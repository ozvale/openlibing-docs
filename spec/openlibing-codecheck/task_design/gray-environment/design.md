# 【openlibing-codecheck】灰度环境搭建和切换 — 详细设计

[需求 460](https://gitcode.com/openlibing/openlibing-codecheck/issues/460) · [评审材料](design-review.html) · [三仓对比](comparison.md) · [实施与验收](tasks.md)

## 1.方案设计

### 1.1 目标与范围

在同一环境保留稳定组和灰度组。Gateway 按用户分流，CodeCheck 按本实例版本选择下游。两组复用现有数据库，直接投递的业务消息通过独立 RabbitMQ vhost 隔离。全局任务仅由稳定组触发，灰度组保留手动业务入口。

以 CodeCheck 主仓 `7e209dec` 为基线。版本注册、选路和调度以 vulnerability 的 `8f5f97bb` 为基础，版本归一和告警去重参考 [SBOM PR 231](https://gitcode.com/openlibing/openlibing-sbom/pull/231)。消息和数据层参考 [CICD PR 750](https://gitcode.com/openlibing/openlibing-cicd/pull/750)，通过部署配置切换 vhost。保持 Controller、扫描执行、流水线启动、告警接收、业务消息格式和数据模型不变。

### 1.2 请求与消息路径

| 环节       | 稳定组                                             | 灰度组                                         |
| ---------- | -------------------------------------------------- | ---------------------------------------------- |
| 入口       | 常规用户 → 稳定 Service → 稳定 Pod                 | 名单用户或按比例命中 → 灰度 Service → 灰度 Pod |
| 服务发现   | 同一 Nacos 服务名，注册稳定地址和 `version=stable` | 注册独立灰度地址和 `version=gray`              |
| 直接发消息 | 稳定组生产者 → 稳定 vhost → 稳定消费者             | 灰度组生产者 → 灰度 vhost → 灰度消费者         |
| 后台工作   | XXL Job、规则集任务、整点扫描、项目更名            | 手动业务调用、本组消费、实例内告警目录刷新     |
| 共享资源   | 两组读写同一套 MySQL、MongoDB 和原有 Redis         | 沿用相同的数据结构、鉴权和迁移记录             |

**隔离范围取决于谁发消息。** 静态告警导出由受理请求的实例直接投递，可通过本组 vhost 形成完整验证路径。若任务先写共享库，再由稳定组轮询派发，或者结果由外部系统另发回调，后续处理组由当次派发方或回调接收方决定。本次不记录原请求的组别，不提供跨组派发。

### 1.3 关键决策与取舍

- **同一服务名、按 Nacos 元数据版本选路**：两组以 `openlibing-codecheck` 同一服务名注册，仅以 `metadata.version` 区分，版本归一由 `StableVersionSupport` 统一（缺失、空串或纯空白视为 `stable`）。不新建服务名与接口契约，调用方沿用原 Feign 服务名和鉴权；取舍是所有上游调用方须先支持版本选路，未接入的直调入口必须固定稳定地址，否则禁止注册灰度地址。
- **直接投递的业务消息用独立 RabbitMQ vhost 隔离**：交换机、队列名、路由键和消息字段保持不变，仅由部署参数 `SPRING_RABBITMQ_VHOST` 覆盖 `spring.rabbitmq.vhost`，不在共享 vhost 内按路由键或队列名区分。代价是部署侧需预建 vhost、凭据、权限、绑定与死信配置；应用不自动派生命名或做防误配校验，错连风险由启动前配置核验和启动后连接/队列复核兜底，错连时立即停用错误实例并核对已消费消息。
- **全局任务仅稳定组承担，灰度组保留手动入口**：XXL Job、规则集定时任务、整点全量扫描和项目更名事件只由稳定组注册与消费，避免两组重复触发共享任务；代价是灰度组不覆盖全局调度链路，相关验收在稳定组回归中完成，灰度仅验证手动扫描、本组消费和实例内告警目录刷新。
- **共享原有数据库，不新增灰度表、字段、Redis 键或 changeSet**：两组共用 MySQL、MongoDB 与既有迁移历史，不引入灰度数据模型；代价是后续版本若带新增变更集，灰度实例可能先于稳定组执行，发布前必须人工核查新旧版本共存与回退兼容，本阶段不接受删表、删字段或修改现有字段等不兼容变更，且停用灰度不会撤销已执行的迁移。
- **不记录消息归属组别、不提供跨组派发**：避免为此新增 Redis 任务归属或调度改造，接受隔离范围取决于当次派发方或回调接收方；代价是灰度入口命中不能作为灰度消费已验证的结论，共享库轮询扫描、PR/告警回调与 lintrunner 动态检查项须单独核对实际处理组。
- **回落只发生在选址阶段**：灰度组无同版实例时回落稳定实例仅存在于版本负载均衡的候选选择阶段，已发出的业务写请求失败后不跨版本重放；以少量可用性换取不重复写入与副作用，任一组无可用实例时直接返回无可用实例。
- **灰度配置由部署侧整表覆盖与校验**：`start.sh` 仅在 `-jar` 前注入 `-DAPP_VERSION`，不改 Dockerfile；`NACOS_CONFIG_IMPORT` 由部署参数整表覆盖，灰度组末尾追加必需的 `nacos:codecheck-gray`。应用不内置配置派生和防误配校验，靠发布流程启动前、启动后核验兜底，保持原代码与配置改动最小。

## 2.实现逻辑设计

### 2.1 部署与注册

1. 首次接入前确认 Gateway、CICD、coderepo 等调用方能按版本选路。未接入的直调入口须固定稳定地址。若仍会在全部实例间轮询，禁止注册灰度地址。
2. 保留原稳定 Deployment 和 Service。在同一 CCE 命名空间增设灰度工作负载和 Service，两组选择器互斥。核对 EndpointSlice、DNS、端口和健康状态。应用默认端口 `8091`，以环境实际可达的 Service 端口为准。
3. 两组在相同 CSE 命名空间和分组以 `openlibing-codecheck` 注册，保留 HTTPS。灰度差异配置指定独立可达地址。验证同组副本滚动重启不会导致服务整体失联。
4. `start.sh` 在 `-jar` 前传入 `-DAPP_VERSION="${APP_VERSION:-stable}"`，不改 Dockerfile。`application.yaml` 新增 `spring.cloud.nacos.discovery.metadata.version=${APP_VERSION:stable}`。发布时仅使用无空格的 `stable` 或 `gray`。

### 2.2 配置导入与 RabbitMQ 隔离

`application-beta.yaml`、`application-gama.yaml`、`application-prod.yaml` 以 `NACOS_CONFIG_IMPORT` 覆盖 `spring.config.import`。稳定组不传变量时保留原五项及顺序。灰度组传入**完整列表**，最后一项为必需的灰度配置。以下是 beta 部署参数示例，其他环境使用各自预建的 vhost。

```yaml
APP_VERSION: gray
SPRING_RABBITMQ_VHOST: /codecheck-beta-gray
NACOS_CONFIG_IMPORT: "optional:nacos:application,optional:nacos:framework,optional:nacos:cicd,optional:nacos:codecheck,optional:nacos:xxl-job,nacos:codecheck-gray"
```

**启动前**由发布流程校验灰度 Data ID、注册地址、vhost、队列权限及绑定。通过 `SPRING_RABBITMQ_VHOST` 显式注入原有 `spring.rabbitmq.vhost`。如 `codecheck-gray` 也定义此项，两处值必须一致。禁止使用与稳定组相同的 vhost。建议让灰度凭据仅能访问灰度业务 vhost。

**启动后**检查 RabbitMQ 管理端的实际连接、消费者、交换机、路由键、同名队列与死信配置。原 `RabbitConnectionFactoryConfig` 读取单一业务 vhost，无自动派生命名或防误配校验。缺少覆盖可能导致灰度实例一启动就消费稳定消息，不能仅靠关闭网关流量防止串组。连接有误时立即停用错误实例并核对被消费的消息。

项目更名使用现有独立的 `rabbitmq.vhost`，仅稳定组声明和消费。两组业务 vhost 之间不建立第二条发送连接，不迁移积压消息。

### 2.3 版本选路

复用 Gateway 的 `gray.enabled`、`gray.whitelist.userIds` 和 `gray.ratio`。这些是平台级规则。CodeCheck 不新增用户名单、请求头或鉴权分支。Feign 保留带 `https://` 的服务名，通过 LoadBalancer 和 Nacos 选址。回归测试禁止显式设置 `@FeignClient.url`，部署时另查运行时 URL 覆盖。

| 调用方 | 已发现的下游       | 结果                         |
| ------ | ------------------ | ---------------------------- |
| stable | 有稳定实例         | 在稳定实例间轮询             |
| stable | 只有非稳定实例     | 返回无可用实例，禁止转入灰度 |
| gray   | 有同版实例         | 在同版实例间轮询             |
| gray   | 无同版、有稳定实例 | 回落稳定组                   |
| gray   | 只有其他非稳定版本 | 在全部可用实例间轮询         |
| 任意   | 无实例             | 返回无可用实例               |

本机 `APP_VERSION` 和下游 `metadata.version` 采用相同规则。缺失、空串或纯空白视为 stable，其余去除首尾空格后匹配。回落只发生在选址阶段，业务写请求失败后不跨版本重放。

按调用实例和目标服务分别记录告警。实例列表为空、稳定组无稳定候选、灰度组回退到全部实例时，连续异常期间只记一次 WARN。重新命中同版或稳定实例后重置。

### 2.4 后台处理边界

| 场景          | 保留的行为                                                                                                                                     | 验收边界                                                                         |
| ------------- | ---------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------- |
| 静态告警导出  | `StaticAlarmServiceImpl` 经 framework 创建记录，`StaticAlarmExportProducer` 发送原 `recordId`，本组 `StaticAlarmExportConsumer` 生成文件并回写 | 两组用同项目、同筛选条件对照，核对入口、framework 版本、消费镜像、文件内容和权限 |
| 扫描任务      | 稳定组 XXL Job 轮询共享库并从稳定组投递                                                                                                        | 灰度发起的扫描也可能由稳定组处理结果，不据此认定灰度消费者已验证                 |
| PR 与告警回调 | 复用流水线启动和接收端原逻辑，回调按实际接收组投递                                                                                             | 不保证回到最初发起 PR 的实例组，不增加写 Redis 前置条件或项目入库校验            |
| lintrunner    | 稳定 XXL 更新执行实例的进程内检查项                                                                                                            | 灰度实例不会自动取得该配置，依赖动态检查项的用例单独验证                         |
| 告警分类目录  | 各实例保留启动加载与本机定时刷新                                                                                                               | 不能整体关闭 Spring 调度                                                         |

### 2.5 发布与回退

按 CodeArts 现有构建与检查流程增加灰度发布、灰度部署和灰度验证三个阶段。保留原生产发布、部署及自动化测试。

1. **灰度发布**。记录候选镜像摘要、稳定镜像、配置修订和入口规则。确认稳定组能独立承载全部流量，新版本对共享数据向后兼容。
2. **灰度部署**。先校验 2.1、2.2 的启动条件，再部署。确认迁移完成、实例就绪、实际版本和连接正确，且灰度无全局调度。名单验证前控制其他调用方和入口。
3. **灰度验证**。在平台允许的窗口以名单和零比例进行对照，核对 2.3、2.4 的实际落点。按发布要求扩大比例，出现错投、稳定组异常、迁移失败或积压持续增长时停止放量。
4. **生产发布**。使用同一候选镜像升级稳定组，保留稳定组的版本、地址和 vhost。回归后摘除灰度入口，处理完灰度在途工作再缩容。

**故障回退**。暂停发布，摘除灰度地址并防止自动重注册，确认直调和网关新请求均回到稳定组。平台全局开关影响其他服务，需协调后使用。若已升级稳定组，恢复兼容当前数据库的稳定镜像和配置。保留连接正确的灰度消费者，核对已受理请求、导出记录、队列 Ready 与 Unacked、死信、在途扫描和回调。故障消费者在原 vhost 恢复处理，核对完成后再缩容。禁止将灰度积压直接改投稳定组。

## 3.类设计

| 组件                                                                                  | 职责                                                                                                             |
| ------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `VersionLoadBalancerRegistration`、`VersionLoadBalancerConfig`、`VersionLoadBalancer` | 分别注册全局默认配置、在服务子上下文创建负载均衡器、按版本选择候选实例                                           |
| `StableVersionSupport`                                                                | 统一本机和下游版本的判定，供条件装配和负载均衡共用                                                               |
| `ConditionalOnStableVersion`、`OnStableVersionCondition`                              | 统一控制稳定组 Bean 的装配                                                                                       |
| `XxlJobConfig`、`XxlJobHandler`、`RuleSetScheduleTask`                                | 仅在稳定组启用执行器、处理器和规则集定时任务                                                                     |
| `FullCheckScheduleTrigger`                                                            | 仅稳定组按原整点 cron 委托 `runTask()`。从 `ScheduleDelegateImpl` 仅移除调度注解和对应导入，保留方法体及手动入口 |
| `ProjectRenameRabbitConfig`、`ProjectRenameConsumer`                                  | 同时限制为稳定组，避免灰度组订阅共享的更名事件                                                                   |

## 4.数据模型设计

本次不新增表、字段、索引、Redis 键或 changeSet。两组共享原有 MySQL、MongoDB。Liquibase 维持原开关和执行历史。启动先执行 MySQL 迁移，`MongoLiquibaseConfig` 依赖其完成后执行 MongoDB 迁移，完成后才允许接流量。后续迭代若由灰度组率先启动新版本，它可能首先执行新增变更集。

发布前人工核查新旧版本共存和回退兼容性。本阶段不接受删表、删字段或修改现有字段等不兼容变更。此约束由评审执行。摘除灰度流量不会撤销迁移或业务写入。

## 5.性能设计

版本过滤在当次候选列表内完成，不增加远程查询。按组观察错误率、延迟、消费速率、积压及共享数据库连接负载。对照发布前基线和既有告警阈值，在灰度验证与恢复稳定组后分别核查。

## 6.API接口设计

无新增接口、参数、鉴权头或消息字段。保留原有 Feign 认证、回调协议、任务状态和导出文件权限校验。通过 [验收清单](tasks.md) 记录两组实际请求和回调结果。

## 7.安全设计

名单仅决定路由，用户权限仍由原有鉴权和项目授权校验。灰度配置按环境隔离，凭据由部署平台注入。仅留存必要的镜像摘要、配置修订、脱敏业务标识、实例和验收记录。禁止在日志、评审材料或部署示例中写入密钥和个人数据。

## 附录　实现依据

- [CICD Issue 591](https://gitcode.com/openlibing/openlibing-cicd/issues/591)。
- [vulnerability 版本选路](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/java/com/openlibing/common/config/loadbalancer/VersionLoadBalancer.java)、[注册配置](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/java/com/openlibing/common/config/loadbalancer/VersionLoadBalancerRegistration.java)、[条件装配](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/java/com/openlibing/common/config/OnStableVersionCondition.java)。
- [vulnerability 生产配置](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/resources/application-prod.yaml)、[启动脚本](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/start.sh)。
- [codecheck 服务源码](https://gitcode.com/openlibing/openlibing-codecheck/tree/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/java/com/openlibing/codecheck)、[生产配置](https://gitcode.com/openlibing/openlibing-codecheck/blob/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/resources/application-prod.yaml)。
- [Gateway 染色](https://gitcode.com/openlibing/openlibing-gateway/blob/3f36f20957af877727ba78a22e65bc71ff22bfe1/src/main/java/com/openlibing/gateway/business/filter/GrayReleaseFilter.java)、[版本选择](https://gitcode.com/openlibing/openlibing-gateway/blob/3f36f20957af877727ba78a22e65bc71ff22bfe1/src/main/java/com/openlibing/gateway/common/loadbalancer/VersionLoadBalancer.java)。
- [SQL 变更集](https://gitcode.com/openlibing/openlibing-codecheck/blob/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/resources/db/changelog/db.changelog.xml)、[Mongo 迁移入口](https://gitcode.com/openlibing/openlibing-codecheck/blob/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/java/com/openlibing/codecheck/common/config/mongo/MongoLiquibaseConfig.java)、[Mongo 变更集](https://gitcode.com/openlibing/openlibing-codecheck/blob/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/resources/db/changelog/db.mongodb.changelog.xml)。
- [framework 导出记录](https://gitcode.com/openlibing/openlibing-framework/blob/7b5c073c0bbd3d43214be644e3596d50e3a51098/src/main/java/com/openlibing/framework/business/service/impl/ObsServiceImpl.java)。
