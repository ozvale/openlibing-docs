# 质量评估遗留ISSUE问题接口文档（前端联调）

> 适用范围：质量评估“遗留ISSUE问题”模块（`QaOutstandingIssueController`）的《遗留ISSUE问题指标》与《遗留ISSUE问题影响评估》两个子模块的**新增、分页查询、详情查询、修改、批量删除**能力，以及影响评估的 **Excel 导入与模板下载** 能力（位于 `QaImportController`），共 12 个接口。
>
> 指标子模块的评估项编码由后端固定为 `outstanding_issue_problem`（对应 `QaItemCodeConstants.OUTSTANDING_ISSUE_PROBLEM.getItemCode()` 与 `getModuleName()`），前端无需传入 `itemCode`。影响评估子模块不参与点灯卷积。整体评估结论和评价描述接口由全部原子项共用，前端**必须传入 `itemCode`**，详见 [assessment-summary-api.md](./assessment-summary-api.md)。

## 1. 接口清单

遗留ISSUE问题接口基础路径：`/projects/quality-assessment/outstanding-issues`

| 功能             | 请求方式 | 相对路径           | 成功时 `data` 类型                         |
| ---------------- | -------- | ------------------ | ------------------------------------------ |
| 新增指标         | POST     | `/metrics/add`     | `QaOutstandingIssueMetricResp`             |
| 分页查询指标     | GET      | `/metrics/getPage` | `PageResult<QaOutstandingIssueMetricResp>` |
| 查询指标详情     | GET      | `/metrics/detail`  | `QaOutstandingIssueMetricResp`             |
| 修改指标         | POST     | `/metrics/update`  | `QaOutstandingIssueMetricResp`             |
| 批量删除指标     | POST     | `/metrics/delete`  | `null`                                     |
| 新增影响评估     | POST     | `/impacts/add`     | `QaOutstandingIssueImpactResp`             |
| 分页查询影响评估 | GET      | `/impacts/getPage` | `PageResult<QaOutstandingIssueImpactResp>` |
| 查询影响评估详情 | GET      | `/impacts/detail`  | `QaOutstandingIssueImpactResp`             |
| 修改影响评估     | POST     | `/impacts/update`  | `QaOutstandingIssueImpactResp`             |
| 批量删除影响评估 | POST     | `/impacts/delete`  | `null`                                     |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

所有接口均通过 Query 参数 `reportId` 指定当前质量评估报告编号。指标与影响评估的新增会校验报告存在且未删除；分页/详情查询按 `reportId` 过滤，仅返回未删除数据。

> 影响评估还支持 Excel 批量导入：`POST /projects/quality-assessment/imports/excel?reportId=<reportId>&itemCode=outstanding_issue_problem`（`QaImportController`），详见 4.6。
>
> 导入模板可通过 `GET /projects/quality-assessment/imports/template?itemCode=outstanding_issue_problem`（`QaImportController`）下载，详见 4.7。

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

### 2.4 指标对象 `QaOutstandingIssueMetricResp`

| 字段                   | 类型    | 是否可能为 null | 说明                                                                 |
| ---------------------- | ------- | --------------- | -------------------------------------------------------------------- |
| `id`                   | Long    | 否              | 指标 ID                                                              |
| `reportId`             | String  | 否              | 质量评估报告编号                                                     |
| `metricName`           | String  | 否              | 指标/数据名称                                                        |
| `targetValue`          | String  | 是              | 目标值                                                               |
| `actualValue`          | String  | 是              | 实际值                                                               |
| `conclusion`           | String  | 是              | 评估结论：`Go` / `Go With Risk` / `Redirect` / `Reset`，空表示未评估 |
| `conclusionModifyFlag` | Integer | 否              | 评估结论是否人工修改：`0` 否，`1` 是                                 |
| `reasonRecord`         | String  | 是              | 原因说明及备案信息                                                   |
| `customFlag`           | Integer | 否              | 是否自定义：`0` 否（同步或初始化维护），`1` 是（人工新增默认值）     |
| `createBy`             | String  | 否              | 创建人（操作人中文名称）                                             |
| `createTime`           | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`                                 |
| `updateBy`             | String  | 是              | 最后修改人（操作人中文名称）                                         |
| `updateTime`           | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`                             |

