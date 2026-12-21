# CI/CD 六类外部调用异常治理任务清单

任务编号与[详细设计](design.md)一致。已完成指对应实现已合入，环境复验和生产观察单独跟踪。

## 已合入的实现

| 任务                    | 实现位置与交付结果                                                                                                                   | 对应的回归测试                                                                                                                                          |
| ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| A1.1 限定 GET 连接池    | `HttpRequestUtil`、`RepoServiceImpl` 和 `PipelineStatusThirdPartyApiClient` 只对 Webhook 和标签查询使用专用连接池                    | `HttpRequestUtilTest`、`RepoServiceImplTest`、`PipelineStatusThirdPartyApiClientTest`                                                                   |
| A1.2 补齐邀请查询       | `XxlJobHandler.getGitCodeInvitations` 复用 A1.1 的 GET 方法，接受邀请仍走原 POST                                                     | `XxlJobHandlerTest`                                                                                                                                     |
| A2 隔离构建记录查询     | `HwBuildClient` 提供专用配置，`BuildServiceImpl.getRecordDetail` 选择按项目缓存的专用客户端                                          | `HwBuildClientTest`、`BuildServiceImplTest`                                                                                                             |
| A3.1 保存快照           | Liquibase 增加可空标题列，`PipelineStartEventHandler`、`PipelineRunRelationEntity` 和 `PipelineRunRelationMapper.xml` 传递触发标题   | `PipelineStartEventHandlerTest`、运行关系写入和读取验证                                                                                                 |
| A3.2 展示快照           | `PipelineServiceImpl.fillRunMetadata` 按运行 ID 批量填充，保留无标题时的原消息                                                       | `PipelineServiceImplTest`                                                                                                                               |
| A4 区分状态与正文       | `OutboundWriteClient` 处理写请求，评论、标签及 MQS 调用方检查状态，消息侧标签删除区分拒绝与限流                                      | `OutboundWriteClientTest`、`PipelineServiceImplTest`、`PrCommentServiceImplTest`、`CrossRegionServiceImplTest`、`PipelineStatusThirdPartyApiClientTest` |
| A5.1 限制排队时间补查   | `PipelineEventConsumer` 在抢占前检查冷却，`BuildServiceImpl` 按记录预约一次补查                                                      | `PipelineEventConsumerTest`、`BuildServiceImplTest`                                                                                                     |
| A5.2 限制状态补投       | `PipelineStatusUpdateConsumer` 校验轮次与次数，`PipelineStatusUpdateProducerImpl` 等待发送确认，`PipelineRunInfoMapper.xml` 条件更新 | `PipelineStatusUpdateConsumerTest`、`PipelineStatusUpdateProducerImplTest`、Mapper 条件更新验证                                                         |
| A6 正确处理分支名与权限 | `PrServiceImpl.setBaseBranchInfo` 分平台处理路径，`fetchBranchData` 分别读取保护状态和权限                                           | `PrBranchInfoTest`、`PrServiceImplTest`、`ThirdPartyParamValidatorTest`                                                                                 |

## 发布及复验顺序

- [ ] 核对目标环境的标题列、任务调度、Redis 和延迟队列，记录服务部署版本。已存在的标题列还要核对类型和可空性。
- [ ] 按[自验证记录](self-test.md)执行 A1 至 A6。用独立测试仓库和隔离队列验证拒绝响应、重复投递、同轮终态和分支不可见。
- [ ] 针对 Issue 581，比对 PR 标签查询返回 403 和 `200 + []` 时的后续写入及同步结果。不能仅根据查询日志判定已跳过同步。
- [ ] 选取流量可比的发布前后时段，记录各接口调用量、异常次数、HTTP 状态分布、耗时和业务结果。无流量的接口留待有样本后验收。
- [ ] 如需回退，按[详细设计](design.md)第 6 节处理相互依赖的调用、已保存的快照和未消费消息。
