# 质量评估资料评估接口文档（前端联调）

> 适用范围：质量评估“资料评估”模块（`QaDocumentationController`）的《资料评估》与《资料遗留ISSUE影响分析》两个子模块的**新增、分页查询、详情查询、修改、批量删除**能力，共 10 个接口。
>
> 评估记录子模块的评估项编码由后端固定为 `material`（对应 `QaItemCodeConstants.MATERIAL.getItemCode()` 与 `getModuleName()`），前端无需传入 `itemCode`。影响分析子模块不参与点灯卷积。整体评估结论和评价描述接口由全部原子项共用，前端**必须传入 `itemCode`**，详见 [test-execution-api.md](./test-execution-api.md) 第 5 节。

## 1. 接口清单

资料评估接口基础路径：`/projects/quality-assessment/documentation`

| 功能                 | 请求方式 | 相对路径                | 成功时 `data` 类型                        |
| -------------------- | -------- | ----------------------- | ----------------------------------------- |
| 新增评估             | POST     | `/assessments/add`      | `QaDocumentationAssessmentResp`           |
| 分页查询评估         | GET      | `/assessments/getPage`  | `PageResult<QaDocumentationAssessmentResp>` |
| 查询评估详情         | GET      | `/assessments/detail`   | `QaDocumentationAssessmentResp`           |
| 修改评估             | POST     | `/assessments/update`   | `QaDocumentationAssessmentResp`           |
| 批量删除评估         | POST     | `/assessments/delete`   | `null`                                    |
| 新增影响分析         | POST     | `/issue-impacts/add`    | `QaDocumentationImpactResp`               |
| 分页查询影响分析     | GET      | `/issue-impacts/getPage`| `PageResult<QaDocumentationImpactResp>`   |
| 查询影响分析详情     | GET      | `/issue-impacts/detail` | `QaDocumentationImpactResp`               |
| 修改影响分析         | POST     | `/issue-impacts/update` | `QaDocumentationImpactResp`               |
| 批量删除影响分析     | POST     | `/issue-impacts/delete` | `null`                                    |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

所有接口均通过 Query 参数 `reportId` 指定当前质量评估报告编号。评估与影响分析的新增会校验报告存在且未删除；分页/详情查询按 `reportId` 过滤，仅返回未删除数据。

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

### 2.4 评估对象 `QaDocumentationAssessmentResp`

| 字段                     | 类型    | 是否可能为 null | 说明                                              |
| ------------------------ | ------- | --------------- | ------------------------------------------------- |
| `id`                     | Long    | 否              | 评估 ID                                           |
| `reportId`               | String  | 否              | 质量评估报告编号                                  |
| `assessmentItem`         | String  | 否              | 评估项                                            |
| `assessmentContent`      | String  | 是              | 评估内容                                          |
| `conclusion`             | String  | 是              | 评估结论：`Go` / `Go With Risk` / `Redirect` / `Reset`，空表示未评估 |
| `conclusionModifyFlag`   | Integer | 否              | 评估结论是否人工修改：`0` 否，`1` 是               |
| `evaluationDescription`  | String  | 是              | 评价说明                                          |
| `descriptionModifyFlag`  | Integer | 否              | 评价说明是否人工修改：`0` 否，`1` 是               |
| `createBy`               | String  | 否              | 创建人用户 ID                                     |
| `createTime`             | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`              |
| `updateBy`               | String  | 是              | 最后修改人用户 ID                                 |
| `updateTime`             | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`          |

### 2.5 影响分析对象 `QaDocumentationImpactResp`

