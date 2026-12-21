# 度量指标达成情况 — API 文档

## 1. 概述

度量指标达成情况数据由质量评估报告所属里程碑从质量策划表 `pq_metric_plan` 同步而来，**每个来源指标对应一条记录**。记录指标名称、目标值、单位、底线值、实际值、来源状态、评估结论与评价描述。评估结论与评价描述允许人工维护，其余字段只读。目标值与实际值仅存数值（同步时自动剥离来源值携带的单位），单位单独存储在 `unit` 字段。

- 同步：支持手动同步（前端按钮）和自动同步（DolphinScheduler 定时调用 `POST /schedule/quality-assessment/sync`），两者共用同一业务逻辑。
- 创建报告：创建质量评估报告（`POST /projects/quality-assessment/reports/add`）时自动同步本模块数据并刷新评估项灯色，前端无需再额外调用同步接口。
- 查询：分页查询与详情查询。
- 修改：仅允许修改评估结论和评价描述。
- 人工修改记录操作日志到 `qa_metric_log`；同步执行过程记录同步日志到 `qa_sync_log`，不记录逐条新旧数据日志。
- 同步与修改后刷新「度量指标达成情况」评估项灯色（评估项编码由后端固定为 `metric_target_achieved_status`，前端不传）。

## 2. 接口总览

| 功能         | 方法 | 路径                                                    |
| ------------ | ---- | ------------------------------------------------------- |
| 手动同步     | POST | `/projects/quality-assessment/metrics/sync`             |
| 分页查询     | GET  | `/projects/quality-assessment/metrics/getPage`          |
| 详情查询     | GET  | `/projects/quality-assessment/metrics/detail`           |
| 修改         | POST | `/projects/quality-assessment/metrics/update`           |
| 恢复默认点灯 | POST | `/projects/quality-assessment/metrics/reset-conclusion` |

## 3. 同步接口

### 3.1 接口定义

| 项           | 内容                                                         |
| ------------ | ------------------------------------------------------------ |
| 请求路径     | `/projects/quality-assessment/metrics/sync`                  |
| 请求方法     | `POST`                                                       |
| Content-Type | `application/x-www-form-urlencoded`（参数在 Query 或表单中） |

### 3.2 请求参数

| 参数     | 位置  | 类型   | 必填 | 说明            |
| -------- | ----- | ------ | ---- | --------------- |
| reportId | Query | string | 是   | 质量评估报告 ID |

### 3.3 响应参数

统一响应结构 `Result<Integer>`：

| 字段    | 类型   | 说明                   |
| ------- | ------ | ---------------------- |
| code    | int    | 状态码，成功为 200     |
| message | string | 提示信息               |
| data    | int    | 本次同步的来源记录数量 |

### 3.4 请求示例

```http
POST /projects/quality-assessment/metrics/sync?reportId=QA20261121000003
```

### 3.5 响应示例

```json
{
  "code": 200,
  "message": "success",
  "data": 5
}
```

### 3.6 来源字段映射

| 目标字段 `qa_metric` | 来源字段 `pq_metric_plan` | 说明                                                   |
| -------------------- | ------------------------- | ------------------------------------------------------ |
| `sourceId`           | `id`                      | 质量策划来源记录 ID                                    |
| `metricName`         | `metric_name`             | 度量指标                                               |
| `targetValue`        | `version_target_value`    | 目标值，仅存数值；来源值携带单位时同步前剥离           |
| `unit`               | `unit`                    | 单位，目标值与实际值仅存数值，单位单独存储             |
| `actualValue`        | `actual_value`            | 实际值，仅存数值；来源值携带单位时同步前剥离           |
| `sourceStatus`       | `status`                  | 来源状态                                               |
| `sourceUpdateTime`   | `update_time`             | 来源记录更新时间                                       |
| `baselineValue`      | —                         | 质量策划暂无底线值字段，同步时置空，可通过人工方式补充 |

### 3.7 默认结论规则

未人工修改评估结论时，按来源状态推导默认评估结论并写入 `conclusion`：

| 来源状态 `sourceStatus` | 默认评估结论 `conclusion` |
| ----------------------- | ------------------------- |
| 绿灯                    | Go                        |
| 黄灯                    | Go With Risk              |
| 红灯                    | Redirect                  |
| 灰灯 / 空值 / 其他      | Reset                     |

### 3.8 同步规则

