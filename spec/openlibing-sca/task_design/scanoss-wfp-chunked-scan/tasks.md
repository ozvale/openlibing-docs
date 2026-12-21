# scanoss-wfp-chunked-scan — 实现任务

## 进度: 6/6 complete

实现依据：PR #430 中提交 `dbf85fdeeda4412a583d560d0d04818764f1a6b3`，已合入 `master`。本清单只回溯 scanoss 大仓内存治理，不包含项目级 license 识别链路。

- [x] Task 1: 在 `DownLoadFilesUtils` 新增 `scanoss.wfp.chunk.size.mb` 配置（默认 `64`，`<=0` 关闭）、WFP `file=` 前缀及分片文件后缀常量；配置默认值只落在 `@Value`，未提交 `sca.properties` 变更。
- [x] Task 2: 实现 `splitWfpIntoChunks`：使用 `ISO_8859_1` 按行读取，在 `file=` 边界按阈值分片，保留前导内容，不拆单个文件块；切分失败时清理已创建分片。
- [x] Task 3: 实现 `scanWfpInChunks`：逐片复用 `jsonOfScanoss` 构造命令并调用 `CmdInjection.runCmd`，校验 `STATUS`，失败时抛出 `ScaException(500, "generate json failed")`，不执行后续分片和结果合并。
- [x] Task 4: 实现 `mergeScanossChunkResults`：使用 fastjson2 `JSONReader` 逐顶层文件条目读取，经 `BufferedWriter` 覆盖写最终 JSON；跳过空或缺失分片结果，无条目时输出 `{}`。
- [x] Task 5: 在 `wfpScanossToJson` 接入阈值分流：小 WFP、文件不存在或配置 `<=0` 时保持原单次扫描；超阈值时执行分片扫描与合并，并在 `finally` 中清理 `.chunk` 和 `.chunk.json` 临时文件。
- [x] Task 6: 在 `DownLoadFilesUtilsTest` 新增 7 项测试及辅助方法，覆盖：
  - 文件块边界切分、前导内容与超大文件块；
  - 多分片合并、空/缺失结果跳过、旧输出覆盖及空对象输出；
  - 超阈值分片编排与成功清理、中间分片失败清理、小 WFP 原路径兼容。

## 交付核对

- 实现文件：`DownLoadFilesUtils.java`。
- 测试文件：`DownLoadFilesUtilsTest.java`。
- 提交规模：`+434/-6`。
- 业务行为：只改变大 WFP 的版本扫描执行方式；最终输出路径和顶层 JSON 结构保持不变。
- 验证证据边界：本 spec 在 PR 合入后补录，已静态核对实现及 7 项新增测试存在；本次未重新运行业务单测或大仓性能测试，不额外声明测试通过或内存收益数值。
