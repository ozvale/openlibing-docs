# 黄蓝协同安全问题修复 — 技术设计

> 关联 Issue：https://gitcode.com/openlibing/openlibing-cicd/issues/574
> 目标仓：`openlibing-cicd`；基线 `upstream/master`（`0d14df31e`）

## 1. 方案设计

### 1.1 总体思路

把黄蓝协同的"跨区 PR 同步"从「以 PR 为中心、状态写在共享表上」改造成「以任务为中心、以 MQS `msgId` 为唯一标识」。

一次触发产生一条任务记录：`trigger` 接口先发 MQS 拿到 `msgId`，再把 `msgId` 连同 PR 元数据、分支、触发人一并插入新表；黄区回调只带 `msgId`，蓝区据此精确定位并做状态迁移；插件轮询传 `msgId` 时按唯一键查、不传时按 PR 维度取最新一条，从而兼容存量插件。

这个改造同时解决三类问题：

| 问题                                  | 解决方式                                                        |
| ------------------------------------- | --------------------------------------------------------------- |
| H-0005 回调可伪造成成功               | 回调强制 `msgId` 绑定 + 状态迁移白名单；旧版无 `msgId` 分支下线 |
| M-0006 触发可打断他人流水线、放大 MQS | 去掉"打断在途任务"；`merge` 不再豁免幂等与限流                  |
| 慢 SQL（两张表无二级索引、全表扫描）  | 新表两条索引精确对应两条访问路径；旧表不再被新链路读写          |

### 1.2 关键决策

| #   | 决策                | 结论与理由                                                                                                                                                                                                                                                                                                                                  | 被否方案                                                                                                                     |
| --- | ------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| 1   | 鉴权落点            | 由 APIG 网关负责，应用层不新增验签                                                                                                                                                                                                                                                                                                          | 在 `CrossRegionServiceImpl` 加 HMAC：网关已是唯一入口，双份验签会让 APIG 报文的任何调整都要求应用同步发版                    |
| 2   | 任务标识            | `msgId`（MQS 响应返回）                                                                                                                                                                                                                                                                                                                     | 自建 UUID 或雪花：黄区已经按 `msgId` 回写，自建 ID 需要黄区改造                                                              |
| 3   | 触发顺序            | 先发 MQS，再插记录                                                                                                                                                                                                                                                                                                                          | 先插记录再补 `msg_id`：`msg_id` 需要 NOT NULL + 唯一键，先插必然出现空值窗口                                                 |
| 4   | 打断在途任务        | 去掉                                                                                                                                                                                                                                                                                                                                        | 保留并在同一 `msgId` 内打断：按 `msgId` 定位后各次运行本来就互不可见，保留只会给越权改写留口子                               |
| 5   | 旧版回调分支        | 删除                                                                                                                                                                                                                                                                                                                                        | 保留并补 `msgId` 校验：字段存在性分叉本身就是绕过点，两条路径维护成本翻倍                                                    |
| 6   | 幂等实现            | 查新表（`idx_pr`）取该 PR 最新一条，比对 `(trigger_event, commit_id)` + 非终态 + 在窗口内，命中直接返回旧 `msgId`；本次与最新记录的 `commitId` 均为空时不判重（无法证明同一提交，重复下发由限流兜底）                                                                                                                                       | 纯 Redis 键：Redis 故障会丢幂等，而幂等去重属于"可降级"语义，落库判断更可靠                                                  |
| 6.1 | merge 与幂等的关系  | merge 记录建库即终态，不会命中**前置幂等判断**；同 PR 在 60 秒内重复 merge 被限流时，走限流分支的优雅收敛：最新任务同 event / commitId 且在幂等窗口内（`commitId` 双空时仅最新非终态或本次 `trigger_event=merge` 允许复用）→ 复用原 `msgId` 返回 `SEND_OK`，不新增记录；不满足才返回限流错误。幂等窗口外再次 merge 会新建记录（标记类事件） | 为 merge 单独复用窗口内的 cancel 记录：与旧行为不一致，且 merge 是标记类事件、重复下发无副作用                               |
| 7   | 限流键              | `platform:org:repo:pr:event:commitId`，60 秒固定窗口                                                                                                                                                                                                                                                                                        | 沿用 `org:repo:pr`：会把"同一 PR 的新 commit 在 60 秒内到达"误杀，与决策 9 冲突                                              |
| 8   | 切换期兼容          | **不做回退**：新表查不到 `msgId` 即拒绝。旧链路的状态推进靠 PR 标签事件，不经过本接口                                                                                                                                                                                                                                                       | 回退旧表：旧记录 `msg_id` 恒为 NULL，回退等于保留一条无绑定校验的伪造通道                                                    |
| 9   | 新 commit 的 update | 视为新任务正常下发                                                                                                                                                                                                                                                                                                                          | 按 PR 做窗口去重：会造成 10 分钟内新提交被吞                                                                                 |
| 10  | 代码归置            | 全部改动留在 `CrossRegionServiceImpl` + 新增 Mapper，不拆新 Service                                                                                                                                                                                                                                                                         | 拆 `CrossRegionPrSyncTaskService`：现有 `DataResult`/事务边界都在 `CrossRegionServiceImpl`，拆类要先抽公共上下文，属额外重构 |
| 11  | 看板与耗时统计      | 保留旧看板（读旧表），不展示 v2 链路（`/cross-region/pr-sync/trigger`）产生的记录；后续如需覆盖新链路需另立需求让看板切读新表                                                                                                                                                                                                               | 本次改看板会扩大范围；旧表/新表双读或迁移需单独设计                                                                          |