> 说明：业务表 `qa_residual_issue_metric` 已增加 `custom_flag` 列（`TINYINT NOT NULL DEFAULT 1`，是否自定义：0-否（同步或初始化维护），1-是（默认值），实体字段 `customFlag`）。首次查询自动初始化写入的行写 `0`，人工新增写 `1`，修改保留原值；该字段由服务端维护，`QaOutstandingIssueMetricResp` 已透出该字段，前端无需传参。

### 2.5 影响评估对象 `QaOutstandingIssueImpactResp`

| 字段               | 类型    | 是否可能为 null | 说明                                     |
| ------------------ | ------- | --------------- | ---------------------------------------- |
| `id`               | Long    | 否              | 影响评估 ID                              |
| `reportId`         | String  | 否              | 质量评估报告编号                         |
| `issueNo`          | String  | 否              | ISSUE 编号                               |
| `issueDescription` | String  | 是              | 问题描述                                 |
| `priority`         | String  | 是              | 优先级                                   |
| `status`           | String  | 是              | 状态：`OPEN` / `CLOSE`                   |
| `residualFlag`     | Integer | 是              | 是否遗留：`0` 否，`1` 是                 |
| `ccbReviewOpinion` | String  | 是              | CCB 评审意见                             |
| `impactAssessment` | String  | 是              | 影响评估                                 |
| `actionPlan`       | String  | 是              | 措施及计划                               |
| `createBy`         | String  | 否              | 创建人（操作人中文名称）                 |
| `createTime`       | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`     |
| `updateBy`         | String  | 是              | 最后修改人（操作人中文名称）             |
| `updateTime`       | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss` |

### 2.6 点灯卷积规则

每次指标新增、修改、删除后，服务端按固定评估项编码 `outstanding_issue_problem` 自动执行一次公共点灯卷积：

| 条件                                     | 整体结论       |
| ---------------------------------------- | -------------- |
| 指标列表为空，或所有指标均未评估         | `Reset`        |
| 存在 `Redirect`（红灯）                  | `Redirect`     |
| 无 Redirect，存在 `Go With Risk`（黄灯） | `Go With Risk` |
| 只有 `Go`（绿灯）                        | `Go`           |

- 卷积结果写入 `qa_assessment_summary`，记录不存在时自动插入。
- 若整体结论已被人工修改（`conclusionModifyFlag=1`），卷积不再覆盖，保持人工结果。
- 卷积产生的结论变更会写入 `qa_operation_log`。
- 影响评估子模块不参与卷积。

### 2.7 通用错误响应

| `code`  | `messageCn`                                           | 触发场景                                |
| ------- | ----------------------------------------------------- | --------------------------------------- |
| `40001` | `质量评估报告不存在或已被删除`                        | `reportId` 对应报告不存在               |
| `40001` | `遗留ISSUE问题指标不存在或已被删除`                   | 指标详情/修改/删除时记录不存在          |
| `40001` | `新增遗留ISSUE问题指标失败`                           | 写入指标失败                            |
| `40001` | `修改遗留ISSUE问题指标失败，记录不存在或已被删除`     | 修改时记录已被其他请求删除              |
| `40001` | `删除遗留ISSUE问题指标失败，记录不存在或已被删除`     | 删除时记录已被其他请求删除              |
| `40001` | `遗留ISSUE问题影响评估不存在或已被删除`               | 影响评估详情/修改/删除时记录不存在      |
| `40001` | `新增遗留ISSUE问题影响评估失败`                       | 写入影响评估失败                        |
| `40001` | `修改遗留ISSUE问题影响评估失败，记录不存在或已被删除` | 修改影响评估时记录已被其他请求删除      |
| `40001` | `删除遗留ISSUE问题影响评估失败，记录不存在或已被删除` | 删除影响评估时记录已被其他请求删除      |
| `40001` | `记录遗留ISSUE问题操作日志失败`                       | 修改/删除时写操作日志失败，事务整体回滚 |
| `40001` | 具体校验提示                                          | 请求参数未通过校验                      |
| `403`   | `用户身份无效，无权限访问遗留ISSUE问题`               | 查询接口 token 缺失或无效               |
| `403`   | `用户身份无效，无权限维护遗留ISSUE问题`               | 新增/修改/删除接口 token 缺失或无效     |
| `500`   | `系统异常`                                            | 未被其他处理器捕获的系统异常            |

