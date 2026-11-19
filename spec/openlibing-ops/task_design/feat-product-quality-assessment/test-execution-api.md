# 质量评估测试执行完成接口文档（前端联调）

> 适用范围：`QaTestExecutionController` 中“测试执行完成”模块的指标、用例 **新增、修改、删除、查询** 能力，以及原子项整体结论查询/人工修改，共 12 个接口。
>
> 该模块对应固定评估项编码 `TEST_EXECUTION`，结论汇总写入 `qa_assessment_summary`。

## 1. 接口清单

统一基础路径：`/projects/quality-assessment/test-executions`

| 功能                     | 请求方式 | 相对路径            | 成功时 `data` 类型                     |
| ------------------------ | -------- | ------------------- | -------------------------------------- |
| 新增指标                 | POST     | `/metrics/add`      | `QaTestExecutionMetricResp`            |
| 分页查询指标             | GET      | `/metrics/getPage`  | `PageResult<QaTestExecutionMetricResp>` |
| 查询指标详情             | GET      | `/metrics/detail`   | `QaTestExecutionMetricResp`            |
| 修改指标                 | POST     | `/metrics/update`   | `QaTestExecutionMetricResp`            |
| 删除指标                 | GET      | `/metrics/delete`   | `null`                                 |
| 新增用例                 | POST     | `/cases/add`        | `QaTestExecutionCaseResp`              |
| 分页查询用例             | GET      | `/cases/getPage`    | `PageResult<QaTestExecutionCaseResp>`  |
| 查询用例详情             | GET      | `/cases/detail`     | `QaTestExecutionCaseResp`              |
| 修改用例                 | POST     | `/cases/update`     | `QaTestExecutionCaseResp`              |
| 删除用例                 | GET      | `/cases/delete`     | `null`                                 |
| 查询整体结论和描述       | GET      | `/summary/detail`   | `QaAssessmentSummaryResp`              |
| 人工修改整体结论和描述   | POST     | `/summary/update`   | `QaAssessmentSummaryResp`              |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

所有接口均通过 Query 参数 `reportId` 指定当前质量评估报告编号，服务端会校验报告存在且未删除。

## 2. 通用约定

### 2.1 身份认证

接口要求请求携带有效的 `token` Cookie，服务端从 JWT 中读取用户身份。

- 不接收通过 Query 参数或请求体传递的用户身份。
- token 缺失、无效或无法解析出用户 ID 时，返回业务状态码 `403`。

### 2.2 统一响应结构

所有业务响应使用产品质量模块专用 `Result<T>`：

| 字段        | 类型    | 说明                            |
| ----------- | ------- | ------------------------------- |
| `code`      | Integer | 业务状态码，成功固定为 `200`    |
| `messageCn` | String  | 中文消息，成功为 `成功`         |
| `messageEn` | String  | 英文消息，成功为 `success`      |
| `data`      | T/null  | 业务数据；异常响应通常为 `null` |

前端应根据响应体中的 `code` 判断业务是否成功，不要只依赖 HTTP 状态码。

### 2.3 分页结构 `PageResult<T>`

| 字段       | 类型    | 说明                 |
| ---------- | ------- | -------------------- |
| `records`  | Array   | 当前页数据           |
| `total`    | Integer | 满足条件的记录总数   |
| `page`     | Integer | 当前页码，从 `1` 开始 |
| `pageSize` | Integer | 每页条数             |

### 2.4 指标对象 `QaTestExecutionMetricResp`

| 字段                   | 类型    | 是否可能为 null | 说明                                              |
| ---------------------- | ------- | --------------- | ------------------------------------------------- |
| `id`                   | Long    | 否              | 指标 ID                                           |
| `reportId`             | String  | 否              | 质量评估报告编号                                  |
| `metricName`           | String  | 否              | 指标/数据名称                                     |
| `targetValue`          | String  | 是              | 目标值                                            |
| `actualValue`          | String  | 是              | 实际值                                            |
| `conclusion`           | String  | 是              | 评估结论：`REDIRECT` / `GO_WITH_RISK` / `GO`，空表示未评估 |
| `conclusionModifyFlag` | Integer | 否              | 评估结论是否人工修改：`0` 否，`1` 是               |
| `reasonRecord`         | String  | 是              | 原因说明及备案信息                                |
| `createBy`             | String  | 否              | 创建人用户 ID                                     |
| `createTime`           | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`              |
| `updateBy`             | String  | 是              | 最后修改人用户 ID                                 |
| `updateTime`           | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`          |

