# 【openlibing】【sbom】SBOM 解析触发链路 MQ 化 — 技术设计

## 方案概述

RabbitMQ 消息驱动替代 Quartz 轮询触发 SBOM 解析跑批：publish API 事务提交后（afterCommit）投递触发消息（只带 taskId）→ 触发队列消费者秒级拉起同一 Spring Batch 作业链；失败重试走独立重试队列按 taskId 定向续跑；低频对账任务（10min）识别 DB 滞留记录并补发；原 Quartz 触发链路保留、按 `sbom.rabbitmq.enabled` 条件装配，支持一键应急回滚。HTTP 契约与页面可见性零变化。

## 架构决策与取舍

1. **触发链路选型：MQ 消息驱动替代 Quartz 轮询**：发布事务提交后投递触发消息、消费者秒级拉起作业，替代 1min 轮询。被否备选 = 继续 Quartz 轮询（触发延迟最长 1min、无任务时空转启动、失败恢复粒度粗——RestartFailedReadJob 5min 任意捡活一条 FAILED）；采纳 MQ 的代价为 broker 运维、消息一致性复杂度（对账任务 + 幂等消费双兜底）与双轨链路维护（enabled 条件装配保留回滚态，见第 6 条），均已接受并兜底。
2. **消息是触发信号，DB 记录是事实源**：消息只带 taskId，SBOM 内容不进消息；任何消息丢失可由对账自愈，任何重复消息被幂等消费吸收。被否备选 = 消息携带完整 SBOM 内容（大消息风险 + 事实源分裂为 raw_sbom 与消息体两份）；代价为消费端多一次 DB 读，换取消息体积可控与丢失可对账自愈。
3. **幂等互斥点唯一**：触发链路 WAIT→RUNNING 条件更新抢占（FOR UPDATE SKIP LOCKED 语义）是同一任务唯一真执行点，重复/并发消息全部空跑 ACK；重试链路对称——FAILED→RUNNING 条件更新原子抢占（影响行数 0 即并发被抢），同 taskId 多条重试消息只有一条能 restart。被否备选 = 新增去重表 / 分布式锁做消费端幂等（多一套状态需维护，且与既有抢占互斥语义重复）；代价为零新增组件，空跑消息零副作用。
4. **并发模型（方案 1，已拍板）**：每实例触发消费并发=1 + prefetch=1 + 同步阻塞 ACK，集群并发上限 = 实例数，随扩缩容伸缩；全局防重判断（findRunningJobExecutions）仅在应急回滚模式生效，MQ 模式跳过——通过**入口分流**实现而非运行时条件分支：原 `launchSbomReadJob()`（全局防重 + start）零改动保留供回滚态 Quartz 调用，MQ 消费走新入口 `tryLaunchSbomReadJob`（无全局防重，实例级并发由消费串行性保证）。被否备选 = 保留全局防重闸门 + 多并发消费（并发上限固定 1，扩缩容无收益）；代价是同实例极端情况下触发与重试并行 2 作业（重试稀疏，已接受）。delay 延迟队列随并发放开失去存在必要，从契约中移除（队列 3→2）——被否备选 = 保留 delay 队列做「消息被拒」延迟重投（方案 1 下抢占互斥吸收并发，不存在消息被拒场景）。
5. **熔断语义不变**：重启计数与 maxRestart(3) 熔断逻辑零改动，仅触发源从轮询换成消息；三道闸防熔断绕过（发送侧超限不发 / 对账判据不查 FAILED_FINISH / 重试消费者对 FAILED_FINISH 陈旧消息 ACK 跳过）。被否备选 = 用 MQ 原生重试（TTL / 死信队列）承载次数限制（与 DB 计数形成双事实源，状态判定割裂）；代价为不新增死信队列，毒消息按陈旧/非 FAILED 判据 ACK + 告警。
6. **回滚保留 Quartz 链路**：`ReadSbomJob`/`RestartFailedReadJob` 类保留并改条件装配（默认 enabled=true 不装配），回滚态恢复"现状等价"能力（每分钟轮询 + 全局防重 + 5min 失败捡活 + 对账兜底共用），避免删类后回滚无人触发的瘫痪态。被否备选 = 直接删除旧轮询链路（代码更净，但回滚时无人触发解析）；代价为保留少量暂不装配的类，换取一键应急回滚。
7. **RUNNING 孤儿对账回收（已拍板，阈值 24h）**：仅覆盖 kill -9/OOM/掉电场景，判据 = 对应 Spring Batch execution（sbom_batch_job_execution）last_updated > 24h；回收动作 = execution 元数据置 FAILED（补 end_time/exit_code）+ raw_sbom 置 FAILED + sendRetry → 定向续跑（计入一次重启数，与人工 restart 语义一致）。被否备选 = 消息侧 TTL / 死信兜底（broker 感知不到「作业还在不在跑」，无法以执行态为判据）；代价为 24h 阈值下误回收 = 断点续跑损失可控。
8. **update_time 维护契约**：task_status 的每次状态写（WAIT→RUNNING 抢占、FAILED→RUNNING 续跑、置 FAILED 终态/停机/失败）在同一事务内 touchUpdateTime 刷新 update_time，保证对账「滞留 30min」判据始终基于最后一次状态变更时间；业务 sendRetry 不单独触碰 update_time（状态写已刷新），长作业失败后 update_time 已被失败置态刷新，不会被对账重复补发；消费侧对非 FAILED 陈旧消息 ACK 空跑作为兜底。

