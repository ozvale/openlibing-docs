# sync-task-api.md — 质量管理同步任务接口文档

> 面向前端/调度平台的同步任务接口说明。对应业务仓 commit：`28295dfe`（基础指标同步）、
> `75e3d2fe`（定时任务改造）、`38c62250`（度量指标手动同步）。

## 通用约定

- **Base Path**：接口部署于 openlibing-ops 服务。
- **响应包装**（`Result<T>`）：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {}
}
```

| code  | 含义         |
| ----- | ------------ |
| 200   | 成功         |
| 40001 | 请求参数异常 |
| 50001 | 查询异常     |

- **认证**：携带系统统一登录态（Cookie/Header token）。
- **权限**：标注"写权限"的接口要求当前用户在目标项目具有 `project_manager` 角色，无权限返回 `PermissionDeniedException` 错误响应。

---

## 1. 同步质量策划基础指标（系统级）

质量策划基础指标的定时同步入口，可由 DolphinScheduler 编排调用，也可人工触发。
按项目维度从运营总览取数，写入 `pq_basic_metric`（实际值 + 点灯状态），并记录同步日志 `pq_sync_log`。

```
POST /projects/product-quality/basic-metrics/sync
```

POST 请求体（JSON，均可选，可传空对象）：

| 参数        | 类型      | 必填 | 说明                         |
| ----------- | --------- | ---- | ---------------------------- |
| `startDate` | LocalDate | 否   | 统计开始日期，缺省默认昨天   |
| `endDate`   | LocalDate | 否   | 统计结束日期，缺省默认昨天   |
| `page`      | Integer   | 否   | 起始页码，默认 1             |
| `pageSize`  | Integer   | 否   | 每页大小，默认 100，最大 100 |

统计区间为空时默认昨天，不为空时按传入时间查询；起始页码与页大小由服务内部兜底。

### 响应

`data`：`int`，写入行数（项目数 × 16 个指标）。

```json
{ "code": 200, "messageCn": "成功", "messageEn": "success", "data": 320 }
```

**失败响应**（`code` 非 200）：

| code  | 场景                                                      | messageCn 示例                                      |
| ----- | --------------------------------------------------------- | --------------------------------------------------- |
| 40001 | 业务异常（未录入 basic 指标定义、运营总览接口调用失败等） | `未查询到 basic 指标定义，请先录入质量策划基础指标` |
| 500   | 未预期系统异常                                            | `系统异常`                                          |

### 说明

- 同步执行期间会先写入一条"同步中"日志，成功回填完成状态，失败回填失败状态（`pq_sync_log`）。
- **度量指标联动刷新**（2026-12-24 增量）：基础指标落库 `pq_basic_metric` 之后，服务端自动对所有未实际结束的里程碑逐个执行手动同步度量指标逻辑（第 3 节，`pq_sync_log` 记录 `item_code=metric_plan` 日志，同步人沿用本次同步操作人 `SYSTEM`），用户无需手动点击同步即可看到最新数据；单个里程碑联动失败仅记录失败日志并继续，不影响本接口返回值。前端手动同步入口（第 4 节）不触发该联动。
- **同步人**：本接口（定时/人工触发定时入口）的同步日志 `sync_by` 记录系统身份 `SYSTEM`；
  前端手动同步应使用第 4 节的 `/projects/product-quality/metric-plans/sync-actual-values` 接口，
  同步人记录为当前登录用户。
- PR 执行时长[P90]（prDurationP90）目标阈值取接口返回的 `targetMinutes`，缺省 60 分钟。
- **DolphinScheduler 判定**：HTTP 任务建议使用 `BODY_CONTAINS_SUCCESS` + 条件 `"code":200`，
  业务失败（40001/500）时 HTTP 状态仍为 200，仅靠状态码无法识别失败。

---

## 2. 质量评估定时同步（DolphinScheduler 专用）

原每日 02:00 `@Scheduled` 定时任务已移除，改为本接口，由 DolphinScheduler 定时编排以 HTTP 形式调用。
遍历所有有效质量评估报告，执行已注册的同步任务并统一卷积报告整体评估结论。

```
GET /schedule/quality-assessment/sync
```

无请求参数。

### 响应

`data`：`String`，同步结果汇总描述。

成功（全部报告同步成功）：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": "质量评估同步完成，成功 12 个，失败 0 个"
}
```