### 2.5 用例对象 `QaTestExecutionCaseResp`

| 字段              | 类型   | 是否可能为 null | 说明                            |
| ----------------- | ------ | --------------- | ------------------------------- |
| `id`              | Long   | 否              | 用例 ID                         |
| `reportId`        | String | 否              | 质量评估报告编号                |
| `caseNo`          | String | 否              | 用例编号                        |
| `caseName`        | String | 是              | 用例名称                        |
| `caseType`        | String | 是              | 用例类型                        |
| `caseLevel`       | String | 是              | 用例级别                        |
| `executionResult` | String | 是              | 用例执行结果                    |
| `remark`          | String | 是              | 备注                            |
| `createBy`        | String | 否              | 创建人用户 ID                   |
| `createTime`      | String | 否              | 创建时间                        |
| `updateBy`        | String | 是              | 最后修改人用户 ID               |
| `updateTime`      | String | 是              | 最后修改时间                    |

### 2.6 整体结论对象 `QaAssessmentSummaryResp`

| 字段                    | 类型    | 是否可能为 null | 说明                                                |
| ----------------------- | ------- | --------------- | --------------------------------------------------- |
| `id`                    | Long    | 是              | 汇总记录 ID；汇总尚未落库时为空                     |
| `reportId`              | String  | 否              | 质量评估报告编号                                    |
| `itemCode`              | String  | 否              | 固定评估项编码，本模块固定为 `TEST_EXECUTION`       |
| `conclusion`            | String  | 否              | 整体结论：`RED` / `YELLOW` / `GREEN` / `GRAY`       |
| `conclusionModifyFlag`  | Integer | 否              | 结论是否人工修改：`0` 否，`1` 是                    |
| `descriptionHtml`       | String  | 是              | 评估描述富文本                                      |
| `descriptionModifyFlag` | Integer | 否              | 描述是否人工修改：`0` 否，`1` 是                    |
| `updateBy`              | String  | 是              | 最后修改人用户 ID                                   |
| `updateTime`            | String  | 是              | 最后修改时间                                        |

### 2.7 点灯卷积规则

每次指标新增、修改、删除后，服务端自动执行一次公共点灯卷积：

| 条件                                   | 整体结论 |
| -------------------------------------- | -------- |
| 指标列表为空，或所有指标均未评估       | `GRAY`   |
| 存在 `REDIRECT`（红灯）                | `RED`    |
| 无红灯，存在 `GO_WITH_RISK`（黄灯）    | `YELLOW` |
| 只有 `GO`（绿灯）                      | `GREEN`  |

- 用例的新增/修改/删除不参与卷积。
- 卷积结果写入 `qa_assessment_summary`，记录不存在时自动插入。
- 若整体结论已被人工修改（`conclusionModifyFlag=1`），卷积不再覆盖，保持人工结果。
- 卷积产生的结论变更会写入 `qa_operation_log`。

### 2.8 通用错误响应

| `code`  | `messageCn`                              | 触发场景                                 |
| ------- | ---------------------------------------- | ---------------------------------------- |
| `40001` | `质量评估报告不存在或已被删除`           | `reportId` 对应报告不存在                 |
| `40001` | `测试执行指标不存在或已被删除`           | 指标详情/修改/删除时记录不存在            |
| `40001` | `测试执行用例不存在或已被删除`           | 用例详情/修改/删除时记录不存在            |
| `40001` | `新增测试执行指标失败`                   | 写入指标失败                             |
| `40001` | `修改测试执行指标失败，记录不存在或已被删除` | 修改时记录已被其他请求删除            |
| `40001` | `删除测试执行指标失败，记录不存在或已被删除` | 删除时记录已被其他请求删除            |
| `40001` | `新增测试执行用例失败`                   | 写入用例失败                             |
| `40001` | `修改测试执行用例失败，记录不存在或已被删除` | 修改时记录已被其他请求删除            |
| `40001` | `删除测试执行用例失败，记录不存在或已被删除` | 删除时记录已被其他请求删除            |
| `40001` | `记录测试执行操作日志失败`               | 修改/删除时写操作日志失败，事务整体回滚  |
| `40001` | `评估结论只能为RED、YELLOW、GREEN或GRAY` | 人工修改整体结论时取值非法               |
| `40001` | 具体校验提示                             | 请求参数未通过校验                       |
| `403`   | `用户身份无效，无权限访问测试执行完成`   | 查询接口 token 缺失或无效                |
| `403`   | `用户身份无效，无权限维护测试执行完成`   | 新增/修改/删除接口 token 缺失或无效      |
| `500`   | `系统异常`                               | 未被其他处理器捕获的系统异常             |

