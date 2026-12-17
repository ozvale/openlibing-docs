# 黄蓝协同安全问题修复 — 实现任务

## 进度: 46/47 complete

### A. 数据层

- [x] A1：在 `db.changelog.xml` 追加 4 个 changeset：`20261207-create-cross-region-pr-sync-task` 建新表（`not tableExists` + `rollback dropTable`）；`20261210-add-uk-cross-region-pr-sync-task` 加唯一键 `uk_msg_id`；`20261210-add-idx-cross-region-pr-sync-task` 建 `idx_pr`；`20261210-alter-cross-region-pr-sync-task-engine` 补引擎与字符集；唯一键/索引/引擎拆分为独立 changeset，避免建表已存在被 `MARK_RAN` 时漏补
- [x] A2：新增 `CrossRegionPrSyncTaskEntity`（`@TableName` + `@Accessors(chain=true)` + `@TableId(AUTO)`）
- [x] A3：新增 `CrossRegionPrSyncTaskMapper` 接口与 `CrossRegionPrSyncTaskMapper.xml`（`selectByMsgId` / `selectLatestByPr` / `insertTask` / `updateStatusIfAllowed` / `updateCallbackMetadata` / `deleteExpiredTasks`）

### B. 触发链路 `POST /cross-region/pr-sync/trigger`

- [x] B1：重写 `prSyncTrigger` 执行顺序为「校验 → 幂等 → 限流 → 发 MQS → 插入 → 返回 msgId」
- [x] B2：幂等改为按 `idx_pr` 查最新一条并比对 `(trigger_event, commit_id)` + 非终态 + 窗口，命中直接返回旧 `msgId`（merge 记录创建即终态，不会命中前置幂等判断；双方 `commitId` 均为空时不判重，重复下发由限流兜底）
- [x] B3：限流键改为含 `platform/org/repo/pr/event/commitId`，`merge` 不再豁免；被限流时先尝试优雅收敛（最新任务同 event / commitId、在幂等窗口内，且 commitId 非空或最新非终态或本次事件为 merge）→ 复用其 `msgId` 返回 `SEND_OK`，否则返回 too frequently；MQS 失败释放占位
- [x] B4：`trigger_event=merge` 插入即落 `cancel` 终态（`start_time`/`end_time` 均写，`fail_reason='merge 事件不产生门禁结论'`）
- [x] B5：插入失败重试一次，仍失败返回失败并打 ERROR 告警日志
- [x] B6：删除 `interruptNonTerminalPipeline`、`upsertTriggerPrInfo` 及其调用
- [x] B7：`CrossRegionServiceImplTest` 更新触发相关用例（幂等/限流/merge 终态/MQS 失败/插入重试）

### C. 回调链路 `PUT /cross-region/pipeline-status`

- [x] C1：改为 `Gson → YellowPipelineCallbackDTO`，`msgId` 为空直接拒绝并审计
- [x] C2：按 `msg_id` 查新表命中后走「目标状态计算 → 白名单 CAS → 字段落库」，返回内存对象
- [x] C3：CAS 影响 0 行（重复回调/非法迁移）返回成功 + 当前记录，写 WARN 审计
- [x] C4：新表未命中时直接拒绝（不查旧表、不回退）
- [x] C5：删除 `handleWebhookCallback`、`isYellowServiceCallback`
- [x] C6：`CrossRegionServiceImplTest` 更新回调用例（缺 msgId 拒绝/新表未命中拒绝/重复回调收敛/非法迁移/元数据 CAS）

### D. 查询链路 `POST /cross-region/pipelineInfo`

- [x] D1：`ExternalPipelineInfoReqDTO` 增加可选 `msgId`
- [x] D2：改 `getPipelineStatus` 为「有 msgId 按唯一键查 / 无 msgId 按 `idx_pr` 取最新」，`platform` 小写归一化
- [x] D3：VO 映射改为 `pipelineStatus←mr_status`（非终态空值兜底 `WAIT_START`；终态仅当 `mapStatus(mr_status)` 与最终 `status` 同向时透传，否则返回 `null`）、`targetMrUrl←mr_url`，时间格式化与 `duration` 计算对齐现状
- [x] D4：更新查询相关单测（带/不带 msgId、查不到返回 null、platform 归一化）

