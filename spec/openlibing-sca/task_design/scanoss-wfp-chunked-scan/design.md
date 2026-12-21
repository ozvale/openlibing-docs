# scanoss-wfp-chunked-scan — 技术设计

## 1. 方案概述

在 Java 调度侧将“一次扫描整份 WFP”改为“按文件块分片 → 逐片顺序扫描 → 按顶层条目合并结果”。单个大仓版本扫描任一时刻只运行一个分片 scanoss-py 进程，使其结果驻留规模与单个分片相关，而不是与全仓结果总量相关。

最终产物仍为原路径下的 `<workspace>--<时间戳>.json`，顶层仍为 `{文件路径: [匹配...]}`。变更不改变 scanoss 参数、检出规则或下游业务判定。

## 2. 原链路与内存根因

```text
版本扫描生成完整 WFP
  → wfpScanossToJson
  → jsonOfScanoss 构造 scanoss-py 命令
  → CmdInjection.runCmd 单次执行
  → scanoss-py 累积全部 API 响应
  → 聚合为大对象并整体序列化
  → 输出完整 JSON
  → 下游解析
```

内存压力来自 scanoss-py 进程内的全量响应和最终序列化副本。Java 侧原逻辑只启动一次进程，无法限制该进程内部的结果累积；继续增大容器内存只能推迟 OOM，不能改变增长方式。

## 3. 目标流程

```text
wfpScanossToJson
  ├─ 计算 chunkBytes = scanoss.wfp.chunk.size.mb × 1024 × 1024
  ├─ chunkBytes <= 0，或 WFP 不存在，或 WFP 大小 <= chunkBytes
  │    └─ 原单次扫描：jsonOfScanoss → runCmd → STATUS 校验
  └─ WFP 存在且大小 > chunkBytes，且 chunkBytes > 0
       ├─ splitWfpIntoChunks
       │    └─ <wfp 文件名>.<i>.chunk
       ├─ 按 i 从小到大逐片执行
       │    └─ <最终输出文件名>.<i>.chunk.json
       ├─ 全部分片成功后 mergeScanossChunkResults
       │    └─ 覆盖写原最终输出路径
       └─ finally 清理所有已登记的分片和分片结果
```

分片执行日志包括：

- 入口：`generate Json file start, wfp exceeds {} MB, scanning in chunks`
- 每片：`scanoss chunk {}/{} start`

## 4. 详细设计

### 4.1 入口分流与原路径兼容

新增字段：

```java
@Value("${scanoss.wfp.chunk.size.mb:64}")
private int wfpChunkSizeMb;
```

只有 `chunkBytes > 0`、WFP 文件存在且文件大小严格大于阈值时才进入分片路径。以下情况保持原逻辑：

- 小仓 WFP 未超过阈值；
- 配置为 `0` 或负数，显式关闭分片；
- WFP 不存在，仍由原命令执行与错误处理路径处理。

PR 扫描使用独立的 `prScanossJson`，不经过本次新增分片逻辑。

### 4.2 WFP 切分

`splitWfpIntoChunks(Path wfpFile, long chunkBytes)` 使用 `ISO_8859_1` 按行读取和写入，使字节值与字符值一一对应，避免 UTF-8 多字节字符造成预算换算偏差。每行写出时统一使用 `\n`，因此保证的是文件内容和块边界语义，不承诺与原文件换行格式逐字节一致。

切分规则：

1. 以 `file=` 开头的一行视为新文件块起点，后续指纹行属于当前文件块。
2. 首个 `file=` 前的前导行写入第一片。
3. 遇到新的 `file=` 时，如果当前片已有文件块，且“当前累计大小 + 新 header 行大小”超过阈值，则先关闭当前片，再从该 header 开始新片。
4. 不在指纹行中间强制截断；单个文件块超过阈值时仍完整保留。
5. 切分发生 `IOException` 时删除已经创建的分片，再继续向上抛出。

阈值是在 `file=` 边界检查的分片触发条件，不是每片字节数的严格上限：当前文件块的后续指纹行会持续计入本片，直到下一个 `file=` 才再次判断。因此实际分片可能超过配置值，单块超大时尤为明显。

分片命名为 `<wfp 文件名>.<i>.chunk`，`i` 从 `0` 开始，顺序与源文件一致。

### 4.3 分片顺序执行

