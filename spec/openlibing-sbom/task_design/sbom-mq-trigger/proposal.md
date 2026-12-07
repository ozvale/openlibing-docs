# 【openlibing】【sbom】SBOM 解析触发链路 MQ 化

## 需求背景

当前 openlibing-sbom 的 SBOM 解析触发依赖 Quartz 轮询：publish API 写入 raw_sbom(WAIT) 后，`readSbomJob` 每分钟轮询拉起 Spring Batch 作业链，停机/失败恢复依赖 `RestartFailedReadJob` 每 5 分钟扫 FAILED 捡活。轮询模式存在触发延迟（最长 1 分钟）、无任务时段空转启动作业链、失败恢复粒度粗（任意挑一条 FAILED）等问题。

本次变更将触发链路 MQ 化：publish 事务提交后（afterCommit）投递触发消息（只带 taskId），RabbitMQ 消费者秒级拉起同一作业链；失败重试改走独立重试队列按 taskId 定向续跑；低频对账任务（10min）兜底消息丢失并回收 RUNNING 孤儿；原 Quartz 触发链路保留并按开关条件装配，支持一键应急回滚。

关联 Issue: https://gitcode.com/openlibing/openlibing-sbom/issues/201

## 功能描述

- publish 链路改造：`SbomServiceImpl.publishSbom(...)` 事务提交后注册 afterCommit 回调投递触发消息（消息体仅 `{"taskId":"<uuid>"}`，SBOM 内容不进消息）
- MQ 基础设施：`sbom.job.exchange`（direct）+ 触发队列 `sbom.job.trigger.queue` + 重试队列 `sbom.job.retry.queue`（均 durable），publisher confirm + 失败有界重试（3 次）+ ERROR 告警，amqps TLS（use-tls 默认 true：生产强制 amqps + 证书校验，明文仅限 beta/本地联调），凭证走 Nacos
- 触发消费者：每实例并发=1 + prefetch=1（容器工厂显式声明）+ 同步阻塞 ACK，集群并发上限 = 实例数；抢占互斥唯一收敛在 tryLaunchSbomReadJob 入口（WAIT→RUNNING 条件更新），吸收重复/并发消息（后来者影响行数 0 空跑 ACK）
- 重试消费者：FAILED → `restartByTaskId` 定向续跑（计入 maxRestart）；白名单守卫 + FAILED→RUNNING 条件更新原子抢占（同 taskId 多条消息仅一条 restart），FAILED_FINISH/非 FAILED 陈旧消息 → ACK 空跑（熔断不可被消息绕过）
- 对账兜底：`ReconcileStuckTaskJob` 每 10min 补发 WAIT/FAILED 滞留记录（阈值 30min，confirm 成功后触碰 update_time 防重复补发）、回收 RUNNING 孤儿（execution last_updated > 24h）
- 应急回滚：`sbom.rabbitmq.enabled=false` 时 MQ 组件不装配，`ReadSbomJob`/`RestartFailedReadJob` 恢复装配接管轮询触发（现状等价能力）

### 不做什么

- 不做运行时热切换（开关为启动期装配开关，Nacos 修改后需重启生效）
- 不改任务状态机的状态集合与既有流转、maxRestart 熔断计数逻辑（仅触发源从轮询换成消息）；WAIT 抢占互斥 SQL 语义不变，仅新增按 taskId 定向抢占重载与 FAILED→RUNNING 重试抢占（自选逻辑保留供回滚态）；新增 RUNNING 孤儿 24h 对账回收转移（→ FAILED 补发重试续跑）
- 不改 HTTP 接口契约（publishSbomFile / querySbomPublishResult 路径、出入参、错误码均不变）
- 前端零改动；CI / sbom-action 零改动
- 不新增死信队列（毒消息 ACK + 告警，不入死信）

## 验收标准

- [ ] publish 事务提交后触发消息秒级到达消费者并拉起解析作业（不再依赖 1min 轮询延迟）
- [ ] 触发链路集群并发上限 = 实例数：每实例触发消费并发=1 + prefetch=1 + 同步阻塞 ACK，随扩缩容伸缩
- [ ] 重试链路并发口径：单实例触发+重试两容器极端并行 2 个作业、集群最坏 2×实例数（重试稀疏，已接受）
- [ ] 幂等：触发链路重复/并发消息被 WAIT→RUNNING 条件更新抢占吸收（影响行数 0 空跑 ACK）；重试链路同 taskId 多条消息被 FAILED→RUNNING 条件更新原子抢占吸收，无重复执行
- [ ] 熔断语义不变：重启计数 ≥ maxRestart(3) 置 FAILED_FINISH 不再重试；重试消息消费到 FAILED_FINISH 直接 ACK 跳过
- [ ] 对账兜底生效：WAIT/FAILED 滞留超 30min 补发对应消息；RUNNING 孤儿（execution last_updated > 24h）回收置 FAILED 并补发重试
- [ ] 应急回滚开关生效：`sbom.rabbitmq.enabled=false` 重启后 MQ 不装配，Quartz 轮询触发链路恢复，链路不断
- [ ] HTTP 契约零变化：publish 返回 taskId、querySbomPublishResult、任务状态机均不变，sbom-action 轮询链路无感知
- [ ] 编译通过（`mvn compile`）+ 相关单元测试通过 + pre-commit 通过