### E. 保留期清理

- [x] E1：新增 `@XxlJob("cleanPrSyncTaskHandler")`，按 `cross-region.pr-sync.retention-days`（默认 30）清理过期记录
- [x] E2：`deleteExpiredTasks` 按 `start_time < 截止时间` **无状态**删除（不区分终态/非终态），批循环（`cleanup.batch-size` 默认 1000、`cleanup.max-batches` 默认 20，均可配），末批未装满即判定已清空，触顶打 WARN
- [x] E3：执行摘要写入 xxl-job 调度日志（`deleted / batches / batchSize / retentionDays / cutoff / capped`）
- [x] E4：为清理逻辑补单测（多批循环、触顶告警、末批未装满不误报、配置下界钳制）

### F. 质量闸门

- [x] F1：删除 `queryLatestRunningPipeline`（Mapper 接口 + XML 语句）
- [x] F2：增量行覆盖率实测 ≥80%（`incremental_coverage.py --ignore-absent`：94.93% = 318/335）
- [x] F3：`pre-commit` 全部通过（mvn 四个钩子等价执行：spotless / checkstyle / pmd / spotbugs 全绿）
- [x] F4：本地预检视 3 轮收敛（末轮仅 1 处续期语义 + 2 处文档同步，已修）
- [x] F5：SPEC 设计点覆盖度比对通过（design.md / design-review.html / tasks.md）
- [ ] F6：按《本地自测文档》执行并留证（需联调环境）

### G. 第 1 轮检视修复

- [x] G1：`mrLink` 格式校验（`^https?://\S+$`）与 ≤255 长度校验迁回回调主路径
- [x] G2：`extension` 必须是 JSON object，超 4096 字符拒绝
- [x] G3：回调返回体 `pipelineStatus` 空值兜底 `WAIT_START`，保持旧链路语义
- [x] G4：限流 fail-open 改返回空哨兵，避免释放时误删他实例的合法占位
- [x] G5：回调 `prId` 与任务 PR 编号不一致时打 WARN，便于排查串号
- [x] G6：审计日志对 `msgId` 做 CRLF 过滤；更新 `CrossRegionController` 过时 Javadoc

### H. 第 2 轮检视修复

- [x] H1：迁移到 `running` 时续期 `expire_time`（后随 J 项一并移除）
- [x] H2：收尾记录同步写 `mr_status='TIMEOUT'`（后随 J 项一并移除）
- [x] H3：回调 `prId` 一致性核对改为比对 PR 编号（`pr_number`），消除正常回调 100% 误报 WARN
- [x] H4：轮询返回体 `pipelineStatus` 同样兜底 `WAIT_START`
- [x] H5：另两处日志的 `msgId` 也做 CRLF 过滤；回退分支补 `prId` 必填
- [x] H6：配置默认值保留在代码 `@Value` 里，不写入 `application.yaml`；修正 `CrossRegionService` 接口 Javadoc

### I. 第 3 轮检视修复

- [x] I1：允许 `running → running` 自转移，使后续 running 回调可继续更新 build/mr 状态；超时续期已随 J 项移除，自转移保留
- [x] I2：Controller 与 docs（design / design-review）同步回退条件新增的 `prId` 判空

### J. 需求变更：去掉超时收尾

- [x] J1：删除 `expirePrSyncTaskHandler`、`expireTasks`、`PR_SYNC_TASK_EXPIRE_LIMIT` 及对应单测
- [x] J2：删除 `expire_time` 列、`idx_expire` 索引、running 续期逻辑与 `callback-timeout-minutes` 配置

### K. 需求变更：去掉旧表回调回退

- [x] K1：删除 `updatePipelineStatus` 的旧表回退分支，新表查不到即拒绝
- [x] K2：删除随之失效的 `handlePrSyncCallback`、`isMsgIdBindingValid`、`isCallbackPayloadValid`、`parseOrgRepo`、`updateMrLinkIfNeeded`、`applyCompositeStatus`、`applyExtension` 及对应单测
