# 度量指标策划接口文档（前端联调）

> 适用范围：`ProductQualityMetricPlanController` 的新增、分页、详情、修改、单条删除和批量删除接口。
>
> 本文以当前代码和 `V20261104__product_quality_planning.sql` 为依据，示例数据仅用于说明结构。

## 1. 接口清单

统一基础路径：`/projects/product-quality/metric-plans`

| 功能           | 请求方式 | 相对路径              | 成功时 `data` 类型           |
| -------------- | -------- | --------------------- | ---------------------------- |
| 新增           | POST     | `/add`                | `MetricPlanResp`             |
| 分页查询       | GET      | `/getPage`            | `PageResult<MetricPlanResp>` |
| 单条详情       | GET      | `/detail`             | `MetricPlanResp`             |
| 修改           | POST     | `/update`             | `MetricPlanResp`             |
| 手动同步       | POST     | `/sync`               | `Integer`                    |
| 同步实际值     | POST     | `/sync-actual-values` | `Integer`                    |
| 裁剪           | POST     | `/trim`               | `MetricPlanResp`             |
| 恢复           | POST     | `/restore`            | `MetricPlanResp`             |
| 恢复状态默认值 | POST     | `/restore-status`     | `MetricPlanResp`             |
| 已裁剪列表     | GET      | `/trimmed`            | `List<MetricPlanResp>`       |
| 单条逻辑删除   | POST     | `/delete`             | `null`                       |
| 批量逻辑删除   | POST     | `/batch-delete`       | `null`                       |

## 2. 通用约定

### 2.1 身份认证与权限

所有接口均要求请求携带有效的 `token` Cookie，服务端从 JWT 中读取用户身份，并通过产品质量策划权限白名单校验读写权限。查询接口要求读权限，新增、修改、同步、裁剪、恢复、恢复状态默认值和删除接口要求写权限。

### 2.2 公共 Query 参数

| 参数          | 位置  | 类型 | 必填 | 说明                                            |
| ------------- | ----- | ---- | ---- | ----------------------------------------------- |
| `milestoneId` | Query | Long | 是   | 里程碑 ID，对应 `pq_milestone.id`，必须为正整数 |

数据查询、修改和删除均限定在该里程碑内；记录不存在、已删除或不属于该里程碑时，返回业务失败提示。

### 2.3 统一响应结构

所有业务响应使用产品质量模块专用 `Result<T>`，与通用 `Result` 字段结构一致：

| 字段        | 类型    | 说明                                    |
| ----------- | ------- | --------------------------------------- |
| `code`      | Integer | 业务状态码，成功固定为 `200`            |
| `messageCn` | String  | 中文消息，成功为 `成功`                 |
| `messageEn` | String  | 英文消息，成功为 `success`              |
| `data`      | T/null  | 业务数据；删除成功或异常时通常为 `null` |

产品质量业务异常与参数校验失败统一返回 `code = 40001`，`messageCn` 为具体场景提示、`messageEn` 为 `params invalid`；参数校验失败时具体原因同时写入 `data`。前端可直接展示 `messageCn`：