| 字段               | 类型   | 是否可能为 null | 说明                                 |
| ------------------ | ------ | --------------- | ------------------------------------ |
| `id`               | Long   | 否              | 影响分析 ID                          |
| `reportId`         | String | 否              | 质量评估报告编号                     |
| `issueNo`          | String | 否              | ISSUE 编号                           |
| `issueDescription` | String | 是              | 问题描述                             |
| `priority`         | String | 是              | 优先级                               |
| `status`           | String | 是              | 状态：`OPEN` / `CLOSED` / `DELAYED`  |
| `resultImpact`     | String | 是              | 结果影响                             |
| `causeAnalysis`    | String | 是              | 原因分析                             |
| `createBy`         | String | 否              | 创建人用户 ID                        |
| `createTime`       | String | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss` |
| `updateBy`         | String | 是              | 最后修改人用户 ID                    |
| `updateTime`       | String | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss` |

### 2.6 点灯卷积规则

每次评估新增、修改、删除后，服务端按固定评估项编码 `material` 自动执行一次公共点灯卷积：

| 条件                                     | 整体结论 |
| ---------------------------------------- | -------- |
| 评估列表为空，或所有评估均未评估         | `Reset`      |
| 存在 `Redirect`（红灯）                  | `Redirect`   |
| 无 Redirect，存在 `Go With Risk`（黄灯） | `Go With Risk` |
| 只有 `Go`（绿灯）                        | `Go`         |

- 卷积结果写入 `qa_assessment_summary`，记录不存在时自动插入。
- 若整体结论已被人工修改（`conclusionModifyFlag=1`），卷积不再覆盖，保持人工结果。
- 卷积产生的结论变更会写入 `qa_operation_log`。
- 影响分析子模块不参与卷积。

### 2.7 通用错误响应

| `code`  | `messageCn`                                        | 触发场景                                 |
| ------- | -------------------------------------------------- | ---------------------------------------- |
| `40001` | `质量评估报告不存在或已被删除`                     | `reportId` 对应报告不存在                 |
| `40001` | `资料评估记录不存在或已被删除`                     | 评估详情/修改/删除时记录不存在            |
| `40001` | `新增资料评估失败`                                 | 写入评估失败                             |
| `40001` | `修改资料评估失败，记录不存在或已被删除`           | 修改时记录已被其他请求删除                |
| `40001` | `删除资料评估失败，记录不存在或已被删除`           | 删除时记录已被其他请求删除                |
| `40001` | `资料遗留ISSUE影响分析记录不存在或已被删除`        | 影响分析详情/修改/删除时记录不存在        |
| `40001` | `新增资料遗留ISSUE影响分析失败`                    | 写入影响分析失败                         |
| `40001` | `修改资料遗留ISSUE影响分析失败，记录不存在或已被删除` | 修改影响分析时记录已被其他请求删除    |
| `40001` | `删除资料遗留ISSUE影响分析失败，记录不存在或已被删除` | 删除影响分析时记录已被其他请求删除    |
| `40001` | `记录资料评估操作日志失败`                         | 修改/删除时写操作日志失败，事务整体回滚  |
| `40001` | 具体校验提示                                       | 请求参数未通过校验                       |
| `403`   | `用户身份无效，无权限访问资料评估`                 | 查询接口 token 缺失或无效                |
| `403`   | `用户身份无效，无权限维护资料评估`                 | 新增/修改/删除接口 token 缺失或无效      |
| `500`   | `系统异常`                                         | 未被其他处理器捕获的系统异常             |

错误响应示例：

```json
{
  "code": 40001,
  "messageCn": "资料评估记录不存在或已被删除",
  "messageEn": "params invalid",
  "data": null
}
```

## 3. 资料评估接口

### 3.1 新增评估

