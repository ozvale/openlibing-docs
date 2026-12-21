# 【openlibing-codecheck】灰度环境搭建和切换 — 详细设计

## 1.方案设计

### 1.1 建设目标与交付范围

Gateway 按用户分流，codecheck 以同一服务名注册稳定组和灰度组。两组共用 MySQL、MongoDB 和 Redis，RabbitMQ 使用两个独立的 vhost。以候选版新增 Excel 导出列为例，名单账号应下载含新列的文件，对照账号应得到原格式文件。验收时用 `recordId` 关联受理实例、消费实例和实际文件。

本方案按 [CICD Issue 591](https://gitcode.com/openlibing/openlibing-cicd/issues/591) 的九项业务仓改造和三个流水线阶段组织。启动、服务选路和稳定组条件装配对齐 [openlibing-vulnerability 的 master 实现](https://gitcode.com/openlibing/openlibing-vulnerability/tree/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/java/com/openlibing/common/config)。数据库沿用 CICD 的共享方式，本次不新增表、字段、索引或 changeSet。 三仓差异见[实现对比](comparison.md)。

| 处理环节   | 设计选择                                                 | 验证重点                                       |
| ---------- | -------------------------------------------------------- | ---------------------------------------------- |
| 入口       | 复用 Gateway 的身份校验、名单、比例和版本路由            | 核对账号实际命中的 Service 与 Pod              |
| 服务调用   | 以本实例 `APP_VERSION` 选下游，沿用内部认证              | 同版本优先，稳定调用方禁止选中非稳定实例       |
| 直接发消息 | 业务生产者和消费者默认使用本组 vhost                     | 两组交换机、路由键、队列同名，消费互不干扰     |
| 延后派发   | 扫描提交和 PR 预处理将归属暂存到共享 Redis，保留 7 天    | 稳定组调度器和可信内部回调可向原组 vhost 发送  |
| 全局作业   | 仅稳定组启用 XXL、整点全量扫描、规则集定时任务和项目更名 | 每个实例仍独立刷新内存中的告警目录             |
| 切换       | 同时只运行一个非稳定批次，先摘流，再由原组完成存量工作   | 归属过期前完成扫描与回调，确认无在途工作后缩容 |

### 1.2 一次灰度请求的处理路径

```mermaid
flowchart LR
    U[已认证用户] --> G[Gateway]
    N[CSE Nacos] -. 规则与实例地址 .-> G
    G -->|stable| S[codecheck 稳定组]
    G -->|gray| Y[codecheck 灰度组]
    S -->|直接发送| Q[稳定 vhost]
    Y -->|直接发送| R[灰度 vhost]
    S -->|提交扫描或 PR| K[(共享 Redis)]
    Y -->|提交扫描或 PR| K
    J[稳定组 XXL 或可信内部回调] -->|查询原组| K
    J -->|稳定任务| Q
    J -->|灰度任务| R
    Q --> W[稳定消费者]
    R --> H[灰度消费者]
    W --> DB[(共享业务数据)]
    H --> DB
```

**静态告警导出。** `StaticAlarmServiceImpl.exportStaticAlarmList` 调用 framework 创建导出记录，`StaticAlarmExportProducer` 向本组 vhost 发送字符串形式的 `recordId`。本组 `StaticAlarmExportConsumer` 调用 `processExport`，沿用现有查询、Excel 生成、OBS 上传和结果回写流程。该链路无需查询灰度归属。

两组以相同筛选条件分别导出，核对记录、处理镜像、表头、数据、下载权限和最终状态。灰度消费者暂停时，稳定消费者无法读取灰度 vhost 中的消息。恢复原组消费后再验证文件结果。

### 1.3 九项改造对照

| Issue 591 步骤 | codecheck 处理                                               | 交付位置                                  | 验收                   |
| -------------- | ------------------------------------------------------------ | ----------------------------------------- | ---------------------- |
| 1 注册版本     | 保留 HTTPS 注册，增加 `metadata.version`                     | `application.yaml`                        | AC01、AC02             |
| 2 服务名发现   | 四个业务 Feign 已写服务名，检查运行时 URL 覆盖及其他调用方式 | `business/delegate`、`RestTemplateConfig` | AC04、AC05             |
| 3 版本负载均衡 | 复用 vulnerability 注册类与子上下文配置分离的结构            | `common/config/loadbalancer`              | AC04～AC06             |
| 4 定时任务     | 稳定组执行全局调度，各实例刷新本地目录，按 vhost 隔离消费    | `XxlJobConfig`、调度类、消息生产及监听    | AC07～AC10、AC19～AC24 |
| 5 日志         | 沿用现有日志，以 Pod、镜像和业务 ID 核对实际处理组           | Log4j2、LTS                               | AC11                   |
| 6 启动参数     | 在实际 Java 启动命令透传版本，沿用镜像入口                   | `start.sh`                                | AC01                   |
| 7 CCE 工作负载 | 同一生产命名空间新增独立灰度 Deployment 和 Service           | CCE、CodeArts Deploy                      | AC02、AC03             |
| 8 灰度地址     | 单一 Nacos 服务 ID 下分别注册稳定与灰度地址                  | CSE `codecheck-gray`                      | AC02、AC03             |
| 9 配置差异     | 采用环境变量选择导入列表，复用现有五份配置，只追加灰度差异   | `application-{beta,gama,prod}.yaml`       | AC01、AC12             |

### 1.4 跨仓责任

- **codecheck** 负责服务选路、调度条件、vhost 隔离与跨组派发。对外接口和内部认证保持不变。
- **Gateway** 由平台维护，沿用 `gray.enabled`、`gray.whitelist.userIds` 和 `gray.ratio`。接入前核实 codecheck 路由使用服务发现，验证网关实际命中。现有配置为全局规则，不假设存在 codecheck 专属开关。
- **cicd、coderepo** 既是下游也是上游。`CodeCheckClient` 和 `OpenlibingCodeCheckClient` 可经服务发现直调 codecheck。首次注册灰度地址前，由调用方验证按版本选择或固定到稳定专用地址。未适配的调用方可能在名单之外选中灰度实例。
- **framework、common** 沿用 framework 的权限、导出及操作日志协议和 common 的内部认证。下游可先只有稳定实例。新增负载均衡和条件类放在 codecheck 包内，避免与 common 后续同名类冲突。
- **发布与测试** 维护 CCE、CSE、CodeArts、LTS、RabbitMQ 拓扑与测试账号。APIG 等未接入的入口保持稳定地址。

## 2.实现逻辑设计

### 2.1 同服务名注册两个可区分的地址

| 配置维度       | 稳定组                                             | 灰度组                                           |
| -------------- | -------------------------------------------------- | ------------------------------------------------ |
| CCE 工作负载   | 沿用当前 Deployment                                | 新增 `openlibing-codecheck-gray`                 |
| Pod 与 Service | 现有业务标签加 `version=stable`                    | 匹配灰度工作负载的业务标签和 `version=gray`      |
| 运行环境       | `prod`，`APP_VERSION=stable`                       | `prod`，`APP_VERSION=gray`                       |
| CSE 注册       | `openlibing-codecheck`，稳定地址，`version=stable` | `openlibing-codecheck`，灰度地址，`version=gray` |
| 配置来源       | 现有五份 Data ID                                   | 按需在同五份配置之后追加 `nacos:codecheck-gray`  |
| 后台职责       | 统一调度、稳定任务消费、全局事件                   | 灰度任务消费、本地刷新，无全局触发               |
| 业务消息       | 稳定 vhost，默认 `/codecheck-prod`                 | 独立 vhost，默认 `/codecheck-prod-gray`          |

两组沿用同一生产 CCE 命名空间和 CSE 的 `openlibing-prod / OPENLIBING`。CCE 命名空间与 CSE namespace 分别取值。应用默认端口为 `8091`，实际注册端口须对应可达的 Service 端口。不得将参考仓的服务名或端口复制到 codecheck。

**首次接入。** 先准备灰度 vhost 和访问权限，将支持双 vhost 发送的接入版本滚动部署到稳定组。存量任务和消息在稳定组继续处理。确认包括 XXL 调度器在内的全部稳定副本完成升级、旧副本退出且稳定回归通过后，保存该版本作为可回退基线，再启用灰度。后续迭代沿用两组部署和消息拓扑。

1. 导出现有 Deployment、Service 和 CSE 注册信息，保存镜像摘要及配置修订。核对现有 Deployment 选择器，设计灰度标签时避免两个控制器重叠选择 Pod。若旧控制器按唯一 app 值匹配，给灰度组使用独立 app 值。
2. 发布接入版本时给稳定 Pod 模板加版本标签，滚动就绪后收紧稳定 Service 的 selector。核对 EndpointSlice 只含稳定 Pod，确认原地址可用，再创建灰度资源。
3. 灰度组继承已有证书、资源配置、探针、网络策略和日志采集。先验证服务发现调用方和当前网关规则，再允许 gray 注册。若已有其他服务正在灰度，新注册的 gray 可能立即接流量，应先安排隔离验证或协调注册窗口。
4. 在 Nacos 同一服务下核对两类健康地址和版本。分别从调用方解析并调用两个地址，以实例日志核验最终落点。若同组多副本注册相同的 Service 地址与端口，逐个重启 Pod 验证健康地址不会因单副本注销而消失。`GET /health-check` 返回 `ok` 仅说明接口可访问。

### 2.2 Nacos 配置与启动参数

在 `application.yaml` 的现有 discovery 配置下合并版本元数据。

```yaml
spring:
  cloud:
    nacos:
      discovery:
        secure: true
        metadata:
          version: ${APP_VERSION:stable}
```

`application-prod.yaml`、`application-beta.yaml` 和 `application-gama.yaml` 当前五项导入顺序相同。参考 vulnerability 的环境变量模式替换 `spring.config.import`，其余环境配置保持各自取值。`local`、`icsl` 不套用生产导入列表。

```yaml
spring:
  config:
    import: "${NACOS_CONFIG_IMPORT:optional:nacos:application,optional:nacos:framework,optional:nacos:cicd,optional:nacos:codecheck,optional:nacos:xxl-job}"
```

稳定组不传 `NACOS_CONFIG_IMPORT` 时加载原五项。需要覆盖灰度注册地址时，在灰度 Deployment 传入以下完整列表。该变量替换整个导入列表，遗漏基础项会使相应业务配置缺失。

```properties
APP_VERSION=gray
NACOS_CONFIG_IMPORT=optional:nacos:application,optional:nacos:framework,optional:nacos:cicd,optional:nacos:codecheck,optional:nacos:xxl-job,nacos:codecheck-gray
```

灰度差异配置 `codecheck-gray` 在使用专用 Service 时按必需项导入，仅覆盖确有差异的配置，例如 `spring.cloud.nacos.discovery.ip` 指向灰度 Service。若 Service 和应用监听端口不同，核对 `spring.cloud.nacos.discovery.port`。使用 Pod IP 注册时沿用现场方式。beta、gama 环境分别核对 `openlibing-beta`、`openlibing-gamma` 空间，文件名保留 `application-gama.yaml`。

`Dockerfile` 与 `entrypoint.sh` 沿用现有入口。`start.sh` 只在 Java 命令的 `-jar` 前增加 `-DAPP_VERSION="${APP_VERSION:-stable}"`。未设置或为空时脚本使用 stable，条件装配与负载均衡对空白的处理见 2.3.1。部署模板显式填写无首尾空格的版本，避免注册元数据和本机判定不一致。

**发布核验。** 环境变量与地址由发布流程核对。应用不增加 Pod 标签、批次或预期地址的启动校验。灰度差异配置采用可选导入，启动成功不能证明地址正确。首次部署及重新部署均需检查生效的 Data ID、Nacos 地址和版本、两组 EndpointSlice、实际订阅的 vhost。任一项错配时暂停放量。

### 2.3 入口分流与服务间选路

Gateway 总开关关闭时分配 stable，开启后先匹配用户白名单，再以用户 ID 的哈希桶和比例比较。比例代表用户桶占比，实际请求量随用户活跃度变化。当前网关对空 ID 使用的哈希值为 0，比例大于 0 时无身份请求可能命中灰度。优先采用比例 0 的名单验证，扩大范围前核对匿名入口、机器人和其他灰度服务的影响。

codecheck 只根据本机 `APP_VERSION` 进行下游版本选择，沿用内部认证拦截器，不新增灰度 HTTP Header、请求标识透传或日志上下文。若网关分配 gray 却因缺少灰度实例而回落到稳定组，后续调用和直接消息均由稳定实例按自身版本处理。实际处理组以 Pod 和镜像为准。

| 调用方                                                      | 目标服务               | 核查内容                                                            |
| ----------------------------------------------------------- | ---------------------- | ------------------------------------------------------------------- |
| `OpenlibingFrameworkClient`                                 | `openlibing-framework` | 权限检查、导出任务创建、查询、更新                                  |
| `OpenlibingCicdClient`                                      | `openlibing-cicd`      | `POST /internal/prStartPipeline`，覆盖异步线程回调                  |
| `CodeMetricsFeignClient`、`CoderepoBranchAlertClient`       | `openlibing-coderepo`  | 度量查询、分支告警统计刷新，保留 `coderepoBranchAlert` 的 contextId |
| 启动类扫描的 common 操作日志客户端                          | `openlibing-framework` | 检查 `OperationLogWriteFeignClient` 所在包实际装配及内部鉴权        |
| `ProblemshieldDelegateImpl` 的 `@LoadBalanced RestTemplate` | `openlibing-framework` | `/select/get-committer` 实际落点与 Feign 选路一致                   |

现有四个业务 Feign 已采用 `name = "https://openlibing-..."`，与样例的服务名写法一致。保留 HTTPS、contextId 和认证拦截器，排查注解 `url`、运行时 `spring.cloud.openfeign.client.config.*.url` 及自定义 Client 是否绕开服务发现。以测试中的实际目标地址和选路器调用记录为准。外部 SDK 和普通固定 URL 不纳入版本过滤。

#### 2.3.1 候选实例选择

本机通过 `Environment` 读取 `APP_VERSION`。未设置、空串或纯空白均按 `stable` 处理，其他值调用 `trim()` 后参与精确匹配。下游 `metadata.version` 仅在缺失、为 `null` 或空串时视为 `stable`，其余按原值比较，不调用 `trim()`。例如下游 `" stable "` 和 `" "` 均不属于稳定候选。

| 本机版本 | 可用目标实例                       | 选择结果                                       |
| -------- | ---------------------------------- | ---------------------------------------------- |
| 任意     | 无实例                             | 返回 `EmptyResponse`                           |
| 任意     | 存在同版本                         | 只在同版本候选内轮询                           |
| 非稳定   | 无同版，有 stable 或未标记的旧实例 | 在稳定候选内轮询                               |
| stable   | 无稳定候选                         | 返回 `EmptyResponse`，由调用层按原错误契约处理 |
| 非稳定   | 列表非空，同版与稳定候选均不存在   | 输出 `WARN`，在全部可用实例中轮询              |

该顺序沿用样例仓 `VersionLoadBalancer.selectInstance`。例如本机为 `gray`、下游仅注册 `canary` 时会告警并选用该实例。此行为仅限发出同步请求前的选路，写请求失败后不跨版本重放，RabbitMQ 也不按此规则改投。

#### 2.3.2 组件注册

采用 vulnerability 的三类结构。`VersionLoadBalancerRegistration` 使用 `@LoadBalancerClients(defaultConfiguration = VersionLoadBalancerConfig.class)`。`VersionLoadBalancerConfig` 只定义 `reactorServiceInstanceLoadBalancer` Bean，避免父容器组件扫描，按服务子上下文读取 `LoadBalancerClientFactory.getName(environment)`。`VersionLoadBalancer` 从 `Environment` 读取一次本实例版本，按目标服务独立维护轮询位置。配置类不加 `@Configuration`，不用空服务名创建全局 Bean。

默认注册可覆盖业务 Feign、公共包客户端和负载均衡 RestTemplate。联调时分别检查三个服务的子上下文及所有真实调用方式。现有 common 上下文若已提供同类 Bean，按实际依赖选择一个实现，避免重复注册。

### 2.4 全链路异步灰度

#### 2.4.1 调度职责与任务归属

复用 `@ConditionalOnStableVersion` 和 `OnStableVersionCondition` 的条件装配方式，只限制需要由稳定组独占的组件。保留 `@EnableScheduling`。codecheck 没有参考仓的 `xxl.job.enable` 前置条件，沿用现有稳定组启动行为。

| 当前入口                        | 数量                         | 改造及理由                                                                                                                 |
| ------------------------------- | ---------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| `XxlJobConfig`、`XxlJobHandler` | 1 个执行器配置、9 个 Handler | 两者均限 stable，gray 不注册执行器、不挂载处理器。稳定组保留原 appName、鉴权与调度策略                                     |
| `RuleSetScheduleTask`           | 4 个定时入口                 | 整类限 stable。覆盖 `getAllAccountRule`、`syncRule`、`getProjectRuleSets`、`syncRepoSelectedRuleSetTask`                   |
| `ScheduleDelegateImpl.runTask`  | 1 个整点触发                 | 将 `@Scheduled` 移到只在 stable 装配的触发类，委托原 `runTask()`。原实现保留业务方法及分布式锁，避免其他 Delegate 注入失败 |
| `AlertTypeCatalogRefresher`     | 1 个定时入口及启动刷新       | 两组均保留。告警分类目录存放在实例内存中，每个实例单独刷新                                                                 |
| 项目更名                        | 1 个专用监听                 | `ProjectRenameConsumer` 和 `ProjectRenameRabbitConfig` 仅稳定组启用，保留原专用连接、校验与项目锁                          |
| 业务 MQ                         | 6 条消息路径                 | 增量、全量、解析、导出、屏蔽、统计均使用本组监听连接，按 2.4.2 选择发送连接                                                |

**PR 自动修复参数。** `lintRunnerChecksHandler` 属于稳定组 XXL，读写通过 `LintRunnerChecks` 组件完成。稳定组先用 `CommandArgSanitizer.sanitizeLintRunnerChecks` 做白名单校验，校验通过才写入共享 Redis。两组 `PipelineDelegateImpl` 在构造 PR 自动修复命令前读取同一配置并再次校验，拒绝非法值。这样灰度实例无需注册 XXL，也能使用最新配置。

#### 2.4.2 独立 RabbitMQ vhost

两组共享同一份 RabbitMQ 基础配置。`spring.rabbitmq.vhost` 始终表示稳定 vhost，灰度部署也保留这个值。`spring.rabbitmq.gray-vhost` 为可选项，未指定时在稳定 vhost 名后追加 `-gray`。两者去除首尾空格后必须非空且不同，否则拒绝该配置。自定义灰度 vhost 时，两组应读取同一份配置，确保稳定调度器能找到灰度消费者。

| 资源       | 稳定组示例                     | 灰度组示例                     |
| ---------- | ------------------------------ | ------------------------------ |
| 本组 vhost | `/codecheck-prod`              | `/codecheck-prod-gray`         |
| 导出交换机 | `static_alarm_export_exchange` | `static_alarm_export_exchange` |
| 导出路由键 | `static_alarm_export_key`      | `static_alarm_export_key`      |
| 导出队列   | `static_alarm_export_queue`    | `static_alarm_export_queue`    |

- 发布前准备灰度 vhost 与必要的访问权限。两组的交换机、队列、绑定、路由键、过期时间和既有死信规则沿用相同配置，分别在各自的 vhost 内生效。核验绑定时同时记录 vhost 和资源名。
- 主连接指向本组 vhost，承载本组资源声明、业务监听及默认发送。只有原组与当前实例分组不同时才使用另一连接向对端发送，不能用它监听对端队列或修改共享连接的 vhost。项目更名保留稳定组专用连接。
- 灰度消费者中断时，稳定消费者不会取走灰度消息。暂停新增相关任务，检查目标 vhost 的消费者、积压、未确认消息及原有 TTL 和死信配置，在原组恢复处理。沿用各业务已有的错误处理，不新增统一重试机制。

#### 2.4.3 直接发送与跨组派发

| 业务           | 原消息体                          | 选择发送连接的依据                                          |
| -------------- | --------------------------------- | ----------------------------------------------------------- |
| 告警导出       | `recordId`                        | 本组，沿用 framework、OBS 和导出状态更新流程                |
| 批量屏蔽       | `ShieldAllMessage` JSON           | 本组，沿用原有占位、运行锁和通知流程                        |
| 分支告警统计   | `BranchAlertCountRefreshDTO` JSON | 本组，例如灰度解析完成后由灰度组触发统计并调用 coderepo     |
| SARIF 解析     | `scanRunId`                       | 外部上传和独立流水线用本组。可信内部 PR 回调按原组派发      |
| 增量、全量同步 | 任务文档 ID                       | 稳定组 XXL 按 `taskId + jobId` 找到原组，消息头携带 `jobId` |

**增量和全量扫描。**

1. 增量入口 `ExternalcheckDelegateImpl`、`ExternalcheckAllDelegateImpl` 和全量入口 `ScheduleDelegateImpl.execTask` 取得外部执行 ID（`jobId`）后，在任务变为可调度之前按 `taskId + jobId` 暂存实际受理组。手动和内部触发取受理实例所属组，整点全量扫描只由稳定组触发。若外部已启动而归属写入失败，沿用原有失败状态并保留 `jobId`，便于核实外部执行结果，避免任务被当成无标识存量调度。
2. `syncIncCheckTasksHandler`、`syncDailyCheckTasksHandler` 在稳定组执行。无论自动还是手动触发，均按当前任务的 `taskId + jobId` 查询共享 Redis，选择对应 vhost，继续发送任务文档 ID。
3. 新消息在 AMQP 头 `codecheckJobId` 中携带本轮 `jobId`。消费者以当前文档中的 `jobId` 核对本次执行。若一条全量任务先后运行 A、B 两轮，A 的消息在 B 开始后才到达，检测到不一致后跳过旧消息，避免以 A 的结果更新 B。历史消息无该头时，仍按当前文档的 `taskId + jobId` 查询归属。归属与本组不符时跳过，缺少归属的历史任务仅稳定组可处理。原子更新处理状态时也将 `jobId` 加入条件，避免读取后、抢占前发生重跑。首次放量前核对并排空旧消息。

**PR 预处理与内部回调。**

1. `POST /internal/pre-commit` 沿用 `prPipelineExecutor` 与 CICD 的原调用流程，在调用 CICD 启动流水线之前，按已有的 `preCommitId` 将受理组暂存到共享 Redis。CICD 沿用原逻辑回写 `pre_commit_record.pipeline_run_id`。
2. 仅 `POST /internal/codescan/v1/result/receive` 通过内部认证后，才允许对 `HUAWEI_PIPELINE` 来源且具备流水线 ID 和运行 ID 的结果查询预处理记录。对匹配记录核验流水线、运行 ID、项目及仓库，使用记录 ID 查 Redis 获取原组。即使灰度入口已摘除，稳定组收到该回调也可将 `scanRunId` 发至灰度 vhost。关联信息冲突时拒绝派发。跨组发送时等待 RabbitMQ broker 确认并检查消息是否退回。只有肯定确认且未退回才算派发成功。等待确认的上限为 3 秒。确认超时、拒绝或不可路由时报告失败，禁止改投本组。仅允许将仍处于 `PARSING` 的记录标为失败。确认超时仍可能送达，重试前核实 `scanRunId` 的实际结果。
3. 外部上传不能通过提交流水线 ID 选择另一组。非流水线来源、缺少运行信息或未关联 PR 的独立流水线按本组处理。已关联的历史 PR 和历史扫描在 Redis 查询成功但无标识时按稳定组处理。Redis 访问失败时中止相关操作，不按无标识处理，不改投其他组。

### 2.5 共享数据库与 Liquibase

与 CICD 一致，两组使用同一套业务数据库。此次灰度接入不新增表、字段、索引、changeSet 或迁移脚本，不回填历史任务。`spring.liquibase.enabled=true` 和原有启动顺序保持不变。Spring Boot 先加载 `db/changelog/db.changelog.xml`，随后 `MongoLiquibaseConfig` 通过 `@DependsOn("liquibase")` 加载 `db/changelog/db.mongodb.changelog.xml`。稳定组和灰度组共用相同的变更历史。后续迭代若携带未执行的变更，先启动的新版本会执行这些变更，另一组启动时按原有变更历史判断。灰度期间按团队评审约定禁止删除表或字段、修改已有字段的名称及其他破坏旧版兼容性的变更，本次不增加 SQL 拦截器。

若原有迁移失败，暂停发布，核对应用启动日志、两库执行记录和实例就绪状态。修复后按现有流程重新部署。切流或回退应用不会撤销已写入的数据。

### 2.6 发布、投流与转正

沿用 Issue 591 的三个灰度阶段。Liquibase 随应用启动执行，流水线沿用现有部署结果判断实例是否启动成功。

```text
流水线源 → 构建和检查 → 灰度发布 → 灰度部署 → 灰度验证 → 生产发布 → 部署 → 自动化测试
灰度部署核验　应用正常启动 → 检查版本与端点 → 核对 vhost 和消费者 → 验证实际落点
```

| 阶段             | 执行人及操作                                                               | 进入下一阶段的依据                                                                           |
| ---------------- | -------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------- |
| 首次接入准备     | 开发与运维按 2.1 完成稳定接入版本、调用方改造、vhost 隔离及存量处理        | 两组地址不交叉，稳定组可以独立承载全部请求并投递两组消息                                     |
| 灰度发布         | 变更责任人审核构建和测试结果，固定候选镜像摘要                             | 保留原分流规则、稳定镜像与配置                                                               |
| 灰度部署         | 开发通过 `Deploy 部署_灰度` 在蓝区部署候选镜像                             | 实例正常启动，服务地址、注册版本、队列及消费者均符合预期                                     |
| 灰度验证         | 测试配置 `TestPlan 接口测试`，自动比较名单与对照账号，从入口追踪到异步终态 | 接口、文件内容、实际消费版本和业务结果全部符合预期。错投、未命中、迁移不完整或业务失败均阻断 |
| 生产发布与部署   | 复用原审批，使用已验证的镜像摘要滚动升级 stable                            | 稳定组正常处理新旧消息，存量灰度任务仍由原组完成                                             |
| 自动化测试及收尾 | 回归稳定 API、调度、消费和回调，按 2.7 单独关闭灰度入口并排空              | 原组在归属过期前完成任务及回调，保留回退制品                                                 |

**名单验证。** 以无其他灰度活动的窗口为例，平台设置 `gray.enabled=true`、`gray.ratio=0` 并加入测试用户。使用同一项目下权限相同的两个账号重复访问同一接口，检查各自的实际实例版本。保留对照请求。若已有其他服务使用全局规则，复用获批名单或协调窗口，不覆盖原名单、比例和开关。

**按比例放量。** 由平台按发布计划决定是否扩大，记录每次变更的样本量、观察时长和回退条件。若仅需名单验证，通过后即可走原生产发布流程。`gray.ratio=0` 仍允许名单命中，`100` 也不会替代生产部署。转正保持两组角色不变，禁止直接将 gray 的运行标签改为 stable。

### 2.7 切换、回退与在途工作

| 情况                  | 操作顺序                                                                                       | 验证结果                                               |
| --------------------- | ---------------------------------------------------------------------------------------------- | ------------------------------------------------------ |
| 仅 codecheck 灰度异常 | 暂停发布，摘除灰度地址并防止自动重注册。保留灰度进程及消费者，等待服务发现缓存更新             | 网关和直调的新请求回到 stable，其他服务分流不变        |
| 平台整体停流          | 确认影响范围后由平台设置 `gray.enabled=false`，另行核对绕过网关的直调入口                      | 网关不再分配新灰度流量，已有任务仍归原组               |
| 正常退出              | 停止新灰度请求后，稳定 XXL 和可信回调继续按 Redis 记录派发，灰度消费者继续运行                 | 在归属过期前确认存量工作完成，再缩容                   |
| Redis 异常            | 暂停受影响的提交、调度或回调。若外部扫描已启动但写入标识失败，先核实外部执行状态，避免重复触发 | 故障期间没有改投，恢复后核对标识及业务状态再继续       |
| 灰度消费者异常        | 停止新增相关任务，核对消息时效与外部结果，在原组修复并恢复消费                                 | 灰度消息仅由灰度组执行，已有业务结果可核实             |
| stable 升级后异常     | 暂停滚动发布，摘除故障灰度地址，恢复支持双 vhost 发送的上一稳定镜像和配置                      | 稳定接口、调度和消费恢复，仍能处理未完成灰度任务的派发 |

**退出条件。** 同一环境同时只支持一个非稳定批次。摘流后核对灰度 vhost 中可投递和未确认消息、既有死信、运行中及待轮询的扫描、导出记录、`prPipelineExecutor` 和等待回调的流水线。队列为空时仍可能有外部扫描尚未返回。必须在各自 7 天归属有效期内完成在途任务，再缩容或启用下一批次。若 Redis 标识提前丢失或过期，系统无法凭现有表结构区分无标识的历史任务与原灰度任务。发现该风险时暂停相关派发并核对业务记录，不自动转组。

回退演练记录指令时间、最后一个新命中 gray 的请求、实际稳定请求恢复时间和在途工作完成时间。Nacos 缓存、Pod 注册和长任务都会影响耗时，不将配置提交时间视为回退完成时间。

## 3.类设计

以下路径相对 `src/main/java/com/openlibing/codecheck/`。新增类名为设计名称。

| 文件或组件                                                                                                                              | 改动与验证边界                                                                                            |
| --------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| `common/config/loadbalancer/VersionLoadBalancerRegistration.java`                                                                       | 注册默认 LB 子上下文配置，启动类已有 codecheck 包扫描                                                     |
| `common/config/loadbalancer/VersionLoadBalancerConfig.java`                                                                             | 按目标服务名创建 Bean，验证父上下文无重复实例                                                             |
| `common/config/loadbalancer/VersionLoadBalancer.java`                                                                                   | 读取本实例版本，按 2.3.1 选择候选、轮询并记录回落原因                                                     |
| `common/config/ConditionalOnStableVersion.java`、`OnStableVersionCondition.java`                                                        | 对类级 Bean 应用统一条件。缺省、空白和 stable 兼容稳定组，gray 不装配                                     |
| `common/config/XxlJobConfig.java`、`common/job/XxlJobHandler.java`、`business/schedule/RuleSetScheduleTask.java`                        | 增加稳定组条件，保留既有 Handler 名、参数与 cron。扫描调度按原组派发                                      |
| `business/schedule/FullCheckScheduleTrigger.java`、`business/impl/ScheduleDelegateImpl.java`                                            | 稳定组触发器承接整点注解并调用 `ScheduleDelegate.runTask()`，原 Bean 保持可注入                           |
| `common/config/rabbitmq/ProjectRenameRabbitConfig.java`、`business/projectrename/ProjectRenameConsumer.java`                            | 项目更名专用连接和消费者仅在稳定组装配                                                                    |
| `common/config/rabbitmq/RabbitConnectionFactoryConfig.java`、`RabbitVhosts`、`RabbitLane`                                               | 解析两个 vhost，主连接供本组监听和发送，另一连接用于向对端发送。读写 Redis 临时归属                       |
| `ExternalcheckDelegateImpl`、`ExternalcheckAllDelegateImpl`、`ScheduleDelegateImpl`、`CodeCheckEventProducer`、`CodeCheckEventConsumer` | 复用现有任务文档 ID、`jobId`，提交时记组，派发时带上本轮 `jobId`，消费前核对轮次                          |
| `PipelineDelegateImpl`、`PipelineCallbackRoute`                                                                                         | 按 `preCommitId` 暂存归属。使用 `PreCommitRecordMapper` 查询 CICD 回写的流水线运行 ID，校验关联后取回原组 |
| `StaticAlarmInternalController`、`StaticAlarmReceiveServiceImpl`、`StaticAlarmEventProducer`                                            | 区分内部回调和外部上传，解析消息保留 `scanRunId`，仅可信且关联成功的内部回调按原组发送                    |
| `start.sh`、`src/main/resources/application*.yaml`                                                                                      | 增加 JVM 版本参数、注册元数据和三套环境的可替换导入列表，保留原数据库与日志配置                           |

样例的 `com.openlibing.common.config` 位于 vulnerability 业务仓中，不能假定 codecheck 引用的公共 SDK 已提供这些类。保持参考实现的装配方式，使用本仓包名。若后续 SDK 提供相同能力，再统一切换并回归选路矩阵。

## 4.数据模型设计

两组共用现有业务存储。MySQL 和 MongoDB 保持原数据模型，临时归属保存在同一环境的共享 Redis 中。RabbitMQ 仅增加灰度 vhost，沿用已有业务消息体。

| 对象            | 复用的标识                              | 归属信息和生命周期                                                                                             |
| --------------- | --------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| 增量、全量扫描  | `codecheck:route:scan:<taskId>:<jobId>` | 按本次执行暂存 `stable` 或 `gray`，TTL 为 7 天。复用文档 ID 后的新 `jobId` 对应另一轮执行                      |
| PR 预处理       | `codecheck:route:pr:<preCommitId>`      | 按预处理记录 ID 暂存所属组，TTL 为 7 天。内部回调通过现有 `pre_commit_record.pipeline_run_id` 找到该 ID        |
| PR 自动修复配置 | `codecheck:config:lint-runner-checks`   | `LintRunnerChecks` 读写时都按白名单校验。缺省为空，非法参数不覆盖原值。该配置独立于任务归属，不使用 7 天有效期 |
| 扫描 MQ 消息    | 消息体仍为文档 ID                       | AMQP 消息头 `codecheckJobId` 保存现有 `jobId`，供消费者与任务当前轮次比对                                      |
| 直接发出的消息  | `recordId`、`scanRunId` 和既有 DTO      | 不额外持久化归属，本组连接决定目标 vhost                                                                       |

**兼容与限制。** Redis 查询成功但标识不存在时，已关联 PR 和扫描按历史稳定任务处理。读写故障或非法值需按异常处理，禁止将错误视为未命中。七天从各任务标识写入时计算，摘流不会重新计时。运维应关注最早一条未完成任务的剩余有效期和 Redis 淘汰情况，提前排空。Redis 用于临时关联，业务结果仍以原系统记录为准。

## 5.性能设计

### 5.1 容量与放量条件

stable 保留独立承接全量流量的能力。按两组副本数合计核算数据库连接池、线程池、Redis、MQ 连接与外部 CodeCheck API 配额。负载均衡在本地候选列表上过滤，禁止逐请求查询配置中心。按实际命中量比较两组同类接口，避免把用户比例当作请求比例。

| 观察项   | 判断方式                                                                                 | 处置                                                                     |
| -------- | ---------------------------------------------------------------------------------------- | ------------------------------------------------------------------------ |
| 路由     | 对照账号进 gray、灰度测试实际回落 stable、未适配上游混选                                 | 前者和混选立即停止放量。预期验证 gray 却回落时，该用例不计通过           |
| 后台     | 非稳定实例注册 XXL、执行全局作业或监听对端业务队列                                       | 停止验证，核对实例版本、条件装配和 vhost                                 |
| 异步任务 | 分 vhost 观察消费者、积压、未确认消息和死信，检查 Redis 错误、淘汰及最早在途标识到期时间 | 原组处理能力不足或临近过期时停止放量，核对扫描、流水线与回调状态         |
| 业务     | 同接口错误率、P95、任务完成时长、队列积压、死信和重复外部写入                            | 按发布前约定的稳定基线、样本量和观察窗口判断。错投、重复写或越权直接止流 |
| 资源     | Pod 健康、连接数、CPU、内存、线程池排队与拒绝次数                                        | 超过容量预算时停止扩大，保留稳定组回退空间                               |

### 5.2 日志与证据

沿用 `log4j2-spring.xml`、原有脱敏、操作日志和 LTS 采集。非稳定调用方在没有同版和稳定候选时输出 `WARN`。不增加请求头到 MDC 的透传。

一次验证关联时间、配置修订、受理及消费 Pod、镜像摘要、vhost、脱敏业务 ID 和最终结果。导出使用 `recordId` 核对 framework 和 OBS。扫描使用 `taskId + jobId`，PR 使用 `preCommitId` 及流水线运行 ID。名单命中但实际由稳定实例处理时，该请求不计入灰度验证成功。

## 6.API接口设计

### 6.1 入口和兼容性

公开 API、返回码、请求体和认证沿用现有契约。下表路径为服务内路径，网关前缀取现场路由。外部调用方无须自行添加灰度头。

| 入口                                                                            | 访问方式与预期                                                            |
| ------------------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| `GET /health-check`                                                             | 两个 Service 分别探测，检查 `ok` 后继续验证实际版本                       |
| `POST /static-alarm/v1/list`、`GET /static-alarm/v1/issue/detail`               | 同权限名单与对照账号经 Gateway 查询同一项目，核对数据和实际版本           |
| `POST /static-alarm/v1/list/export`                                             | 追踪 framework 记录、本组消费版本、下载内容和权限                         |
| `POST /codescan/v1/result/receive`、`POST /internal/codescan/v1/result/receive` | 外部上传在本组解析，可信内部 PR 回调按原组派发，核对 scanRunId 及处理结果 |
| `POST /internal/pre-commit`                                                     | CICD、coderepo 可直接发起。核对进程内异步工作与 CICD 回调结果             |
| `GET /internal/full/invoke/task`、`POST /internal/rule-set/recompute-used`      | coderepo 直调，核验目标实例及业务写入，不能按普通只读探针调用             |

### 6.2 验收矩阵

| 编号 | 操作或故障注入                                                                           | 观察结果                                                                                                                       |
| ---- | ---------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| AC01 | 分别使用缺省、空串、纯空白、带空格的 stable、gray 和自定义非稳定版本启动                 | `-DAPP_VERSION` 位于 `-jar` 前。本机缺省或空白为 stable，其他值去除首尾空格，非稳定实例不启用全局调度                          |
| AC02 | 全部稳定副本及调度器升级后部署灰度，检查两组端点、Nacos、HTTPS 和单副本重启              | 同服务名、独立地址、正确版本，稳定 Service 不含灰度 Pod，单副本重启不摘掉整组地址                                              |
| AC03 | 名单与对照账号访问同一查询，核对比例为 0、空身份和外部自带版本标识的情况                 | 实际落点符合网关规则，客户端标识不能指定后续服务版本，放量前识别匿名入口风险                                                   |
| AC04 | 四个业务 Feign 分别访问三类下游，对同版双实例重复请求                                    | 按服务名选择，命中同版实例并轮询，内部认证正常                                                                                 |
| AC05 | 核对负载均衡 RestTemplate、公共操作日志客户端和 URL 覆盖的反例                           | 经服务发现的调用可观察实际选路，能识别绕过服务发现的配置，保留 HTTPS                                                           |
| AC06 | 下游分别提供同版、stable、其他版本、缺失版本、空串、纯空白、首尾带空格和空列表           | 按 2.3.1 逐行断言。远端版本不去空格，稳定调用方无稳定候选失败，非稳定调用方在同版和稳定版均缺失时对全部可用实例轮询并输出 WARN |
| AC07 | 核对 XXL 注册和定时任务，测试 `lintRunnerChecks` 正常更新、非法提交及缓存中的非法值      | 非稳定组无 XXL 执行器、9 个 Handler 和 5 个全局定时入口。稳定组只写入合法配置，两组 PR 均在使用前拒绝非法值                    |
| AC08 | 调用依赖 `ScheduleDelegateImpl` 的业务，观察告警目录启动及定时刷新                       | 两组业务均可注入，告警分类目录按实例刷新，整点全量扫描只由稳定组触发                                                           |
| AC09 | 分别验证默认和自定义灰度 vhost，再将其配置为稳定 vhost                                   | 六条业务链路的交换机、路由键及队列两边同名，消费者只监听本组，相同 vhost 配置被拒绝                                            |
| AC10 | 两个同权限账号以相同条件导出，使用可区分列或格式的测试制品                               | 两份文件分别符合对应版本，`recordId`、消费镜像和 OBS 文件可对应                                                                |
| AC11 | 检查 Feign、RestTemplate 请求、控制台、文件与 LTS                                        | 原内部认证和日志脱敏有效，不新增灰度 HTTP Header 或日志透传，通过 Pod、镜像和业务 ID 可核对实际版本                            |
| AC12 | 依次验证 beta、gama、prod 默认导入和末项追加 `nacos:codecheck-gray`，模拟差异配置缺失    | 缺省保留五项及顺序，部署复核能识别地址错配，错配时停止放量，两组稳定 vhost 配置一致                                            |
| AC13 | 验证 CICD、coderepo、APIG 直调以及未认证的内部请求                                       | 上游选路符合预期，内部认证未放宽，未认证回调不能选择对端 vhost                                                                 |
| AC14 | 分别使用无归属历史扫描、已关联无标识 PR 及无头消息，再复用文档 ID 将当前扫描改为灰度任务 | 无标识存量走稳定组。稳定组收到无头消息仍检查当前归属，跳过现已属于灰度组的任务                                                 |
| AC15 | 触发灰度 TestPlan 失败，并模拟用例回落稳定组                                             | 两种情形均阻断转正，留存实际命中和业务结果                                                                                     |
| AC16 | 同一镜像转正，核对稳定配置及后台职责                                                     | 接口、消费者、稳定调度和内部回调均通过回归                                                                                     |
| AC17 | PR 预处理或导出进行中摘除灰度地址，观察发现缓存和线程池                                  | 新请求回到稳定组，原组进程与消费者保留至在途工作完成                                                                           |
| AC18 | 演练全局停流和稳定镜像回退                                                               | 网关和内部直调分别核对，上一稳定版本仍可向原组派发，已写数据可读                                                               |
| AC19 | 稳定 XXL 手动与自动派发两组增量、全量任务，复用同一文档 ID 后延迟投递前一轮消息          | 依据 `taskId + jobId` 选择 vhost，消息体仍为文档 ID，迟到消息因 `jobId` 不符被跳过                                             |
| AC20 | 灰度 PR 在摘流后由稳定入口接收内部回调，再测项目、仓库或流水线不符及外部伪造标识         | 已关联可信回调按原组派发，关联冲突拒绝，外部上传与独立流水线沿用本组                                                           |
| AC21 | 两组执行批量屏蔽、分支统计并触发项目更名                                                 | 屏蔽和统计沿用本组业务流程，项目更名仅由稳定组监听处理                                                                         |
| AC22 | 模拟归属读写故障、未命中、跨组 PR 确认超时、拒绝及消息退回                               | 归属写入失败时扫描标失败并保留 `jobId`。仅查询成功无记录按历史规则处理。跨组派发仅肯定确认且未退回才成功，故障不改投           |
| AC23 | 暂停灰度导出消费者，分别提交两组导出，随后在消息有效期内恢复灰度消费                     | 稳定导出正常，灰度消息留在原 vhost，恢复后原组沿用 framework 和 OBS 流程完成                                                   |
| AC24 | 灰度队列为空但扫描待轮询或 PR 待回调，检查 Redis TTL 并模拟标识到期                      | 标识保留 7 天，摘流不重置计时。到期后无法凭缺失标识区分原组，需在到期前完成存量，再缩容或开启下一批                            |
| AC25 | 对比改动前后两库 changelog、任务模型及索引，依次启动两个版本                             | 本次无新增表、字段、索引或 changeSet，原 MySQL、MongoDB 启动顺序保持不变                                                       |
| AC26 | 在隔离测试环境模拟原有 Liquibase 启动失败，再恢复配置                                    | 暂停发布，核对失败实例就绪状态和执行历史，按原流程恢复并回归既有读写                                                           |

## 7.安全设计

### 7.1 鉴权

网关继续校验身份。业务服务保留项目、仓库和资源归属鉴权，内部 Feign 和回调沿用原认证。只有可信内部回调经业务关联核验后才按原组选择目标。两组 Service 沿用内部网络访问限制，RabbitMQ 按部署职责配置本组声明、消费和发送权限，以及必要的对端发送权限。

### 7.2 敏感信息

名单和凭证使用原有受控配置，差异 Data ID 仅存确需覆盖的非敏感参数。保留对凭证、输入内容和换行符的过滤。验证材料以脱敏记录和配置修订号为准。

### 7.3 硬编码

环境名、Service 地址、端口和制品由部署配置提供，示例中的占位符不能直接发布。`discovery.secure=true` 描述被发现服务的 HTTPS 属性，不能作为配置中心连接或证书校验通过的证明。

### 7.4 审计日志

每次操作保留 CodeArts 审核记录、镜像摘要、配置修订、灰度名单变更范围、Nacos 实例上下线时间、TestPlan 执行结果及 LTS 检索证据。回退记录包括新请求恢复时间、在途任务去向和已发生写入的核对结果。

## 附录 A　实现依据

| 来源                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         | 主要依据                                                                                                                                         |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| [CICD Issue 591](https://gitcode.com/openlibing/openlibing-cicd/issues/591)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  | 下游服务九项改造及 CodeArts 阶段顺序，网关能力由平台提供                                                                                         |
| [vulnerability 版本选路](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/java/com/openlibing/common/config/loadbalancer/VersionLoadBalancer.java)、[注册配置](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/java/com/openlibing/common/config/loadbalancer/VersionLoadBalancerRegistration.java)、[条件装配](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/java/com/openlibing/common/config/OnStableVersionCondition.java) | 实例版本优先级、子上下文、稳定组 Bean 条件。可参考同仓 `VersionLoadBalancerTest`、`OnStableVersionConditionTest`、`XxlJobConfigTest`             |
| [vulnerability 生产配置](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/resources/application-prod.yaml)、[启动脚本](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/start.sh)                                                                                                                                                                                                                                                                                                                         | 配置列表可替换、JVM 环境变量传递。示例地址来自 Issue，真实部署地址由环境提供                                                                     |
| [codecheck 服务源码](https://gitcode.com/openlibing/openlibing-codecheck/tree/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/java/com/openlibing/codecheck)、[生产配置](https://gitcode.com/openlibing/openlibing-codecheck/blob/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/resources/application-prod.yaml)                                                                                                                                                                                                                                                                                                       | `OpenlibingCodecheckApplication`、`XxlJobHandler`、`ScheduleDelegateImpl`、`ProjectRenameRabbitConfig`、`MongoLiquibaseConfig` 及 2.4 的业务路径 |
| [Gateway 染色](https://gitcode.com/openlibing/openlibing-gateway/blob/3f36f20957af877727ba78a22e65bc71ff22bfe1/src/main/java/com/openlibing/gateway/business/filter/GrayReleaseFilter.java)、[版本选择](https://gitcode.com/openlibing/openlibing-gateway/blob/3f36f20957af877727ba78a22e65bc71ff22bfe1/src/main/java/com/openlibing/gateway/common/loadbalancer/VersionLoadBalancer.java)                                                                                                                                                                                                                                   | 全局分流、灰度无实例时回落、稳定无实例时返回空响应。实际部署修订由发布前核验                                                                     |
| [SQL 变更集](https://gitcode.com/openlibing/openlibing-codecheck/blob/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/resources/db/changelog/db.changelog.xml)、[Mongo 迁移入口](https://gitcode.com/openlibing/openlibing-codecheck/blob/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/java/com/openlibing/codecheck/common/config/mongo/MongoLiquibaseConfig.java)、[Mongo 变更集](https://gitcode.com/openlibing/openlibing-codecheck/blob/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/resources/db/changelog/db.mongodb.changelog.xml)                                                                       | 现有 MySQL 与 MongoDB 迁移入口和执行顺序                                                                                                         |
| [framework 导出记录](https://gitcode.com/openlibing/openlibing-framework/blob/7b5c073c0bbd3d43214be644e3596d50e3a51098/src/main/java/com/openlibing/framework/business/service/impl/ObsServiceImpl.java)                                                                                                                                                                                                                                                                                                                                                                                                                     | 沿用 framework 创建导出记录、查询和状态更新的既有业务流程                                                                                        |