错误响应示例：

```json
{
  "code": 40001,
  "messageCn": "遗留ISSUE问题指标不存在或已被删除",
  "messageEn": "params invalid",
  "data": null
}
```

## 3. 遗留ISSUE问题指标接口

### 3.1 新增指标

```http
POST /projects/quality-assessment/outstanding-issues/metrics/add?reportId=QA20261119000001
Content-Type: application/json

{
  "metricName": "遗留ISSUE关闭率",
  "targetValue": "100%",
  "actualValue": "90%",
  "conclusion": "Go With Risk",
  "reasonRecord": "剩余 2 个遗留 ISSUE 已制定闭环计划"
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
- 新增成功后立即重新卷积，刷新 `qa_assessment_summary` 中 `outstanding_issue_problem` 对应的整体结论，并联动刷新 `qa_report.conclusion`（报告整体评估结论）；定时任务由任务在全部模块完成后统一刷新报告结论。
- 新增不写操作日志。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 301,
    "reportId": "QA20261119000001",
    "metricName": "遗留ISSUE关闭率",
    "targetValue": "100%",
    "actualValue": "90%",
    "conclusion": "Go With Risk",
    "conclusionModifyFlag": 0,
    "reasonRecord": "剩余 2 个遗留 ISSUE 已制定闭环计划",
    "customFlag": 1,
    "createBy": "张三",
    "createTime": "2026-11-23 16:00:00",
    "updateBy": "张三",
    "updateTime": "2026-11-23 16:00:00"
  }
}
```

### 3.2 分页查询指标

```http
GET /projects/quality-assessment/outstanding-issues/metrics/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                                |
| ---------- | ----- | ------- | ---- | ----------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                    |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数          |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

首次查询自动初始化：当报告内无有效指标数据时，服务端按评估项编码 `outstanding_issue_problem` 从基础映射表 `qa_assessment_target_relation` 查询映射数据并批量写入 `qa_residual_issue_metric`，随后返回初始化后的分页数据。映射规则：`metricName` 取 `target_cn_name`（为空时回退 `target_en_name`）；`targetValue` 取 `target_value`；其余字段留空（视为未评估）。业务表已有有效数据或映射表无该评估项数据时不做任何写入；初始化成功后按最新指标数据重新卷积整体灯色。

### 3.3 查询指标详情

```http
GET /projects/quality-assessment/outstanding-issues/metrics/detail?reportId=QA20261119000001&id=301
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 指标 ID，须为正整数 |

### 3.4 修改指标

```http
POST /projects/quality-assessment/outstanding-issues/metrics/update?reportId=QA20261119000001&id=301
Content-Type: application/json

{
  "metricName": "遗留ISSUE关闭率",
  "targetValue": "100%",
  "actualValue": "100%",
  "conclusion": "Go",
  "reasonRecord": "遗留 ISSUE 已全部关闭"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 指标 ID，须为正整数 |

请求体字段同“新增指标”，为全量覆盖。修改会记录 `qa_outstanding_issue_log`（`resourceType=METRIC`、`operationType=UPDATE`，包含修改前/后完整快照），并重新卷积。

### 3.5 批量删除指标

```http
POST /projects/quality-assessment/outstanding-issues/metrics/delete?reportId=QA20261119000001
Content-Type: application/json

[301, 302]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                   |
| ---------- | ----- | ---------- | ---- | -------------------------------------- |
| `reportId` | Query | String     | 是   | 质量评估报告编号                       |
| `ids`      | Body  | List<Long> | 是   | 指标 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条指标不存在、删除或日志写入失败，整批回滚。删除会为每条指标记录 `qa_outstanding_issue_log`（`resourceType=METRIC`、`operationType=DELETE`，包含删除前完整快照），整批删除完成后按固定编码 `outstanding_issue_problem` 重新卷积一次。

## 4. 遗留ISSUE问题影响评估接口

> 影响评估子模块用于维护《遗留ISSUE问题影响评估》，仅记录 ISSUE 信息，不参与点灯卷积；修改与删除会写入共享日志表 `qa_outstanding_issue_log`（`resourceType=IMPACT`）。

### 4.1 新增影响评估

