# scanoss-wfp-chunked-scan — scanoss 大仓内存治理

## 需求背景

大仓版本扫描通过 `DownLoadFilesUtils#wfpScanossToJson` 执行 `scanoss-py scan --wfp <wfp> --output <json>`。scanoss-py 会先将各文件的 API 响应保存在内存中，扫描结束后再聚合并序列化整份结果；仓库和匹配结果越大，进程峰值内存越高，最终可能 OOM，导致版本扫描失败。

现有命令使用 `-F 256` 返回全部匹配，进一步放大了结果体量。仅调整请求并发或 POST 大小不能改变“全量结果驻留后统一序列化”的内存模型，因此需要在 Java 调度侧限制单次 scanoss-py 处理的数据规模。

本文依据已合入的 [PR #430](https://gitcode.com/openlibing/openlibing-sca/merge_requests/430) 补录，只覆盖提交 [`dbf85fde`](https://gitcode.com/openlibing/openlibing-sca/commit/dbf85fdeeda4412a583d560d0d04818764f1a6b3) 的 scanoss 大仓内存治理。

## 功能描述

### 做

- 为版本扫描新增 WFP 分片阈值 `scanoss.wfp.chunk.size.mb`，默认 `64` MB；配置值 `<= 0` 时关闭分片。
- WFP 超过阈值时，按 `file=` 文件块边界切分，避免把一个文件的指纹拆到不同分片。
- 逐片顺序执行 scanoss-py，每个进程只处理一个 WFP 分片并输出独立 JSON。
- 使用 fastjson2 `JSONReader` 按顶层文件条目读取各分片结果，再通过 `BufferedWriter` 写入同一个最终结果文件。
- 任一分片失败时停止后续扫描并向上抛出异常；已创建的分片及分片结果在 `finally` 中清理。
- 保持最终输出路径和顶层 JSON 结构不变，使下游版本扫描解析逻辑无需改造。

### 不做

- 不修改 scanoss-py 第三方包及其扫描算法。
- 不调整 `-F 256`、`--min-snippet-*` 等影响扫描覆盖面的参数。
- 不修改 PR 扫描的 `prScanossJson` 路径；本变更只接入版本扫描的 `wfpScanossToJson`。
- 不修改下游 scanoss 结果的业务解析、入库和合规判定规则。
- 不引入跨任务并发治理或全局内存配额；多个版本扫描任务仍按既有调度方式运行。
- 不覆盖 PR #430 中项目级 license 识别、声明深度、表达式继承及 PR license 上下文等其他改动。

## 验收标准

- [ ] AC1：对超过阈值的大仓 WFP，日志显示按多个分片顺序扫描，最终只向下游提供一个结果 JSON；在合理阈值及目标容器内存规格下完成扫描，不再复现原全量扫描 OOM。
- [ ] AC2：合并结果保持 `{文件路径: [匹配...]}` 的顶层结构，覆盖全部分片条目，无因切分产生的重复文件块，下游可正常解析；只保证 JSON 语义等价，不要求缩进或字节级一致。
- [ ] AC3：WFP 未超过阈值、文件不存在或配置 `<= 0` 时，沿用原单次扫描分支，不创建 `.chunk` 或 `.chunk.json` 文件。
- [ ] AC4：切分只发生在 `file=` 边界；首个 `file=` 前的前导内容保留在第一片，单个文件块超过阈值时不拆块。
- [ ] AC5：任一分片命令失败时抛出 `ScaException(500, "generate json failed")`，不执行结果合并，并清理已创建的分片和分片结果。
- [ ] AC6：分片结果为空或文件缺失时按实现跳过；全部结果为空时输出 `{}`；已有最终输出文件在合并时被覆盖而非追加。
- [ ] AC7：新增单测覆盖切分、前导内容、超大文件块、结果合并、空结果、分片编排、失败清理和原路径兼容，并在目标环境执行通过。
- [ ] AC8：在大仓场景记录 scanoss-py 峰值 RSS 和分片数量，确认内存不再随全仓结果总量线性增长；阈值是分片控制参数，不作为绝对 RSS 上限。

## 影响范围

| 维度       | 影响                                                                                                           |
| ---------- | -------------------------------------------------------------------------------------------------------------- |
| 业务仓     | `openlibing/openlibing-sca`                                                                                    |
| 模块       | `analysis/utils/security`，版本扫描的 scanoss WFP 执行链路                                                     |
| Java 实现  | `src/main/java/com/openlibing/sca/analysis/utils/security/DownLoadFilesUtils.java`                             |
| 测试       | `src/test/java/com/openlibing/sca/analysis/utils/security/DownLoadFilesUtilsTest.java`                         |
| 配置       | 新增可选 Spring 属性 `scanoss.wfp.chunk.size.mb`，代码默认值 `64`；未修改 `sca.properties`，无强制部署配置变更 |
| 接口与数据 | 无 REST、MQ、数据库 schema 或最终 JSON 顶层契约变化                                                            |
| 资源       | 大仓扫描增加分片及分片结果临时文件，并增加多次进程启动开销；临时文件在分片流程结束时清理                       |
| 跨仓影响   | 无                                                                                                             |