1. 以报告 `qa_report.milestone_id` 为条件查询 `pq_metric_plan` 中未删除且未裁剪（`trim_flag = 0`）的记录；已裁剪的指标不参与同步。
2. 一次性查询本报告已有指标记录并按 `source_id` 建立索引，全部来源记录按 `(report_id, source_id)` 唯一键一次性批量写入（`insert ... on duplicate key update`），不再逐条 insert/update：
   - 来源不存在：新增记录。`conclusion` 按上表推导默认值，`conclusion_modify_flag = 0`；`evaluation_description` 默认空，`description_modify_flag = 0`。
   - 来源已存在且 `conclusion_modify_flag = 1`：保留原 `conclusion` 与人工标识，不受来源变化影响。
   - 来源已存在且 `conclusion_modify_flag = 0`：按最新来源状态重新推导 `conclusion` 默认值。
   - 来源已存在且 `description_modify_flag = 1`：保留原 `evaluation_description` 与人工标识。
   - 来源已存在且 `description_modify_flag = 0`：`evaluation_description` 置空恢复默认。
   - 其余来源字段（指标名称、目标值、单位、底线值、实际值、来源状态、来源更新时间）和 `sync_time` 每次同步按来源最新值覆盖；`create_by`、`create_time`、`*_modify_flag` 不被覆盖。
   - 人工修改与同步都先锁定报告行，串行执行，避免人工修改被同步覆盖。
3. 质量策划中已删除或已裁剪（`trim_flag = 1`）的来源：先在 Java 端比对本报告已有记录与本次来源，得到需要删除的记录 ID，再按 `report_id + id in (...)` 批量物理删除（无 `deleted` 软删除字段），不使用 `not in`；没有需要删除的记录时不执行删除 SQL。即质量策划侧裁剪指标后，再次同步会把报告内对应指标记录一并清除。
4. 同步完成后按固定评估项编码 `metric_target_achieved_status`，取报告内全部有效评估结论重新计算评估项灯色：全部 Reset 时为灰灯；任一无 Reset 结论按 Redirect > Go With Risk > Go 取最高风险。
5. 性能：每次同步固定 1 条批量查询 + 1 条批量 upsert，仅当存在来源已删除的记录时再执行 1 条按 ID 批量删除 SQL，与来源记录数量无关。
6. **里程碑结束跳过**：报告关联里程碑已实际结束（`pq_milestone.actual_time` 非空）时不执行同步，手动与定时同步均静默返回 `data = 0`，不写入同步日志，不视为失败。

### 3.9 定时任务

- 触发方式：DolphinScheduler 定时编排调用 `POST /schedule/quality-assessment/sync`（原 `@Scheduled` 每日 02:00 定时任务 `QualityAssessmentSyncJob` 已移除，编排逻辑迁移至 `QualityAssessmentSyncService`，灰度实例跳过）。
- 手动同步与定时同步共用同一个业务方法 `QaMetricService.sync(reportId, operator)`，仅操作人不同：手动为当前登录用户中文名称（按 `user_id` 查询 `openlibing.user_basic_info.user_name`），定时为系统身份 `SYSTEM`。
- 遍历所有未删除的质量评估报告，逐个报告同步；单个报告失败记录错误日志，不阻断其他报告。
- 定时任务通过 `QualityAssessmentSyncTask` 扩展点聚合，`QaMetricSyncTask` 实现该接口并注册为 Bean 自动接入。
- 每次同步（手动或定时）写入一条 `qa_sync_log` 同步日志：开始时状态为「同步中」，结束后回填结束时间、耗时（秒）和最终状态。
- 创建报告时同样复用上述同步逻辑：创建报告流程先完成目录与各评估项业务表明细数据初始化，再由应用服务调用 `QaPlanningSyncDomainService.syncAll`，依次同步质量目标、质量要求、交付件、度量指标四张策划表并刷新各自评估项灯色，保证报告创建完成即可查询到本模块数据。

## 4. 查询接口

### 4.1 分页查询

| 项       | 内容                                           |
| -------- | ---------------------------------------------- |
| 请求路径 | `/projects/quality-assessment/metrics/getPage` |
| 请求方法 | `GET`                                          |

请求参数：

| 参数     | 位置  | 类型   | 必填 | 说明                        |
| -------- | ----- | ------ | ---- | --------------------------- |
| reportId | Query | string | 是   | 质量评估报告 ID             |
| page     | Query | int    | 否   | 页码，从 1 开始，默认 1     |
| pageSize | Query | int    | 否   | 每页条数，默认 20，最大 200 |

响应参数 `Result<PageResult<QaMetricResp>>`：

| 字段     | 类型  | 说明                           |
| -------- | ----- | ------------------------------ |
| records  | array | 当前页度量指标列表，按 id 倒序 |
| total    | int   | 总记录数                       |
| page     | int   | 当前页码                       |
| pageSize | int   | 每页条数                       |