`scanWfpInChunks` 复用 `jsonOfScanoss` 构造每片命令，保持原有 scanoss URL、key、配置文件及扫描参数不变。分片输入和输出路径由已校验的源路径派生，并通过 `CmdInjection.transPath` 兼容 Windows 路径。

每片流程为：

1. 生成结果路径 `<最终输出文件名>.<i>.chunk.json`；
2. 调用 `CmdInjection.runCmd`；
3. 仅当 `CmdResultInfo.STATUS` 为布尔值 `true` 时继续下一片；
4. 任一片失败立即抛出 `ScaException(500, "generate json failed", "cmd is error")`，不再扫描后续分片，也不进入合并。

顺序执行是本设计约束内存的关键。若改为并行，多个 scanoss-py 进程会同时驻留各自结果，重新放大单任务峰值内存。

### 4.4 结果合并

`mergeScanossChunkResults(List<Path> chunkResults, Path outputFile)` 按分片顺序处理结果：

- 使用 `CREATE + TRUNCATE_EXISTING + WRITE` 打开最终文件，避免旧内容或 scanoss-py 写入模式造成追加重复。
- 使用 fastjson2 `JSONReader` 验证每个非空分片结果以 JSON 对象开始。
- 循环读取顶层字段名和对应值，将字段名与值依次写入最终对象。
- 不存在或大小为 `0` 的分片结果直接跳过；没有任何条目时写出 `{}`。
- 分片结果不是 JSON 对象时抛出 `ScaException`；其他读取或写入异常向上传播。

这里的“流式”粒度是**顶层文件条目**，不是条目内部的每个 match：`readAny()` 仍会物化当前文件的匹配值，`JSON.toJSONString(matches)` 也会生成该值的序列化字符串。因此 Java 堆不再持有整份合并结果，但仍会受单个文件匹配结果大小影响。

切分以源 WFP 文件块互不重叠为前提，合并不额外做顶层 key 去重。最终 JSON 为紧凑格式，条目按分片和分片内读取顺序写出；下游只能依赖 JSON 语义，不能依赖缩进或字节级输出一致性。

### 4.5 异常与资源清理

`scanWfpInChunks` 在 `finally` 中统一删除：

- 所有已生成的 `.chunk` 输入文件；
- 所有已登记的 `.chunk.json` 结果文件。

该清理覆盖正常完成、分片命令失败和合并异常。源 WFP 的删除仍由外层原逻辑负责，只有扫描及合并成功返回后才执行；失败时源 WFP 可保留用于排查。最终输出文件及下游后续清理由原版本扫描流程负责。

### 4.6 配置与回退

| 配置                             | 默认值 | 行为                              |
| -------------------------------- | ------ | --------------------------------- |
| `scanoss.wfp.chunk.size.mb`      | `64`   | 单位 MB；WFP 超过该阈值时启用分片 |
| `scanoss.wfp.chunk.size.mb <= 0` | —      | 关闭分片，恢复原单次扫描          |

默认值通过 `@Value` 提供，本提交未修改 `sca.properties` 或其他部署配置。需要调整时使用现有 Spring 配置机制覆盖。设置为非正数可作为快速回退手段，但大仓原有的 OOM 风险也会随之恢复。

## 5. 架构决策

| 决策     | 选择                             | 原因                                                 |
| -------- | -------------------------------- | ---------------------------------------------------- |
| 改造位置 | Java 调度侧，不修改 scanoss-py   | 避免维护第三方包 fork，保持升级路径                  |
| 分片粒度 | `file=` 文件块                   | 每片都是可独立扫描的完整 WFP，避免文件结果重复或缺失 |
| 执行模型 | 单任务内顺序执行                 | 控制单任务 scanoss-py 进程数量和结果驻留规模         |
| 合并粒度 | 顶层文件条目                     | 避免整份结果进入 Java 堆，同时保持最终 JSON 契约     |
| 小仓策略 | 保留原单次扫描                   | 避免小仓增加进程启动、临时磁盘和合并开销             |
| 输出兼容 | 保持路径和结构，不保证格式化一致 | 下游按 JSON 解析，无需修改业务代码                   |
| 回退方式 | 配置 `<= 0` 关闭分片             | 无需改代码即可恢复原执行路径                         |

## 6. 涉及文件