## 涉及文件

| 文件                                                                                      | 操作 | 说明                                                                                                                                                                                                                                                                                                                                                                                                       |
| ----------------------------------------------------------------------------------------- | ---- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/SbomMqProperties.java`               | 新增 | `@ConfigurationProperties("sbom.rabbitmq")`：enabled（默认 true）/ addresses / username / password / vhost / use-tls（默认 true：生产强制 amqps + 证书校验，明文仅限 beta/本地联调）/ 队列交换机名覆盖 / reconcile 参数                                                                                                                                                                                    |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/SbomMqConfig.java`                   | 新增 | CachingConnectionFactory（publisherConfirms、可选 TLS）、Jackson2JsonMessageConverter、DirectExchange `sbom.job.exchange`、触发/重试队列（durable）+ Binding、RabbitTemplate、SimpleRabbitListenerContainerFactory（prefetchCount=1、acknowledgeMode=AUTO（方法正常返回即 ACK）+ defaultRequeueRejected=true 显式声明）                                                                                    |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/SbomMqMessageSender.java`            | 新增 | `sendTrigger(UUID)` / `sendRetry(UUID)` / `sendTriggerAfterCommit(UUID)`（TransactionSynchronizationManager 注册 AFTER_COMMIT 回调）；confirm 回调按 CorrelationData 分发（对账动作成功→触碰 update_time，业务动作成功→日志）；失败有界重试 3 次；回滚态依赖未注入判空跳过 + WARN                                                                                                                          |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/TriggerMessageListener.java`         | 新增 | `@RabbitListener(triggerQueue, concurrency="1")`：唯一职责 = 委托 `tryLaunchSbomReadJob(taskId)` 并按 LaunchResult 分流——LAUNCHED/NO_WAIT_TASK/LAUNCH_FAILED→方法正常返回即 AUTO ACK，REJECTED_SHUTDOWN→抛异常 NACK+requeue（defaultRequeueRejected=true）；意外异常兜底 catch→ERROR 告警 + AmqpRejectAndDontRequeueException 不重投（对账补发自愈）；抢占互斥唯一收敛在入口 tryOccupy，监听器不做二次抢占 |
| `batch/src/main/java/org/opensourceway/sbom/batch/mq/RetryMessageListener.java`           | 新增 | `@RabbitListener(retryQueue, concurrency="1")`：唯一职责 = 委托 `restartByTaskId(taskId)` 并按 LaunchResult 分流——LAUNCHED/NO_FAILED_TASK（非 FAILED/并发被抢/陈旧/FAILED_FINISH 白名单外）→方法正常返回即 AUTO ACK，REJECTED_SHUTDOWN→抛异常 NACK+requeue（defaultRequeueRejected=true）；意外异常兜底同触发监听器                                                                                        |
| `batch/src/main/java/org/opensourceway/sbom/batch/reconcile/StuckTaskReconciler.java`     | 新增 | `reconcile()`：WAIT/FAILED 滞留查询→补发对应队列（CorrelationData 携带 action:taskId，confirm 成功触碰 update_time）；RUNNING 孤儿回收（execution last_updated > 24h → 置 FAILED + 补发）                                                                                                                                                                                                                  |
| `quartz/src/main/java/org/opensourceway/sbom/quartz/job/ReconcileStuckTaskJob.java`       | 新增 | QuartzJobBean → 调 `StuckTaskReconciler.reconcile()`，异常吞掉并 ERROR 日志                                                                                                                                                                                                                                                                                                                                |
| `batch/src/main/java/org/opensourceway/sbom/batch/job/JobConfiguration.java`              | 修改 | 新增 `tryLaunchSbomReadJob(UUID): LaunchResult`（LAUNCHED/REJECTED_SHUTDOWN/NO_WAIT_TASK/LAUNCH_FAILED，无全局防重；start 异常回滚 WAIT + 对账兜底）+ `restartByTaskId(UUID): LaunchResult`（白名单守卫 + FAILED→RUNNING 条件更新原子抢占；restart 异常回滚 FAILED）；原 `launchSbomReadJob()` 与 `restartSbomReadJob()` 零改动保留（回滚态入口）                                                          |
| `batch/src/main/java/org/opensourceway/sbom/batch/step/SelectWaitRawSbomStep.java`        | 修改 | 新增 `tryOccupy(UUID)` 条件更新抢占（WHERE task_status='WAIT'）+ 定向模式：作业参数带 BATCH_RAW_SBOM_ID_KEY 时按 taskId 加载已抢占记录补 jobExecutionId（不再自选）；无参数走原自选逻辑（回滚态共用）                                                                                                                                                                                                      |
| `batch/src/main/java/org/opensourceway/sbom/batch/listener/AllStepsListener.java`         | 修改 | 注入 sender；dealStoppedJob 置 FAILED 后 sendRetry；dealFailedJob 未超限分支 sendRetry（超限分支不变）                                                                                                                                                                                                                                                                                                     |
| `quartz/src/main/java/org/opensourceway/sbom/quartz/stopper/BatchJobGracefulStopper.java` | 修改 | 停机序列第 1 步追加 `RabbitListenerEndpointRegistry.stop()`（unacked 自动 requeue 不丢）                                                                                                                                                                                                                                                                                                                   |
| `quartz/src/main/java/org/opensourceway/sbom/quartz/config/ScheduleBatchJobConfig.java`   | 修改 | readSbomJob/restartFailedReadJob 按 `sbom.rabbitmq.enabled` 条件装配；新增 ReconcileStuckTaskJob 调度（`0 0/10 * * * ?`，两模式共用）                                                                                                                                                                                                                                                                      |
| `dao/src/main/java/org/opensourceway/sbom/dao/repository/RawSbomRepository.java`          | 修改 | 新增 `findByTaskStatusAndUpdateTimeBefore(String, Instant)`、`touchUpdateTime(UUID, Instant)`（@Modifying 仅刷 update_time，状态写同事务调用）、`occupyWaitByTaskId(UUID)`（条件更新 WAIT→RUNNING，tryOccupy 底层）、`occupyFailedByTaskId(UUID)`（条件更新 FAILED→RUNNING，重试原子抢占）、`revertRunningToStatus(UUID, String)`（启动异常回滚补偿）                                                      |
| `sbom-web/src/main/java/org/opensourceway/sbom/service/sbom/impl/SbomServiceImpl.java`    | 修改 | `publishSbom(...)` 末尾追加 `sender.sendTriggerAfterCommit(taskId)`（类级事务下，提交前不发送）                                                                                                                                                                                                                                                                                                            |
| `batch/pom.xml`、`sbom-web/pom.xml`                                                       | 修改 | 新增 `spring-boot-starter-amqp`（版本走 parent BOM）                                                                                                                                                                                                                                                                                                                                                       |
| `sbom-web/src/main/resources/application*.properties` + Nacos                             | 修改 | 新增 `sbom.rabbitmq.*` 配置项（quartz 现有配置保留：fetchMajunCveJob/sbomDashboardReportJob 仍在用）；必交付迁移脚本：复合索引 `idx_raw_sbom_status_update (task_status, update_time)`（对账滞留查询依赖该索引，避免全表扫）                                                                                                                                                                               |