错误响应示例：

```json
{
  "code": 40001,
  "messageCn": "测试执行指标不存在或已被删除",
  "messageEn": "params invalid",
  "data": null
}
```

## 3. 指标接口

### 3.1 新增指标

```http
POST /projects/quality-assessment/test-executions/metrics/add?reportId=QA20261119000001
Content-Type: application/json

{
  "metricName": "用例通过率",
  "targetValue": "100%",
  "actualValue": "98%",
  "conclusion": "GO_WITH_RISK",
  "reasonRecord": "剩余 2 个用例未通过，已备案"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明                 |
| ---------- | ----- | ------ | ---- | -------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号     |

请求体：

| 字段           | 类型   | 必填 | 说明                                                          |
| -------------- | ------ | ---- | ------------------------------------------------------------- |
| `metricName`   | String | 是   | 指标/数据名称，最大 255 字符                                  |
| `targetValue`  | String | 否   | 目标值，最大 255 字符                                         |
| `actualValue`  | String | 否   | 实际值，最大 255 字符                                         |
| `conclusion`   | String | 否   | `REDIRECT` / `GO_WITH_RISK` / `GO`；空表示未评估              |
| `reasonRecord` | String | 否   | 原因说明及备案信息，最大 65535 字符                           |

服务端处理规则：

- `conclusion` 传入空白字符串时按未评估（`null`）保存。
- 新增成功后立即重新卷积，刷新 `qa_assessment_summary` 中 `TEST_EXECUTION` 的整体结论。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 101,
    "reportId": "QA20261119000001",
    "metricName": "用例通过率",
    "targetValue": "100%",
    "actualValue": "98%",
    "conclusion": "GO_WITH_RISK",
    "conclusionModifyFlag": 0,
    "reasonRecord": "剩余 2 个用例未通过，已备案",
    "createBy": "user-1",
    "createTime": "2026-11-19 16:20:00",
    "updateBy": "user-1",
    "updateTime": "2026-11-19 16:20:00"
  }
}
```

### 3.2 分页查询指标

```http
GET /projects/quality-assessment/test-executions/metrics/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

Query 参数：

| 参数       | 位置  | 类型    | 必填 | 说明                          |
| ---------- | ----- | ------- | ---- | ----------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号              |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数    |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

### 3.3 查询指标详情

```http
GET /projects/quality-assessment/test-executions/metrics/detail?reportId=QA20261119000001&id=101
```

| 参数       | 位置  | 类型    | 必填 | 说明             |
| ---------- | ----- | ------- | ---- | ---------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号 |
| `id`       | Query | Long    | 是   | 指标 ID，须为正整数 |

### 3.4 修改指标

```http
POST /projects/quality-assessment/test-executions/metrics/update?reportId=QA20261119000001&id=101
Content-Type: application/json

