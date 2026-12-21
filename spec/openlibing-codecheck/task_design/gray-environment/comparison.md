# 【openlibing-codecheck】灰度环境搭建和切换 · 三仓实现对比

## 一、结论和取证范围

CodeCheck 与 vulnerability 的启动、版本注册、下游选择和全局任务启用条件保持一致。它与 CICD 都按独立 RabbitMQ vhost 隔离消息，沿用原有业务库和 Liquibase。**差异最大的环节是延迟派发**。CodeCheck 的稳定调度器会扫描两组共享的任务记录，流水线回调也可能落到另一组。单独切换实例的 MQ 连接无法还原任务最初的受理组，CodeCheck 为这两种场景增加了短期归属记录和跨组发送能力。

| 对象          | 核对版本                                                                                                                                       | 证据范围                                                                                                               |
| ------------- | ---------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| CodeCheck     | [灰度接入提交 b0f871ad](https://gitcode.com/xiezhiqiang/openlibing-codecheck/commit/b0f871adccd83b369ec289f5e31f9f13a291d263)，基线 `7e209dec` | [详细设计](design.md)、[评审材料](design-review.html)、[实施任务](tasks.md) 与该提交的代码和测试。部署示例不代表已部署 |
| CICD          | [PR 750](https://gitcode.com/openlibing/openlibing-cicd/pull/750)，查询时开放，`627ee9f0` → `84ce9f7f`                                         | 18 个变更文件含 5 个测试文件，结合基线现有 MQ 与流水线回调代码。灰度 vhost 来自 PR 自测说明                            |
| vulnerability | [主仓 master 快照](https://gitcode.com/openlibing/openlibing-vulnerability/tree/8f5f97bb968da56d4076da71fbcf260d6af301df)，`8f5f97bb`          | 以已落地的 Java、启动脚本和资源配置为准。未推断线上平台参数                                                            |

## 二、部署和服务调用

| 项目                | CodeCheck 本次实现                                                                             | CICD PR 750                                                      | vulnerability master                                                |
| ------------------- | ---------------------------------------------------------------------------------------------- | ---------------------------------------------------------------- | ------------------------------------------------------------------- |
| 注册                | 同一服务名 `openlibing-codecheck`，保留 HTTPS，增加 `metadata.version`                         | `openlibing-cicd`，增加版本元数据                                | 原有服务名下按版本注册                                              |
| 启动                | `start.sh` 在 `-jar` 前传入 `-DAPP_VERSION="${APP_VERSION:-stable}"`，原 Dockerfile 和入口不动 | 同样传 JVM 参数，Dockerfile 另设 `ENV APP_VERSION=stable`        | 脚本传同一 JVM 参数，Dockerfile 未设该默认值                        |
| Nacos 配置覆盖      | beta、gama、prod 支持 `NACOS_CONFIG_IMPORT`                                                    | PR 只改 prod 的导入方式                                          | beta、gama、prod 均支持                                             |
| 默认 Data ID 及顺序 | application → framework → cicd → codecheck → xxl-job                                           | application → framework → cicd → xxl-job                         | application → vulnerability-view                                    |
| 选路依据            | 调用实例的 `APP_VERSION`，四个业务 Feign、公共操作日志客户端和负载均衡 RestTemplate            | 调用实例版本，所有接入默认负载均衡配置的服务发现调用             | 调用实例版本，按服务子上下文生效                                    |
| 版本选择器          | 默认配置与注册类分开，按服务维护轮询位置，保留 Spring 选中实例通知和空流处理                   | 注册类与配置分开，公共常量类统一处理版本字符串                   | 注册类、配置类、选择器分开                                          |
| 本机版本            | 缺省或纯空白按 stable，其余去首尾空格。允许自定义非稳定名称                                    | 同左                                                             | 同左                                                                |
| 远端元数据          | 缺失或空串按 stable，非空值精确匹配，保留空格                                                  | 缺失、空串、纯空白按 stable，其余去首尾空格                      | 与 CodeCheck 相同                                                   |
| 调用头与日志        | 沿用内部认证与 Log4j2。未新增灰度 HTTP 请求头和日志字段                                        | 本 PR 未新增灰度 HTTP 透传或日志改造                             | 版本选择器不读取 HTTP 请求头                                        |
| 全局任务            | 仅稳定组注册 XXL 执行器和 9 个处理入口，触发 4 个规则集定时任务、1 个整点全量扫描              | 仅稳定组注册 XXL 配置、14 个处理入口及 ScheduleTaskImpl 定时任务 | 稳定条件覆盖 XXL 及各业务定时类，XXL 同时受原 `xxl.job.enable` 约束 |
| 本地与共享状态      | 两组刷新本机告警分类缓存。稳定 XXL 更新共享 lintrunner 检查项，两组读写均校验                  | PR 未增加 CodeCheck 对应的检查项分发                             | 没有该 CodeCheck 业务逻辑                                           |

### 下游实例选择矩阵

| 本地版本  | 下游版本集合                              | CodeCheck      | CICD           | vulnerability  |
| --------- | ----------------------------------------- | -------------- | -------------- | -------------- |
| stable    | stable、gray                              | 只选 stable    | 只选 stable    | 只选 stable    |
| stable    | 只有 gray                                 | 返回无可用实例 | 返回无可用实例 | 返回无可用实例 |
| gray      | gray、stable                              | 只选 gray      | 只选 gray      | 只选 gray      |
| canary-v2 | canary-v1、stable                         | 回落 stable    | 回落 stable    | 回落 stable    |
| canary-v2 | 只有其他非稳定版本                        | 告警并全量轮询 | 告警并全量轮询 | 告警并全量轮询 |
| stable    | 唯一实例版本为纯空白或带首尾空格的 stable | 无可用实例     | 按 stable 选中 | 无可用实例     |
| 任意      | 空实例列表                                | 无可用实例     | 无可用实例     | 无可用实例     |

部署时版本值应无首尾空格，且各服务的版本名应一致。网关名单只决定入口，服务端按本机版本选择下游。直连固定 URL 会绕过服务发现。灰度调用回落到稳定下游后，后续调用按该稳定实例的版本继续。验收应核对关键服务实际命中情况。

## 三、消息、数据和异常处理

| 项目          | CodeCheck 本次实现                                                                                                                 | CICD PR 750                                                                           | vulnerability master                                             |
| ------------- | ---------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- | ---------------------------------------------------------------- |
| RabbitMQ 隔离 | 两组均保留原 `spring.rabbitmq.vhost` 作为稳定值，另读 `spring.rabbitmq.gray-vhost`，默认在稳定名后追加 `-gray`。按实例版本选主连接 | 沿用原 `spring.rabbitmq.vhost`，由环境配置切换。PR 报告在 beta 连接 `/cicd-beta-gray` | 主仓生产源码与 POM 未发现对应 RabbitMQ 监听或 vhost 改造，不适用 |
| 队列          | 六条业务链路及已有死信规则沿用原名和绑定。项目更名仍用专属连接，仅稳定组监听                                                       | 现有 11 处 RabbitListener 保留。本 PR 没有修改队列名称、监听器或引入跨组模板          | 不适用                                                           |
| 直接投递      | 导出、批量屏蔽、分支统计和外部 SARIF 上传用本组主连接。业务消息体不变                                                              | 本 PR 未改现有消息生产和消费逻辑                                                      | 不适用                                                           |
| 延后投递      | 稳定 XXL 按 taskId 与 jobId 查询发起组，再发到目标 vhost。对端连接只发送，不监听                                                   | 本 PR 未引入任务归属记录和跨组派发                                                    | 未发现此类 MQ 逻辑                                               |
| 扫描重跑      | 文档 ID 仍为消息体。AMQP 头携带 codecheckJobId，旧消息核对归属，数据库原子抢占也匹配现有 jobId                                     | 无对应改动                                                                            | 无对应改动                                                       |
| 流水线回调    | PR 启动前记录 preCommitId 的组别。可信回调查运行 ID 并校验项目、仓库和流水线。匹配后发往原组，独立流水线用接收组                   | 沿用回写 pipelineRunId 和调用内部扫描结果接口的原有流程，PR 未改接口                  | 无对应 CodeCheck 回调                                            |
| 跨组异常      | PR 跨组发出后最多等 3 秒确认，需 ACK 且无退回。超时只对仍在 PARSING 的记录标失败，避免覆盖成功结果。扫描发送失败留待下轮调度       | 本 PR 没有新增该确认流程                                                              | 不适用                                                           |
| 业务数据库    | stable 和 gray 共用原 MySQL、MongoDB，无新表、字段、索引、迁移脚本或历史任务回填                                                   | 沿用现有业务库，PR 无灰度 DDL、实体变更和 changeSet                                   | 原有 Liquibase 入口，所核灰度代码未引入专用业务表                |
| Liquibase     | 保留 enabled=true，先 MySQL，随后由 MongoLiquibaseConfig 通过 DependsOn 执行 MongoDB 迁移                                          | 保留原开关、入口和执行历史，无灰度专用开关                                            | 保留原开关和 changelog，无灰度专用开关                           |
| Redis         | 扫描和关联 PR 的组别保留 7 天。检查项使用独立共享键，无 7 天过期策略                                                               | 本 PR 未新增灰度专用 Redis 键                                                         | 未见相同任务归属机制                                             |

**数据库发布边界**　两组保留原迁移机制。若后续迭代首次部署的是灰度版本，它可能首先执行新 changeSet，共享库会立即影响稳定版本。删除表、字段和不兼容的字段修改由评审约束。关闭灰度不会撤销迁移，也不会清理已经写入的业务数据。

## 四、发布和验收重点

1. **首次接入**　管理员预建两个 vhost 并授权。例如生产稳定组沿用 `/codecheck-prod`，灰度组使用 `/codecheck-prod-gray`。先升级全部稳定副本和调度器，确认原队列无旧版积压，再部署候选组、核对两边的交换机绑定、消费者和实际注册地址，最后开放网关名单。
2. **同条件导出**　分别用名单与对照账号提交静态告警导出。按各自的 recordId 核对入口、framework 实例、vhost、消费者镜像和 OBS 文件。只有灰度文件包含候选列、稳定文件保持原格式，才能说明两组任务隔离且新版功能生效。
3. **跨组回调**　灰度发起 PR 后摘流，让稳定组接收 CICD 回调。核对运行 ID 已回写、归属匹配、确认结果及灰度解析终态。确认超时仍可能已送达，重试前先查 scanRunId，避免重复。
4. **回退和下一批**　先停新流量，保留能向两组发送的稳定版本和灰度消费者。除队列外，还要检查待轮询扫描、异步线程池、未确认消息、死信及外部回调。一个环境同时运行一个灰度批次，排空后再缩容或换版。
5. **已知边界**　Redis 成功读取但标记不存在时，扫描和已关联 PR 走历史稳定逻辑。标记过期或提前被淘汰也表现为缺失，运行超过 7 天的任务无法保证继续由原组处理。Redis 读写失败禁止改投。未回写运行 ID 的独立回调只能按接收实例处理。

## 五、代码核对入口

- CICD 的 [PR 文件列表](https://gitcode.com/openlibing/openlibing-cicd/pull/750/files)、[版本选择器](https://gitcode.com/openlibing/openlibing-cicd/blob/84ce9f7fb3365b76ef8eb46cb8e85dbcdfdb92e9/src/main/java/com/openlibing/cicd/common/config/loadbalancer/VersionLoadBalancer.java)、[生产配置](https://gitcode.com/openlibing/openlibing-cicd/blob/84ce9f7fb3365b76ef8eb46cb8e85dbcdfdb92e9/src/main/resources/application-prod.yaml)、[原连接工厂](https://gitcode.com/openlibing/openlibing-cicd/blob/627ee9f079e9b4f5bcf8e60cf9fc3afd7b8bc7db/src/main/java/com/openlibing/cicd/common/config/rabbitmq/RabbitConnectionFactoryConfig.java) 和 [原流水线结果上报](https://gitcode.com/openlibing/openlibing-cicd/blob/627ee9f079e9b4f5bcf8e60cf9fc3afd7b8bc7db/src/main/java/com/openlibing/cicd/business/listener/PipelineEventConsumer.java)。
- vulnerability 的 [版本选择器](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/java/com/openlibing/common/config/loadbalancer/VersionLoadBalancer.java)、[启动脚本](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/start.sh)、[版本注册与 Liquibase](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/resources/application.yaml) 和 [XXL 配置](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/java/com/openlibing/common/config/XxlJobConfig.java)。
- CodeCheck 的业务实现位于 `common/config/loadbalancer`、`common/config/rabbitmq`、`common/job/XxlJobHandler`、`business/service/producer/PipelineCallbackRoute` 和 `business/service/producer/StaticAlarmEventProducer`。部署和预检见业务仓 `deploy/gray/README.md`。
