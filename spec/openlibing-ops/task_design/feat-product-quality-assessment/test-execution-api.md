# 质量评估测试执行完成接口文档（前端联调）

> 适用范围：质量评估“测试执行完成”模块的指标 **新增、修改、删除、查询** 能力、**未执行及未通过用例明细** 的 **新增、修改、删除、查询** 能力（均位于 `QaTestExecutionController`），以及用例明细的 **Excel 导入与模板下载** 能力（位于 `QaImportController`），共 12 个接口。
>
> 指标相关接口的评估项编码由后端固定为 `test_execution_completed`（对应 `QaItemCodeConstants.TEST_EXECUTION_COMPLETED.getItemCode()` 与 `getModuleName()`），前端无需传入 `itemCode`。未执行及未通过用例明细仅记录用例信息，不参与点灯卷积。所有原子项共用的整体评估结论和评价描述接口（`QaAssessmentSummaryController`）已迁移至 [assessment-summary-api.md](./assessment-summary-api.md)。

## 1. 接口清单

测试执行完成指标接口基础路径：`/projects/quality-assessment/test-executions`

| 功能             | 请求方式 | 相对路径           | 所在 Controller             | 成功时 `data` 类型                      |
| ---------------- | -------- | ------------------ | --------------------------- | --------------------------------------- |
| 新增指标         | POST     | `/metrics/add`     | `QaTestExecutionController` | `QaTestExecutionMetricResp`             |
| 分页查询指标     | GET      | `/metrics/getPage` | `QaTestExecutionController` | `PageResult<QaTestExecutionMetricResp>` |
| 查询指标详情     | GET      | `/metrics/detail`  | `QaTestExecutionController` | `QaTestExecutionMetricResp`             |
| 修改指标         | POST     | `/metrics/update`  | `QaTestExecutionController` | `QaTestExecutionMetricResp`             |
| 批量删除指标     | POST     | `/metrics/delete`  | `QaTestExecutionController` | `null`                                  |
| 新增用例明细     | POST     | `/cases/add`       | `QaTestExecutionController` | `QaTestExecutionCaseResp`               |
| 分页查询用例明细 | GET      | `/cases/getPage`   | `QaTestExecutionController` | `PageResult<QaTestExecutionCaseResp>`   |
| 查询用例明细详情 | GET      | `/cases/detail`    | `QaTestExecutionController` | `QaTestExecutionCaseResp`               |
| 修改用例明细     | POST     | `/cases/update`    | `QaTestExecutionController` | `QaTestExecutionCaseResp`               |
| 批量删除用例明细 | POST     | `/cases/delete`    | `QaTestExecutionController` | `null`                                  |

> 整体评估结论和评价描述接口由独立 Controller `QaAssessmentSummaryController` 提供，文档见 [assessment-summary-api.md](./assessment-summary-api.md)。
>
> 未执行及未通过用例明细还支持 Excel 批量导入：`POST /projects/quality-assessment/imports/excel?reportId=<reportId>&itemCode=test_execution_completed`（`QaImportController`），详见 4.6。
>
> 导入模板可通过 `GET /projects/quality-assessment/imports/template?itemCode=test_execution_completed`（`QaImportController`）下载，详见 4.7。

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

所有接口均通过 Query 参数 `reportId` 指定当前质量评估报告编号。指标相关接口的评估项编码由后端固定为 `test_execution_completed`，前端无需传 `itemCode`。指标与用例新增会校验报告存在且未删除，分页/详情查询按 `reportId` 过滤。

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

| 字段       | 类型    | 说明                  |
| ---------- | ------- | --------------------- |
| `records`  | Array   | 当前页数据            |
| `total`    | Integer | 满足条件的记录总数    |
| `page`     | Integer | 当前页码，从 `1` 开始 |
| `pageSize` | Integer | 每页条数              |

### 2.4 指标对象 `QaTestExecutionMetricResp`