### 1.3 已确认的外部约束

| #   | 事项                                    | 确认结论                                              | 对设计的约束                                                                                                         |
| --- | --------------------------------------- | ----------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| 1   | 黄区回调失败是否重试                    | **会重试若干次**                                      | 回调对"重复到达/非法迁移"必须返回成功 + 当前记录，否则黄区重试不终止；重试同时天然覆盖"消息已发、记录未插"的亚秒窗口 |
| 2   | 黄区对 merge 事件是否回调               | **不回调**                                            | merge 触发不能依赖回调，必须在插入时直接落终态，否则会长期停在非终态、只能等保留期清理回收                           |
| 3   | `code-cooperate-url` 对新流程是否还在用 | **不再使用**；`mr_url` 由 `updatePipelineStatus` 回写 | 新表 `mr_url` 只从回调 `mrLink` 取；`code-cooperate-url` 及其写旧表的逻辑本次不动                                    |
| 4   | 网关能否只授权黄区调回调                | **可以**                                              | 残余风险（插件持 `msgId` 自证）关闭，应用层无需额外来源校验                                                          |

### 1.4 与旧链路的边界

- 旧表 `yellow_region_pipeline`、`gitee_pr_info` **不新增列、不新增索引、不回填**；本方案的新链路完全不读写旧表，旧表只由旧链路（webhook 入口 + 标签事件）自行维护。
- PR 看板 `/project/{projectId}/pr` 下三个接口继续读旧表，本次不动。**代价是看板与耗时统计不再展示 v2 链路（`/cross-region/pr-sync/trigger`）产生的记录** —— 这是决策 11「保留看板、不展示新方案记录」的既定结果，不是遗漏；若后续要看板覆盖新链路，需要另立需求让看板切读新表。
- **`pipelineInfo` 的切换窗口**：上线前已触发、仍只存在于旧表的在途任务，在新网关之后查 `pipelineInfo` 会返回 `successData(null)`（该接口只查新表，旧链路有自己的查询口）。发布说明需写明该窗口，避免被误判为故障。
- **旧 webhook 入口仍在写旧表**：`ApigWebhookController` 的 `/apig/v1/{gitee,gitcode}/pipeline/cross-region` 等端点经 `handleGiteeHooks` / `handleGitCodeHooks` 会直接 `insert`/`update` `yellow_region_pipeline`，并为 `compile` 事件打断上一条非终态记录。这条链路**本次完全不改**，因此切换期两张表并存：新链路只写新表，旧 webhook 链路只写旧表。
- 两条链路的**状态查询口是分开的**：旧 webhook 链路走 `PrMachineInterfaceController#getPipelineInfo`（`/pr/machine-interface/cross-region/info`，读旧表）；v2 插件链路走 `/cross-region/pipelineInfo`（读新表）。因此 `/cross-region/pipelineInfo` **不需要兼容旧表**，两条链路互不影响。
- 旧链路的状态推进靠 **PR 标签事件**（`saveData` / `saveGitCodeData` 读协同标签写旧表），**不经过** `/cross-region/pipeline-status`；因此回调侧不需要、也不保留任何旧表回退。
- 旧 webhook 链路发送 MQS 后不回写 `msg_id`，旧记录 `msg_id` 恒为 NULL；这也是回调侧只按 `msg_id` 查新表、查不到即拒绝的原因。

## 2. 实现逻辑设计

### 2.1 触发 `POST /cross-region/pr-sync/trigger`

```
① 必填校验（orgName/repoName/prNumber/prId）
② platform 归一化（空→gitcode；仅 gitcode/gitee/github）
③ triggerEvent 归一化（空→comment；白名单 open/reopen/update/merge/comment）
④ 幂等判断：查新表按 idx_pr 取该 PR 最新一条
   ├ 命中（同 event + 同 commit + 非终态 + 在 idempotent 窗口内；双方 commitId 均为空时不判重）→ 直接返回其 msgId，SEND_OK
   └ 未命中 → ⑤
⑤ 限流：Redis SET NX EX，键含 platform/org/repo/pr/event/commitId，窗口 60s，merge 同样适用
   ├ 放行 → ⑥
   └ 被限流 → 优雅收敛：最新任务存在、event 与 commitId 均与本次相同、在 idempotent 窗口内，且（commitId 非空，或最新任务非终态，或本次 triggerEvent=merge）→ 复用最新任务 msgId，返回 SEND_OK（不新增记录）
        └ 不满足则返回 "trigger too frequently ..."
⑥ 发 MQS（复用 sendPrSyncMessage + sendMqsMessage），取响应 msgId
   └ 失败 → 不产生任何记录，返回失败
⑦ 插入新表（按事件分两条路径）
   ├ trigger_event = merge → status=cancel、start_time=now、end_time=now、
   │                          fail_reason='merge 事件不产生门禁结论'（不等待回调）
   └ 其他事件            → status=start、start_time=now
   └ 插入失败 → 重试一次；仍失败 → 释放限流、返回失败并打告警日志
⑧ 返回 msgId + SEND_OK
```

merge 记录同样要写 `start_time`：DDL 中该列 `NOT NULL`，只写 `end_time` 会插入失败。