| `code`  | `messageCn`                                            | 触发场景                                                               |
| ------- | ------------------------------------------------------ | ---------------------------------------------------------------------- |
| `40001` | `度量指标策划数据不存在或已被删除`                     | 查询、修改或删除时记录不存在或已被逻辑删除                             |
| `40001` | `新增度量指标策划数据失败`                             | 新增数据落库失败                                                       |
| `40001` | `修改度量指标策划数据失败，记录不存在或已被删除`       | 修改时记录不存在或已被逻辑删除                                         |
| `40001` | `恢复度量指标状态默认值失败，记录不存在或已被删除`     | 恢复状态默认值时记录不存在或已被逻辑删除（并发下状态已被其他请求恢复） |
| `40001` | `删除度量指标策划数据失败，记录不存在或已被删除`       | 删除时记录不存在或已被逻辑删除                                         |
| `40001` | `批量删除失败，部分度量指标策划数据不存在或已被删除`   | 批量删除时存在无效 ID                                                  |
| `40001` | `记录度量指标策划数据操作日志失败`                     | 修改或删除操作日志落库失败                                             |
| `40001` | `质量策划基础指标同步正在执行中，请等待同步完成后再试` | 同步实际值时，基础指标模块（`BASIC_METRIC`）最近一次同步日志仍为同步中 |
| `40001` | `项目 ID 格式不正确，必须为数字`                       | 里程碑关联的项目 ID 不是合法数字                                       |
| `40001` | 具体校验提示                                           | 请求参数未通过校验，`messageCn` 与 `data` 均为具体校验原因             |
| `403`   | `没有权限`                                             | token Cookie 缺失、无效，或用户无对应读写权限                          |
| `500`   | `系统异常`                                             | 未被其他处理器捕获的系统异常                                           |

### 2.4 保存请求对象 `MetricPlanSaveReq`

| 字段                 | 类型   | 必填 | 校验规则        | 说明                                                                                                                        |
| -------------------- | ------ | ---- | --------------- | --------------------------------------------------------------------------------------------------------------------------- |
| `milestoneName`      | String | 否   | 最大 255 字符   | 里程碑名称，由前端传入；修改时允许更新                                                                                      |
| `metricName`         | String | 否   | 最大 255 字符   | 指标名称                                                                                                                    |
| `evaluationItem`     | String | 否   | 最大 255 字符   | 指标评估项                                                                                                                  |
| `metricDefinition`   | String | 否   | 最大 65535 字符 | 指标定义                                                                                                                    |
| `metricAttribute`    | String | 否   | 最大 128 字符   | 指标属性                                                                                                                    |
| `metricAlgorithm`    | String | 否   | 最大 65535 字符 | 指标算法文本                                                                                                                |
| `ownerName`          | String | 否   | 最大 128 字符   | 责任人                                                                                                                      |
| `versionTargetValue` | String | 否   | 最大 255 字符   | 版本级目标值，仅存数值；若携带单位（如 `85.5%`），服务端剥离单位后入库                                                      |
| `itActualValue`      | String | 否   | 最大 255 字符   | IT实际值                                                                                                                    |
| `actualValue`        | String | 否   | 最大 255 字符   | 实际值，仅存数值；若携带单位（如 `12.5min`），服务端剥离单位后入库                                                          |
| `unit`               | String | 否   | 最大 32 字符    | 单位，目标值与实际值仅存数值，单位单独存储                                                                                  |
| `status`             | String | 否   | 最大 64 字符    | 状态                                                                                                                        |
| `statusModifyReason` | String | 条件 | 不限长度        | 状态修改原因：请求状态与原状态不同（人工修改状态）时**必填**，否则返回 `40001` 参数校验失败；状态未变化时携带无效，保留原值 |

### 2.5 响应对象 `MetricPlanResp`

