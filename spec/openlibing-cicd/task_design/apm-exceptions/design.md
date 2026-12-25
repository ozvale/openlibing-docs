# CI/CD 六类外部调用异常治理详细设计

**适用服务**　openLiBing 的 `openlibing-cicd`。本文按七个业务 PR 合入后的实现归档。合入版本见[交付记录](archive.md)，验证方法见[自验证记录](self-test.md)。

## 1. 从现象定位到调用

APM 的外部调用异常、上游 HTTP 状态和业务最终结果分别回答三个问题。请求在什么阶段出错？对端返回了什么？这次业务操作最终完成了吗？一次请求可能先出现底层异常，随后由客户端恢复。反过来，应用即使没有打印堆栈，也可能收到真实的拒绝响应。

| 编号 | APM 现象                          | 业务场景                         | Issue                                                            | 已合入 PR                                                                                                                                          |
| ---- | --------------------------------- | -------------------------------- | ---------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| A1   | Broken pipe                       | Webhook、PR 标签和邀请列表 GET   | [581](https://gitcode.com/openlibing/openlibing-cicd/issues/581) | [737](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/737)、[746](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/746) |
| A2   | unexpected end of stream          | CodeArts 构建记录详情查询        | [583](https://gitcode.com/openlibing/openlibing-cicd/issues/583) | [738](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/738)                                                                           |
| A3   | Read timed out                    | 流水线执行历史的 PR 标题         | [585](https://gitcode.com/openlibing/openlibing-cicd/issues/585) | [740](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/740)                                                                           |
| A4   | HTTP 403                          | PR 评论、标签写入和 MQS 发送     | [588](https://gitcode.com/openlibing/openlibing-cicd/issues/588) | [743](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/743)                                                                           |
| A5   | timeout                           | 排队时间补查和流水线状态补投     | [589](https://gitcode.com/openlibing/openlibing-cicd/issues/589) | [744](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/744)                                                                           |
| A6   | FileNotFoundException（HTTP 404） | GitCode 目标分支与协作者权限查询 | [590](https://gitcode.com/openlibing/openlibing-cicd/issues/590) | [745](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/745)                                                                           |

先按异常栈中第一个业务方法确定调用，再结合 HTTP 方法、目标接口和运行结果归类。`Read timed out` 与 `timeout` 都可能表现为 `SocketTimeoutException`，处理方式取决于该请求能否省去、能否安全补查。日志正文中的 PR 评论、构建输出也可能包含同名异常字符串，不能仅凭关键字命中认定服务出错。

## 2. 读请求的连接策略

### A1　写出请求时发生 Broken pipe

`SocketException: Broken pipe` 出现在 OkHttp 向连接写入请求的阶段。若对端已回收空闲连接，客户端再次写入时可能失败。异常栈能确定写入失败的阶段，无法单独确定连接何时关闭、由谁关闭。

| 触发点               | 调用路径                                                                               | 保留的业务行为                                |
| -------------------- | -------------------------------------------------------------------------------------- | --------------------------------------------- |
| 流水线详情或权限检查 | `RepoServiceImpl.getRepoWebhookList` → `HttpRequestUtil.sendGetWithoutConnectionReuse` | 按原平台查询 GitCode 或 Gitee，沿用原响应解析 |
| PR 标签同步          | `PipelineStatusThirdPartyApiClient.getPrLabels` → `sendMqRequest` 的 GET 分支          | 读取现有标签，保留拒绝访问、限流和超时处理    |
| 定时接受项目邀请     | `XxlJobHandler.getGitCodeInvitations` → `sendGetWithoutConnectionReuse`                | 非 200 返回空列表，接受邀请的 POST 路径不变   |

通用请求工具和消息客户端分别从已有 OkHttp 客户端派生专用 GET 客户端，独立连接池设置 `maxIdleConnections = 0`。连接空闲后不留在池中等待下次使用。原有超时、重定向及客户端重试策略随派生客户端保留。该策略只覆盖表中查询，不为业务增加重试，也不改变全局连接池。

**标签查询的验收边界**　Webhook 列表收到 500 时抛出异常。标签列表收到 500 时抛出业务异常，收到 403 时则记录告警并返回空列表。`PipelineServiceImpl` 用返回集合计算待添加标签。当期望标签非空时，403 和 `200 + []` 都可能进入添加路径。仅凭空列表或日志中的跳过提示无法确认没有继续写入。这是原有行为，连接池调整没有消除该风险，Issue 581 的失败语义需单独复验。

### A2　响应头未读完时发生 unexpected end of stream

10 份历史样本中，6 份来自构建记录查询，3 份来自 Webhook 列表，1 份来自 PR 标签列表。后两条路径复用 A1 的调整。若同一异常栈同时含 `Broken pipe` 和附带的 `EOFException`，保留主异常和附带异常的关系，不据此推算两次业务失败。

构建记录查询路径为 `PipelineEventConsumer.handleQueueTimeEvent` → `BuildServiceImpl.fillQueueTime` → `getRecordDetail` → `CodeArtsBuildClient.showBuildRecord`。`HwBuildClient.buildRecordDetailClient` 在 SDK 默认 HTTP 配置上指定不保留空闲连接的连接池。服务仍按项目缓存这个 SDK 客户端，其他构建接口使用原有配置。客户端实例可以复用，已空闲的底层连接不会保留。

**共同取舍**　这两项改动减少复用失效空闲连接的机会。服务端、网关或网络在请求途中断开连接时，两类异常仍可能出现。握手增加也可能拉长尾部耗时，因此同时观察接口成功率、P95、P99 和建连成本。

## 3. 执行历史的标题来源

### A3　移除列表中的 PR 标题补查

历史堆栈指向 `PipelineServiceImpl.queryPrTitle`。缓存未命中时，列表会异步请求 GitCode 或 Gitee，等待响应头时可能出现 `Read timed out`。用 PR 当前标题刷新旧运行还会让历史展示随改名而变化。

1. **触发时提取。** 流水线启动成功并取得运行 ID 后，`PipelineStartEventHandler` 依次读取 Webhook 中的 `merge_request.title`、`pull_request.title` 和 `object_attributes.title`。取首个非空白标题并去除首尾空白，缺失或无法解析时不生成标题。
2. **按运行保存。** `pipeline_run_relation.pr_title` 为可空 `TEXT`。新增运行关系时写入标题。按运行 ID 更新已有关系时，对非空白输入使用 `COALESCE(pr_title, 新标题)`，保留已保存的非空值。同一 PR 改名后再次触发，新的运行可以有不同标题。
3. **列表按批读取。** `POST /openlibing-cicd/project/pipeline/pipeline-run/list` 仍从 CodeArts 获取运行记录。分页或 Merge ID 筛选后，`fillRunMetadata` 复用 `selectByPipelineRuns` 批量查询执行人和标题，按 `pipeline_run_id` 匹配。标题展示不再依赖缓存或单独的 GitCode、Gitee 调用。

| 输入场景                                                                   | `build_params.message` 的返回结果        |
| -------------------------------------------------------------------------- | ---------------------------------------- |
| 同一 PR 先以“修正构建参数”触发，改名为“修正发布参数”后再触发，两次快照完整 | 两条运行各自展示触发时的标题             |
| 运行关系缺失、标题为空白或手动运行没有标题快照                             | 保留 CodeArts 原消息，原消息为空时仍为空 |
| 运行没有 `build_params`                                                    | 保持原结构，不额外构造字段               |

本次没有新增前端字段。缺少快照的记录仍需与新触发且成功写入快照的记录分开验收。列表不执行历史标题补录。

## 4. HTTP 状态与业务结果

### A4　写请求收到 403

PR 评论、标签删除和 MQS 发送的历史栈中，底层 `HttpURLConnection` 读取拒绝响应时产生 `IOException`。表单评论另有一个业务问题，收到 `403` 和 `{}` 时仍可能按成功响应解析。

迁移的写路径使用共享 `OutboundWriteClient`，返回状态码和响应体。连接、写入和读取沿用该客户端的默认 10 秒超时。关闭自动重定向、连接失败自动重试，并将请求体标记为一次性写入，防止客户端在 `503` 携带 `Retry-After: 0` 时自动重放。该限制只约束此客户端的一次调用，业务消息的补投策略见 A5。

| 场景                                           | 响应处理                                                                                                                                                   |
| ---------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `PrCommentServiceImpl` 的表单及 JSON 评论      | 先判断 HTTP 状态，非 2xx 走失败处理，不能把空 JSON 对象当作成功证明                                                                                        |
| `CrossRegionServiceImpl.sendMqsMessage`        | 保留认证头和调用方指定的内容类型，非 2xx 返回 `SEND_FAILED`，成功响应再按 MQS 协议解析                                                                     |
| `PipelineServiceImpl.addRpLabel` 直接添加标签  | `OutboundWriteClient.postJson` 收到 2xx 时返回成功，非 2xx 返回 `false`。消息同步添加标签走 `PipelineStatusThirdPartyApiClient.addPrLabel`，沿用消息客户端 |
| `PipelineServiceImpl` 的标签删除               | 2xx 返回成功，404 表示目标已不存在。即使正文含 `Labels not found`，403 仍为失败，429 仍为限流                                                              |
| `PipelineStatusThirdPartyApiClient` 的标签删除 | 保留消息客户端路径，同样排除 403 和 429 被正文误判为已删除的情况                                                                                           |

HTTP 状态与传输异常分别处理。收到真实的 403 时仍需检查调用身份、仓库权限及服务端策略。验收时同时检查上游状态和业务结果，不能只看 `Server returned HTTP response code: 403 for URL` 是否消失。

### A6　目标分支名被拆分导致 404

`PrServiceImpl.setBaseBranchInfo` 在校验仓库、账号和分支名后，按平台构造请求。GitCode 将分支名作为一个路径段传递，例如 `release/v1` 对应 `branches/release%2Fv1`。编码只作用于分支参数，Gitee 保留原来的路径处理。

补查前先清空派生字段 `baseProtected` 和 `basePermission`。分支保护和协作者权限并发查询，各自只使用本轮成功响应中存在的 `protected` 或 `permission` 字段。GitCode 客户端关闭连接失败自动重试和重定向。若首次收到 503 且响应头含 `Retry-After: 0`，OkHttp 仍可能重发一次 GET。以最终响应为准，404、其他非成功响应、解析失败或字段缺失时，相关值保持未知，另一项成功的结果仍然保留。

例如，分支返回 404、协作者查询成功时，保留协作者信息，不能推断分支未受保护。反过来，权限查询失败也不能沿用预填权限。真实不存在或不可见的分支仍可能返回 404。

## 5. CodeArts 超时后的补查和补投

### A5　区分记录、项目和消息

10 份 `timeout` 样本中，8 份来自构建排队时间补查，2 份来自流水线详情查询。两者都可能在读响应头时超时。保留 SDK 超时配置，按各自的业务单位限制后续调用。

#### 构建排队时间

1. `PipelineEventConsumer` 在抢占记录前检查项目冷却。冷却中的项目暂缓查询，避免留下无法继续处理的 `ANALYZING` 记录。
2. `BuildServiceImpl.getRecordDetail` 将异常链中的 `RequestTimeoutException` 或 `SocketTimeoutException` 识别为内部超时结果。`fillQueueTime` 对该项目设置 60 秒冷却，后到的 429 不缩短已有冷却时间。
3. 按记录 ID 在 Redis 中用 `setIfAbsent` 预约，窗口为 24 小时。首次预约成功将查询状态恢复为 `INITIALIZED`，由后续 `queryQueueTimeHandler` 扫描拾取。冷却到期仅表示允许再查，实际执行时间取决于任务调度。
4. 已使用预约机会又超时，或写入预约所需的 Redis 操作失败，保留 `ANALYZE_FAILED`。该状态针对排队时间分析，不改变构建执行结果。

#### 流水线状态消息

| 消费条件                                                     | 行为                                                                                                                             |
| ------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------- |
| 首次收到消息，含首次终态通知                                 | 正常处理，不因本地已有终态而跳过首次详情查询                                                                                     |
| 发生超时，`timeoutRetryCount` 小于 3                         | 在原消息上更新超时次数和发送时间，保留密文、扩展字段和业务重跑轮次 `retryNum`，投到 60 秒延迟队列并等待发送确认                  |
| 发生限流                                                     | 按限流逻辑补投，保留已有超时次数。三次上限仅指同一消息因超时引起的补投                                                           |
| 超时补投到达时，本地轮次更新，或同轮本地已终态且来信为非终态 | 直接跳过，不再查询外部接口。若无法读取当前记录，继续处理，避免误丢消息                                                           |
| 补投失败或超时次数耗尽                                       | 停止本次补投并告警。`markTimeoutFailed` 只将相同运行 ID、相同轮次且尚未终态的 `pipeline_run_info.message_status` 设置为 `FAILED` |

终态包括 `COMPLETED`、`FAILED`、`CANCELED` 和 `SKIPPED`。失败标记不改流水线的业务状态 `status`。若标记写库异常，按运行 ID 和轮次核实实际状态、队列中是否已有消息，再决定是否需要补发。

## 6. 发布、观测与回退

**发布顺序**　先应用 Liquibase 变更 `20261217_pipeline_run_pr_title`，确认 `pipeline_run_relation.pr_title` 可用后再发布服务。列已存在时跳过加列，缺表时加列会失败。确认 Redis 可用、排队时间任务在调度、60 秒延迟队列可路由并能收到发送确认。无需更改 APM 黑名单或日志级别。

**对照方法**　按环境、版本、实例、目标接口和 HTTP 方法分组，选择发布前后等长且流量可比的时段。每万次调用异常数 = 该接口指定异常事件数 ÷ 该接口调用数 × 10 000。事件数可能包含同一次业务操作的多次尝试。分母为零时标记无样本。A3 已移除的调用用执行历史访问量和调用链验证，不能拿消失的外部调用作分母。

| 对象   | 首要观察项                                                                 | 必须一起检查的业务结果                                             |
| ------ | -------------------------------------------------------------------------- | ------------------------------------------------------------------ |
| A1、A2 | 分接口异常频次、P95/P99、每千次请求的新建连接数及 TCP/TLS 耗时（有采集时） | Webhook 校验、标签同步、邀请处理和构建详情最终失败率               |
| A3     | 有列表访问时，调用链中不再出现 `queryPrTitle` 补查                         | 触发时有标题的新运行展示正确，历史原消息、执行人和筛选结果符合预期 |
| A4、A6 | Java 异常频次与 HTTP 403、404 分开统计                                     | 拒绝响应无误报成功，含斜杠的可见分支可读取，未知权限未被放宽       |
| A5     | 同项目重复查询、超时补投次数、队列积压                                     | 排队时间补齐率、终态落库延迟、失败标记与告警是否一致               |

**回退条件**　发现写操作误报成功、权限错误放宽、消息覆盖新轮次等正确性问题应立即停止放量。若连接成本或队列积压持续恶化，按受影响路径回退应用并复查上述指标。A1 的邀请查询依赖先前引入的专用方法，单独撤销时先处理调用方。A3 先回退应用并保留标题列和数据。A5 回退前核对待消费的延迟消息、运行轮次和 Redis 冷却状态，防止重复补发。