merge 事件仍照常下发 MQS（黄区侧行为不因本次改造改变），但蓝区记录在插入时就落 `cancel` 终态：因为黄区对 merge 不回调，等回调只会让记录长期停在 `start`，直到被保留期清理回收；这与旧链路"merge 记录无人收尾"的问题同源。记录写 `cancel` 而不是 `success`，避免 PR 门禁把"已合入"误读成"构建通过"。

与现状的差异：不再 `upsertTriggerPrInfo`（新表自带 org/repo/分支）、不再 `interruptNonTerminalPipeline`、不再往 `yellow_region_pipeline` 插行、`merge` 不再跳过④⑤，且 merge 记录不再等待回调。

### 2.2 回调 `PUT /cross-region/pipeline-status`

```
① 解析 JSON → YellowPipelineCallbackDTO（Gson）
② dto.msgId 为空 → 拒绝（审计日志：来源、原因），不写任何表
③ 按 msg_id 查新表
   ├ 命中 → ④
   └ 未命中 → 直接拒绝（只认新表）
④ 计算目标状态：computeCompositeStatus(buildProjectStatus, mrStatus)
   ├ 任一状态字段缺失 → 拒绝（buildProjectStatus / mrStatus is required）
   └ 返回 null（两侧都在但取值无法映射）→ 不推进状态，补写 mrLink / extension 元数据后返回成功（记录保持原状态）
⑤ 迁移白名单条件更新（目标状态无合法前驱 → 同样只补元数据并返回成功）：
   UPDATE ... WHERE id=? AND status IN (<当前状态允许转出的前驱集合>)
   影响行数 0 → 非法迁移或重复回调，记告警日志，**返回成功 + 当前记录**
⑥ 更新 build_status / mr_status / mr_url / extension；终态时写 end_time，failure 时写 fail_reason
⑦ 直接返回内存对象（不再二次查库）
```

第⑤步"返回成功而非报错"是硬约束：黄区回调失败会重试若干次，若重复回调（含相同终态重复到达）返回失败，黄区会持续重试并放大入口流量；返回成功 + 当前记录可让重试立即收敛。唯一该报错的是"`msgId` 查不到"——说明蓝区未落库，让黄区有限次重试后放弃，并通过 ERROR 日志触发人工补偿。

补充若干实现约束：

- **状态字段缺失直接拒绝**：`buildProjectStatus` / `mrStatus` 任一为空（或两者都空）时返回失败（`xxx is required`），让黄区重试或修正报文；只有"两侧都在、但取值无法映射"才走 fail-soft。区分二者的原因：缺失属于上游报文问题，静默忽略会让任务永久停在非终态。
- **目标状态无合法前驱或取值未知时只补元数据**：`WAIT_START` 这类映射成 `start` 的回调没有合法前驱，不推进状态机，但 `mrLink` / `extension` 仍要落库（否则首轮回调就把链接丢掉）。
- **元数据写入走独立语句 + 旧值 CAS**：状态不变时用 `updateCallbackMetadata`（只写 `mr_url` / `extension`，`WHERE ... AND mr_url <=> #{oldMrUrl} AND extension <=> #{oldExtension}`），并发落空时重查最新记录重试一次，避免两次并发补丁互相覆盖。
- **状态迁移不整列覆盖**：`updateStatusIfAllowed` 的 `mr_url` / `extension` / `fail_reason` / `end_time` 全部改为动态 `<set>`（参数为 `null` 即跳过该列），未回传字段由数据库保留原值，不再依赖回调开头的快照；`affected = 0` 时若本次带了元数据，再补一次 `updateCallbackMetadata`。
- **返回体做类型转换**：接口签名固定为 `DataResult<YellowRegionPipelineEntity>`，新表实体需映射成一个视图对象返回（`id`←任务主键、`prId`←`pr_global_id`、`pipelineStatus`←按 2.3 规则、`targetMrUrl`←`mr_url` 等），保证对外契约不变。

状态机（小写，与 `PipelineStatus` 常量一致）：

| 当前                                 | 允许转到                                     | 触发者                                |
| ------------------------------------ | -------------------------------------------- | ------------------------------------- |
| `start`                              | `running` / `success` / `failure` / `cancel` | 黄区回调                              |
| `running`                            | `running` / `success` / `failure` / `cancel` | 黄区回调                              |
| 终态（`success`/`failure`/`cancel`） | 无                                           | —                                     |
| （记录创建即为 `cancel`）            | 无                                           | `trigger_event=merge`，蓝区直接落终态 |

实现上不维护"当前状态机表"，而是由目标状态反推允许的前驱集合，直接拼进 `WHERE status IN (...)`：

| 目标状态                         | 允许前驱           |
| -------------------------------- | ------------------ |
| `running`                        | `start`、`running` |
| `success` / `failure` / `cancel` | `start`、`running` |

`running → running` 自转移保留（后续 `running` 回调可继续更新 build/mr 状态）；`expire_time` 续期相关逻辑已随超时收尾方案移除。

### 2.3 查询 `POST /cross-region/pipelineInfo`