| 字段                 | 类型        | 说明                                                |
| -------------------- | ----------- | --------------------------------------------------- |
| `id`                 | Long        | 记录主键                                            |
| `projectId`          | Integer     | 项目 ID，由里程碑归属生成                           |
| `milestoneId`        | Long        | 里程碑 ID                                           |
| `milestoneName`      | String/null | 里程碑名称                                          |
| `metricCode`         | String/null | 指标编码，由基础指标映射维护                        |
| `metricName`         | String/null | 指标名称                                            |
| `lightAlgorithm`     | String/null | 默认点灯算法                                        |
| `unit`               | String/null | 单位，目标值与实际值仅存数值，单位单独存储          |
| `evaluationItem`     | String/null | 指标评估项                                          |
| `metricDefinition`   | String/null | 指标定义                                            |
| `metricAlgorithm`    | String/null | 指标算法文本                                        |
| `ownerName`          | String/null | 责任人                                              |
| `versionTargetValue` | String/null | 版本级目标值                                        |
| `actualValue`        | String/null | 实际值                                              |
| `status`             | String/null | 状态                                                |
| `statusModifyReason` | String/null | 状态修改原因：人工修改状态时记录，默认值为 `null`   |
| `manualTargetFlag`   | Integer     | 是否人工修改目标值：0-否，1-是                      |
| `manualStatusFlag`   | Integer     | 是否人工修改状态值：0-否，1-是                      |
| `customFlag`         | Integer     | 是否自定义指标：0-否，1-是                          |
| `editableFlag`       | Integer     | 是否可编辑：0-否，1-是                              |
| `trimmableFlag`      | Integer     | 是否可裁剪：0-否，1-是                              |
| `trimFlag`           | Integer     | 裁剪状态：0-未裁剪，1-裁剪                          |
| `trimReason`         | String/null | 裁剪原因（仅已裁剪列表返回）                        |
| `trimOperator`       | String/null | 裁剪操作人名称（仅已裁剪列表返回）                  |
| `trimTime`           | String/null | 裁剪操作时间（仅已裁剪列表返回）                    |
| `createBy`           | String      | 创建人名称（解析自登录用户，查不到回退用户 ID）     |
| `createTime`         | String      | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`                |
| `updateBy`           | String/null | 最后修改人名称（解析自登录用户，查不到回退用户 ID） |
| `updateTime`         | String/null | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`            |

> `customFlag`（是否自定义）标识已同步覆盖 `pq_quality_objective`、`pq_feature_plan` 等指标业务表，语义一致：同步或初始化产出的行写 `0`，人工新增写 `1`（数据库默认值兜底），修改时保留原值；该字段由服务端维护，前端不透传。

单条成功响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 1,
    "projectId": 100,
    "milestoneId": 7,
    "milestoneName": "TR1",
    "metricCode": "示例",
    "metricName": "示例",
    "lightAlgorithm": "示例",
    "unit": "示例",
    "evaluationItem": "示例",
    "metricDefinition": "示例",
    "metricAlgorithm": "示例",
    "ownerName": "示例",
    "versionTargetValue": "示例",
    "actualValue": "示例",
    "status": "示例",
    "manualTargetFlag": 0,
    "manualStatusFlag": 0,
    "customFlag": 0,
    "editableFlag": 0,
    "trimmableFlag": 1,
    "trimFlag": 0,
    "trimReason": null,
    "trimOperator": null,
    "trimTime": null,
    "createBy": "user-1",
    "createTime": "2026-11-09 10:00:00",
    "updateBy": "user-1",
    "updateTime": "2026-11-09 10:00:00"
  }
}
```

## 3. 新增

```http
POST /projects/product-quality/metric-plans/add?milestoneId=7
Content-Type: application/json
```

服务端校验里程碑存在后，从里程碑生成 `projectId` 和 `milestoneId`，`milestoneName` 取自请求体（允许前端修改），并写入创建/更新审计字段。新增记录默认为自定义指标（`custom_flag=1`）且**可编辑**（`editable_flag=1`）、不可裁剪（`trimmable_flag=0`），目标值与状态值均未被人工修改（`manual_target_flag=0`、`manual_status_flag=0`）。新增不写独立操作日志。

## 4. 分页查询

```http
GET /projects/product-quality/metric-plans/getPage?milestoneId=7&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 默认值 | 说明             |
| ---------- | ----- | ------- | ---- | ------ | ---------------- |
| `page`     | Query | Integer | 否   | `1`    | 页码，必须大于 0 |
| `pageSize` | Query | Integer | 否   | `20`   | 每页条数，1～200 |

