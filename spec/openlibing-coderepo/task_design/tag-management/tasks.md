# 代码仓 Tag 管理能力 — 后端实现任务

> FE 需求名称：【openLiBing-coderepo】代码仓管理新增 Tag 管理能力
> 实现范围：`openlibing-coderepo` 补全完整同步 Tag 阶段；配套前端适配在 `openlibing-repos-web` 独立任务清单维护。

## 进度：0/16 complete

## Task 1：数据模型与 Liquibase

- [ ] 新增 `repo_tag` 表 changeSet 和 rollback：雪花主键、`repo_id + tag_name` 唯一约束、Tag 创建时间分页索引；平台元数据使用 `platform_*`，本地仅保留 `create_time/update_time`，不增加逐行 `sync_time/create_by/update_by`，字段长度与空值口径遵循 `design.md`。
- [ ] 将新 changeSet 纳入 `src/main/resources/db/changelog/db.changelog.xml`。
- [ ] 增加 Liquibase 迁移测试，验证重复执行安全、唯一约束和 rollback。

## Task 2：Tag 领域对象

- [ ] 新增 `RepoTagInfoEntity`、`RepoTagDTO/VO`、`QueryProjectTagDTO`、`TagSyncResultDTO`。
- [ ] ID 出入参使用字符串；`platformCreateTime` 序列化为带时区偏移的 ISO-8601（存储为 UTC）；分页参数 `pageNum >= 1`、`1 <= pageSize <= 100`，越界返回参数错误；排序字段仅允许 `repoName/tagName/platformCreateTime`，排序方向仅允许 `asc/desc`。
- [ ] 对 Tag 名称、Commit SHA、创建人设置长度上限并拒绝非法控制字符；Tag 说明落库为 `TEXT`，不设长度上限，仅拒绝非法控制字符，极端超过 TEXT 65535 字节上限时置 NULL 并记录告警，不丢弃整条 Tag 记录。

## Task 3：Mapper 与查询契约

- [ ] 新增 `RepoTagInfoMapper` 与 XML：批量 upsert、按仓删除差集、按唯一键幂等删除、权限范围内分页查询和 count；查询基于 `repo_tag JOIN repo_info`（平台、项目隔离、仓库名称/地址均取自 `repo_info`），`repo_tag` 不冗余这些列。
- [ ] 查询使用白名单稳定排序：代码仓按仓库展示名、`repo_id`、`id` 排序；创建时间按 `platform_create_time IS NULL`（该标志位固定 ASC，不随升/降序翻转）、`platform_create_time`、`id` 排序且空值始终置底。
- [ ] 列表与 count 复用同一条件构造，避免权限和筛选口径漂移。

## Task 4：三平台 Tag API 适配

- [ ] 定义统一 `RepoTagPlatformAdapter` 契约和标准化模型。
- [ ] 实现 GitCode、Gitee、GitHub Tag 分页拉取与详情补全；明确最终 Commit 解析和平台缺失字段回退边界。
- [ ] 覆盖分页终止、重复记录、空响应、限流、超时、5xx 和异常字段。

## Task 5：全量同步核心服务

- [ ] 新增 `RepoTagSyncService`：解析服务端令牌、完整拉取、内存去重、批量 upsert、成功后差集删除。
- [ ] 同仓并发同步使用仓库级锁 `distributed_lock:REPO_TAG_SYNC:%d`；重复触发返回正在处理中或复用任务，不并行写同一仓。新增仓库（`addRepoInfo` 的 afterCommit 与无事务两个分支、`syncRepoBranchInfo`、`importSigRepoByJob`）时异步补一次单仓 Tag 同步（`buildRepoTagSyncTask`，内部异常只写服务日志）。
- [ ] 单仓失败隔离，返回成功数、失败数和脱敏失败摘要；日志包含 traceId、repoId、平台，不记录令牌。

## Task 6：项目维度列表接口

- [ ] 新增 `POST /repo/tag/list`，由网关注入 `userId`。
- [ ] 复用现有项目/仓库权限解析，生成可访问 `repoIds`，同一范围用于列表和 count。
- [ ] 支持平台、代码仓、Tag 名称、创建人组合筛选，其中代码仓使用 `repoNameLike`、Tag 名称使用 `tagNameLike` 模糊匹配；增加分页边界（`pageNum >= 1`、`1 <= pageSize <= 100`）、代码仓/名称/创建时间排序白名单、空值置底、稳定翻页和统一无权限/不存在错误口径测试。
- [ ] 明确列表交互契约：代码仓名称、Tag 名称、Commit 均跳转托管平台对应页面；服务端基于 `repoUrl` 组装返回 `tagUrl`/`commitUrl`（URL 编码处理），前端新窗口打开。
- [ ] 新增 `POST /repo/tag/filter-meta`：白名单维度 `platform/platformCreateBy`，按需返回 `value/label/count`，单维度候选全量返回、不截断；当前维度排除自身已选值，代码仓与 Tag 名称模糊条件及其他筛选条件参与计数。
- [ ] Mapper 使用 SQL `GROUP BY` 查询平台和创建人候选项及数量，创建人排除空值，不设候选数量上限；代码仓通过 `repoNameLike` 在授权范围内模糊匹配；验证授权范围与列表一致、组合筛选计数和稳定排序；构造 >100 个不同 `platform_create_by` 的授权仓库数据，断言 filter-meta 返回候选数等于授权范围内去重创建人数、包含 count 最小的低频创建人，且 `platform_create_by` 为 NULL/空串不进入候选。