| 字段                   | 类型    | 是否可能为 null | 说明                                                                 |
| ---------------------- | ------- | --------------- | -------------------------------------------------------------------- |
| `id`                   | Long    | 否              | 指标 ID                                                              |
| `reportId`             | String  | 否              | 质量评估报告编号                                                     |
| `metricName`           | String  | 否              | 指标/数据名称                                                        |
| `targetValue`          | String  | 是              | 目标值                                                               |
| `actualValue`          | String  | 是              | 实际值                                                               |
| `conclusion`           | String  | 否              | 评估结论：`Go` / `Go With Risk` / `Redirect` / `Reset`，空表示未评估 |
| `conclusionModifyFlag` | Integer | 否              | 评估结论是否人工修改：`0` 否，`1` 是                                 |
| `reasonRecord`         | String  | 是              | 原因说明及备案信息                                                   |
| `customFlag`           | Integer | 否              | 是否自定义：`0` 否（同步或初始化维护），`1` 是（人工新增默认值）     |
| `createBy`             | String  | 否              | 创建人（操作人中文名称）                                             |
| `createTime`           | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`                                 |
| `updateBy`             | String  | 是              | 最后修改人（操作人中文名称）                                         |
| `updateTime`           | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`                             |

> 说明：业务表 `qa_test_execution_metric` 已增加 `custom_flag` 列（`TINYINT NOT NULL DEFAULT 1`，是否自定义：0-否（同步或初始化维护），1-是（默认值），实体字段 `customFlag`）。首次查询自动初始化写入的行写 `0`，人工新增写 `1`，修改保留原值；该字段由服务端维护，`QaTestExecutionMetricResp` 已透出该字段，前端无需传参。

### 2.5 点灯卷积规则

每次指标新增、修改、删除后，服务端按固定评估项编码 `test_execution_completed` 自动执行一次公共点灯卷积：

| 条件                                     | 整体结论       |
| ---------------------------------------- | -------------- |
| 指标列表为空，或所有指标均未评估         | `Reset`        |
| 存在 `Redirect`（红灯）                  | `Redirect`     |
| 无 Redirect，存在 `Go With Risk`（黄灯） | `Go With Risk` |
| 只有 `Go`（绿灯）                        | `Go`           |

- 卷积结果写入 `qa_assessment_summary`，记录不存在时自动插入，并同步写入评估项名称、大类编码、大类名称与排序号（`sort_no`，取自 `QaItemCodeConstants.getSortNo()`）。
- 若整体结论已被人工修改（`conclusionModifyFlag=1`），卷积不再覆盖，保持人工结果。
- 卷积产生的结论变更会写入 `qa_operation_log`。
- 非定时任务（如指标新增、修改、删除，手动同步，人工修改评估项结论）在评估项卷积完成后立即刷新 `qa_report.conclusion`（报告整体评估结论）；定时任务同步时各模块只刷新评估项结论，待该报告全部模块同步完成后由任务统一刷新报告整体评估结论。

### 2.6 用例明细对象 `QaTestExecutionCaseResp`

| 字段              | 类型   | 是否可能为 null | 说明                                     |
| ----------------- | ------ | --------------- | ---------------------------------------- |
| `id`              | Long   | 否              | 用例明细 ID                              |
| `reportId`        | String | 否              | 质量评估报告编号                         |
| `caseNo`          | String | 否              | 用例编号                                 |
| `caseName`        | String | 是              | 用例名称                                 |
| `caseType`        | String | 是              | 用例类型                                 |
| `caseLevel`       | String | 是              | 用例级别                                 |
| `executionResult` | String | 是              | 用例执行结果（如未执行、不通过等）       |
| `remark`          | String | 是              | 备注                                     |
| `createBy`        | String | 否              | 创建人（操作人中文名称）                 |
| `createTime`      | String | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`     |
| `updateBy`        | String | 是              | 最后修改人（操作人中文名称）             |
| `updateTime`      | String | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss` |

### 2.7 通用错误响应

