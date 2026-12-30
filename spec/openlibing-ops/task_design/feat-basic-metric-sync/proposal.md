# feat-basic-metric-sync（质量策划基础指标同步任务）

## 需求背景

质量策划基础指标表 `pq_basic_metric` 已由人工录入 16 个指标定义（`project_id='basic'`）。需要一个同步任务接口，从运营总览接口 `/ops-overview/main` 取数，按项目把实际值落到各项目名下的基础指标行中，实现指标实际值与点灯状态的自动回填。

## 功能描述

- 新增同步接口：`POST /projects/product-quality/basic-metrics/sync`，入参 `{"startDate":"2026-12-01","endDate":"2026-12-01","page":1,"pageSize":100}`，`startDate`/`endDate` 缺省默认为昨天。`startDate`/`endDate` 传空字符串或纯空白字符串时，Jackson 3（Spring Boot 4 默认 HTTP 栈）按空字符串→`null` 处理，等同缺省，同样取昨天；非 ISO-8601 格式（如 `12/01/2026`）会反序列化失败返回 400。
- 内部复用 `OpsOverviewService.queryMain`，自动翻页取回时间范围内全部项目。
- 对每个项目 × 16 个 `basic` 指标定义，按 `metric_code` 匹配：
  - 复制指标定义字段（metric_name/evaluation_item/metric_definition/metric_algorithm/unit 等）；
  - 回填 `actual_value`（按指标类型格式化）；
  - 按 16 条点灯规则计算 `status`；
  - `prDurationP90` 特殊处理：目标值取接口 `targetMinutes`（null 默认 60），并重写 `light_algorithm` 为 `<= Nmin 绿灯；> Nmin & <= Nmin * 1.2 黄灯；> Nmin * 1.2 红灯`。
- 写入策略：`INSERT INTO ... ON DUPLICATE KEY UPDATE`，只更新 `project_name/target_value/light_algorithm/actual_value/status`，不 DELETE、不覆盖指标定义字段（避免覆盖人工编辑、上游缺失不误删本地数据）。

## 验收标准

- [ ] 同步接口可按默认昨天取数并覆盖全部项目（自动翻页）
- [ ] 每个项目插入/更新 16 行，`metric_code` 与 `basic` 定义一一对应
- [ ] 16 条点灯规则按需求表格实现（含 prDurationP90 动态阈值）
- [ ] 重复执行同步不产生重复行、不删除本地数据
- [ ] 单元测试覆盖点灯规则与实际值格式化
- [ ] 构建、单测、门禁（spotless/checkstyle/spotbugs/pmd）通过

## 影响范围

- 业务仓 `openlibing-ops`：新增 1 个 Controller + 1 个 Req + 1 个实体 + 1 个 Mapper + 1 个 Mapper XML + 1 个 Service + 单测，不改现有文件行为。
- 数据表：`openlibing_quality.pq_basic_metric`（已存在，无 schema 变更）。
  - > 2026-12-10 增量：`V20261203__quality_basic.sql` 为该表追加 `update_by`/`update_time` 两列（均 `DEFAULT NULL`）；同步逻辑已适配——实体与 `batchInsertOrUpdate` 写入两字段，冲突更新时刷新最后更新人与更新时间。

## 2026-12-17 增量：工程安全运营看板指标同步

需求扩展：`pq_basic_metric` 由人工录入 12 个安全指标定义（`project_id='basic'`：LICENSE/COPYRIGHT/BRANCH_PROTECTION/CODE_REVIEW/BINARY_ARTIFACTS/WEBHOOKS/TOKEN_PERM/DANGEROUS_WF/CI_TESTS/PACKAGING/SECURITY_POLICY/VULNS，评估项覆盖安全合规/代码合入/安全测试/完整性保护/漏洞管理，目标值多为 10 分、分支保护 8 分，点灯算法"小于目标值红灯"），同步接口需一并回填其项目维度实际值与点灯状态。

- 取数规则：① 经 `/common/detail`（category=security-community-summary，includeMetrics=true，startDate 动态入参缺省当天，与效率看板缺省昨天的逻辑不同）分页取全部社区 ID；② 逐社区经 `/common/detail`（category=security-project-list，communityId/startDate 动态入参）分页取项目数据，按 `metrics[].metricCode` 匹配安全指标定义。
- 值与状态回填：`actual_value` 直接取接口 `score`（NA/暂缓/未扫描为空不回填）；`status` 直接映射接口 `light`（1 绿灯/2 黄灯/3 红灯/其他含 null 灰灯），**不重算**。
- 重构：`sync()` 拆分为编排 + `fetchEfficiencyRows()`（工程效率，原 `/ops-overview/main` 逻辑）+ `fetchSecurityRows()`（安全看板），定义字段复制抽为 `copyDefinitionFields()`。
- 人工恢复状态（recalculateStatus）支持安全指标：`>= 目标值 → 绿灯`、`< 目标值 → 红灯`、实际值缺失/无法解析 → 灰灯、目标值缺失 → 不点灯。
- 落库单批上限 `BATCH_SIZE` 500 → 2000。
- 影响范围增补：新增 `infrastructure/client/ops/CommonDetailFeignClient` 与安全同步单测；`ProductQualityBasicMetricSyncLogTest` 构造器补 mock；无 schema 变更。