请求示例：

```http
GET /projects/quality-assessment/metrics/getPage?reportId=QA20261121000003&page=1&pageSize=20
```

响应示例：

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "records": [
      {
        "id": 401,
        "reportId": "QA20261121000003",
        "sourceId": 11,
        "metricName": "需求交付及时率",
        "targetValue": "95",
        "unit": "%",
        "baselineValue": null,
        "actualValue": "96",
        "sourceStatus": "绿灯",
        "conclusion": "Go",
        "conclusionModifyFlag": 0,
        "evaluationDescription": null,
        "descriptionModifyFlag": 0,
        "sourceUpdateTime": "2026-11-20 18:00:00",
        "syncTime": "2026-11-21 02:00:06",
        "customFlag": 0,
        "createBy": "SYSTEM",
        "createTime": "2026-11-21 02:00:06",
        "updateBy": "SYSTEM",
        "updateTime": "2026-11-21 02:00:06"
      }
    ],
    "total": 1,
    "page": 1,
    "pageSize": 20
  }
}
```

### 4.2 详情查询

| 项       | 内容                                          |
| -------- | --------------------------------------------- |
| 请求路径 | `/projects/quality-assessment/metrics/detail` |
| 请求方法 | `GET`                                         |

请求参数：

| 参数     | 位置  | 类型   | 必填 | 说明                |
| -------- | ----- | ------ | ---- | ------------------- |
| reportId | Query | string | 是   | 质量评估报告 ID     |
| id       | Query | long   | 是   | 度量指标达成情况 ID |

响应参数 `Result<QaMetricResp>`，字段与分页记录一致。

请求示例：

```http
GET /projects/quality-assessment/metrics/detail?reportId=QA20261121000003&id=401
```

## 5. 修改接口

### 5.1 接口定义

| 项           | 内容                                          |
| ------------ | --------------------------------------------- |
| 请求路径     | `/projects/quality-assessment/metrics/update` |
| 请求方法     | `POST`                                        |
| Content-Type | `application/json`                            |

### 5.2 请求参数

Query：

| 参数     | 类型   | 必填 | 说明                |
| -------- | ------ | ---- | ------------------- |
| reportId | string | 是   | 质量评估报告 ID     |
| id       | long   | 是   | 度量指标达成情况 ID |

Body：

| 字段                  | 类型   | 必填 | 校验                                                        | 说明                                                     |
| --------------------- | ------ | ---- | ----------------------------------------------------------- | -------------------------------------------------------- |
| conclusion            | string | 否   | 只能是 `Redirect`、`Go With Risk`、`Go`、`Reset` 或空字符串 | 评估结论。不传表示不修改；传空字符串表示恢复默认结论     |
| evaluationDescription | string | 否   | 长度 ≤ 65535                                                | 评价描述。不传表示不修改；传空字符串表示恢复默认（清空） |

> `conclusion` 与 `evaluationDescription` 不能同时不传，否则返回 400。

### 5.3 请求示例

```http
POST /projects/quality-assessment/metrics/update?reportId=QA20261121000003&id=401
Content-Type: application/json

{
  "conclusion": "Go With Risk",
  "evaluationDescription": "指标达标，但数据来源存在统计口径风险"
}
```

### 5.4 响应参数

`Result<QaMetricResp>`，返回修改后的完整记录，字段含义见第 6 节。

### 5.5 响应示例

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "id": 401,
    "reportId": "QA20261121000003",
    "conclusion": "Go With Risk",
    "conclusionModifyFlag": 1,
    "evaluationDescription": "指标达标，但数据来源存在统计口径风险",
    "descriptionModifyFlag": 1,
    "customFlag": 0,
    "updateBy": "张三",
    "updateTime": "2026-11-21 10:30:00"
  }
}
```

### 5.6 修改规则

| 场景                             | 处理                                                                      |
| -------------------------------- | ------------------------------------------------------------------------- |
| 传 conclusion                    | 更新 conclusion，`conclusion_modify_flag = 1`                             |
| conclusion 传空字符串            | 按来源状态重新推导默认结论写入 `conclusion`，`conclusion_modify_flag = 0` |
| 传 evaluationDescription         | 更新 evaluation_description，`description_modify_flag = 1`                |
| evaluationDescription 传空字符串 | `evaluation_description = null`，`description_modify_flag = 0`            |
| 两个字段都不传                   | 返回 400，不做任何修改                                                    |

修改完成后会按固定评估项编码 `metric_target_achieved_status` 刷新「度量指标达成情况」评估项灯色，并写入人工修改日志到 `qa_metric_log`（`operation_type = UPDATE`，包含修改前后完整数据）。同步操作不写该表，只写 `qa_sync_log`。