| `code`  | `messageCn`                                  | 触发场景                                |
| ------- | -------------------------------------------- | --------------------------------------- |
| `40001` | `质量评估报告不存在或已被删除`               | `reportId` 对应报告不存在               |
| `40001` | `测试执行指标不存在或已被删除`               | 指标详情/修改/删除时记录不存在          |
| `40001` | `新增测试执行指标失败`                       | 写入指标失败                            |
| `40001` | `修改测试执行指标失败，记录不存在或已被删除` | 修改时记录已被其他请求删除              |
| `40001` | `删除测试执行指标失败，记录不存在或已被删除` | 删除时记录已被其他请求删除              |
| `40001` | `测试执行用例不存在或已被删除`               | 用例详情/修改/删除时记录不存在          |
| `40001` | `新增测试执行用例失败`                       | 写入用例失败                            |
| `40001` | `修改测试执行用例失败，记录不存在或已被删除` | 修改用例时记录已被其他请求删除          |
| `40001` | `删除测试执行用例失败，记录不存在或已被删除` | 删除用例时记录已被其他请求删除          |
| `40001` | `记录测试执行操作日志失败`                   | 修改/删除时写操作日志失败，事务整体回滚 |
| `40001` | 具体校验提示                                 | 请求参数未通过校验                      |
| `403`   | `用户身份无效，无权限访问测试执行完成`       | 查询接口 token 缺失或无效               |
| `403`   | `用户身份无效，无权限维护测试执行完成`       | 新增/修改/删除接口 token 缺失或无效     |
| `500`   | `系统异常`                                   | 未被其他处理器捕获的系统异常            |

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
  "conclusion": "Go With Risk",
  "reasonRecord": "剩余 2 个用例未通过，已备案"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

请求体：

| 字段           | 类型   | 必填 | 说明                                                       |
| -------------- | ------ | ---- | ---------------------------------------------------------- |
| `metricName`   | String | 是   | 指标/数据名称，最大 255 字符                               |
| `targetValue`  | String | 否   | 目标值，最大 255 字符                                      |
| `actualValue`  | String | 否   | 实际值，最大 255 字符                                      |
| `conclusion`   | String | 否   | `Go` / `Go With Risk` / `Redirect` / `Reset`；空表示未评估 |
| `reasonRecord` | String | 否   | 原因说明及备案信息，最大 65535 字符                        |

服务端处理规则：

- `conclusion` 传入空白字符串时按未评估（`null`）保存。
- 新增成功后立即重新卷积，刷新 `qa_assessment_summary` 中 `test_execution_completed` 对应的整体结论，并联动刷新 `qa_report.conclusion`（报告整体评估结论）；定时任务由任务在全部模块完成后统一刷新报告结论。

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
    "conclusion": "Go With Risk",
    "conclusionModifyFlag": 0,
    "reasonRecord": "剩余 2 个用例未通过，已备案",
    "customFlag": 1,
    "createBy": "张三",
    "createTime": "2026-11-19 16:20:00",
    "updateBy": "张三",
    "updateTime": "2026-11-19 16:20:00"
  }
}
```

### 3.2 分页查询指标

```http
GET /projects/quality-assessment/test-executions/metrics/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

Query 参数：

| 参数       | 位置  | 类型    | 必填 | 说明                                |
| ---------- | ----- | ------- | ---- | ----------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                    |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数          |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

首次查询自动初始化：当报告内无有效指标数据时，服务端按评估项编码 `test_execution_completed` 从基础映射表 `qa_assessment_target_relation` 查询映射数据并批量写入 `qa_test_execution_metric`，随后返回初始化后的分页数据。映射规则：`metricName` 取 `target_cn_name`（为空时回退 `target_en_name`）；`targetValue` 取 `target_value`；其余字段留空（视为未评估）。业务表已有有效数据或映射表无该评估项数据时不做任何写入；初始化成功后按最新指标数据重新卷积整体灯色。

### 3.3 查询指标详情

```http
GET /projects/quality-assessment/test-executions/metrics/detail?reportId=QA20261119000001&id=101
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 指标 ID，须为正整数 |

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

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 指标 ID，须为正整数 |

请求体字段同“新增指标”，为全量覆盖。修改会记录 `qa_test_execution_log`（`resourceType=METRIC`、`operationType=UPDATE`，包含修改前/后完整快照），并重新卷积。

### 3.5 批量删除指标

```http
POST /projects/quality-assessment/test-executions/metrics/delete?reportId=QA20261119000001
Content-Type: application/json