**消费确认机制（AUTO 模式，含异常分流）**：容器工厂声明 `acknowledgeMode=AUTO + defaultRequeueRejected=true`。监听器方法正常返回即 ACK（确认发生在方法返回之后），jobOperator.start/restart 同步阻塞到作业结束，「同步阻塞 ACK」语义天然成立，无需 MANUAL + Channel 手工 basicAck/basicNack；REJECTED_SHUTDOWN 分支抛普通异常 → 容器 NACK + requeue（依赖 defaultRequeueRejected=true），消息回队列待停机完成后重投；意外异常（tryOccupy/查询等基础设施异常，不被入口 start/restart 的 try/catch 覆盖）由监听器兜底 catch → ERROR 告警 + 抛 AmqpRejectAndDontRequeueException → NACK 不重投，防 requeue 热循环，消息丢失由对账 30min 补发自愈。

### 关键代码变更对比（JobConfiguration 入口分流）

**闸门判断片段——改动前后对比**：

```java
// ── 改动前（现状）：全局串行闸门，任何时刻全局只允许一个 readSbomJob execution ──
if (!jobRepository.findRunningJobExecutions("readSbomJob").isEmpty()) {
  logger.warn("readSbomJob is already running, skip execution");
  return;
}
```

```java
// ── 改动后（MQ 模式）：此判断不再存在于 MQ 消费路径 ──
//    实例级并发上限由 MQ 消费串行性保证（每实例 concurrency=1 + prefetch=1 + 同步阻塞 ACK），
//    任务级防重由抢占步骤承担（FOR UPDATE SKIP LOCKED），无"消息被拒"场景。

// ── 改动后（语义视角）：全局防重仅在回滚模式下保留 ──
// 仅回滚模式（MQ 关、Quartz 开）生效；MQ 模式由消费串行性保证
if (!mqEnabled && !findRunningJobExecutions("readSbomJob").isEmpty()) {
  return;
}
```