失败（存在失败报告，`code` 为 50001，汇总描述置于 `messageCn`）：

```json
{
  "code": 50001,
  "messageCn": "质量评估同步完成，成功 10 个，失败 2 个",
  "messageEn": "query error",
  "data": null
}
```

### 特殊行为（均视为同步成功，返回 `code=200`）

- **灰度实例跳过**：`APP_VERSION` 非空且不等于 `stable` 的实例直接返回提示，不执行同步：
  `data = "当前实例为灰度版本，跳过质量评估同步"`。
- **无有效报告**：`data = "不存在有效质量评估报告，同步跳过"`。
- **里程碑结束跳过**：报告关联里程碑已实际结束（`pq_milestone.actual_time` 非空）时，
  该报告下所有同步任务（质量目标、质量要求、交付件、度量指标、措施闭环）跳过执行（返回 0，
  不写同步日志），整体结论卷积仍执行，报告计入成功。
- 单个报告/任务失败只记录错误日志并计入失败数，不影响其他报告继续同步；
  **存在失败报告时整体返回 `code=50001`**，供 DolphinScheduler 判定同步失败。

### 说明

- **DolphinScheduler 判定**：HTTP 任务建议使用 `BODY_CONTAINS_SUCCESS` + 条件 `"code":200`，
  同步失败（50001）时 HTTP 状态仍为 200，仅靠状态码无法识别失败。

---

## 3. 手动同步度量指标策划（前端用）

前端"刷新"按钮入口。按里程碑所属项目从 `pq_basic_metric` 刷新度量指标策划（`pq_metric_plan`）：

- 仅刷新**非自定义**指标（`custom_flag = 0`）；人工新增的自定义指标整行跳过；
- 同步后**非自定义指标覆盖基础指标全集**（plans ⊇ basics）：已存在且编码匹配的行按基础指标刷新；
  基础指标存在而业务表缺失的指标按初始化逻辑补齐插入（`custom_flag = 0`）；
  被**裁剪**（`trim_flag = 1`）的指标同步时保持隐藏，需调用恢复接口回退到正常状态；
- **里程碑结束跳过**：里程碑已实际结束（`pq_milestone.actual_time` 非空）时不执行同步，
  静默返回 `data = 0`；分页查询的空数据惰性初始化同样跳过；
- 人工修改过的**目标值**（`manual_target_flag = 1`）与**状态值**（`manual_status_flag = 1`）不会被覆盖；
  **实际值始终按基础指标刷新**（`manual_status_flag` 原为 `manual_actual_flag`，
  建表脚本 V20261203 已直接按新列名定义，保护语义由"实际值+状态"调整为"仅状态值"）；
- 同时刷新指标定义字段（名称/评估项/定义/算法/点灯算法/单位/可编辑/可裁剪标志）。
- `custom_flag` 语义已扩展到 `pq_quality_objective`、`pq_feature_plan` 及质量评估各指标/评估项业务表（`qa_metric`、`qa_quality_objective`、`qa_test_execution_metric`、`qa_residual_issue_metric`、`qa_key_requirement_assessment` 及 5 张 DFX/资料评估表）：
  同步或初始化产出的行写 `0`，人工新增默认 `1`（数据库默认值兜底），更新保留原值，前端不透传该字段。
  `qa_assessment_summary` 不涉及该字段（汇总表无自定义行场景，不加此列）。

```
POST /projects/product-quality/metric-plans/sync?milestoneId={milestoneId}
```

### 请求参数（Query）

| 字段        | 类型 | 必填 | 说明      |
| ----------- | ---- | ---- | --------- |
| milestoneId | Long | 是   | 里程碑 ID |

### 权限

写权限（项目 `project_manager` 角色）。

### 响应

`data`：`int`，本次实际同步（更新 + 补齐插入）的指标条数。

```json
{ "code": 200, "messageCn": "成功", "messageEn": "success", "data": 16 }
```

### 前端配套行为变更（同轮交付）

- **GET /projects/product-quality/metric-plans/getPage**：里程碑下无指标数据时自动初始化
  （项目维度基础指标行优先，缺失回退 basic 定义行），前端首次进入无需额外调用初始化接口。