## Task 7：手动同步接口

- [ ] 新增 `POST /project-repo/sync-repo-tag`，按项目维度同步当前项目全部可访问仓库，不提供指定仓库范围参数。
- [ ] 使用独立写权限锚点，不复用 Tag 查询权限；校验所有目标仓库均在用户可操作范围内。
- [ ] 返回全成功、部分成功、全部失败三类摘要；不得回显令牌或平台原始敏感异常。
- [ ] 复用 `SyncProgressService`（Redis 临时进度）记录执行中状态与最终摘要；操作日志记录触发人、触发方式、开始/结束时间，执行结果只表达接口是否受理成功——受理后固定记成功且不写失败信息，受理前失败由 `AsyncOperationLogFailureRecorder` 补记，`begin` 移到任务侧握手成功之后，空仓直接成功返回时补一条成功操作日志，`/sync-repo-tag` 已加入 `AsyncOperationLogSkipFilter`；不新增同步状态字段或同步状态表，不让列表接口依赖操作日志查询。

## Task 8：Webhook 增量同步

- [ ] 新增 `TagPushEventHandler` 处理 GitCode/Gitee `Tag Push Hook`（独立事件类型，按 eventType 精确分发进不了现有 `PushEventHandler`）：`ref` 归一化（有 `refs/tags/` 前缀则剥离，无前缀按裸名），新建/移动查询平台详情后 upsert，删除幂等删除；判定不依赖 payload 的 `created/deleted` 标志（GitCode/Gitee 无该字段）。
- [ ] 扩展 GitHub 处理：`create/delete` 仅处理 `ref_type=tag`；`PushEventHandler` 对 GitHub `push` 事件扩展 `refs/tags/` 路由，按 `created/deleted` 标志区分新建/强制移动与删除；与分支处理逻辑隔离。
- [ ] 对同一远端仓库匹配到的全部 `repo_info` 逐条处理并按 repoId 去重；单行失败不阻断其余记录。
- [ ] 增加重投、乱序、同名强制移动、不同域名同仓坐标、多项目重复录入测试。

## Task 9：Webhook 订阅补齐

- [ ] GitCode/Gitee 新建 webhook 时启用 Tag push 事件；GitHub 维持并核对 `push/create/delete` 事件订阅（push 已有，供 `refs/tags/` 路由使用）。
- [ ] 扩展 `refreshWebhookHandler`，对存量 webhook 原地 PATCH 补齐 Tag 事件，保留原 URL、密钥和其他订阅。
- [ ] 保持 beta/local 跳过策略与现有行为一致，记录各环境运维配置要求。

## Task 10：定时全量对账

- [ ] Tag 定时对账并入同步仓库定时任务：`XxlJobHandler.syncRepoInfoHandler` → `runSyncRepoInfoJob` 在 `syncProjectsByJob(...)` 之后新增第六步 `syncProjectTagsByJob(projectIdFilter, errors, warnings)`，执行频率与同步仓库定时任务一致；errors 只收集任务级失败，仓级失败明细经 warnings 汇总进操作日志说明（任务仍记成功）；不新增独立 xxl-job handler（`RepoTagSyncHandler` 及其测试已删除，不再需要单独配置 xxl-job）。
- [ ] 按项目分组（LinkedHashMap）复用项目级 Tag 锁 `coderepo:tag:project-sync-lock:{projectId}` `tryLock(0, TimeUnit.SECONDS)`，抢不到锁则整项目跳过且不计失败；按 `tag-sync.job-batch-size`（默认 50）分批调用 `RepoTagSyncService.syncProjectTags`；剔除 `hasRepo="0"` 的已移除仓，`projectId` 任务参数同样生效，无项目归属的仓 warn 跳过；单仓失败隔离、重试幂等。
- [ ] 增加空目标、部分失败、任务重试和完整拉取失败不差集删除测试。
- [ ] Tag 对账失败仓不再按分支口径 `errors.add(...)` 计入同步仓库定时任务的 errors（2026-12-11 变更），改为 `warnings.add("项目" + projectId + describeTagFailures(summary))` 汇总进同步仓库定时任务操作日志说明（任务仍记成功），并同步 `logger.warn` 服务日志留痕，不再单独写 Tag 项目级操作日志；明细最多展开 20 条、超出折叠为「，…等N个仓」，单条原因超 500 字符截断加 `...`，仓名缺失回退 `repoId`、再兜底「未知仓库」；本期不提供持久化的最近 Tag 同步时间查询。