[101, 102]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                   |
| ---------- | ----- | ---------- | ---- | -------------------------------------- |
| `reportId` | Query | String     | 是   | 质量评估报告编号                       |
| `ids`      | Body  | List<Long> | 是   | 指标 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条指标不存在、删除或日志写入失败，整批回滚。删除会为每条指标记录 `qa_test_execution_log`（`resourceType=METRIC`、`operationType=DELETE`，包含删除前完整快照），整批删除完成后按固定编码 `test_execution_completed` 重新卷积一次。

## 4. 未执行及未通过用例明细接口

> 以下接口位于 `QaTestExecutionController`，用于维护《未执行及未通过用例明细》。仅记录用例信息，不参与点灯卷积；修改与删除会写入共享日志表 `qa_test_execution_log`（`resourceType=CASE`）。

### 4.1 新增用例明细

```http
POST /projects/quality-assessment/test-executions/cases/add?reportId=QA20261119000001
Content-Type: application/json

{
  "caseNo": "TC-001",
  "caseName": "登录功能用例",
  "caseType": "功能",
  "caseLevel": "P1",
  "executionResult": "未执行",
  "remark": "本轮未覆盖"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

请求体：

| 字段              | 类型   | 必填 | 说明                       |
| ----------------- | ------ | ---- | -------------------------- |
| `caseNo`          | String | 是   | 用例编号，最大 128 字符    |
| `caseName`        | String | 否   | 用例名称，最大 255 字符    |
| `caseType`        | String | 否   | 用例类型，最大 64 字符     |
| `caseLevel`       | String | 否   | 用例级别，最大 64 字符     |
| `executionResult` | String | 否   | 用例执行结果，最大 64 字符 |
| `remark`          | String | 否   | 备注，最大 65535 字符      |

服务端处理规则：

- 新增前校验报告存在且未删除。
- `caseNo` 统一去除首尾空白；新增不写操作日志。
- 新增不触发点灯卷积。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 201,
    "reportId": "QA20261119000001",
    "caseNo": "TC-001",
    "caseName": "登录功能用例",
    "caseType": "功能",
    "caseLevel": "P1",
    "executionResult": "未执行",
    "remark": "本轮未覆盖",
    "createBy": "张三",
    "createTime": "2026-11-23 10:00:00",
    "updateBy": "张三",
    "updateTime": "2026-11-23 10:00:00"
  }
}
```

### 4.2 分页查询用例明细

```http
GET /projects/quality-assessment/test-executions/cases/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                                |
| ---------- | ----- | ------- | ---- | ----------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                    |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数          |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

### 4.3 查询用例明细详情

```http
GET /projects/quality-assessment/test-executions/cases/detail?reportId=QA20261119000001&id=201
```

| 参数       | 位置  | 类型   | 必填 | 说明                    |
| ---------- | ----- | ------ | ---- | ----------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号        |
| `id`       | Query | Long   | 是   | 用例明细 ID，须为正整数 |

### 4.4 修改用例明细

```http
POST /projects/quality-assessment/test-executions/cases/update?reportId=QA20261119000001&id=201
Content-Type: application/json