实现形态说明：`if (!mqEnabled)` 是**语义等价表述**，落地实现采用更简洁的**入口分流**——原方法保留（仅回滚态 Quartz 调用，闸门自动生效），MQ 新入口不包含该判断（见下方方法级对比），避免在热路径上增加运行时条件分支。

**方法级完整对比**：

改动前（现状，`batch/src/main/java/org/opensourceway/sbom/batch/job/JobConfiguration.java`）——单入口，全局串行防重，作业启动时参数只有 startTimestamp、由抢占步骤在作业内部自选任意一条 WAIT 任务：

```java
/** jobOperator.start is synchronized, thread will block until job finish or failure */
public void launchSbomReadJob() throws Exception {
  // 停机流程中不再启动新作业，否则会在停机窗口内被强杀而卡死
  if (batchJobShutdownState.isShuttingDown()) {
    logger.info("instance is shutting down, skip launching readSbomJob");
    return;
  }
  if (!jobRepository.findRunningJobExecutions("readSbomJob").isEmpty()) {
    logger.warn("readSbomJob is already running, skip execution");
    return;
  }
  jobOperator.start(readSbomJob, new JobParametersBuilder()
      .addLong("startTimestamp", System.currentTimeMillis()).toJobParameters());
}
```

改动后——**原方法零改动保留**（回滚态 Quartz 入口），新增两个 MQ 定向入口。"全局防重仅回滚态生效"通过入口分流实现（MQ 模式下该方法不被调用），无需 `if (!mqEnabled)` 条件判断：