- `msgId` 非空 → `selectByMsgId`（`uk_msg_id`）。
- `msgId` 为空 → `selectLatestByPr(platform, org, repo, prNumber)`（`idx_pr`），即"不传 `msgId` 就直接取该 PR 最新一条"，`platform` 统一 `trim().toLowerCase(Locale.ROOT)`。
- **不查旧表**：旧 webhook 链路有自己的状态查询口（`/pr/machine-interface/cross-region/info`），本接口只服务 v2 插件链路，不做跨表兼容。
- 查不到时返回 `successData(null)`（保持现有契约）。
- VO 映射：`status`←`status`、`pipelineStatus`←按下方规则、`targetMrUrl`←`mr_url`、`startTime`/`endTime` 由 `DATETIME` 格式化为 `yyyy-MM-dd HH:mm:ss`、`duration` 由两时间计算、`extension` 原样透传。旧表记录的 `pipeline_status` 仍取旧字段，保持与现状一致。
- `pipelineStatus` 规则：非终态且 `mr_status` 为空 → 兜底 `WAIT_START`（与旧链路一致）；终态时只有 `mapStatus(mr_status)` 与最终 `status` 同向才透传，否则返回 `null`——避免出现 `failure` + `SUCCESS`、`cancel` + `WAIT_START` 这类自相矛盾的组合。

### 2.4 保留期清理（新增定时任务）

`cleanPrSyncTaskHandler`：

```
单次调度按批循环（每批 batch-size 行，最多 max-batches 批）：
  DELETE FROM cross_region_pr_sync_task
   WHERE start_time < now() - retention-days
   LIMIT batch-size
  重复执行直到某批返回行数 < batch-size（说明已删空）或达到批数上限；
  达到上限时打 WARN（可能仍有积压，需加调度频率或抬高 max-batches）
```

- 三个配置项：`cross-region.pr-sync.retention-days`（默认 30）、`cross-region.pr-sync.cleanup.batch-size`（默认 1000）、`cross-region.pr-sync.cleanup.max-batches`（默认 20），均为代码内 `@Value` 默认值，可通过 Nacos 覆盖，**不写入 `application.yaml`**；三者都做下界钳制（`Math.max(1, …)`），防止配 0/负数把截止时间推到未来或空转。
- **不区分状态**：按 `start_time` 统一回收，非终态记录同样超期删除。保留期（30 天）远大于黄区最长构建时长，超期记录不可能仍在途；这也替代了应用层超时兜底（不引入 `expire_time` 列与收尾任务）。
- **批循环而非单批**：只删一批时，日增量超过单批上限就会持续积压；循环可追上增长速度，批数上限则防止单次执行时间失控。
- **执行摘要写入 xxl-job 调度日志**（`XxlJobHelper.log`），admin 任务日志可直接看到 `deleted / batches / batchSize / retentionDays / cutoff / capped`，不必登机器翻应用日志。
- **不为 `start_time` 新增索引**：`id` 自增且 `start_time` 与插入顺序基本一致，聚簇索引从头扫描时最老的行就在最前面；万级表（30 天 × 日增几百）全表扫描为毫秒级。已知拐点：单表到百万级、或调度频率过高导致"每轮过期行很少"时退化为每轮一次全表扫，届时补 `idx_start_time` 即可。

## 3. 类设计

### 3.1 新增类

| 类                                | 位置                            | 职责                                                                                                                     |
| --------------------------------- | ------------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| `CrossRegionPrSyncTaskEntity`     | `business/entity/cross_region/` | 新表实体，`@TableName("cross_region_pr_sync_task")` + `@Accessors(chain = true)`；`id` 用 `@TableId(type = IdType.AUTO)` |
| `CrossRegionPrSyncTaskMapper`     | `business/mapper/`              | `@Mapper extends BaseMapper<CrossRegionPrSyncTaskEntity>`                                                                |
| `CrossRegionPrSyncTaskMapper.xml` | `resources/mapper/`             | 6 条语句（见 3.3）                                                                                                       |

### 3.2 修改类

| 类                           | 改动                                                                                                                                |
| ---------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| `CrossRegionController`      | 三个接口签名不变；`pipelineInfo` 入参校验沿用 `@Valid`                                                                              |
| `ExternalPipelineInfoReqDTO` | 新增 `msgId`（可选，无 `@NotNull`）                                                                                                 |
| `CrossRegionServiceImpl`     | 重写 `prSyncTrigger`、`updatePipelineStatus`、`getPipelineStatus`；新增私有方法（见 3.4）；删除旧分支方法（见 3.5）；新增配置项字段 |
| `XxlJobHandler`              | 新增 `@XxlJob("cleanPrSyncTaskHandler")` 一个方法                                                                                   |
| `db.changelog.xml`           | 追加 4 个 changeset（建表 / 唯一键 / 索引 / 引擎字符集，见 §4.3）                                                                   |

### 3.3 Mapper 方法约定

```java
CrossRegionPrSyncTaskEntity selectByMsgId(@Param("msgId") String msgId);

CrossRegionPrSyncTaskEntity selectLatestByPr(@Param("platform") String platform,
                                             @Param("orgName") String orgName,
                                             @Param("repoName") String repoName,
                                             @Param("prNumber") Integer prNumber);

int insertTask(@Param("entity") CrossRegionPrSyncTaskEntity entity);

int updateStatusIfAllowed(@Param("entity") CrossRegionPrSyncTaskEntity entity,
                          @Param("allowedStatuses") List<String> allowedStatuses);

int updateCallbackMetadata(@Param("id") Integer id,
                           @Param("mrUrl") String mrUrl,
                           @Param("extension") String extension,
                           @Param("oldMrUrl") String oldMrUrl,
                           @Param("oldExtension") String oldExtension);

int deleteExpiredTasks(@Param("before") LocalDateTime before, @Param("limit") int limit);
```

