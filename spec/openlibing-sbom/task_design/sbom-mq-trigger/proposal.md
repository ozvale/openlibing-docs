# 【openlibing】【sbom】SBOM 解析触发链路 MQ 化

## 需求背景

当前 openlibing-sbom 的 SBOM 解析触发依赖 Quartz 轮询：publish API 写入 raw_sbom(WAIT) 后，`readSbomJob` 每分钟轮询拉起 Spring Batch 作业链，停机/失败恢复依赖 `RestartFailedReadJob` 每 5 分钟扫 FAILED 捡活。轮询模式存在触发延迟（最长 1 分钟）、无任务时段空转启动作业链、失败恢复粒度粗（任意挑一条 FAILED）等问题。

本次变更将触发链路 MQ 化：publish 事务提交后（afterCommit）投递触发消息（只带 taskId），RabbitMQ 消费者秒级拉起同一作业链；失败重试改走独立重试队列按 taskId 定向续跑；低频对账任务（10min）兜底消息丢失并回收 RUNNING 孤儿；原 Quartz 触发链路保留并按开关条件装配，支持一键应急回滚。

关联 Issue: https://gitcode.com/openlibing/openlibing-sbom/issues/201

## 功能描述

- publish 链路改造：`SbomServiceImpl.publishSbom(...)` 事务提交后注册 afterCommit 回调投递触发消息（消息体仅 `{"taskId":"<uuid>"}`，SBOM 内容不进消息）
- MQ 基础设施：`sbom.job.exchange`（direct）+ 触发队列 `sbom.job.trigger.queue` + 重试队列 `sbom.job.retry.queue`（均 durable），publisher confirm + 失败有界重试（3 次）+ ERROR 告警，amqps TLS，凭证走 Nacos
- 触发消费者：每实例并发=1 + prefetch=1 + 同步阻塞 ACK，集群并发上限 = 实例数；抢占互斥（FOR UPDATE SKIP LOCKED）吸收重复/并发消息
- 重试消费者：FAILED → `restartByTaskId` 定向续跑（计入 maxRestart）；FAILED_FINISH → ACK 跳过（熔断不可被消息绕过）
- 对账兜底：`ReconcileStuckTaskJob` 每 10min 补发 WAIT/FAILED 滞留记录（阈值 30min，confirm 成功后触碰 update_time 防重复补发）、回收 RUNNING 孤儿（execution last_updated > 24h）
- 应急回滚：`sbom.rabbitmq.enabled=false` 时 MQ 组件不装配，`ReadSbomJob`/`RestartFailedReadJob` 恢复装配接管轮询触发（现状等价能力）

### 不做什么

- 不做运行时热切换（开关为启动期装配开关，Nacos 修改后需重启生效）
- 不改任务状态机、WAIT 抢占互斥逻辑与 maxRestart 熔断计数逻辑（仅触发源从轮询换成消息）
- 不改 HTTP 接口契约（publishSbomFile / querySbomPublishResult 路径、出入参、错误码均不变）
- 前端零改动；CI / sbom-action 零改动
- 不新增死信队列（毒消息 ACK + 告警，不入死信）

## 验收标准

- [ ] publish 事务提交后触发消息秒级到达消费者并拉起解析作业（不再依赖 1min 轮询延迟）
- [ ] 集群并发上限 = 实例数：每实例触发消费并发=1 + prefetch=1 + 同步阻塞 ACK；同实例触发+重试两容器极端并行 2 个作业（重试稀疏，已接受）
- [ ] 幂等：同一任务的重复/并发消息被 WAIT 抢占互斥吸收（后来者查不到 WAIT，空跑 ACK），无重复执行
- [ ] 熔断语义不变：重启计数 ≥ maxRestart(3) 置 FAILED_FINISH 不再重试；重试消息消费到 FAILED_FINISH 直接 ACK 跳过
- [ ] 对账兜底生效：WAIT/FAILED 滞留超 30min 补发对应消息；RUNNING 孤儿（execution last_updated > 24h）回收置 FAILED 并补发重试
- [ ] 应急回滚开关生效：`sbom.rabbitmq.enabled=false` 重启后 MQ 不装配，Quartz 轮询触发链路恢复，链路不断
- [ ] HTTP 契约零变化：publish 返回 taskId、querySbomPublishResult、任务状态机均不变，sbom-action 轮询链路无感知
- [ ] 编译通过（`mvn compile`）+ 相关单元测试通过 + pre-commit 通过