```java
// ① 回滚态入口：原方法原样保留，仅 enabled=false 时由恢复装配的 Quartz 调用。
//    全局防重随之只在回滚态生效（MQ 模式不调用本方法）。
public void launchSbomReadJob() throws Exception { /* 原实现零改动 */ }

// ② MQ 触发入口（新增，定向启动）：无全局防重——
//    实例级并发由 MQ 消费串行性保证（每实例 concurrency=1 + 同步阻塞 ACK），
//    任务级防重由抢占步骤承担（FOR UPDATE SKIP LOCKED，并发消息后来者空跑）。
public LaunchResult tryLaunchSbomReadJob(UUID taskId) throws Exception {
  if (batchJobShutdownState.isShuttingDown()) {
    return LaunchResult.REJECTED_SHUTDOWN;            // 消费者 → 抛异常 NACK + requeue（defaultRequeueRejected=true）
  }
  boolean occupied = selectWaitRawSbomStep.tryOccupy(taskId); // 定向抢占 WAIT→RUNNING（唯一抢占点，条件更新）
  if (!occupied) {
    return LaunchResult.NO_WAIT_TASK;                 // 非 WAIT（并发/陈旧消息）→ 空跑 ACK
  }
  try {
    jobOperator.start(readSbomJob, new JobParametersBuilder()
        .addString(BATCH_RAW_SBOM_ID_KEY, taskId.toString())  // 定向作业参数：SelectWaitRawSbomStep 据此走定向分支
        .toJobParameters());
  } catch (Exception e) {
    rawSbomRepository.revertRunningToStatus(taskId, TASK_STATUS_WAIT); // 补偿：作业未启动，回滚 RUNNING→WAIT
    logger.error("start readSbomJob failed, taskId={}", taskId, e);
    return LaunchResult.LAUNCH_FAILED;                // 消费者 → ACK（对账 30min 内补发兜底，避免 NACK 紧密循环）
  }
  return LaunchResult.LAUNCHED;
}

// ③ MQ 重试入口（新增，定向续跑）：按 taskId 精确 restart，
//    替代回滚态 RestartFailedReadJob 的"任意挑一条 FAILED"语义。
//    白名单守卫 + FAILED→RUNNING 条件更新原子抢占：同 taskId 多条重试消息并发时
//    只有影响行数 1 的一条能 restart，其余空跑 ACK（含 FAILED_FINISH 熔断终态）。
public LaunchResult restartByTaskId(UUID taskId) throws Exception {
  if (batchJobShutdownState.isShuttingDown()) {
    return LaunchResult.REJECTED_SHUTDOWN;            // 消费者 → 抛异常 NACK + requeue（defaultRequeueRejected=true）
  }
  RawSbom rawSbom = rawSbomRepository.findByTaskId(taskId).orElse(null);
  if (rawSbom == null || !TASK_STATUS_FAILED.equals(rawSbom.getTaskStatus())
      || rawSbom.getJobExecutionId() == null) {
    return LaunchResult.NO_FAILED_TASK;               // 陈旧/非 FAILED/executionId 缺失 → ACK 跳过
  }
  JobExecution execution = jobRepository.getJobExecution(rawSbom.getJobExecutionId());
  if (execution == null || COMPLETED.equals(execution.getStatus())
      || STARTED.equals(execution.getStatus())) {
    return LaunchResult.NO_FAILED_TASK;               // execution 异常路径 → ACK 跳过
  }
  if (rawSbomRepository.occupyFailedByTaskId(taskId) == 0) {
    return LaunchResult.NO_FAILED_TASK;               // 并发被抢（影响行数 0）→ 空跑 ACK
  }
  try {
    jobOperator.restart(execution);
  } catch (Exception e) {
    rawSbomRepository.revertRunningToStatus(taskId, TASK_STATUS_FAILED); // 补偿：回滚 RUNNING→FAILED，对账补发兜底
    logger.error("restart execution failed, taskId={}", taskId, e);
    return LaunchResult.LAUNCH_FAILED;                // 消费者 → ACK
  }
  return LaunchResult.LAUNCHED;
}
```