```http
POST /projects/quality-assessment/outstanding-issues/impacts/add?reportId=QA20261119000001
Content-Type: application/json

{
  "issueNo": "ISSUE-2026-001",
  "issueDescription": "高并发场景偶现超时",
  "priority": "P1",
  "status": "OPEN",
  "residualFlag": 1,
  "ccbReviewOpinion": "同意遗留到下一版本解决",
  "impactAssessment": "对核心业务无影响，仅影响统计报表",
  "actionPlan": "下一版本 12 月 15 日前完成优化"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

请求体：

| 字段               | 类型    | 必填 | 说明                           |
| ------------------ | ------- | ---- | ------------------------------ |
| `issueNo`          | String  | 是   | ISSUE 编号，最大 128 字符      |
| `issueDescription` | String  | 否   | 问题描述，最大 65535 字符      |
| `priority`         | String  | 否   | 优先级，最大 32 字符           |
| `status`           | String  | 否   | `OPEN` / `CLOSE`；空表示未填写 |
| `residualFlag`     | Integer | 否   | 是否遗留：`0` 否，`1` 是       |
| `ccbReviewOpinion` | String  | 否   | CCB 评审意见，最大 65535 字符  |
| `impactAssessment` | String  | 否   | 影响评估，最大 65535 字符      |
| `actionPlan`       | String  | 否   | 措施及计划，最大 65535 字符    |

服务端处理规则：

- 新增前校验报告存在且未删除。
- `issueNo` 统一去除首尾空白；`status` 传入空白字符串时按未填写（`null`）保存。
- 新增不写操作日志，不触发点灯卷积。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 401,
    "reportId": "QA20261119000001",
    "issueNo": "ISSUE-2026-001",
    "issueDescription": "高并发场景偶现超时",
    "priority": "P1",
    "status": "OPEN",
    "residualFlag": 1,
    "ccbReviewOpinion": "同意遗留到下一版本解决",
    "impactAssessment": "对核心业务无影响，仅影响统计报表",
    "actionPlan": "下一版本 12 月 15 日前完成优化",
    "createBy": "张三",
    "createTime": "2026-11-23 16:00:00",
    "updateBy": "张三",
    "updateTime": "2026-11-23 16:00:00"
  }
}
```

### 4.2 分页查询影响评估

```http
GET /projects/quality-assessment/outstanding-issues/impacts/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                                |
| ---------- | ----- | ------- | ---- | ----------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                    |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数          |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

### 4.3 查询影响评估详情

```http
GET /projects/quality-assessment/outstanding-issues/impacts/detail?reportId=QA20261119000001&id=401
```

| 参数       | 位置  | 类型   | 必填 | 说明                    |
| ---------- | ----- | ------ | ---- | ----------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号        |
| `id`       | Query | Long   | 是   | 影响评估 ID，须为正整数 |

### 4.4 修改影响评估

```http
POST /projects/quality-assessment/outstanding-issues/impacts/update?reportId=QA20261119000001&id=401
Content-Type: application/json