`updateStatusIfAllowed` 的 SQL 形态（`mr_url` / `extension` / `fail_reason` / `end_time` 未回传时不写，保留库内原值）：

```xml
<update id="updateStatusIfAllowed">
  update cross_region_pr_sync_task
  <set>
    status = #{entity.status},
    build_status = #{entity.buildStatus},
    mr_status = #{entity.mrStatus},
    <if test="entity.mrUrl != null">mr_url = #{entity.mrUrl},</if>
    <if test="entity.extension != null">extension = #{entity.extension},</if>
    <if test="entity.failReason != null">fail_reason = #{entity.failReason},</if>
    <if test="entity.endTime != null">end_time = #{entity.endTime},</if>
  </set>
  where id = #{entity.id}
    and status in
    <foreach collection="allowedStatuses" item="allowedStatus" open="(" separator="," close=")">#{allowedStatus}</foreach>
</update>
```

`updateCallbackMetadata` 只写回调附带的元数据（`mr_url` / `extension`），并以旧值做 CAS（`<=>` 处理 NULL），并发落空时由调用方重查重试：

```xml
<update id="updateCallbackMetadata">
  update cross_region_pr_sync_task
  set mr_url    = #{mrUrl},
      extension = #{extension}
  where id = #{id}
    and mr_url &lt;=&gt; #{oldMrUrl}
    and extension &lt;=&gt; #{oldExtension}
</update>
```

### 3.4 `CrossRegionServiceImpl` 新增私有方法

| 方法                                                                                            | 作用                                           |
| ----------------------------------------------------------------------------------------------- | ---------------------------------------------- |
| `String normalizePlatform(String)`                                                              | 触发与查询共用的大小写归一化                   |
| `CrossRegionPrSyncTaskEntity buildTaskEntity(...)`                                              | 由 DTO + msgId + 时间组装插入对象              |
| `boolean isDuplicateTrigger(CrossRegionPrSyncTaskEntity latest, String event, String commitId)` | 幂等命中判定                                   |
| `String acquireRateLimit(PrSyncTriggerReqDTO dto, String event)`                                | 生成限流键并 `SET NX EX`；返回键以便失败时释放 |
| `void releaseRateLimit(String key)`                                                             | MQS 发送失败时释放占位                         |
| `int insertWithRetry(CrossRegionPrSyncTaskEntity entity)`                                       | 插入失败重试一次                               |
| `List<String> allowedPredecessors(String targetStatus)`                                         | 状态机白名单反推                               |
| `void auditCallback(String msgId, String from, String to, String reason)`                       | 统一审计日志出口                               |

### 3.5 删除清单（需用户确认后执行）

| 方法/分支                                      | 删除理由                                          | 影响面                                                 |
| ---------------------------------------------- | ------------------------------------------------- | ------------------------------------------------------ |
| `handleWebhookCallback`                        | 旧版回调分支，无 `msgId` 绑定，是 H-0005 的绕过点 | 仅 `updatePipelineStatus` 内调用；删除后旧格式回调被拒 |
| `isYellowServiceCallback`                      | 字段存在性分叉的判定入口                          | 同上                                                   |
| `interruptNonTerminalPipeline`                 | 决策 4 去掉"打断在途任务"                         | 仅 `prSyncTrigger` 内调用                              |
| `upsertTriggerPrInfo`                          | 新表自带 org/repo/分支，无需再补旧表 PR 元数据    | 仅 `prSyncTrigger` 内调用                              |
| `queryLatestRunningPipeline`（旧 Mapper 方法） | 全仓无调用方的死代码                              | 只删 Mapper 接口方法 + XML 语句，不动表                |

## 4. 数据模型设计

### 4.1 新表 DDL

```sql
CREATE TABLE cross_region_pr_sync_task (
  id            INT AUTO_INCREMENT PRIMARY KEY,
  msg_id        VARCHAR(64)  NOT NULL COMMENT 'MQS消息ID，发送成功后获得，回调原样带回',
  platform      VARCHAR(20)  NOT NULL COMMENT 'gitcode/gitee/github，小写',
  org_name      VARCHAR(255) NOT NULL,
  repo_name     VARCHAR(255) NOT NULL,
  pr_number     INT          NOT NULL COMMENT 'PR 编号（插件视角）',
  pr_global_id  INT          NULL     COMMENT '平台全局 PR id',
  trigger_event VARCHAR(20)  NOT NULL COMMENT 'open/reopen/update/merge/comment',
  commit_id     VARCHAR(64)  NULL,
  source_branch VARCHAR(255) NULL,
  target_branch VARCHAR(255) NULL,
  account       VARCHAR(255) NULL COMMENT '触发人',
  status        VARCHAR(20)  NOT NULL COMMENT 'start/running/success/failure/cancel',
  build_status  VARCHAR(64)  NULL COMMENT '黄区回传的工程流水线状态',
  mr_status     VARCHAR(64)  NULL COMMENT '黄区回传的 MR 门禁状态',
  mr_url        VARCHAR(255) NULL,
  fail_reason   VARCHAR(255) NULL,
  extension     JSON         NULL,
  start_time    DATETIME     NOT NULL,
  end_time      DATETIME     NULL,
  UNIQUE KEY uk_msg_id (msg_id),
  KEY idx_pr (platform, org_name, repo_name, pr_number, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='跨区PR同步任务表';
```

> 上述 DDL 为字段与索引示意，实际建表/索引以 §4.3 changeset 为准。