## 影响范围

| 文件                                                                                      | 操作     | 说明                                                                                                                                                                                                                                             |
| ----------------------------------------------------------------------------------------- | -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/SbomMqProperties.java`               | **新增** | `@ConfigurationProperties("sbom.rabbitmq")` 连接/拓扑/重试/对账参数                                                                                                                                                                              |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/SbomMqConfig.java`                   | **新增** | ConnectionFactory（publisherConfirms、TLS 默认开启）、Jackson2JsonMessageConverter、Exchange、2 队列 + 2 Binding、RabbitTemplate、SimpleRabbitListenerContainerFactory（prefetchCount=1、AUTO ACK + defaultRequeueRejected=true 显式声明）       |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/SbomMqMessageSender.java`            | **新增** | sendTrigger / sendRetry / sendTriggerAfterCommit；confirm 回调分发；失败有界重试；回滚态判空跳过                                                                                                                                                 |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/TriggerMessageListener.java`         | **新增** | 触发队列消费者：委托 tryLaunchSbomReadJob 按 LaunchResult 分流——方法正常返回即 AUTO ACK，REJECTED_SHUTDOWN 抛异常 NACK+requeue（defaultRequeueRejected=true），意外异常 AmqpRejectAndDontRequeueException 不重投（对账自愈；抢占唯一收敛在入口） |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/RetryMessageListener.java`           | **新增** | 重试队列消费者：委托 restartByTaskId（FAILED→RUNNING 条件更新原子抢占，白名单外 ACK 空跑；REJECTED_SHUTDOWN 抛异常 NACK+requeue，意外异常兜底同触发监听器）                                                                                      |
| `batch/src/main/java/org/opensourceway/sbom/batch/reconcile/StuckTaskReconciler.java`     | **新增** | 对账：滞留查询补发 + RUNNING 孤儿回收                                                                                                                                                                                                            |
| `quartz/src/main/java/org/opensourceway/sbom/quartz/job/ReconcileStuckTaskJob.java`       | **新增** | Quartz 调度入口（0 0/10 * * * ?，两模式共用）                                                                                                                                                                                                    |
| `batch/src/main/java/org/opensourceway/sbom/batch/job/JobConfiguration.java`              | 修改     | 新增 tryLaunchSbomReadJob（MQ 定向入口，无全局防重，start 异常回滚 WAIT）+ restartByTaskId（白名单守卫 + 条件更新原子抢占）；原 launchSbomReadJob 零改动保留（回滚态入口）                                                                       |
| `batch/src/main/java/org/opensourceway/sbom/batch/step/SelectWaitRawSbomStep.java`        | 修改     | 新增 tryOccupy(taskId) 条件更新抢占 + 定向模式（作业参数带 BATCH_RAW_SBOM_ID_KEY 时按 taskId 加载，不再自选）；无参数走原自选逻辑（回滚态共用）                                                                                                  |
| `batch/src/main/java/org/opensourceway/sbom/batch/listener/AllStepsListener.java`         | 修改     | dealStoppedJob / dealFailedJob 未超限分支追加 sendRetry                                                                                                                                                                                          |
| `quartz/src/main/java/org/opensourceway/sbom/quartz/stopper/BatchJobGracefulStopper.java` | 修改     | 停机序列第 1 步追加停所有 RabbitListener 容器                                                                                                                                                                                                    |
| `quartz/src/main/java/org/opensourceway/sbom/quartz/config/ScheduleBatchJobConfig.java`   | 修改     | readSbomJob/restartFailedReadJob 条件装配；新增 ReconcileStuckTaskJob 调度                                                                                                                                                                       |
| `dao/src/main/java/org/opensourceway/sbom/dao/repository/RawSbomRepository.java`          | 修改     | 新增滞留查询 + touchUpdateTime + occupyWaitByTaskId/occupyFailedByTaskId（条件更新抢占）+ revertRunningToStatus（异常回滚补偿）                                                                                                                  |
| `batch/pom.xml`、`sbom-web/pom.xml`                                                       | 修改     | 新增 spring-boot-starter-amqp（版本走 parent BOM）                                                                                                                                                                                               |
| `sbom-web/src/main/java/org/opensourceway/sbom/service/sbom/impl/SbomServiceImpl.java`    | 修改     | publishSbom 末尾追加 sendTriggerAfterCommit                                                                                                                                                                                                      |
| `sbom-web/src/main/resources/application*.properties` + Nacos                             | 修改     | 新增 `sbom.rabbitmq.*` 配置项（quartz 现有配置保留）                                                                                                                                                                                             |

## 跨仓影响

无。本次仅涉及 openlibing-sbom 单仓（batch / quartz / sbom-web / dao 四模块）内部改造；外部依赖仅 RabbitMQ broker（vhost 分环境 /beta /gamma /prod）与 Nacos 配置项，属环境侧部署动作，不影响其他仓。上线前置条件：RabbitMQ 集群 consumer_timeout 调整为 5400000ms（rabbitmq.conf / 运维基线，broker 侧投递确认超时，应用侧无对应 Spring 配置项）。
