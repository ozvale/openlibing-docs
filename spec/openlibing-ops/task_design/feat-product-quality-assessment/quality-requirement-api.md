# 质量要求通过情况 — API 文档

## 1. 概述

质量要求通过情况数据由质量评估报告所属里程碑从质量策划表 `pq_quality_requirement` 同步而来。**每个报告只保留一条汇总记录**，记录质量要求总数、各完成状态数量、完成率、评估结论与评价描述。评估结论与评价描述允许人工维护，其余字段只读。

- 同步：支持手动同步（前端按钮）和自动同步（DolphinScheduler 定时调用 `POST /schedule/quality-assessment/sync`），两者共用同一业务逻辑。
- 创建报告：创建质量评估报告（`POST /projects/quality-assessment/reports/add`）时自动同步本模块数据并刷新评估项灯色，前端无需再额外调用同步接口。
- 查询：分页查询（每个报告最多返回 1 条）与详情查询。
- 修改：仅允许修改评估结论和评价描述。
- 人工修改记录操作日志到 `qa_quality_requirement_log`；同步执行过程记录同步日志到 `qa_sync_log`，不记录逐条新旧数据日志。
- 同步与修改后刷新「质量要求通过情况」评估项灯色（评估项编码由后端固定为 `quality_req_pass_status`，前端不传）。

## 2. 接口总览

| 功能         | 方法 | 路径                                                                 |
| ------------ | ---- | -------------------------------------------------------------------- |
| 手动同步     | POST | `/projects/quality-assessment/quality-requirements/sync`             |
| 分页查询     | GET  | `/projects/quality-assessment/quality-requirements/getPage`          |
| 详情查询     | GET  | `/projects/quality-assessment/quality-requirements/detail`           |
| 修改         | POST | `/projects/quality-assessment/quality-requirements/update`           |
| 恢复默认点灯 | POST | `/projects/quality-assessment/quality-requirements/reset-conclusion` |

## 3. 同步接口

### 3.1 接口定义