### 4.2 索引与访问路径

| 索引        | 命中查询                 | 说明                                                                                                       |
| ----------- | ------------------------ | ---------------------------------------------------------------------------------------------------------- |
| `uk_msg_id` | 回调定位、轮询按 `msgId` | 唯一键，等值查找                                                                                           |
| `idx_pr`    | 兼容轮询、幂等判断       | 前缀 `(platform, org_name, repo_name, pr_number)` 等值，尾部带 `id` 保证 `ORDER BY id DESC LIMIT 1` 走索引 |

两个索引各自对应一条真实查询路径，没有冗余索引。

### 4.3 Liquibase changeset

实际实现拆成 4 个 changeset，按顺序追加到 `src/main/resources/db/changelog/db.changelog.xml`：

| #   | changeset id                                      | 内容                                                                                                 | 前置条件 / 回滚                                                                       |
| --- | ------------------------------------------------- | ---------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| 1   | `20261207-create-cross-region-pr-sync-task`       | `createTable` 新建 `cross_region_pr_sync_task`（20 列，主键 `pk_cross_region_pr_sync_task`）         | `onFail="MARK_RAN"`：`not(tableExists)`；rollback `dropTable cascadeConstraints=true` |
| 2   | `20261210-add-uk-cross-region-pr-sync-task`       | `addUniqueConstraint`：`msg_id` → `uk_msg_id`                                                        | `tableExists` + `not(indexExists uk_msg_id)`；rollback `dropIndex uk_msg_id`          |
| 3   | `20261210-add-idx-cross-region-pr-sync-task`      | `createIndex` `idx_pr (platform, org_name, repo_name, pr_number, id)`                                | `tableExists` + `not(indexExists idx_pr)`；rollback `dropIndex idx_pr`                |
| 4   | `20261210-alter-cross-region-pr-sync-task-engine` | MySQL `ALTER TABLE ... CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci, ENGINE = InnoDB` | `tableExists`；rollback `<empty/>`                                                    |

拆分原因：建表 changeset 带 `not(tableExists)` 前置，表已存在（重放、灰度、手工建表或半失败）时整段会被 `MARK_RAN`；若把唯一键、索引、引擎追加在同一 changeset，将永远不会补建。实际 DDL 以本表 4 个 changeset 为准（§4.1 的完整 `CREATE TABLE` 仅为字段与索引示意）。

约束：**不改任何已执行 changeset**（history 表 `LIQUIBASE_DATABASE_CHANGELOG` 有 checksum 校验，改动会导致启动失败）。

### 4.4 与旧表的字段差异

| 语义     | 旧表                                             | 新表                                                                 |
| -------- | ------------------------------------------------ | -------------------------------------------------------------------- |
| 定位键   | `(org, repo, number)` 查 `gitee_pr_info` 再 join | `msg_id` 唯一键                                                      |
| 时间     | `VARCHAR(20)` 秒级字符串                         | `DATETIME`                                                           |
| 状态     | `status` 与 `pipeline_status` 混用、大小写混用   | `status`（蓝区小写）+ `build_status`/`mr_status`（黄区原始值分列存） |
| 扩展信息 | `extension` JSON                                 | `extension` JSON（沿用）                                             |
| 超时     | 无                                               | 无（由 pipeline 侧超时兜底）                                         |

## 5. 性能设计

### 5.1 访问路径与预期耗时

| 路径               | 旧实现（BETA 实测）                                       | 新实现                                     |
| ------------------ | --------------------------------------------------------- | ------------------------------------------ |
| 回调定位           | 按 org/repo/number 查 `gitee_pr_info` 全表 + join，3.5 ms | `uk_msg_id` 等值，亚毫秒                   |
| 轮询（带 msgId）   | 不存在该路径                                              | `uk_msg_id` 等值                           |
| 轮询（不带 msgId） | `queryLatestPipelineByPlatform` 全表，12.4 ms             | `idx_pr` 等值 + `ORDER BY id DESC LIMIT 1` |
| 幂等判断           | `queryLatestNonTerminalPipeline` 全表，9.0 ms             | `idx_pr` 等值                              |

### 5.2 容量

- 月增量按旧表实测 1000~~2000 行推算，新表一年约 1.2 万~~2.4 万行，单行宽 < 1 KB，年增 < 30 MB。
- 保留期清理把表稳定压在千行级（30 天保留、月增 1000~2000 行），因此 `idx_pr` 的扫描量不会随历史累积线性增长。

### 5.3 对慢查询的影响

- 新链路完全不再读写 `yellow_region_pipeline` / `gitee_pr_info`，这两张表上由跨区协同产生的全表扫描消失。
- 旧看板查询（`queryPipelineByCondition` 等）本次不动，慢查询风险仍存在，但不在本需求范围。

### 5.4 写放大

- 一次触发 = 1 次 Redis `SET NX`（+ 失败可能 1 次 `DEL`）+ 1 次 MQS 调用 + 1 次 insert。
- 回调 = 1 次 select + 1 次 update。
- 相比旧链路（select + update 旧表 + select PR 元数据 + insert），写次数减少。

## 6. API 接口设计

### 6.1 `POST /cross-region/pr-sync/trigger`

请求体（不变）：