{
  "issueNo": "ISSUE-2026-001",
  "issueDescription": "高并发场景偶现超时",
  "priority": "P1",
  "status": "CLOSE",
  "residualFlag": 0,
  "ccbReviewOpinion": "已解决，无需遗留",
  "impactAssessment": "无影响",
  "actionPlan": "已完成优化并验证"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                    |
| ---------- | ----- | ------ | ---- | ----------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号        |
| `id`       | Query | Long   | 是   | 影响评估 ID，须为正整数 |

请求体字段同“新增影响评估”，为全量覆盖。修改会记录 `qa_outstanding_issue_log`（`resourceType=IMPACT`、`operationType=UPDATE`，包含修改前/后完整快照），不触发点灯卷积。

### 4.5 批量删除影响评估

```http
POST /projects/quality-assessment/outstanding-issues/impacts/delete?reportId=QA20261119000001
Content-Type: application/json

[401, 402]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                       |
| ---------- | ----- | ---------- | ---- | ------------------------------------------ |
| `reportId` | Query | String     | 是   | 质量评估报告编号                           |
| `ids`      | Body  | List<Long> | 是   | 影响评估 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条不存在、删除或日志写入失败，整批回滚。删除会为每条记录 `qa_outstanding_issue_log`（`resourceType=IMPACT`、`operationType=DELETE`，包含删除前完整快照），不触发点灯卷积。

### 4.6 导入遗留ISSUE问题影响评估（Excel）

```http
POST /projects/quality-assessment/imports/excel?reportId=QA20261119000001&itemCode=outstanding_issue_problem
Content-Type: multipart/form-data

file=<遗留ISSUE问题影响评估.xlsx>
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明                               |
| ---------- | ----- | ------ | ---- | ---------------------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号                   |
| `itemCode` | Query | String | 是   | 固定传 `outstanding_issue_problem` |

Form 参数：

| 参数   | 类型          | 必填 | 说明                       |
| ------ | ------------- | ---- | -------------------------- |
| `file` | MultipartFile | 是   | `.xlsx` 或 `.xls` 格式文件 |

Excel 模板列（第 1 行为表头，列名与顺序必须与模板一致）：

| 列名        | 必填 | 对应字段           | 长度上限 | 取值说明                                                                      |
| ----------- | ---- | ------------------ | -------- | ----------------------------------------------------------------------------- |
| ISSUE       | 是   | `issueNo`          | 128      | ISSUE 编号                                                                    |
| 问题描述    | 否   | `issueDescription` | 65535    |                                                                               |
| 优先级      | 否   | `priority`         | 32       | P0、P1、P2、P3                                                                |
| 状态        | 否   | `status`           | 32       | OPEN、CLOSE；`Open` → `OPEN`，`Close` → `CLOSE`，不区分大小写，其他值导入失败 |
| 是否遗留    | 否   | `residualFlag`     | -        | 是、否；`是` → `1`，`否` → `0`，其他值导入失败                                |
| CCB评审意见 | 否   | `ccbReviewOpinion` | 65535    |                                                                               |
| 影响评估    | 否   | `impactAssessment` | 65535    |                                                                               |
| 措施及计划  | 否   | `actionPlan`       | 65535    |                                                                               |

服务端处理规则：

- 导入前校验写权限与报告存在且未删除。
- 导入前校验表头：第 1 行表头名称与顺序必须与模板一致，否则返回 `40001` 并提示具体列，避免表头不一致导致字段被静默忽略、导入后显示为空。
- 导入前逐行校验字段长度，超长时返回 `40001`，提示 `第<N>行ISSUE编号长度不能超过128` 等，避免写入数据库报错。
- 数据行数不能超过 `50000` 行，超过时返回 `40001` 并提示 `Excel数据行数不能超过50000行`；行数在解析阶段边读边计数，超过上限立即中止解析。
- 整行全空的数据行自动跳过；`ISSUE` 为空时返回 `40001`，提示对应 Excel 行号。
- 状态与是否遗留按上表转换，无法识别的值整批导入失败并返回行号：`第<N>行状态只能为OPEN或CLOSE`、`第<N>行是否遗留只能为是或否`；字段为空或空白时按未填写处理，允许导入。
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
GET /projects/quality-assessment/imports/template?itemCode=outstanding_issue_problem
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明                               |
| ---------- | ----- | ------ | ---- | ---------------------------------- |
| `itemCode` | Query | String | 是   | 固定传 `outstanding_issue_problem` |

响应说明：

- 响应为 `.xlsx` 二进制流，`Content-Type` 为 `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`。
- 响应头 `Content-Disposition: attachment;filename=<URL 编码后的模板名>.xlsx`，模板文件名为 `遗留ISSUE问题影响评估.xlsx`。
- 模板仅包含第 1 行表头，列与 4.6 的模板列一致；用户填写后通过 4.6 导入接口上传。
- 模板仅对 `状态`、`是否遗留` 列内置下拉数据验证，取值与列表页下拉一致；其余字段自由填写。
- `itemCode` 为空或不在支持范围内时返回 `40001`。

## 5. 操作日志说明

| 日志表                     | 记录范围                                                                                                                                            |
| -------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| `qa_outstanding_issue_log` | 指标与影响评估的修改、删除操作：指标 `resourceType=METRIC`，影响评估 `resourceType=IMPACT`；保存修改前完整快照与修改后快照（删除时 `newData` 为空） |
| `qa_operation_log`         | 本模块自动卷积 `qa_assessment_summary` 时的整体结论操作，`resource_type` 与 `item_code` 使用固定编码 `outstanding_issue_problem`                    |
