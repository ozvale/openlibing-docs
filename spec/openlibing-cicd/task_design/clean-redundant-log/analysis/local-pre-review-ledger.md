# 本地预检视台账（clean-redundant-log-573）

检视对象：openlibing-cicd 分支 `clean-redundant-log-573` 对 `upstream/master` 三点 diff（45 文件 +1592/-487）。
检视依据：gitcode-pr-review 本地预检视模式（16 维度 + coding-standards java.md），多子代理并发分片，子代理只检不改。
收敛判据：末轮新增意见数 = 0，且末轮为零修复动作的纯复检轮。

## 轮次记录（收敛判据：末轮新增意见数 = 0）

| 轮次 | 新增意见数（阻塞/重要/建议） | 处置摘要                                                        | 修复 commit |
| ---- | ---------------------------- | --------------------------------------------------------------- | ----------- |
| R1   | 13（2/0/11）                 | 已修复 6（含 1 阻塞）、驳回 1（阻塞误报）、定性记录不修 6       | `6a55fde5`  |
| R2   | 1（0/0/1）                   | 已修复 1（deletePrLabel 异常路径无用例）                        | `e03b1083`  |
| R3   | **0**                        | 末轮纯复检（分片复检 + 增量交叉抽检两子代理均零新增），收敛成立 | ——          |

## 意见台账

### R1（13 条 = 2 阻塞 + 11 建议）

**已修复（6，commit `6a55fde5`）**

| 意见                                            | 位置                           | 修复内容                                                                                                                                                                                                                                                                   |
| ----------------------------------------------- | ------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| SWR 列表分页截断（阻塞）                        | ImageServiceImpl.getImageRepos | 单次调用只取默认页，仓库数超限的项目列表不完整且部分数据流入归档判定。改为分页拉全量：limit=1000/offset 递增、`page.size() < 1000` 终止；响应体缺失或异常的项目不进返回结果（归档判定对其豁免）。SDK sources jar 实证 limit/offset 均为 String Query 参数、1000 为官方上限 |
| Gitee note 报文缺 pull_request 段解引用（建议） | NoteEvent.handleGiteeFlow      | 无 pull_request 段的报文（issue/commit 评论）按非 PR 评论早退返回；三消费方（Start/Stop/Retry EventHandler）均按 noteType 过滤，返回语义闭合                                                                                                                               |
| ImageEntity.manageStatus 注释缺 DELETED（建议） | ImageEntity                    | 注释补 DELETED 枚举说明                                                                                                                                                                                                                                                    |
| 镜像异常日志缺异常对象与上下文（建议）          | ImageServiceImpl.getImageTags  | error 日志补异常对象与 org/image 参数                                                                                                                                                                                                                                      |
| 测试注释定性措辞不符（建议）                    | PipelineEventConsumerTest      | 类注释与用例注释改为「fastjson2 非数组 body 抛 ClassCastException，统一按解析失败处理」                                                                                                                                                                                    |
| PrLabel 日志断言用臆断文案（建议）              | PrLabelServiceImplTest         | 四分支断言按实际文案（`Delete label({}) success/failed/not present/rate limited`）以「级别 + 子串」过滤；ListAppender try 前 attach、finally detach，避免跨用例污染                                                                                                        |

**已驳回（1，阻塞误报）**

| 意见                          | 驳回证据                                                                                                                                                                                         |
| ----------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| recordPipelineInfo 疑为死代码 | git 考古 `e9bd08b5` 终审确认：旧路径端点删除、service 方法保留；三处调用方仍在调用（HwApigController:71、PipelineStatusUpdateConsumer:128、PipelineStartEventHandler:675），全仓 grep 实证无遗漏 |

**定性记录不修（6，均非本轮引入、无行为影响）**

- PrLabelServiceImpl switch 无 default 分支（枚举分支穷尽，编译器兜底）
- HwCloudClient 既有写法与测试形态（第十二批已按检视意见改毕，剩余形态意见不属本轮范围）
- AuthInterceptor uri 上下文（第十批仅动日志级别/文案，行为不变）
- XxlJobHandler selectList 下推（既有实现，与本轮无涉）
- 其余 2 条同性质写法类意见，合并记录

### R2（1 条，建议，commit `e03b1083`）

| 意见                               | 修复内容                                                                                                                                                                    |
| ---------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| deletePrLabel 请求抛异常路径无用例 | 新增 `deletePrLabel_RequestThrows_ReturnsFailed`：mock HttpRequest 链式 header 返回自身、execute 抛 RuntimeException，断言返回 FAILED；PipelineServiceImplTest 267/267 通过 |

### R3（0 条，收敛轮）

末轮纯复检，两个子代理（全量分片复检 + 6a55fde5/e03b1083 增量交叉抽检）均零新增意见。复检中实证通过的关键点：SWR SDK 契约（limit=1000 为官方上限）、fetchComplete 语义（部分数据不流入归档）、Gitee 守卫三消费方过滤闭合、ListAppender finally 卸载无跨用例污染、e03b1083 mock 契约有效、accessToken @ToString.Exclude 不泄露、全仓 deletePrLabel 引用无遗漏。

> 修复产生的测试基线（最新）：ImageServiceImplTest 52、NoteEventRoundTripTest 5、PrLabelServiceImplTest 15、PipelineServiceImplTest 267、XxlJobHandlerTest 39、PipelineEventConsumerTest 3，全绿。