{
  "caseNo": "TC-001",
  "caseName": "登录功能用例",
  "caseType": "功能",
  "caseLevel": "P1",
  "executionResult": "不通过",
  "remark": "登录失败"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                    |
| ---------- | ----- | ------ | ---- | ----------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号        |
| `id`       | Query | Long   | 是   | 用例明细 ID，须为正整数 |

请求体字段同“新增用例明细”，为全量覆盖。修改会记录 `qa_test_execution_log`（`resourceType=CASE`、`operationType=UPDATE`，包含修改前/后完整快照），不触发点灯卷积。

### 4.5 批量删除用例明细

```http
POST /projects/quality-assessment/test-executions/cases/delete?reportId=QA20261119000001
Content-Type: application/json

[201, 202]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                       |
| ---------- | ----- | ---------- | ---- | ------------------------------------------ |
| `reportId` | Query | String     | 是   | 质量评估报告编号                           |
| `ids`      | Body  | List<Long> | 是   | 用例明细 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条用例不存在、删除或日志写入失败，整批回滚。删除会为每条用例记录 `qa_test_execution_log`（`resourceType=CASE`、`operationType=DELETE`，包含删除前完整快照），不触发点灯卷积。

### 4.6 导入未执行及未通过用例明细（Excel）

```http
POST /projects/quality-assessment/imports/excel?reportId=QA20261119000001&itemCode=test_execution_completed
Content-Type: multipart/form-data

file=<未执行及未通过用例明细.xlsx>
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明                              |
| ---------- | ----- | ------ | ---- | --------------------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号                  |
| `itemCode` | Query | String | 是   | 固定传 `test_execution_completed` |

Form 参数：

| 参数   | 类型          | 必填 | 说明                       |
| ------ | ------------- | ---- | -------------------------- |
| `file` | MultipartFile | 是   | `.xlsx` 或 `.xls` 格式文件 |

Excel 模板列（第 1 行为表头，列名与顺序必须与模板一致）：

| 列名         | 必填 | 对应字段          | 长度上限 | 取值说明                         |
| ------------ | ---- | ----------------- | -------- | -------------------------------- |
| 用例编号     | 是   | `caseNo`          | 128      | -                                |
| 用例名称     | 否   | `caseName`        | 255      | -                                |
| 用例类型     | 否   | `caseType`        | 64       | 功能、性能、安全、可靠性、兼容性 |
| 用例级别     | 否   | `caseLevel`       | 64       | P0、P1、P2、P3                   |
| 用例执行结果 | 否   | `executionResult` | 64       | 未执行、不通过                   |
| 备注         | 否   | `remark`          | 65535    | -                                |

服务端处理规则：

- 导入前校验写权限与报告存在且未删除。
- 导入前校验表头：第 1 行表头名称与顺序必须与模板一致，否则返回 `40001` 并提示具体列，避免表头不一致导致字段被静默忽略、导入后显示为空。
- 导入前逐行校验字段长度，超长时返回 `40001`，提示 `第<N>行用例编号长度不能超过128` 等，避免写入数据库报错。
- 整行全空的数据行自动跳过；`用例编号` 为空时返回 `40001`，提示对应 Excel 行号。
- 所有文本去除首尾空白，空白单元格按 `null` 保存。
- 采用「先整批校验、后批量落库」：先完成全部数据行的校验与转换，校验全部通过后才执行入库，任一行失败整批失败，不会出现部分数据已入库；导入不写操作日志，不触发点灯卷积。
- 落库使用多值 `INSERT` 批量写入，每批最多 `2000` 条。
- 返回值为成功导入的行数。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": 2
}
```

### 4.7 下载导入模板（Excel）

```http
GET /projects/quality-assessment/imports/template?itemCode=test_execution_completed
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明                              |
| ---------- | ----- | ------ | ---- | --------------------------------- |
| `itemCode` | Query | String | 是   | 固定传 `test_execution_completed` |

响应说明：

- 响应为 `.xlsx` 二进制流，`Content-Type` 为 `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`。
- 响应头 `Content-Disposition: attachment;filename=<URL 编码后的模板名>.xlsx`，模板文件名为 `未执行及未通过用例明细.xlsx`。
- 模板仅包含第 1 行表头，列与 4.6 的模板列一致；用户填写后通过 4.6 导入接口上传。
- 模板仅对 `状态`、`是否遗留` 列内置下拉数据验证，用例模板各字段均为自由填写。
- `itemCode` 为空或不在支持范围内时返回 `40001`。

## 5. 操作日志说明

| 日志表                  | 记录范围                                                                                                                                                                                                               |
| ----------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `qa_test_execution_log` | 指标与用例明细的修改、删除操作：指标 `resourceType=METRIC`，用例明细 `resourceType=CASE`；保存修改前完整快照与修改后快照（删除时 `newData` 为空）                                                                      |
| `qa_operation_log`      | 本模块指标卷积更新 `qa_assessment_summary` 时记录，`resource_type` 与 `item_code` 使用固定编码 `test_execution_completed`；整体评估结论的人工修改与回退日志见 [assessment-summary-api.md](./assessment-summary-api.md) |