```http
POST /projects/quality-assessment/documentation/assessments/add?reportId=QA20261119000001
Content-Type: application/json

{
  "assessmentItem": "用户手册",
  "assessmentContent": "用户手册已按最新版本功能完成更新",
  "conclusion": "Go",
  "evaluationDescription": "文档评审通过"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

请求体：

| 字段                    | 类型   | 必填 | 说明                                                      |
| ----------------------- | ------ | ---- | --------------------------------------------------------- |
| `assessmentItem`        | String | 是   | 评估项，最大 255 字符                                     |
| `assessmentContent`     | String | 否   | 评估内容，最大 65535 字符                                 |
| `conclusion`            | String | 否   | `Go` / `Go With Risk` / `Redirect` / `Reset`；空表示未评估 |
| `evaluationDescription` | String | 否   | 评价说明，最大 65535 字符                                 |

服务端处理规则：

- `assessmentItem` 统一去除首尾空白；`conclusion` 传入空白字符串时按未评估（`null`）保存。
- 新增时 `conclusionModifyFlag`、`descriptionModifyFlag` 固定为 `0`。
- 新增成功后立即重新卷积，刷新 `qa_assessment_summary` 中 `material` 对应的整体结论。
- 新增不写操作日志。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 701,
    "reportId": "QA20261119000001",
    "assessmentItem": "用户手册",
    "assessmentContent": "用户手册已按最新版本功能完成更新",
    "conclusion": "Go",
    "conclusionModifyFlag": 0,
    "evaluationDescription": "文档评审通过",
    "descriptionModifyFlag": 0,
    "createBy": "user-1",
    "createTime": "2026-11-23 18:00:00",
    "updateBy": "user-1",
    "updateTime": "2026-11-23 18:00:00"
  }
}
```

### 3.2 分页查询评估

```http
GET /projects/quality-assessment/documentation/assessments/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                               |
| ---------- | ----- | ------- | ---- | ---------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                   |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数         |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

### 3.3 查询评估详情

```http
GET /projects/quality-assessment/documentation/assessments/detail?reportId=QA20261119000001&id=701
```

| 参数       | 位置  | 类型   | 必填 | 说明               |
| ---------- | ----- | ------ | ---- | ------------------ |
| `reportId` | Query | String | 是   | 质量评估报告编号   |
| `id`       | Query | Long   | 是   | 评估 ID，须为正整数 |

### 3.4 修改评估

```http
POST /projects/quality-assessment/documentation/assessments/update?reportId=QA20261119000001&id=701
Content-Type: application/json

{
  "assessmentItem": "用户手册",
  "assessmentContent": "用户手册补充了故障处理章节",
  "conclusion": "Go With Risk",
  "evaluationDescription": "故障处理章节待复审"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 评估 ID，须为正整数 |

请求体字段同“新增评估”，为全量覆盖。修改保留 `createBy` / `createTime` 以及原 `conclusionModifyFlag` / `descriptionModifyFlag`。修改会记录 `qa_documentation_log`（`resourceType=ASSESSMENT`、`operationType=UPDATE`，包含修改前/后完整快照），并重新卷积。

### 3.5 批量删除评估

```http
POST /projects/quality-assessment/documentation/assessments/delete?reportId=QA20261119000001
Content-Type: application/json

[701, 702]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                   |
| ---------- | ----- | ---------- | ---- | -------------------------------------- |
| `reportId` | Query | String     | 是   | 质量评估报告编号                       |
| `ids`      | Body  | List<Long> | 是   | 评估 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条评估不存在、删除或日志写入失败，整批回滚。删除会为每条评估记录 `qa_documentation_log`（`resourceType=ASSESSMENT`、`operationType=DELETE`，包含删除前完整快照，`newData` 为空），整批删除完成后按固定编码 `material` 重新卷积一次。

## 4. 资料遗留ISSUE影响分析接口

> 影响分析子模块用于维护《资料遗留ISSUE影响分析》，仅记录 ISSUE 信息，不参与点灯卷积；修改与删除会写入共享日志表 `qa_documentation_log`（`resourceType=IMPACT`）。

### 4.1 新增影响分析

```http
POST /projects/quality-assessment/documentation/issue-impacts/add?reportId=QA20261119000001
Content-Type: application/json

{
  "issueNo": "ISSUE-2026-201",
  "issueDescription": "安装手册缺少离线安装步骤",
  "priority": "P1",
  "status": "OPEN",
  "resultImpact": "影响离线部署场景的指导",
  "causeAnalysis": "离线安装能力新引入，文档未同步"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

请求体：

| 字段               | 类型   | 必填 | 说明                                        |
| ------------------ | ------ | ---- | ------------------------------------------- |
| `issueNo`          | String | 是   | ISSUE 编号，最大 128 字符                   |
| `issueDescription` | String | 否   | 问题描述，最大 65535 字符                   |
| `priority`         | String | 否   | 优先级，最大 32 字符                        |
| `status`           | String | 否   | `OPEN` / `CLOSED` / `DELAYED`；空表示未填写 |
| `resultImpact`     | String | 否   | 结果影响，最大 65535 字符                   |
| `causeAnalysis`    | String | 否   | 原因分析，最大 65535 字符                   |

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
    "id": 801,
    "reportId": "QA20261119000001",
    "issueNo": "ISSUE-2026-201",
    "issueDescription": "安装手册缺少离线安装步骤",
    "priority": "P1",
    "status": "OPEN",
    "resultImpact": "影响离线部署场景的指导",
    "causeAnalysis": "离线安装能力新引入，文档未同步",
    "createBy": "user-1",
    "createTime": "2026-11-23 18:00:00",
    "updateBy": "user-1",
    "updateTime": "2026-11-23 18:00:00"
  }
}
```

### 4.2 分页查询影响分析

```http
GET /projects/quality-assessment/documentation/issue-impacts/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                               |
| ---------- | ----- | ------- | ---- | ---------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                   |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数         |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