```json
{
  "platform": "gitcode",
  "orgName": "openlibing",
  "repoName": "openlibing-cicd",
  "prNumber": 574,
  "prId": 11169877,
  "sourceBranch": "fix-cross-region-msgid-task",
  "targetBranch": "master",
  "account": "cuishiying",
  "triggerEvent": "update",
  "commitId": "0d14df31e..."
}
```

响应（不变）：`DataResult{code,msg,data:{msgId, sendStatus}}`。

行为变化：

- `triggerEvent=merge` 现在也受幂等与限流约束；且 merge 记录**创建即为 `cancel` 终态**，不再等待黄区回调（黄区对 merge 不回调）。
- 相同 `(event, commitId)` 在幂等窗口内重复触发返回既有 `msgId`，不新增记录、不重发 MQS。
- MQS 发送失败时不再产生 `failure` 记录（旧行为会插一条失败记录）。

### 6.2 `PUT /cross-region/pipeline-status`

请求体（收敛为结构化字段）：

```json
{
  "msgId": "MQS 返回的消息 ID",
  "prId": 11169877,
  "buildProjectStatus": "SUCCESS",
  "mrStatus": "SUCCESS",
  "mrLink": "https://.../merge_requests/1",
  "extension": { "k": "v" }
}
```

| 字段                                                                                         | 变更                                                       |
| -------------------------------------------------------------------------------------------- | ---------------------------------------------------------- |
| `msgId`                                                                                      | **必填**（原来只在旧表 `msg_id` 非空时才校验）             |
| `buildProjectStatus` / `mrStatus` / `mrLink` / `extension`                                   | 保留，参与状态计算与落库                                   |
| `blueZoneAddress` / `blueZoneBranch` / `yellowZoneAddress` / `yellowZoneBranch` / `repoType` | **不再要求**（回调只认 `msgId`，这些字段不再参与任何判断） |
| 旧版 `org_name` / `repoName` / `data.pipeline_status`                                        | **不再支持**，返回失败                                     |

重复回调（黄区重试）的处理口径：

| 情形                                    | 返回            | 说明                                           |
| --------------------------------------- | --------------- | ---------------------------------------------- |
| 同一终态重复到达                        | 成功 + 当前记录 | CAS 影响 0 行，WARN 审计，不再重试             |
| 状态回退（如 success 后又收到 running） | 成功 + 当前记录 | 同上，终态不可改写                             |
| `msgId` 查不到                          | 失败            | 让黄区有限次重试后放弃，ERROR 日志触发人工补偿 |

### 6.3 `POST /cross-region/pipelineInfo`

请求体新增可选字段：

```json
{
  "owner": "openlibing",
  "repo": "openlibing-cicd",
  "platform": "gitcode",
  "prNumber": 574,
  "msgId": "可选"
}
```

响应 `YellowPipelineStatusVO` 字段不变（`status`/`pipelineStatus`/`targetMrUrl`/`startTime`/`endTime`/`failReason`/`duration`/`extension`）。

### 6.4 兼容与发布顺序

1. 后端先上线：此时插件仍不传 `msgId`，走 `idx_pr` 兼容路径，行为与现在一致。
2. 黄区无需改动（已按 `msgId` 回写）。
3. 下一轮 action 插件改为轮询带 `msgId`，插件侧可灰度。
4. 无回退路径：上线后 `pipeline-status` 只认新表；旧链路（webhook + 标签事件）自有其状态推进，不受影响。回滚到旧代码后，新表中的记录不会被旧链路读取或推进，需人工清理或明确接受丢弃（无数据迁移）。

## 7. 安全设计

### 7.1 鉴权

- 入口鉴权由 APIG 承担（决策 1），应用层不新增验签——与现有 `/apig/**` 机机接口的 `MachineInterfaceAuthUtil` 不同，`/cross-region/**` 不接 `AuthInterceptor`（那是 `/project/**` 的登录态拦截器，套用会挡掉合法机机调用）。
- 应用层本次承担的防护是**数据绑定**：`msgId` 必填且必须与任务记录一致，未认证方即使能到达服务，也无法凭 PR 三元组伪造门禁。
- 回调侧只按 `msg_id` 查新表，查不到即拒绝，**不存在"旧记录无 msg_id 就放行"的旁路**，H-0005 的代码层闭环不依赖网关。
- 仍建议（非本次阻塞）：网关把回调接口只授权给黄区应用，作为纵深防御。

### 7.2 敏感信息

- 不新增存储敏感字段：`account` 是触发人账号名，`extension` 是黄区透传的扩展 JSON（与现状一致）。
- MQS 消息体不携带仓库令牌（沿用现状），日志不打印 MQS 请求头（`X-HW-APPKEY`）。
- `extension` 上限沿用现有 4096 字符校验，超限拒绝。

### 7.3 硬编码

- 幂等窗口 `cross-region.pr-sync.idempotent-window-minutes`（默认 10）。
- 限流窗口 `cross-region.pr-sync.rate-limit-window-seconds`（默认 60）。
- 任务保留期 `cross-region.pr-sync.retention-days`（默认 30）。
- 清理任务单批大小 `cross-region.pr-sync.cleanup.batch-size`（默认 1000）与单次批数上限 `cross-region.pr-sync.cleanup.max-batches`（默认 20）。
- 以上五项默认值**只写在代码的 `@Value` 默认值里，不写入 `application.yaml`**：配置文件对缺省值保持零侵入，避免多环境各自维护一份默认值产生漂移；需要调参时在 Nacos 的 `cicd` dataId 覆盖即可，运行时无需改代码。所有数值项均做下界钳制。