| 项           | 内容                                                         |
| ------------ | ------------------------------------------------------------ |
| 请求路径     | `/projects/quality-assessment/quality-requirements/sync`     |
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
POST /projects/quality-assessment/quality-requirements/sync?reportId=QA20261121000001
```

### 3.5 响应示例

```json
{
  "code": 200,
  "message": "success",
  "data": 8
}
```

### 3.6 来源状态归类规则

来源表 `pq_quality_requirement.overall_conclusion`（整体结论）按以下规则归类：

| 整体结论 `overallConclusion` | 归类                             | 是否计入完成 |
| ---------------------------- | -------------------------------- | ------------ |
| 空值 / 未开始                | 未开始数 `notStartedCount`       | 否           |
| 不通过 / 未通过              | 不通过数 `failedCount`           | 是           |
| 存在风险通过 / 存在风险      | 存在风险通过数 `riskPassedCount` | 是           |
| 不涉及 / 不适用              | 不涉及数 `notApplicableCount`    | 是           |
| 通过                         | 通过数 `passedCount`             | 是           |
| 其他无法识别值               | 未开始数 `notStartedCount`       | 否           |

- `totalCount` = 来源记录总数。
- `completedCount` = 通过 + 不通过 + 存在风险通过 + 不涉及。
- `completionRate` = `completedCount / totalCount × 100`，四舍五入保留两位小数；`totalCount = 0` 时为空。

### 3.7 默认结论规则

未人工修改评估结论时，按完成情况推导默认评估结论并写入 `conclusion`：

| 条件                               | 默认评估结论 `conclusion` |
| ---------------------------------- | ------------------------- |
| `totalCount = 0`                   | Reset                     |
| 完成率 100%，存在不通过            | Redirect                  |
| 完成率 100%，无通过且存在风险通过  | Go With Risk              |
| 完成率 100%，其余情况              | Go                        |
| 完成率 ≥ 80% 且 < 100%，存在不通过 | Redirect                  |
| 完成率 ≥ 80% 且 < 100%，无不通过   | Go With Risk              |
| 完成率 < 80%                       | Redirect                  |

### 3.8 同步规则

1. 以报告 `qa_report.milestone_id` 为条件查询 `pq_quality_requirement` 中未删除的记录。
2. 统计各完成状态数量并计算完成率；每个报告只保留一条汇总记录：
   - 本报告不存在汇总记录：新增记录，`conclusion` 按上表推导默认值，`conclusion_modify_flag = 0`；`evaluation_description` 默认空，`description_modify_flag = 0`。
   - 本报告已存在汇总记录：覆盖来源统计字段、`conclusion`、`evaluation_description`、`sync_time` 和 `update_by/update_time`。
   - 已存在且 `conclusion_modify_flag = 1`：保留原 `conclusion` 与人工标识，不受来源变化影响。
   - 已存在且 `conclusion_modify_flag = 0`：按最新完成情况重新推导 `conclusion` 默认值。
   - 已存在且 `description_modify_flag = 1`：保留原 `evaluation_description` 与人工标识。
   - 已存在且 `description_modify_flag = 0`：`evaluation_description` 置空恢复默认。
   - `create_by`、`create_time`、`*_modify_flag` 不被覆盖。
3. 同步前先锁定报告行（`select ... for update`），串行执行，避免人工修改被同步覆盖；同步过程写入 `qa_sync_log`。
4. 同步完成后按固定评估项编码 `quality_req_pass_status`，取报告内全部有效评估结论重新计算评估项灯色：全部 Reset 时为灰灯；任一无 Reset 结论按 Redirect > Go With Risk > Go 取最高风险。

### 3.9 定时任务

- 触发方式：DolphinScheduler 定时编排调用 `POST /schedule/quality-assessment/sync`（原 `@Scheduled` 每日 02:00 定时任务 `QualityAssessmentSyncJob` 已移除，编排逻辑迁移至 `QualityAssessmentSyncService`，灰度实例跳过）。
- 手动同步与定时同步共用同一个业务方法 `QaQualityRequirementService.sync(reportId, operator)`，仅操作人不同：手动为当前登录用户中文名称（按 `user_id` 查询 `openlibing.user_basic_info.user_name`），定时为系统身份 `SYSTEM`。
- 遍历所有未删除的质量评估报告，逐个报告同步；单个报告失败记录错误日志，不阻断其他报告。
- 定时任务通过 `QualityAssessmentSyncTask` 扩展点聚合，`QaQualityRequirementSyncTask` 实现该接口并注册为 Bean 自动接入。
- 每次同步（手动或定时）写入一条 `qa_sync_log` 同步日志：开始时状态为「同步中」，结束后回填结束时间、耗时（秒）和最终状态。
- 创建报告时同样复用上述同步逻辑：创建报告流程先完成目录与各评估项业务表明细数据初始化，再由应用服务调用 `QaPlanningSyncDomainService.syncAll`，依次同步质量目标、质量要求、交付件、度量指标四张策划表并刷新各自评估项灯色，保证报告创建完成即可查询到本模块数据。

## 4. 查询接口

### 4.1 分页查询

| 项       | 内容                                                        |
| -------- | ----------------------------------------------------------- |
| 请求路径 | `/projects/quality-assessment/quality-requirements/getPage` |
| 请求方法 | `GET`                                                       |

请求参数：

| 参数     | 位置  | 类型   | 必填 | 说明                        |
| -------- | ----- | ------ | ---- | --------------------------- |
| reportId | Query | string | 是   | 质量评估报告 ID             |
| page     | Query | int    | 否   | 页码，从 1 开始，默认 1     |
| pageSize | Query | int    | 否   | 每页条数，默认 20，最大 200 |

响应参数 `Result<PageResult<QaQualityRequirementResp>>`：

| 字段     | 类型  | 说明                                                 |
| -------- | ----- | ---------------------------------------------------- |
| records  | array | 当前页质量要求汇总记录，按 id 倒序；未同步时为空数组 |
| total    | int   | 总记录数，0 或 1                                     |
| page     | int   | 当前页码                                             |
| pageSize | int   | 每页条数                                             |

请求示例：

```http
GET /projects/quality-assessment/quality-requirements/getPage?reportId=QA20261121000001&page=1&pageSize=20
```

响应示例：

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "records": [
      {
        "id": 201,
        "reportId": "QA20261121000001",
        "totalCount": 8,
        "completedCount": 6,
        "passedCount": 4,
        "failedCount": 1,
        "riskPassedCount": 1,
        "notApplicableCount": 0,
        "notStartedCount": 2,
        "completionRate": 75.0,
        "conclusion": "Redirect",
        "conclusionModifyFlag": 0,
        "evaluationDescription": null,
        "descriptionModifyFlag": 0,
        "syncTime": "2026-11-21 02:00:03",
        "createBy": "SYSTEM",
        "createTime": "2026-11-21 02:00:03",
        "updateBy": "SYSTEM",
        "updateTime": "2026-11-21 02:00:03"
      }
    ],
    "total": 1,
    "page": 1,
    "pageSize": 20
  }
}
```

