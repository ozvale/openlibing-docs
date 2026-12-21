# CI/CD 六类外部调用异常治理交付记录

## 归档范围

本次将六个业务 Issue 对应的七个已合入 PR 归入同一份[详细设计](design.md)。实现核对基线为 `openlibing/openlibing-cicd` 的 [15b9e9519](https://gitcode.com/openlibing/openlibing-cicd/commit/15b9e95192727a86a930a8da177e84ed18aedb62)。下表的提交为各 PR 合入主干产生的提交。A1 的两个提交按先后顺序列出。

| 编号 | 业务 Issue                                                       | 已合入 PR                                                                                                                                          | 合入提交                                                                                                                                                                                                                 | 实现范围                         |
| ---- | ---------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | -------------------------------- |
| A1   | [581](https://gitcode.com/openlibing/openlibing-cicd/issues/581) | [737](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/737)、[746](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/746) | [958f29020](https://gitcode.com/openlibing/openlibing-cicd/commit/958f29020811f2f50a703921cf3f48d78773ce69)、[5cd904da5](https://gitcode.com/openlibing/openlibing-cicd/commit/5cd904da51c6b4fcef2be160f1d2ad1faf408785) | Webhook、PR 标签和邀请列表 GET   |
| A2   | [583](https://gitcode.com/openlibing/openlibing-cicd/issues/583) | [738](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/738)                                                                           | [d94897acf](https://gitcode.com/openlibing/openlibing-cicd/commit/d94897acfd832ce2ccf9ae588829202d203b88db)                                                                                                              | CodeArts 构建记录详情查询        |
| A3   | [585](https://gitcode.com/openlibing/openlibing-cicd/issues/585) | [740](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/740)                                                                           | [7c281bea2](https://gitcode.com/openlibing/openlibing-cicd/commit/7c281bea2a3cd48611c57c096d2af19bd4984343)                                                                                                              | 流水线执行历史的 PR 标题         |
| A4   | [588](https://gitcode.com/openlibing/openlibing-cicd/issues/588) | [743](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/743)                                                                           | [04605edcf](https://gitcode.com/openlibing/openlibing-cicd/commit/04605edcf3dd383bb9535e953b7f97e1cba7d81c)                                                                                                              | PR 评论、标签写入和 MQS 发送     |
| A5   | [589](https://gitcode.com/openlibing/openlibing-cicd/issues/589) | [744](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/744)                                                                           | [beed82f2a](https://gitcode.com/openlibing/openlibing-cicd/commit/beed82f2aebc3bee9ffd604cccee64cd3313c806)                                                                                                              | 排队时间补查和流水线状态补投     |
| A6   | [590](https://gitcode.com/openlibing/openlibing-cicd/issues/590) | [745](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/745)                                                                           | [62ff994c7](https://gitcode.com/openlibing/openlibing-cicd/commit/62ff994c72388fc48031b6ec235a4192efa76ccb)                                                                                                              | GitCode 目标分支与协作者权限查询 |

## 设计与实现核对

| 设计点            | 来源                                     | 覆盖情况                       | 实现证据                                                                             | 限制及待验证项                                                                       |
| ----------------- | ---------------------------------------- | ------------------------------ | ------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------ |
| A1 限定连接池     | [需求范围](proposal.md)、详细设计第 2 节 | 连接策略已覆盖，失败语义待复验 | `sendGetWithoutConnectionReuse`、消息客户端 GET 分支、邀请查询                       | 邀请列表在第二次提交补齐。标签 GET 遇到 403 返回空列表，需对照成功空结果检查后续写入 |
| A2 构建记录详情   | 详细设计第 2 节、[任务清单](tasks.md) A2 | 已覆盖                         | `recordDetailHttpConfig`、`getOrCreateRecordDetailClient`                            | 与 A1 重叠的四份样本沿用 A1，需观察新增握手成本                                      |
| A3 运行标题快照   | 详细设计第 3 节、任务 A3.1 和 A3.2       | 已覆盖                         | `20261217_pipeline_run_pr_title`、`extractPrTitleFromRequestBody`、`fillRunMetadata` | 缺少快照时原消息可能为空，需复核实际触发与入库                                       |
| A4 写请求失败语义 | 详细设计第 4 节、任务 A4                 | 已覆盖                         | `OutboundWriteClient.Result.isOk`、`sendMqsMessage`、标签删除状态分支                | 真实权限拒绝仍需保留并单独处置                                                       |
| A5 两类超时恢复   | 详细设计第 5 节、任务 A5.1 和 A5.2       | 已覆盖                         | `deferTimedOutBuild`、`retryTimeout`、`markTimeoutFailed`                            | 依赖 Redis、定时任务和消息投递确认，需跨服务复验                                     |
| A6 分支保护和权限 | 详细设计第 4 节、任务 A6                 | 已覆盖                         | `setBaseBranchInfo`、`fetchBranchData`                                               | 真实不存在或不可见的目标仍可能返回 404                                               |

[评审页](design-review.html) 按相同编号整理处理分歧与验收条件。七个 PR 均为后端改动，沿用现有页面和返回字段，无新增页面原型。随业务代码合入的 `PipelineEndpointConfig` 集中读取 Webhook 回调地址模板和站点环境，目标环境还需核对配置刷新后的回调地址。

## 验证结论

[自验证记录](self-test.md) 汇总原 PR 中可追溯的测试结果，并列出各环境复验步骤。部分 PR 的增量覆盖率低于 80%，未采集行与未命中行分开保留。已有本地证据不能代替真实依赖联调，当前没有足以判定生产异常已消失的对照数据。