| 文件                                                                                   | 操作 | 说明                                                                                        |
| -------------------------------------------------------------------------------------- | ---- | ------------------------------------------------------------------------------------------- |
| `src/main/java/com/openlibing/sca/analysis/utils/security/DownLoadFilesUtils.java`     | 修改 | 新增阈值配置、入口分流、`splitWfpIntoChunks`、`scanWfpInChunks`、`mergeScanossChunkResults` |
| `src/test/java/com/openlibing/sca/analysis/utils/security/DownLoadFilesUtilsTest.java` | 修改 | 新增 7 项测试及分片命令结果构造辅助方法                                                     |

本提交实际为 `+434/-6`；没有修改 `sca.properties`、项目级 license 识别代码或其他 PR #430 文件。

## 7. 验证策略

### 7.1 单元测试

| 测试                                                                      | 验证点                                                    |
| ------------------------------------------------------------------------- | --------------------------------------------------------- |
| `splitWfpIntoChunks_splitsByFileBlockWithoutBreakingBlocks`               | 多文件块按边界切分，文件块不跨片，命名和顺序正确          |
| `splitWfpIntoChunks_keepsPreambleWithFirstChunkAndIsolatesOversizedBlock` | 前导内容留在首片，超大块完整保留                          |
| `mergeScanossChunkResults_mergesEntriesAndSkipsEmptyOrMissingChunks`      | 多分片条目完整合并，空/缺失文件跳过，旧输出被覆盖         |
| `mergeScanossChunkResults_withoutAnyEntries_writesEmptyObject`            | 无输入结果时输出 `{}`                                     |
| `wfpScanossToJson_whenWfpExceedsChunkBudget_scansInChunksAndMerges`       | 超阈值后多次执行、最终合并、临时文件清理及源 WFP 成功清理 |
| `wfpScanossToJson_whenAnyChunkFails_throwsAndCleansUpChunks`              | 中间分片失败即抛出并清理，不继续正常合并                  |
| `wfpScanossToJson_whenWfpWithinChunkBudget_runsSingleScan`                | 小 WFP 只执行一次，输入输出路径不变且不产生分片           |

本文是合入后补录，只静态核对上述测试已随提交加入，不把文档补录过程表述为重新执行了业务测试。

### 7.2 大仓环境验收

1. 选择曾触发 OOM 或 WFP 明显超过 64MB 的版本扫描，记录分片数、各分片执行日志、最终结果可解析性及 scanoss-py 峰值 RSS。
2. 对同一仓库分别使用分片与 `<=0` 回退配置验证路径差异；回退测试需评估 OOM 风险，不在受限生产容器直接执行。
3. 对小仓验证只执行一次 scanoss-py，最终结果与改动前语义一致。
4. 注入中间分片失败，确认扫描状态失败、后续分片未执行、临时分片已清理。

## 8. 风险与缓解

| 风险                            | 影响                                             | 缓解或边界                                                                |
| ------------------------------- | ------------------------------------------------ | ------------------------------------------------------------------------- |
| 阈值不是严格分片大小或 RSS 上限 | 超大文件块、超大单文件匹配结果仍可能带来高内存   | 通过大仓实测选择阈值；必要时优化单块或单条目处理，不能宣称绝对防 OOM      |
| 分片数量增加                    | 增加进程启动、连接建立及临时磁盘开销             | 小仓保持快路径；结合 WFP 规模和容器资源调整阈值                           |
| 单任务顺序执行不治理跨任务并发  | 多个版本扫描仍可能叠加内存                       | 本次只保证单任务内串行；全局并发和内存配额另立需求                        |
| 空或缺失分片结果被跳过          | 若命令异常成功但未产出结果，可能表现为空结果     | 依赖 scanoss 命令状态与扫描结果验收；后续可增强缺失结果告警，不在本次扩展 |
| 合并不做重复 key 校验           | 非规范或重复源文件块可能产生重复顶层 key         | 保证输入 WFP 文件块唯一，并通过 AC2 检查切分前后条目完整性                |
| 临时文件磁盘占用                | 分片输入和结果在合并前同时存在，可能增加磁盘峰值 | `finally` 清理；目标环境验收时同时监控 workspace 磁盘余量                 |

## 9. 安全与跨仓影响

- 复用既有命令构造、路径校验、scanoss URL/key 和配置传递，不新增凭证、外部端点或扫描参数。
- 无 REST、MQ、数据库、数据模型或跨仓接口变化。