## 影响范围

| 文件                                                                                      | 操作     | 说明                                                                                                                         |
| ----------------------------------------------------------------------------------------- | -------- | ---------------------------------------------------------------------------------------------------------------------------- |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/SbomMqProperties.java`               | **新增** | `@ConfigurationProperties("sbom.rabbitmq")` 连接/拓扑/重试/对账参数                                                          |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/SbomMqConfig.java`                   | **新增** | ConnectionFactory（publisherConfirms、可选 TLS）、Jackson2JsonMessageConverter、Exchange、2 队列 + 2 Binding、RabbitTemplate |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/SbomMqMessageSender.java`            | **新增** | sendTrigger / sendRetry / sendTriggerAfterCommit；confirm 回调分发；失败有界重试；回滚态判空跳过                             |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/TriggerMessageListener.java`         | **新增** | 触发队列消费者：停机 NACK+requeue / 非 WAIT ACK 告警 / 抢占互斥 / 抢占成功拉起作业                                           |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/RetryMessageListener.java`           | **新增** | 重试队列消费者：FAILED_FINISH 跳过 / FAILED 定向 restart / 记录缺失 ACK 告警                                                 |
| `batch/src/main/java/org/opensourceway/sbom/batch/reconcile/StuckTaskReconciler.java`     | **新增** | 对账：滞留查询补发 + RUNNING 孤儿回收                                                                                        |
| `quartz/src/main/java/org/opensourceway/sbom/quartz/job/ReconcileStuckTaskJob.java`       | **新增** | Quartz 调度入口（0 0/10 * * * ?，两模式共用）                                                                                |
| `batch/src/main/java/org/opensourceway/sbom/batch/job/JobConfiguration.java`              | 修改     | 新增 tryLaunchSbomReadJob（MQ 定向入口，无全局防重）+ restartByTaskId；原 launchSbomReadJob 零改动保留（回滚态入口）         |
| `batch/src/main/java/org/opensourceway/sbom/batch/listener/AllStepsListener.java`         | 修改     | dealStoppedJob / dealFailedJob 未超限分支追加 sendRetry                                                                      |
| `quartz/src/main/java/org/opensourceway/sbom/quartz/stopper/BatchJobGracefulStopper.java` | 修改     | 停机序列第 1 步追加停所有 RabbitListener 容器                                                                                |
| `quartz/src/main/java/org/opensourceway/sbom/quartz/config/ScheduleBatchJobConfig.java`   | 修改     | readSbomJob/restartFailedReadJob 条件装配；新增 ReconcileStuckTaskJob 调度                                                   |
| `dao/src/main/java/org/opensourceway/sbom/dao/repository/RawSbomRepository.java`          | 修改     | 新增滞留查询 + touchUpdateTime（@Modifying 仅刷 update_time）                                                                |
| `batch/pom.xml`、`sbom-web/pom.xml`                                                       | 修改     | 新增 spring-boot-starter-amqp（版本走 parent BOM）                                                                           |
| `sbom-web/src/main/java/org/opensourceway/sbom/service/sbom/impl/SbomServiceImpl.java`    | 修改     | publishSbom 末尾追加 sendTriggerAfterCommit                                                                                  |
| `sbom-web/src/main/resources/application*.properties` + Nacos                             | 修改     | 新增 `sbom.rabbitmq.*` 配置项（quartz 现有配置保留）                                                                         |

## 跨仓影响

无。本次仅涉及 openlibing-sbom 单仓（batch / quartz / sbom-web / dao 四模块）内部改造；外部依赖仅 RabbitMQ broker（vhost 分环境 /beta /gamma /prod）与 Nacos 配置项，属环境侧部署动作，不影响其他仓。