### 4.3 查询影响分析详情

```http
GET /projects/quality-assessment/documentation/issue-impacts/detail?reportId=QA20261119000001&id=801
```

| 参数       | 位置  | 类型   | 必填 | 说明                    |
| ---------- | ----- | ------ | ---- | ----------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号        |
| `id`       | Query | Long   | 是   | 影响分析 ID，须为正整数 |

### 4.4 修改影响分析

```http
POST /projects/quality-assessment/documentation/issue-impacts/update?reportId=QA20261119000001&id=801
Content-Type: application/json

{
  "issueNo": "ISSUE-2026-201",
  "issueDescription": "安装手册缺少离线安装步骤",
  "priority": "P1",
  "status": "CLOSED",
  "resultImpact": "已补充离线安装章节，无影响",
  "causeAnalysis": "文档已同步更新"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                    |
| ---------- | ----- | ------ | ---- | ----------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号        |
| `id`       | Query | Long   | 是   | 影响分析 ID，须为正整数 |

请求体字段同“新增影响分析”，为全量覆盖，并保留 `createBy` / `createTime`。修改会记录 `qa_documentation_log`（`resourceType=IMPACT`、`operationType=UPDATE`，包含修改前/后完整快照），不触发点灯卷积。

### 4.5 批量删除影响分析

```http
POST /projects/quality-assessment/documentation/issue-impacts/delete?reportId=QA20261119000001
Content-Type: application/json

[801, 802]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                     |
| ---------- | ----- | ---------- | ---- | ---------------------------------------- |
| `reportId` | Query | String     | 是   | 质量评估报告编号                         |
| `ids`      | Body  | List<Long> | 是   | 影响分析 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条不存在、删除或日志写入失败，整批回滚。删除会为每条记录写 `qa_documentation_log`（`resourceType=IMPACT`、`operationType=DELETE`，包含删除前完整快照），不触发点灯卷积。

## 5. 操作日志说明

| 日志表                | 记录范围                                                     |
| --------------------- | ------------------------------------------------------------ |
| `qa_documentation_log`| 评估与影响分析的修改、删除操作：评估 `resourceType=ASSESSMENT`，影响分析 `resourceType=IMPACT`；保存修改前完整快照与修改后快照（删除时 `newData` 为空） |
| `qa_operation_log`    | 本模块自动卷积 `qa_assessment_summary` 时的整体结论操作，`resource_type` 与 `item_code` 使用固定编码 `material` |