### 7.4 审计日志

统一出口 `auditCallback(msgId, from, to, reason)`，记录：`msgId`、迁移前后状态、拒绝原因。覆盖场景：

| 场景           | 级别 | 记录内容       |
| -------------- | ---- | -------------- |
| 回调缺 `msgId` | WARN | 来源、缺失字段 |

| 非法状态迁移 / 重复回调 | WARN | `msgId`、`from`、目标状态、影响行数 0 |
| 触发限流拒绝 | WARN | 限流键 |
| 触发 MQS 失败 | ERROR | org/repo/pr、异常摘要 |
| 插入重试后仍失败 | ERROR | 同上（此时消息已发出、回调会被拒，需人工关注） |

不接入 `log_operation` 通用操作日志：该通道面向 `/project/**` 用户态写操作（依赖 `X-Operation-Log` 菜单标识与网关注入身份），机机接口无用户身份，接入会污染操作日志口径。审计需求由上述结构化日志 + LTS 检索满足。

## 8. 设计自检核对表

> 依据 `.agents/experimental-skills/common/design/requirement-design-check/SKILL.md` 自检清单逐条核对。

| 检查项                                           | 结论                   | 依据 / 原因                                                                                                                              |
| ------------------------------------------------ | ---------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| 筛选项按字段类型选能力                           | 不适用                 | 本次无列表筛选需求                                                                                                                       |
| 筛选项不传即不过滤                               | 不适用                 | 同上                                                                                                                                     |
| 服务端分页 + pageSize 上限                       | 不适用                 | 三个接口都是单记录查询，无列表                                                                                                           |
| 二级页 URL 直达                                  | 不适用                 | 无页面改动                                                                                                                               |
| 跳转链接参数对齐目标页                           | 不适用                 | `targetMrUrl` 由黄区回调透传，不做拼装                                                                                                   |
| 新增接口前复用三问                               | 符合                   | 不新增 HTTP 接口，只改现有三个接口的内部实现                                                                                             |
| 数据变更批量必要性                               | 不适用                 | 无用户态批量增删改                                                                                                                       |
| 身份参数由网关注入                               | 不适用                 | 机机接口，无用户身份参数                                                                                                                 |
| 长整型 ID 字符串传递、主键策略                   | 符合                   | 新表主键 `INT AUTO_INCREMENT`，与仓库现有 `yellow_region_pipeline` 风格一致；`pr_global_id` 用 `INT` 与旧表 `pr_id INT` 对齐，未引入雪花 |
| 复合索引长度不超限                               | 符合                   | 最长索引键 `idx_pr` = 20+255+255+4+4 ≈ 538 字符 × 4 字节 utf8mb4 ≈ 2152 字节 < 3072                                                      |
| 每个索引都命中真实查询                           | 符合                   | `uk_msg_id`→回调/轮询、`idx_pr`→兼容轮询/幂等，见 §4.2                                                                                   |
| 新字段默认值与存量值分别设计                     | 符合                   | 新表无存量数据；旧表不做迁移，新链路也不读写旧表                                                                                         |
| 固定顺序输出有稳定排序                           | 符合                   | `selectLatestByPr` 显式 `ORDER BY id DESC LIMIT 1`                                                                                       |
| 展示与筛选口径一致                               | 不适用                 | 无列表/展示口径                                                                                                                          |
| 新增枚举值的发布顺序                             | 符合                   | `trigger_event` 取值不变；`status` 取值不变；无新增对外枚举                                                                              |
| 文档能力与钉住版本一致                           | 不适用                 | 本设计不涉及对外使用文档；action 插件文档下一轮同步                                                                                      |
| 资源标识入参的授权锚点                           | 符合                   | 改为 `msgId` 绑定后，越权改写不再依赖 org/repo 归属判断；入口授权由 APIG 承担                                                            |
| 写操作接口默认接操作日志                         | 不适用（已写明理由）   | 机机接口无用户身份与菜单标识，接入 `log_operation` 会污染口径；改由结构化审计日志满足，见 §7.4                                           |
| 敏感数据全链路方案                               | 符合                   | 未新增敏感字段；日志不打印 MQS 凭据；`extension` 长度受限                                                                                |
| 外部回调验签防重放、入口与消费端幂等、失败可重放 | 符合                   | 验签由 APIG 承担；消费端幂等靠 `msg_id` 唯一键 + 状态白名单 CAS；`msgId` 单次使用（终态后不再接受改写）                                  |
| 容量上限与超限行为                               | 符合                   | `extension` ≤ 4096 字符；清理任务单批 1000 行；均明确拒绝/分批行为                                                                       |
| 内部/机机接口应用层验签、来源白名单              | 部分符合（已记录风险） | 决策 1 明确由 APIG 承担，应用层不加验签；残余风险与网关授权项记录在 §1.3 待定项 4                                                        |
| Feign 内部路径前缀核对                           | 不适用                 | 本次未新增或修改 Feign 接口                                                                                                              |
| 状态字段自愈路径                                 | 不适用（已明确取舍）   | 不引入应用层超时兜底：pipeline 侧已有超时配置；非终态记录与其他记录一样按 `start_time` 由保留期清理无状态回收                            |
| 对外契约变更向后兼容                             | 符合                   | 触发接口请求/响应不变；回调**收紧**（旧格式拒绝）需与黄区确认上线顺序；查询接口仅新增可选字段。发布顺序见 §6.4                           |