### 4.2 详情查询

| 项       | 内容                                                       |
| -------- | ---------------------------------------------------------- |
| 请求路径 | `/projects/quality-assessment/quality-requirements/detail` |
| 请求方法 | `GET`                                                      |

请求参数：

| 参数     | 位置  | 类型   | 必填 | 说明                |
| -------- | ----- | ------ | ---- | ------------------- |
| reportId | Query | string | 是   | 质量评估报告 ID     |
| id       | Query | long   | 是   | 质量要求通过情况 ID |

响应参数 `Result<QaQualityRequirementResp>`，字段与分页记录一致。

请求示例：

```http
GET /projects/quality-assessment/quality-requirements/detail?reportId=QA20261121000001&id=201
```

## 5. 修改接口

### 5.1 接口定义

| 项           | 内容                                                       |
| ------------ | ---------------------------------------------------------- |
| 请求路径     | `/projects/quality-assessment/quality-requirements/update` |
| 请求方法     | `POST`                                                     |
| Content-Type | `application/json`                                         |

### 5.2 请求参数

Query：

| 参数     | 类型   | 必填 | 说明                |
| -------- | ------ | ---- | ------------------- |
| reportId | string | 是   | 质量评估报告 ID     |
| id       | long   | 是   | 质量要求通过情况 ID |

Body：

| 字段                  | 类型   | 必填 | 校验                                                        | 说明                                                     |
| --------------------- | ------ | ---- | ----------------------------------------------------------- | -------------------------------------------------------- |
| conclusion            | string | 否   | 只能是 `Redirect`、`Go With Risk`、`Go`、`Reset` 或空字符串 | 评估结论。不传表示不修改；传空字符串表示恢复默认结论     |
| evaluationDescription | string | 否   | 长度 ≤ 65535                                                | 评价描述。不传表示不修改；传空字符串表示恢复默认（清空） |

> `conclusion` 与 `evaluationDescription` 不能同时不传，否则返回 400。

### 5.3 请求示例

```http
POST /projects/quality-assessment/quality-requirements/update?reportId=QA20261121000001&id=201
Content-Type: application/json

{
  "conclusion": "Go With Risk",
  "evaluationDescription": "存在 2 条质量要求未开始，已安排本周闭环"
}
```

### 5.4 响应参数

`Result<QaQualityRequirementResp>`，返回修改后的完整记录，字段含义见第 6 节。

