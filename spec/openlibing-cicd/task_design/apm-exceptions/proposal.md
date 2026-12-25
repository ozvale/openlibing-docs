# CI/CD 六类外部调用异常治理

## 背景与目标

openLiBing 的 CI/CD 服务在查询代码托管平台、同步 PR 状态和读取 CodeArts 构建信息时，APM 多次记录连接中断、超时及 HTTP 错误响应。容器日志里同名关键字还会出现在 PR 评论正文中。直接统计日志命中数，无法判断哪次外部请求失败、业务最终是否完成。

本次治理保留接口监控，减少可以避免的外部请求和重复调用，让业务能区分网络失败、HTTP 拒绝和缺少数据。对仍可能出现的异常，给出可按接口复核的验收条件。

## 需求范围

| 编号 | 异常                              | 业务场景                         | Issue                                                            | 已合入 PR                                                                                                                                          |
| ---- | --------------------------------- | -------------------------------- | ---------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| A1   | Broken pipe                       | Webhook、PR 标签和邀请列表 GET   | [581](https://gitcode.com/openlibing/openlibing-cicd/issues/581) | [737](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/737)、[746](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/746) |
| A2   | unexpected end of stream          | CodeArts 构建记录详情查询        | [583](https://gitcode.com/openlibing/openlibing-cicd/issues/583) | [738](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/738)                                                                           |
| A3   | Read timed out                    | 流水线执行历史的 PR 标题         | [585](https://gitcode.com/openlibing/openlibing-cicd/issues/585) | [740](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/740)                                                                           |
| A4   | HTTP 403                          | PR 评论、标签写入和 MQS 发送     | [588](https://gitcode.com/openlibing/openlibing-cicd/issues/588) | [743](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/743)                                                                           |
| A5   | timeout                           | 排队时间补查和流水线状态补投     | [589](https://gitcode.com/openlibing/openlibing-cicd/issues/589) | [744](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/744)                                                                           |
| A6   | FileNotFoundException（HTTP 404） | GitCode 目标分支与协作者权限查询 | [590](https://gitcode.com/openlibing/openlibing-cicd/issues/590) | [745](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/745)                                                                           |

## 验收原则

- A1、A2 在可比流量下检查异常发生率，同时确认连接开销和最终失败率。相同调用链中的两个异常不能直接相加推算失败请求数。
- A3 以每次运行保存的标题为准。执行历史不再为标题向代码托管平台发请求。没有快照时保留构建参数中的原消息。
- A4、A6 分开核对 Java 异常和 HTTP 状态。拒绝写入时不能报告成功，权限查询缺失时不能放宽权限。
- A5 验证补查和补投都有上限。过期消息不得覆盖新一轮运行结果。

本次不调整 APM 采集范围，不更改外部平台授权，不改造前端页面，也不追溯补录历史标题。

## 阅读顺序

[详细设计](design.md) 说明六条处理路径及回退条件。[评审页](design-review.html) 可下载后离线打开。[任务清单](tasks.md) 对照实现位置，[自验证记录](self-test.md) 给出复测步骤，[交付记录](archive.md) 列出合入版本与证据边界。