## 2026-12-17 检视修复增量

代码评审两条意见落地，无新增需求，上文取数规则中 `includeMetrics=true` 与指标分流描述以此为准：

- 指标定义分流由"非效率即安全"反向兜底改为 `EFFICIENCY_METRIC_CODES` / `SECURITY_METRIC_CODES` 双集合显式判定；两集合之外的编码（录入拼错、新增编码未登记）记 warn 日志并跳过，避免被静默归入安全桶后产生 0 行数据且无日志的漏同步。
- 远程取数移出事务：`sync()` 去除 `@Transactional`，取数完成后由 `writeRows()` 经 `TransactionTemplate` 开启短事务分批落库，避免事务持有时长随社区规模线性增长空闲占用数据库连接；社区汇总查询 `includeMetrics` 关闭，仅返回社区 ID。
- 验收：相关测试 47 用例通过，spotless/checkstyle/spotbugs/pmd 全部通过；无 schema 变更、无接口契约变化。

## 2026-12-18 增量：安全看板 startDate 缺省值调整

工程安全运营看板取数（`fetchSecurityRows` 及其内部社区汇总/项目清单查询）的 `startDate` 缺省值由"前一天"调整为"当天"：入参为空（含空字符串 coercion 为 null）时，安全通道取 `LocalDate.now()`，工程效率看板仍保持缺省取昨天的逻辑不变。入参显式传入 `startDate` 时两条通道均使用入参值。

## 2026-12-24 增量：前端手动同步入口与同步人区分

- **手动同步入口**：新增前端接口 `POST /projects/product-quality/metric-plans/sync-actual-values?milestoneId={id}`（`ProductQualityMetricPlanController`），校验里程碑所属项目写权限后复用本同步逻辑，无请求体，统计区间按服务端缺省执行。
- **同步人参数化**：`sync()` 拆分为定时入口 `sync(req)`（同步日志 `sync_by` 记录 `SYSTEM`）与带操作人重载 `sync(req, operator)`（手动同步记录当前登录用户，解析自 token，查不到回退用户 ID），`SYNC_ITEM_CODE` 改为包级可见供同步中检查复用。
- **同步中限制**：手动同步触发前查询 `pq_sync_log` 中 `BASIC_METRIC` 最近一次日志，状态为同步中（`sync_status=0`）时拒绝执行并返回 `40001`（`质量策划基础指标同步正在执行中，请等待同步完成后再试`），避免并发同步互相覆盖；定时入口不受此限制。
- 影响范围增补：`ProductQualityMetricPlanService` 新增 `syncActualValues`（注入 `ProductQualityBasicMetricSyncService`），`ProductQualitySyncTimeService` 行为不变（`/sync-times/last` 的 `syncBy` 字段将随手动同步记录登录用户）。无 schema 变更。

## 2026-12-24 增量：基础指标同步完成后联动刷新度量指标

需求扩展：基础指标同步落库 `pq_basic_metric` 之后，需要联动对所有未结束里程碑下的度量指标执行同步，等同于提前触发手动同步度量指标（`/projects/product-quality/metric-plans/sync`），用户无需手动点击同步即可在上班时看到最新数据。

- **联动时机**：`sync()` 在 `writeRows` 落库并回填 `BASIC_METRIC` 同步日志完成状态之后调用 `cascadeSyncMetricPlans(operator)`；**仅定时任务入口（`sync(req)`，同步人 `SYSTEM`）触发联动**，前端手动同步度量指标实际值入口（`sync(req, operator)`，同步人为当前登录用户）不触发联动，避免全量里程碑同步。
- **联动实现**：`ProductQualityMetricPlanService` 新增 `syncAllMilestonesAfterBasicSync(operator)`——经 `PqMilestoneMapper.selectUnfinishedList()` 查询全部未实际结束里程碑（`actual_time` 为空或空字符串，按 ID 升序），逐个里程碑按项目从基础指标表刷新非自定义指标，并按手动同步相同模式写入度量指标策划同步日志（`item_code=metric_plan`，模块名"度量指标策划"，成功回填完成状态、失败回填失败状态）；每个里程碑使用 `TransactionTemplate` 独立事务；里程碑已实际结束（实际结束时间非空）时跳过；单个里程碑失败（含项目 ID 非法）只记录失败日志并继续其余里程碑，不影响整体级联。
- **循环依赖处理**：`ProductQualityMetricPlanService` 构造器依赖 `ProductQualityBasicMetricSyncService`（手动同步实际值入口），反向联动通过 `ObjectProvider<ProductQualityMetricPlanService>` 延迟注入解除循环依赖。
- **失败隔离**：级联同步任何异常仅记录 warn 日志，不影响基础指标同步的返回值与日志状态。
- 影响范围增补：`PqMilestoneMapper`/`PqMilestoneMapper.xml` 新增 `selectUnfinishedList`，`ProductQualityMilestoneDomainService` 新增 `listUnfinishedMilestones`；无 schema 变更、无接口契约变化（对外接口行为不变，仅服务端内部联动）。