## Task 11：权限与菜单数据

- [ ] 在 `openlibing-framework` 的 `menu_url_info` 交付清单中登记 Tag 列表、筛选元数据、手动同步接口；查询/筛选元数据为读权限，同步为写权限。
- [ ] 核对 gateway 现有 `/openlibing-coderepo/**` 路由、CSRF 和 `userId` 注入无需代码调整。
- [ ] 验证低权限角色可查询但不能同步、高权限角色按范围同步、跨项目 repoId 被拒绝。

## Task 12：性能与容量验证

- [ ] 对列表（含代码仓名称排序的 `repo_tag JOIN repo_info` 场景）、count 与筛选元数据 SQL 执行 `EXPLAIN`，确认仓库范围和创建时间索引生效，评估大 repoIds 列表跨仓排序的 filesort 影响，以及 filter-meta 创建人 `GROUP BY` 扫描量（实测超标时评估补 `idx(repo_id, platform_create_by)` 覆盖索引）；记录 `%tagName%` 模糊搜索不能使用普通 B-Tree 的预期。
- [ ] 实测项目可访问仓库的创建人去重数与单次 `filter-meta` 响应体大小、响应耗时（典型与极端数据）；超阈值时按 `design.md` §5 降级口径处理（改为服务端关键字匹配，或保留全量并配置可观测阈值与告警），不得退回静默截断。
- [ ] 使用多仓/大量 Tag 数据验证分页稳定性、全量同步内存峰值、批量 upsert 大小和平台限流退避。
- [ ] 确认 coderepo HPA 最大 4 副本条件下，平台请求并发和任务队列不会无限放大。

## Task 13：后端测试

- [ ] 按 TDD 补齐 Mapper、Service、Controller、三平台适配、Webhook、xxl-job 测试。
- [ ] 覆盖 `proposal.md` 全部验收标准和 `design.md` 的异常矩阵。
- [ ] 验证 Tag 无变化时不更新 `update_time`；验证空列表响应不携带“平台无 Tag”或“最近同步成功”等无法由当前模型证明的状态。
- [ ] 断言创建时间排序在升序、降序两种方向下，`platform_create_time IS NULL` 的记录均置底。
- [ ] 行为变化代码增量行覆盖率实测不低于 80%。

## Task 14：本地质量闸门

- [ ] 运行受影响单元测试和全量构建。
- [ ] 对全部变更文件运行 `pre-commit run --files ...` 至全部 Passed。
- [ ] 按 Java `coding-standards` 自检，并完成多轮本地预检视至末轮零新增意见。

## Task 15：本地联调

- [ ] 对 GitCode、Gitee、GitHub 各执行以下联调用例矩阵：有说明 / 无说明及创建元数据的 Tag；Tag 新建；Tag 删除；同名 Tag 强制移动；手动全量同步；定时全量兜底。
- [ ] 核验列表、count、筛选元数据和权限范围一致；保存截图、请求响应和日志证据路径。

## Task 16：交付前覆盖度比对

- [ ] 逐条比对 `proposal.md`、`design.md`、`design-review.html`、`tasks.md`，并分别检查 `design-review.html` 的页面原型与设计串讲职责，输出「设计点｜来源文档｜是否覆盖｜实现证据｜未覆盖原因」。
- [ ] 如实现偏离方案，先更新全部受影响 SPEC 并重新串讲确认，再交用户自测。

## Task 17：完整仓库同步接入 Tag（本轮增量）

- [ ] 先补测试：完整同步在 SIG 阶段后执行 Tag；Tag 失败写入 `SyncTaskResult`；完整同步内部不校验独立 Tag 权限、不写 `SyncTaskType.TAG` 进度。
- [ ] 抽取项目级 Tag 同步协调器，复用现有项目锁与仓库级锁；独立 Tag 入口在返回成功前完成单飞占位，消除“已返回但异步线程尚未持锁”的竞态。
- [ ] 独立 Tag 先运行时，完整同步分段等待 Tag 锁（段间复核代次，被更新任务取代时立即中止并释放仓库项目锁），拿到锁后复用终态；完整同步先运行时，独立 Tag 返回正在执行且不创建第二个任务。
- [ ] 完整同步 Tag 阶段在 SIG 仓同步后重新查询项目仓库，确保本轮新增 SIG/组织仓也被覆盖。
- [ ] Tag 阶段任一仓失败使完整同步结果（`SyncTaskResult` 与仓库同步进度）失败，操作日志仍按受理成功记录；不自动重试、不新增专项失败状态或重试接口。
- [ ] 覆盖空项目、全成功、部分失败、全部失败、两个入口先后触发、锁等待中断与跨实例锁竞争测试。