仅查询 `deleted=0` 且 `trim_flag=0`（未被裁剪）的数据，按 `custom_flag`（是否自定义）升序（系统指标优先展示）、`evaluation_item`（指标评估项）升序、`id` 升序（并列行的稳定末级排序键）排序，由数据库分页；`id` 末级排序保证排序键并列的行返回顺序确定，翻页不重复、不漏行。里程碑内尚无指标数据时自动从基础指标表惰性初始化。

## 5. 单条详情

```http
GET /projects/product-quality/metric-plans/detail?milestoneId=7&id=1
```

目标不存在、已删除或跨里程碑时返回业务失败提示。

## 6. 修改

```http
POST /projects/product-quality/metric-plans/update?milestoneId=7&id=1
Content-Type: application/json
```

修改采用全字段保存语义，保留主键、项目/里程碑归属和创建审计字段，更新请求字段（含 `milestoneName`，写入 `milestone_name` 列）、更新人和更新时间。

字段级可编辑规则（请求中不可编辑字段的取值会被忽略，保留原值）：

- **非系统指标**（`customFlag != 0`）：所有字段可编辑；
- **系统指标**（`customFlag = 0`）按 `editableFlag` 判断：
  - `editableFlag = 1`：仅目标值、状态、责任人可编辑，其余字段禁用；
  - `editableFlag != 1`：仅状态、责任人可编辑，其余字段禁用。

其他修改规则：

- **单位单独存储**：目标值与实际值仅存数值，请求值若携带单位（如 `85.5%`、`12.5min`），服务端剥离单位后入库；系统指标的单位由基础指标同步维护，仅非系统指标可通过请求体 `unit` 字段维护；系统指标的实际值由基础指标同步维护，不允许人工修改；
- **状态重算**（系统指标 `customFlag = 0`）：实际值变化，或编辑目标值且状态未被人工修改（原 `manual_status_flag=0` 且本次请求未显式修改状态）时，按点灯算法由当前实际值与版本级目标值重新计算状态；自动重算的状态不属于人工修改，`manual_status_flag` 保留原值；
- **人工指定状态**：本次请求显式修改状态（请求状态与原状态不同）时，人工状态优先于自动重算，状态取请求值且不触发点灯重算，并标记人工修改（`manual_status_flag=1`）；其余场景状态取请求值，与原值不同时同样标记人工修改；
- **状态修改原因**（`statusModifyReason`）：人工修改状态（请求状态与原状态不同）时必填，为空时返回 `40001` 参数校验失败；填写后入库保存（自动去除首尾空白）；状态未变化时（含点灯自动重算）请求携带无效，字段保留原值；恢复状态默认值时清空该字段；
- **目标值人工修改标记**：目标值与原值不同则 `manual_target_flag=1`，否则保留原值。

业务修改与 `pq_metric_plan_log` 日志写入处于同一事务：日志保存修改前和修改后的完整 JSON 快照；任一步骤失败均回滚。

## 7. 单条逻辑删除

```http
POST /projects/product-quality/metric-plans/delete?milestoneId=7&id=1
```

将目标记录 `deleted` 置为 `1`，并在同一事务写入操作日志：保存删除前完整 JSON，`new_data=null`。成功时 `data` 为 `null`。

## 8. 批量逻辑删除

```http
POST /projects/product-quality/metric-plans/batch-delete?milestoneId=7
Content-Type: application/json
```

```json
{
  "ids": [1, 2, 3]
}
```

`ids` 非空、最多 200 个、每个 ID 为正整数，服务端按原顺序去重。任一目标不存在、已删除或不属于该里程碑时整批拒绝；删除和逐条日志写入任一步骤失败时整批回滚。每条日志均保存对应记录删除前完整 JSON，`new_data=null`。

## 9. 手动同步

```http
POST /projects/product-quality/metric-plans/sync?milestoneId=7
```

