# 【openlibing】【sbom】SBOM 解析触发链路 MQ 化 — 实现任务

## 进度: 0/12 complete

- [ ] Task 1: MQ 基础设施 — `batch/src/main/java/org/opensourceway/sbom/batch/mq/SbomMqProperties.java`（`@ConfigurationProperties("sbom.rabbitmq")`：enabled/addresses/username/password/vhost/use-tls/队列名覆盖/reconcile 参数）+ `SbomMqConfig.java`（CachingConnectionFactory publisherConfirms + 可选 TLS、Jackson2JsonMessageConverter、DirectExchange、触发/重试队列 durable + Binding、RabbitTemplate）+ `batch/pom.xml` 新增 spring-boot-starter-amqp
- [ ] Task 2: 消息发送 — `batch/src/main/java/org/opensourceway/sbom/batch/mq/SbomMqMessageSender.java`：sendTrigger / sendRetry / sendTriggerAfterCommit（TransactionSynchronizationManager AFTER_COMMIT 回调）；confirm 回调按 CorrelationData 分发（对账动作成功→触碰 update_time）；失败有界重试 3 次 + ERROR 告警；回滚态判空跳过 + WARN
- [ ] Task 3: 触发消费者 — `batch/src/main/java/org/opensourceway/sbom/batch/mq/TriggerMessageListener.java`（concurrency="1" + prefetch=1）：isShuttingDown→NACK+requeue；记录缺失/非 WAIT→ACK+告警；抢占互斥空跑→ACK；抢占成功→tryLaunchSbomReadJob 拉起作业
- [ ] Task 4: 重试消费者 — `batch/src/main/java/org/opensourceway/sbom/batch/mq/RetryMessageListener.java`：FAILED_FINISH→ACK 跳过；FAILED→restartByTaskId 定向续跑；记录缺失→ACK+告警
- [ ] Task 5: 作业入口分流 — `batch/src/main/java/org/opensourceway/sbom/batch/job/JobConfiguration.java` 新增 `tryLaunchSbomReadJob(UUID): LaunchResult`（无全局防重）+ `restartByTaskId(UUID)`；原 launchSbomReadJob / restartSbomReadJob 零改动保留（回滚态入口）
- [ ] Task 6: publish 链路投递 — `sbom-web/src/main/java/org/opensourceway/sbom/service/sbom/impl/SbomServiceImpl.java` publishSbom 末尾追加 sendTriggerAfterCommit(taskId)；`sbom-web/pom.xml` + application*.properties 新增 amqp 依赖与 `sbom.rabbitmq.*` 配置（quartz 现有配置保留）
- [ ] Task 7: 重试消息发出点 — `batch/src/main/java/org/opensourceway/sbom/batch/listener/AllStepsListener.java`：注入 sender；dealStoppedJob 置 FAILED 后 sendRetry；dealFailedJob 未超限分支 sendRetry（超限分支不变）
- [ ] Task 8: 停机序列 — `quartz/src/main/java/org/opensourceway/sbom/quartz/stopper/BatchJobGracefulStopper.java`：停机序列第 1 步追加 RabbitListenerEndpointRegistry.stop()（unacked 自动 requeue）
- [ ] Task 9: 对账兜底 — `batch/src/main/java/org/opensourceway/sbom/batch/reconcile/StuckTaskReconciler.java`（WAIT/FAILED 滞留补发 + confirm 成功触碰 update_time + RUNNING 孤儿回收 24h）+ `quartz/src/main/java/org/opensourceway/sbom/quartz/job/ReconcileStuckTaskJob.java`（cron `0 0/10 * * * ?`，异常吞掉 ERROR 日志）
- [ ] Task 10: 调度条件装配 — `quartz/src/main/java/org/opensourceway/sbom/quartz/config/ScheduleBatchJobConfig.java`：readSbomJob/restartFailedReadJob 按 `sbom.rabbitmq.enabled` 条件装配（默认 true 不装配）；新增 ReconcileStuckTaskJob 调度（两模式共用）
- [ ] Task 11: dao 支撑 — `dao/src/main/java/org/opensourceway/sbom/dao/repository/RawSbomRepository.java` 新增 findByTaskStatusAndUpdateTimeBefore + touchUpdateTime（@Modifying 仅刷 update_time）；随 PR 评估附复合索引 `idx_raw_sbom_status_update (task_status, update_time)` 迁移脚本
- [ ] Task 12: 测试验证 — 单元测试（TriggerMessageListener/RetryMessageListener 状态机分流、SbomMqMessageSender confirm 分发与有界重试、StuckTaskReconciler 滞留判据与孤儿回收、restartByTaskId FAILED_FINISH 跳过）+ `mvn compile` 编译验证 + BETA 集成验证（publish 秒级触发 / 停机续跑 / 熔断 FAILED_FINISH / enabled=false 回滚切换 / 对账补发）