### 5.7 恢复默认点灯

| 项           | 内容                                                         |
| ------------ | ------------------------------------------------------------ |
| 请求路径     | `/projects/quality-assessment/metrics/reset-conclusion`      |
| 请求方法     | `POST`                                                       |
| Content-Type | `application/x-www-form-urlencoded`（参数在 Query 或表单中） |

请求参数：

| 参数     | 位置  | 类型   | 必填 | 说明                                          |
| -------- | ----- | ------ | ---- | --------------------------------------------- |
| reportId | Query | string | 是   | 质量评估报告 ID                               |
| id       | Query | long   | 是   | 要恢复默认点灯的度量指标记录 ID，必须为正整数 |

响应参数：统一响应结构 `Result<Integer>`，`data` 为本次恢复的记录数（指定记录不存在或未被人工修改时为 0，恢复成功为 1）。

```http
POST /projects/quality-assessment/metrics/reset-conclusion?reportId=QA20261121000003&id=9
```

处理规则：

| 场景                                                | 处理                                                                                            |
| --------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| 指定 `id` 记录存在且 `conclusion_modify_flag = 1`   | 按来源灯色 `sourceStatus` 重新推导自动结论写回 `conclusion`，并把 `conclusion_modify_flag` 置 0 |
| 指定 `id` 记录不存在或 `conclusion_modify_flag = 0` | 不做处理，返回 0                                                                                |
| 其他记录                                            | 不处理，仅恢复 `reportId + id` 定位的单条记录                                                   |
| 评价描述                                            | 不修改 `evaluation_description` 与 `description_modify_flag`                                    |

恢复完成后会按固定评估项编码 `metric_target_achieved_status` 重新刷新评估项灯色，并为该条被恢复的记录写入 `qa_metric_log`（`operation_type = UPDATE`，包含修改前后完整数据）。

## 6. 字段说明

| 字段                  | 类型   | 说明                                                           |
| --------------------- | ------ | -------------------------------------------------------------- |
| id                    | long   | 度量指标达成情况 ID                                            |
| reportId              | string | 质量评估报告 ID                                                |
| sourceId              | long   | 质量策划来源记录 ID                                            |
| metricName            | string | 度量指标                                                       |
| targetValue           | string | 目标值，仅存数值                                               |
| unit                  | string | 单位，目标值与实际值仅存数值，单位单独存储                     |
| baselineValue         | string | 底线值                                                         |
| actualValue           | string | 实际值，仅存数值                                               |
| sourceStatus          | string | 来源状态：绿灯/黄灯/红灯/灰灯                                  |
| conclusion            | string | 有效评估结论：人工修改过取人工值，否则为按来源状态推导的默认值 |
| conclusionModifyFlag  | int    | 评估结论是否人工修改：0 否，1 是                               |
| evaluationDescription | string | 评价描述                                                       |
| descriptionModifyFlag | int    | 评价描述是否人工修改：0 否，1 是                               |
| sourceUpdateTime      | string | 来源记录更新时间                                               |
| syncTime              | string | 最近一次同步时间                                               |
| customFlag            | int    | 是否自定义：0 否（同步或初始化维护），1 是（人工新增默认值）   |
| createBy / createTime | string | 创建人 / 创建时间                                              |
| updateBy / updateTime | string | 最后修改人 / 最后修改时间                                      |

> 说明：业务表 `qa_metric` 已增加 `custom_flag` 列（`TINYINT NOT NULL DEFAULT 1`，是否自定义：0-否（同步或初始化维护），1-是（默认值），实体字段 `customFlag`）。同步产出的行固定写 `0`，人工新增写 `1`，修改保留原值；该字段由服务端维护，`QaMetricResp` 已透出该字段，前端无需传参。
>
> 说明：业务表 `qa_metric` 已增加 `unit` 列（`VARCHAR(32) DEFAULT NULL`，单位，与 `pq_metric_plan.unit` 一致，实体字段 `unit`）。目标值与实际值仅存数值（同步时自动剥离来源值携带的单位），单位通过 `unit` 字段单独存储并由 `QaMetricResp` 透出，前端无需传参。

## 7. 错误码

| code | 场景                                                                                                                             |
| ---- | -------------------------------------------------------------------------------------------------------------------------------- |
| 400  | `reportId` 为空；`id` 非法；同步时质量评估报告不存在或已被删除；度量指标达成情况不存在或已被删除；结论取值非法；结论与描述均未传 |
| 403  | 用户身份无效，无访问/维护度量指标达成情况的权限                                                                                  |