项目维度基础指标行由定时任务 `/projects/product-quality/basic-metrics/sync` 每日同步维护，手动同步的目的是补齐历史数据不全的项目数据，因此不再做 basic 定义对齐：直接读取 `pq_basic_metric` 中项目维度指标行参与同步，不查询、不回写 `project_id='basic'` 定义行；项目维度指标行缺失时保持回退 basic 定义行逻辑（basic 定义行的实际值与状态可能为空）。同步按项目从 `pq_basic_metric` 刷新非自定义指标并补齐业务表缺失的基础指标。同步更新语句对目标值（`version_target_value`）、实际值（`actual_value`）与状态（`status`）三个字段无条件更新，状态取值按人工修改标记分三种情况：未人工修改的指标直接写入基础指标行状态；人工修改过目标值（`manual_target_flag=1`）但未人工修改状态的指标，基础指标行状态与记录目标值不匹配，按点灯算法由同步后的实际值与记录目标值重算状态（与服务端编辑目标值时的重算逻辑一致），重算失败（无法判定）时回传记录原值保持不变；人工修改过状态（`manual_status_flag=1`）的指标状态回传记录原值写入保持不变。目标值与实际值始终写入基础指标值（人工修改过的目标值回传记录原值），仅存数值（来源值若携带单位，剥离后入库），单位取自基础指标 `unit` 字段单独存储。被裁剪（`trim_flag=1`）的指标同步时保持隐藏，不因同步自动恢复。成功时 `data` 为实际同步（更新 + 补齐插入）的指标条数。

> 2026-12-24 增量：基础指标同步（定时任务 `/projects/product-quality/basic-metrics/sync`）落库 `pq_basic_metric` 之后，服务端会自动对所有未实际结束的里程碑逐个执行与本接口一致的同步逻辑（含 `metric_plan` 同步日志记录），即提前触发手动同步；单个里程碑同步失败仅记录失败日志并继续其余里程碑。用户无需手动点击同步即可在基础指标定时同步完成后看到最新数据，本接口仍可手动触发作为兜底。

## 10. 同步度量指标实际值

```http
POST /projects/product-quality/metric-plans/sync-actual-values?milestoneId=7
```

前端"同步实际值"入口，复用质量策划基础指标同步逻辑（与定时任务 `/projects/product-quality/basic-metrics/sync` 一致）：校验里程碑所属项目写权限后，从运营总览主表（工程效率指标）与工程安全运营看板明细（安全指标）取数，按项目写入 `pq_basic_metric` 基础指标实际值与点灯状态。请求不带 JSON 请求体，统计区间由服务端缺省（效率看板默认昨天、安全看板默认当天），页大小默认 100。

与定时任务同步的差异：

- **同步人**：`pq_sync_log.sync_by` 记录当前登录用户名称（解析自 token，查不到回退用户 ID）；定时任务同步记录为系统身份 `SYSTEM`；
- **同步中限制**：触发前查询基础指标模块（`BASIC_METRIC`）最近一次同步日志，状态为同步中（`sync_status=0`）时拒绝执行，返回 `40001` 业务失败，`messageCn` 为 `质量策划基础指标同步正在执行中，请等待同步完成后再试`，前端可直接展示。

成功时 `data` 为写入行数（项目维度基础指标行）。

> 2026-12-24 增量：本接口触发的基础指标同步**不联动**刷新全部里程碑的度量指标（级联刷新仅由定时任务触发），仅按项目写入 `pq_basic_metric` 基础指标实际值与点灯状态，同步人记录为本次登录用户。

## 11. 裁剪

```http
POST /projects/product-quality/metric-plans/trim?milestoneId=7
Content-Type: application/json

{"id": 1, "trimReason": "灰度验证不通过"}
```

请求参数：`milestoneId` 为正整数查询参数；请求体 JSON 携带 `id`（指标数据 ID，正整数必填）与 `trimReason`（裁剪原因，必填且不超过 255 字符，空白时返回参数校验失败）。