### 5.5 响应示例

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "id": 201,
    "reportId": "QA20261121000001",
    "conclusion": "Go With Risk",
    "conclusionModifyFlag": 1,
    "evaluationDescription": "存在 2 条质量要求未开始，已安排本周闭环",
    "descriptionModifyFlag": 1,
    "updateBy": "张三",
    "updateTime": "2026-11-21 10:30:00"
  }
}
```

### 5.6 修改规则

| 场景                             | 处理                                                                          |
| -------------------------------- | ----------------------------------------------------------------------------- |
| 传 conclusion                    | 更新 conclusion，`conclusion_modify_flag = 1`                                 |
| conclusion 传空字符串            | 按来源统计字段重新推导默认结论写入 `conclusion`，`conclusion_modify_flag = 0` |
| 传 evaluationDescription         | 更新 evaluation_description，`description_modify_flag = 1`                    |
| evaluationDescription 传空字符串 | `evaluation_description = null`，`description_modify_flag = 0`                |
| 两个字段都不传                   | 返回 400，不做任何修改                                                        |

修改完成后会按固定评估项编码 `quality_req_pass_status` 刷新「质量要求通过情况」评估项灯色，并写入人工修改日志到 `qa_quality_requirement_log`（`operation_type = UPDATE`，包含修改前后完整数据）。同步操作不写该表，只写 `qa_sync_log`。

### 5.7 恢复默认点灯

| 项           | 内容                                                                 |
| ------------ | -------------------------------------------------------------------- |
| 请求路径     | `/projects/quality-assessment/quality-requirements/reset-conclusion` |
| 请求方法     | `POST`                                                               |
| Content-Type | `application/x-www-form-urlencoded`（参数在 Query 或表单中）         |

请求参数：

| 参数     | 位置  | 类型   | 必填 | 说明                                          |
| -------- | ----- | ------ | ---- | --------------------------------------------- |
| reportId | Query | string | 是   | 质量评估报告 ID                               |
| id       | Query | long   | 是   | 要恢复默认点灯的质量要求记录 ID，必须为正整数 |

响应参数：统一响应结构 `Result<Integer>`，`data` 为本次恢复的记录数（指定记录不存在或未被人工修改时为 0，恢复成功为 1）。

```http
POST /projects/quality-assessment/quality-requirements/reset-conclusion?reportId=QA20261120000004&id=8
```

处理规则：

| 场景                                                | 处理                                                                                                                                      |
| --------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| 指定 `id` 记录存在且 `conclusion_modify_flag = 1`   | 按 `totalCount`、`completedCount`、`failedCount`、`riskPassedCount` 重新推导自动结论写回 `conclusion`，并把 `conclusion_modify_flag` 置 0 |
| 指定 `id` 记录不存在或 `conclusion_modify_flag = 0` | 不做处理，返回 0                                                                                                                          |
| 评价描述                                            | 不修改 `evaluation_description` 与 `description_modify_flag`                                                                              |

恢复完成后会按固定评估项编码 `quality_req_pass_status` 重新刷新评估项灯色，并为该条被恢复的记录写入 `qa_quality_requirement_log`（`operation_type = UPDATE`，包含修改前后完整数据）。

## 6. 字段说明

| 字段                  | 类型    | 说明                                                           |
| --------------------- | ------- | -------------------------------------------------------------- |
| id                    | long    | 质量要求通过情况 ID                                            |
| reportId              | string  | 质量评估报告 ID                                                |
| totalCount            | int     | 需完成的质量要求总数                                           |
| completedCount        | int     | 完成总数，含通过/不通过/存在风险通过/不涉及                    |
| passedCount           | int     | 通过数                                                         |
| failedCount           | int     | 不通过数                                                       |
| riskPassedCount       | int     | 存在风险通过数                                                 |
| notApplicableCount    | int     | 不涉及数                                                       |
| notStartedCount       | int     | 未开始数                                                       |
| completionRate        | decimal | 完成率百分比，保留两位小数，总数为 0 时为空                    |
| conclusion            | string  | 有效评估结论：人工修改过取人工值，否则为按完成情况推导的默认值 |
| conclusionModifyFlag  | int     | 评估结论是否人工修改：0 否，1 是                               |
| evaluationDescription | string  | 评价描述                                                       |
| descriptionModifyFlag | int     | 评价描述是否人工修改：0 否，1 是                               |
| syncTime              | string  | 最近一次同步时间                                               |
| createBy / createTime | string  | 创建人 / 创建时间                                              |
| updateBy / updateTime | string  | 最后修改人 / 最后修改时间                                      |

## 7. 错误码

| code | 场景                                                                                                                             |
| ---- | -------------------------------------------------------------------------------------------------------------------------------- |
| 400  | `reportId` 为空；`id` 非法；同步时质量评估报告不存在或已被删除；质量要求通过情况不存在或已被删除；结论取值非法；结论与描述均未传 |
| 403  | 用户身份无效，无访问/维护质量要求通过情况的权限                                                                                  |