- **POST /projects/product-quality/catalogs/init**：目录初始化时同步初始化度量指标策划，行为不变、返回值仍为目录条数。
- **POST /projects/product-quality/metric-plans/update**：
  - 修改目标值后人工修改标志 `manual_target_flag` 由服务端自动置位；
    最终状态值与原值不同时 `manual_status_flag` 自动置位（无需前端传递）；
  - 非自定义指标修改实际值时，服务端自动按点灯规则重算 `status`（重算导致状态变化同样视为人工修改状态）；
  - `MetricPlanSaveReq` 已删除 `metricAttribute`、`itActualValue` 字段，前端表单请同步移除。
- **MetricPlanResp** 新增字段：`metricCode`、`lightAlgorithm`、`unit`、`manualTargetFlag`、
  `manualStatusFlag`（原 `manualActualFlag`，已更名）、`customFlag`、`editableFlag`、
  `trimmableFlag`、`trimFlag`（前端可用于控制编辑态、裁剪态与同步标识展示）。
- **恢复状态默认值**：人工修改过状态值（`manual_status_flag = 1`）的指标可调用
  `POST /projects/product-quality/metric-plans/restore-status` 消除人工修改的状态值，
  恢复为默认状态（工程安全运营看板指标直接取基础指标表状态，不重算；
  其余非自定义指标按点灯算法由实际值与目标值重算，自定义指标状态清空），
  恢复后 `manual_status_flag` 置回 `0`，后续手动同步可正常刷新状态。
- **裁剪与恢复**：NPU使用(占用)率（`npuAssignedRate`）等可裁剪指标由基础指标数据维护 `trimmable_flag = 1`；
  裁剪通过 `POST /projects/product-quality/metric-plans/trim`（仅 `trimmable_flag = 1` 允许，
  裁剪原因 `trimReason` 必填），裁剪后 `trim_flag = 1`，分页查询不再返回该指标，
  并写入裁剪记录表 `pq_metric_plan_trim_record`（裁剪原因、操作人与操作时间）；
  恢复通过 `POST /projects/product-quality/metric-plans/restore` 将 `trim_flag` 回退为 `0`，
  并物理删除对应裁剪记录；
  已裁剪指标列表通过 `GET /projects/product-quality/metric-plans/trimmed` 查询（供前端展示恢复入口）；
  其余非自定义指标（`trimmable_flag = 0` 且非自定义）后端拒绝删除；
  自定义指标删除不受裁剪标志限制。

---

## 4. 手动同步度量指标实际值（前端用）

前端"同步实际值"入口，复用第 1 节质量策划基础指标同步逻辑（取数源、写入策略与点灯回填完全一致）：

```
POST /projects/product-quality/metric-plans/sync-actual-values?milestoneId={milestoneId}
```

### 请求参数（Query）

| 字段        | 类型 | 必填 | 说明      |
| ----------- | ---- | ---- | --------- |
| milestoneId | Long | 是   | 里程碑 ID |

无 JSON 请求体，统计区间由服务端缺省（效率看板默认昨天、安全看板默认当天），页大小默认 100。

### 权限

写权限（项目 `project_manager` 角色），按里程碑所属项目校验。

### 响应

`data`：`int`，写入行数（项目维度基础指标行）。

```json
{ "code": 200, "messageCn": "成功", "messageEn": "success", "data": 320 }
```

**失败响应**：

| code  | 场景                                               | messageCn 示例                                         |
| ----- | -------------------------------------------------- | ------------------------------------------------------ |
| 40001 | 基础指标模块最近一次同步日志仍为同步中（重复触发） | `质量策划基础指标同步正在执行中，请等待同步完成后再试` |
| 403   | 无项目写权限                                       | `没有权限`                                             |

### 与定时任务同步的差异

- **同步人**：`pq_sync_log.sync_by` 记录当前登录用户名称（解析自 token，查不到回退用户 ID）；
  定时任务入口（第 1 节）记录为 `SYSTEM`；
- **同步中限制**：触发前查询 `BASIC_METRIC` 最近一次同步日志，状态为同步中时拒绝执行，
  避免并发同步互相覆盖；定时任务入口不受此限制。