仅可裁剪指标（`trimmableFlag=1`，如 NPU使用(占用)率）允许裁剪；其余指标返回业务失败提示。裁剪成功后将目标记录 `trim_flag` 置为 `1`，分页查询不再返回该指标；记录本身未删除，可通过恢复接口回退。同时写入已裁剪指标记录表 `pq_metric_plan_trim_record`（里程碑 ID、指标编码、指标名称、裁剪原因、操作人、操作时间）。裁剪更新、日志写入与裁剪记录写入处于同一事务。成功时 `data` 为裁剪后的 `MetricPlanResp`（`trimFlag=1`）。

## 12. 恢复

```http
POST /projects/product-quality/metric-plans/restore?milestoneId=7&id=1
```

将被裁剪（`trim_flag=1`）的指标恢复为正常状态（`trim_flag=0`），恢复后分页查询重新可见；目标不存在、已删除或未被裁剪时返回业务失败提示。恢复成功后按"里程碑 ID + 指标编码"**物理删除** `pq_metric_plan_trim_record` 中对应的裁剪记录。恢复更新、日志写入与记录删除处于同一事务。成功时 `data` 为恢复后的 `MetricPlanResp`（`trimFlag=0`）。

## 13. 恢复状态默认值

```http
POST /projects/product-quality/metric-plans/restore-status?milestoneId=7&id=1
```

人工修改过状态值（`manualStatusFlag=1`）的指标可点击"恢复"按钮，消除人工修改的状态值并恢复为默认状态：

- **工程安全运营看板指标**（`metricCode` 属于 `LICENSE`/`COPYRIGHT`/`BRANCH_PROTECTION`/`CODE_REVIEW`/`BINARY_ARTIFACTS`/`WEBHOOKS`/`TOKEN_PERM`/`DANGEROUS_WF`/`CI_TESTS`/`PACKAGING`/`SECURITY_POLICY`/`VULNS`）：状态直接取基础指标表 `pq_basic_metric` 对应行的状态（项目维度行优先，缺失回退 `project_id='basic'` 定义行），**不按点灯算法重算**；
- **其余非自定义指标**（`custom_flag=0`）：按点灯算法由当前实际值与版本级目标值重新计算默认状态（与服务端修改实际值时的重算逻辑一致）；
- **自定义指标**（`custom_flag=1`，无指标编码）：状态清空为默认值（`NULL`）。

恢复成功后 `manual_status_flag` 置回 `0`，状态修改原因（`status_modify_reason`）清空为 `null`，后续手动同步可正常刷新状态。目标记录不存在、已删除或状态未被人工修改时，不产生任何变更（状态未人工修改时接口原样返回当前数据）。恢复更新与日志写入处于同一事务。成功时 `data` 为恢复后的 `MetricPlanResp`。

## 14. 已裁剪指标查询

```http
GET /projects/product-quality/metric-plans/trimmed?milestoneId=7
```

返回里程碑内已裁剪（`trim_flag=1`）的指标列表，按 `evaluation_item`（指标评估项）升序、`id` 升序排序，不分页（裁剪指标数量有限）。已逻辑删除的指标不返回。响应联查裁剪记录表，每条数据额外携带 `trimReason`（裁剪原因）、`trimOperator`（裁剪操作人）与 `trimTime`（裁剪操作时间），供前端展示"已裁剪指标"区域并提供恢复入口。成功时 `data` 为 `MetricPlanResp` 数组。

## 15. 独立操作日志

日志表：`pq_metric_plan_log`。

| 字段             | 说明                                            |
| ---------------- | ----------------------------------------------- |
| `id`             | 日志主键                                        |
| `metric_plan_id` | 业务记录主键                                    |
| `old_data`       | 修改或删除前完整 JSON，非空                     |
| `new_data`       | 修改后完整 JSON；删除时为 `null`                |
| `update_by`      | 操作人名称（解析自登录用户，查不到回退用户 ID） |
| `update_time`    | 操作时间                                        |

新增和查询不写该日志表；修改、单条删除、批量删除、裁剪、恢复和恢复状态默认值会写入。