要点：现状 `restartSbomReadJob()`（任意捡活）同样零改动保留，供回滚态 RestartFailedReadJob 调用；MQ 重试链路使用定向的 `restartByTaskId`。

## 风险 & 缓解

| 风险                                                                                                                       | 缓解                                                                                                                                                                                                                                                                                                                                               |
| -------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 消息丢失（发送失败 / broker 崩溃 / 消费硬崩溃）                                                                            | 三态自愈：confirm 失败有界重试耗尽→ERROR 告警→对账补发；durable 队列 + deliveryMode=2 持久化消息；unacked 自动 requeue 重投                                                                                                                                                                                                                        |
| 滚动升级新旧实例共存窗口双触发                                                                                             | 旧实例仍跑 Quartz 且不发消息，新实例既发又收；Quartz 抢占 or 消息抢占由抢占互斥天然保证不重复执行                                                                                                                                                                                                                                                  |
| RUNNING 孤儿回收误杀                                                                                                       | 阈值 24h（正常解析任务无超 24h 存活）；即便误判，断点续跑损失可控（续跑计入一次重启数）                                                                                                                                                                                                                                                            |
| 消费端积压/全挂                                                                                                            | 消息滞留队列无害（补发也进同一队列不会加速）；靠 RabbitMQ management 统计级告警暴露（消费者在线=0、ready 持续积压），不新增代码                                                                                                                                                                                                                    |
| 停机窗口消息发送失败                                                                                                       | confirm 等待有界（超时记 ERROR 后继续停机）；FAILED 记录仍在库中，对账任务补发，链路最终一致                                                                                                                                                                                                                                                       |
| 同任务并发消息                                                                                                             | 抢占互斥吸收（后来者查不到 WAIT，空跑 ACK）；重复发布同一制品时 taskId 重新生成，旧消息 findByTaskId 查不到 → 陈旧消息 ACK 吸收                                                                                                                                                                                                                    |
| 同步阻塞 ACK 与 consumer_timeout 冲突（RabbitMQ 3.8.15+ 默认 30min：长解析作业消费期间被 broker 强制关 channel + requeue） | broker 侧调整：RabbitMQ 集群 consumer_timeout=5400000ms（90min，远大于实测最长解析时长），经 rabbitmq.conf / 运维基线下发——consumer_timeout 是 broker 投递确认超时，Spring 客户端 spring.rabbitmq.listener.simple.* 无对应配置键，无法在应用侧设置；列入环境侧部署动作，为上线前置条件。解析时长逼近阈值靠告警暴露，不改「抢占后阻塞 ACK」并发契约 |

## 跨仓影响

无。仅 openlibing-sbom 单仓内部改造；RabbitMQ broker（vhost 分环境 /beta /gamma /prod）与 Nacos 配置项属环境侧部署动作。上线前置条件：RabbitMQ 集群 consumer_timeout 调整为 5400000ms（rabbitmq.conf / 运维基线）——默认 30min 会在长解析作业消费期间强制关 channel 并重投触发消息。