{
  "metricName": "用例通过率",
  "targetValue": "100%",
  "actualValue": "100%",
  "conclusion": "GO",
  "reasonRecord": "全部用例通过"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |
| `id`       | Query | Long   | 是   | 指标 ID，须为正整数 |

请求体字段同“新增指标”，为全量覆盖。修改会记录 `qa_test_execution_log`（`resourceType=METRIC`、`operationType=UPDATE`，包含修改前/后完整快照），并重新卷积。

### 3.5 删除指标

```http
GET /projects/quality-assessment/test-executions/metrics/delete?reportId=QA20261119000001&id=101
```

逻辑删除。删除会记录 `qa_test_execution_log`（`resourceType=METRIC`、`operationType=DELETE`，包含删除前完整快照），并重新卷积。

## 4. 用例接口

### 4.1 新增用例

```http
POST /projects/quality-assessment/test-executions/cases/add?reportId=QA20261119000001
Content-Type: application/json

{
  "caseNo": "TC-001",
  "caseName": "登录异常分支",
  "caseType": "功能",
  "caseLevel": "P1",
  "executionResult": "未通过",
  "remark": "待修复后回归"
}
```

请求体：

| 字段              | 类型   | 必填 | 说明                       |
| ----------------- | ------ | ---- | -------------------------- |
| `caseNo`          | String | 是   | 用例编号，最大 128 字符    |
| `caseName`        | String | 否   | 用例名称，最大 255 字符    |
| `caseType`        | String | 否   | 用例类型，最大 64 字符     |
| `caseLevel`       | String | 否   | 用例级别，最大 64 字符     |
| `executionResult` | String | 否   | 用例执行结果，最大 64 字符 |
| `remark`          | String | 否   | 备注，最大 65535 字符      |

### 4.2 分页查询用例

```http
GET /projects/quality-assessment/test-executions/cases/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

参数与返回结构同 3.2。

### 4.3 查询用例详情

```http
GET /projects/quality-assessment/test-executions/cases/detail?reportId=QA20261119000001&id=201
```

### 4.4 修改用例

```http
POST /projects/quality-assessment/test-executions/cases/update?reportId=QA20261119000001&id=201
Content-Type: application/json

{
  "caseNo": "TC-001",
  "caseName": "登录异常分支",
  "caseType": "功能",
  "caseLevel": "P1",
  "executionResult": "通过",
  "remark": "已回归通过"
}
```

请求体字段同“新增用例”，为全量覆盖。修改会记录 `qa_test_execution_log`（`resourceType=CASE`、`operationType=UPDATE`）。

### 4.5 删除用例

```http
GET /projects/quality-assessment/test-executions/cases/delete?reportId=QA20261119000001&id=201
```

逻辑删除。删除会记录 `qa_test_execution_log`（`resourceType=CASE`、`operationType=DELETE`）。

## 5. 整体结论与描述接口

### 5.1 查询整体结论和描述

```http
GET /projects/quality-assessment/test-executions/summary/detail?reportId=QA20261119000001
```

响应示例（汇总尚未落库时，`id` 为 `null`，`conclusion` 默认 `GRAY`）：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 88,
    "reportId": "QA20261119000001",
    "itemCode": "TEST_EXECUTION",
    "conclusion": "YELLOW",
    "conclusionModifyFlag": 0,
    "descriptionHtml": null,
    "descriptionModifyFlag": 0,
    "updateBy": "user-1",
    "updateTime": "2026-11-19 16:20:00"
  }
}
```

### 5.2 人工修改整体结论和描述

```http
POST /projects/quality-assessment/test-executions/summary/update?reportId=QA20261119000001
Content-Type: application/json

{
  "conclusion": "YELLOW",
  "descriptionHtml": "<p>整体可放行，需跟踪剩余 2 个未通过用例</p>"
}
```

请求体：

| 字段              | 类型   | 必填 | 说明                                                        |
| ----------------- | ------ | ---- | ----------------------------------------------------------- |
| `conclusion`      | String | 否   | `RED` / `YELLOW` / `GREEN` / `GRAY`；不传表示不修改结论     |
| `descriptionHtml` | String | 否   | 评估描述富文本，最大 65535 字符；不传表示不修改描述          |

服务端处理规则：

- 传入 `conclusion` 即视为人工修改，写入后 `conclusionModifyFlag=1`，后续卷积不再覆盖该结论。
- 传入 `descriptionHtml` 即视为人工修改，写入后 `descriptionModifyFlag=1`。
- 两个字段都传时同时更新；都为空字符串时按不修改处理。
- 人工修改会写入 `qa_operation_log`（`resourceType=QA_ASSESSMENT_SUMMARY`，包含修改前/后完整快照）。
- 汇总记录不存在时自动创建。

## 6. 操作日志说明

| 日志表               | 记录范围                                                     |
| -------------------- | ------------------------------------------------------------ |
| `qa_test_execution_log` | 指标/用例的修改、删除操作，`resourceType` 区分 `METRIC` / `CASE`，保存修改前完整快照与修改后快照（删除时 `newData` 为空） |
| `qa_operation_log`   | 各原子项的评估结论、评价描述操作，本模块用于 `qa_assessment_summary` 的卷积更新与人工修改 |
