# 质量评估关键需求质量评估接口文档（前端联调）

> 适用范围：质量评估“关键需求质量评估”模块（`QaKeyRequirementController`）的**新增、分页查询、详情查询、修改、批量删除**能力，共 5 个接口。
>
> 该模块为单表结构，评估项编码由后端固定为 `key_req_assessment`（对应 `QaItemCodeConstants.KEY_REQ_ASSESSMENT.getItemCode()` 与 `getModuleName()`），前端无需传入 `itemCode`。整体评估结论和评价描述接口由全部原子项共用，前端**必须传入 `itemCode`**，详见 [assessment-summary-api.md](./assessment-summary-api.md)。

## 1. 接口清单

关键需求质量评估接口基础路径：`/projects/quality-assessment/key-requirements`

| 功能         | 请求方式 | 相对路径   | 成功时 `data` 类型                           |
| ------------ | -------- | ---------- | -------------------------------------------- |
| 新增评估     | POST     | `/add`     | `QaKeyRequirementAssessmentResp`             |
| 分页查询评估 | GET      | `/getPage` | `PageResult<QaKeyRequirementAssessmentResp>` |
| 查询评估详情 | GET      | `/detail`  | `QaKeyRequirementAssessmentResp`             |
| 修改评估     | POST     | `/update`  | `QaKeyRequirementAssessmentResp`             |
| 批量删除评估 | POST     | `/delete`  | `null`                                       |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

所有接口均通过 Query 参数 `reportId` 指定当前质量评估报告编号。新增会校验报告存在且未删除；分页/详情查询按 `reportId` 过滤，仅返回未删除数据。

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

### 2.4 评估对象 `QaKeyRequirementAssessmentResp`

| 字段                     | 类型    | 是否可能为 null | 说明                                                                 |
| ------------------------ | ------- | --------------- | -------------------------------------------------------------------- |
| `id`                     | Long    | 否              | 评估 ID                                                              |
| `reportId`               | String  | 否              | 质量评估报告编号                                                     |
| `category`               | String  | 否              | 类别，必填，最大 128 字符                                            |
| `requirementDescription` | String  | 是              | 需求描述                                                             |
| `qualityAssessment`      | String  | 是              | 质量评估                                                             |
| `plannedMetric`          | String  | 是              | 规划指标                                                             |
| `achievedMetric`         | String  | 是              | 达成指标                                                             |
| `implementationStatus`   | String  | 是              | 落地情况                                                             |
| `conclusion`             | String  | 是              | 评估结论：`Go` / `Go With Risk` / `Redirect` / `Reset`，空表示未评估 |
| `conclusionModifyFlag`   | Integer | 否              | 评估结论是否人工修改：`0` 否，`1` 是                                 |
| `evaluationDescription`  | String  | 是              | 评价描述                                                             |
| `descriptionModifyFlag`  | Integer | 否              | 评价描述是否人工修改：`0` 否，`1` 是                                 |
| `customFlag`             | Integer | 否              | 是否自定义：`0` 否（同步或初始化维护），`1` 是（人工新增默认值）     |
| `createBy`               | String  | 否              | 创建人（操作人中文名称）                                             |
| `createTime`             | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`                                 |
| `updateBy`               | String  | 是              | 最后修改人（操作人中文名称）                                         |
| `updateTime`             | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`                             |

> 说明：业务表 `qa_key_requirement_assessment` 已增加 `custom_flag` 列（`TINYINT NOT NULL DEFAULT 1`，是否自定义：0-否（同步或初始化维护），1-是（默认值），实体字段 `customFlag`）。首次查询自动初始化写入的行写 `0`，人工新增写 `1`，修改保留原值；该字段由服务端维护，`QaKeyRequirementAssessmentResp` 已透出该字段，前端无需传参。

### 2.5 点灯卷积规则

每次评估新增、修改、删除后，服务端按固定评估项编码 `key_req_assessment` 自动执行一次公共点灯卷积：

| 条件                                     | 整体结论       |
| ---------------------------------------- | -------------- |
| 评估列表为空，或所有评估均未评估         | `Reset`        |
| 存在 `Redirect`（红灯）                  | `Redirect`     |
| 无 Redirect，存在 `Go With Risk`（黄灯） | `Go With Risk` |
| 只有 `Go`（绿灯）                        | `Go`           |

- 卷积结果写入 `qa_assessment_summary`，记录不存在时自动插入。
- 若整体结论已被人工修改（`conclusionModifyFlag=1`），卷积不再覆盖，保持人工结果。
- 卷积产生的结论变更会写入 `qa_operation_log`。

### 2.6 通用错误响应

| `code`  | `messageCn`                                      | 触发场景                                |
| ------- | ------------------------------------------------ | --------------------------------------- |
| `40001` | `质量评估报告不存在或已被删除`                   | `reportId` 对应报告不存在               |
| `40001` | `关键需求质量评估记录不存在或已被删除`           | 详情/修改/删除时记录不存在              |
| `40001` | `新增关键需求质量评估失败`                       | 写入评估失败                            |
| `40001` | `修改关键需求质量评估失败，记录不存在或已被删除` | 修改时记录已被其他请求删除              |
| `40001` | `删除关键需求质量评估失败，记录不存在或已被删除` | 删除时记录已被其他请求删除              |
| `40001` | `记录关键需求质量评估操作日志失败`               | 修改/删除时写操作日志失败，事务整体回滚 |
| `40001` | 具体校验提示                                     | 请求参数未通过校验                      |
| `403`   | `用户身份无效，无权限访问关键需求质量评估`       | 查询接口 token 缺失或无效               |
| `403`   | `用户身份无效，无权限维护关键需求质量评估`       | 新增/修改/删除接口 token 缺失或无效     |
| `500`   | `系统异常`                                       | 未被其他处理器捕获的系统异常            |

错误响应示例：

```json
{
  "code": 40001,
  "messageCn": "关键需求质量评估记录不存在或已被删除",
  "messageEn": "params invalid",
  "data": null
}
```

## 3. 关键需求质量评估接口

### 3.1 新增评估

```http
POST /projects/quality-assessment/key-requirements/add?reportId=QA20261119000001
Content-Type: application/json

{
  "category": "性能",
  "requirementDescription": "支持万级并发连接",
  "qualityAssessment": "压测通过，满足设计要求",
  "plannedMetric": "并发连接数 ≥ 10000",
  "achievedMetric": "并发连接数 12000",
  "implementationStatus": "已在 1.2.0 版本落地",
  "conclusion": "Go",
  "evaluationDescription": "指标达成，无需遗留风险"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

请求体：

| 字段                     | 类型   | 必填 | 说明                                                       |
| ------------------------ | ------ | ---- | ---------------------------------------------------------- |
| `category`               | String | 是   | 类别，最大 128 字符，不能为空或仅包含空格                  |
| `requirementDescription` | String | 否   | 需求描述，最大 65535 字符                                  |
| `qualityAssessment`      | String | 否   | 质量评估，最大 65535 字符                                  |
| `plannedMetric`          | String | 否   | 规划指标，最大 65535 字符                                  |
| `achievedMetric`         | String | 否   | 达成指标，最大 65535 字符                                  |
| `implementationStatus`   | String | 否   | 落地情况，最大 65535 字符                                  |
| `conclusion`             | String | 否   | `Go` / `Go With Risk` / `Redirect` / `Reset`；空表示未评估 |
| `evaluationDescription`  | String | 否   | 评价描述，最大 65535 字符                                  |

服务端处理规则：

- `category` 为必填字段，传入空值或仅包含空格时校验失败，返回 `40001` 参数校验错误。
- `conclusion` 传入空白字符串时按未评估（`null`）保存。
- 新增时 `conclusionModifyFlag`、`descriptionModifyFlag` 固定按 `0`（自动结论）保存。
- 新增成功后立即重新卷积，刷新 `qa_assessment_summary` 中 `key_req_assessment` 对应的整体结论，并联动刷新 `qa_report.conclusion`（报告整体评估结论）；定时任务由任务在全部模块完成后统一刷新报告结论。
- 新增不写操作日志。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 901,
    "reportId": "QA20261119000001",
    "category": "性能",
    "requirementDescription": "支持万级并发连接",
    "qualityAssessment": "压测通过，满足设计要求",
    "plannedMetric": "并发连接数 ≥ 10000",
    "achievedMetric": "并发连接数 12000",
    "implementationStatus": "已在 1.2.0 版本落地",
    "conclusion": "Go",
    "conclusionModifyFlag": 0,
    "evaluationDescription": "指标达成，无需遗留风险",
    "descriptionModifyFlag": 0,
    "customFlag": 1,
    "createBy": "张三",
    "createTime": "2026-11-23 18:00:00",
    "updateBy": "张三",
    "updateTime": "2026-11-23 18:00:00"
  }
}
```

### 3.2 分页查询评估

```http
GET /projects/quality-assessment/key-requirements/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                                |
| ---------- | ----- | ------- | ---- | ----------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                    |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数          |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

### 3.3 查询评估详情

```http
GET /projects/quality-assessment/key-requirements/detail?reportId=QA20261119000001&id=901
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 评估 ID，须为正整数 |

### 3.4 修改评估

```http
POST /projects/quality-assessment/key-requirements/update?reportId=QA20261119000001&id=901
Content-Type: application/json

{
  "category": "性能",
  "requirementDescription": "支持万级并发连接",
  "qualityAssessment": "压测通过，满足设计要求",
  "plannedMetric": "并发连接数 ≥ 10000",
  "achievedMetric": "并发连接数 12000",
  "implementationStatus": "已在 1.2.0 版本落地并持续监控",
  "conclusion": "Go With Risk",
  "evaluationDescription": "长稳定性压测待补充"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 评估 ID，须为正整数 |

请求体字段同“新增评估”，为全量覆盖。修改保留 `createBy` / `createTime`，`conclusionModifyFlag` / `descriptionModifyFlag` 保留原值。修改会记录 `qa_key_requirement_log`（`resourceType=ASSESSMENT`、`operationType=UPDATE`，包含修改前/后完整快照），并重新卷积。

### 3.5 批量删除评估

```http
POST /projects/quality-assessment/key-requirements/delete?reportId=QA20261119000001
Content-Type: application/json

[901, 902]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                   |
| ---------- | ----- | ---------- | ---- | -------------------------------------- |
| `reportId` | Query | String     | 是   | 质量评估报告编号                       |
| `ids`      | Body  | List<Long> | 是   | 评估 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条评估不存在、删除或日志写入失败，整批回滚。删除会为每条评估记录 `qa_key_requirement_log`（`resourceType=ASSESSMENT`、`operationType=DELETE`，包含删除前完整快照，`newData` 为空），整批删除完成后按固定编码 `key_req_assessment` 重新卷积一次。

## 4. 操作日志说明

| 日志表                   | 记录范围                                                                                                                  |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------- |
| `qa_key_requirement_log` | 评估的修改、删除操作，`resourceType` 固定为 `ASSESSMENT`；保存修改前完整快照与修改后快照（删除时 `newData` 为空）         |
| `qa_operation_log`       | 本模块自动卷积 `qa_assessment_summary` 时的整体结论操作，`resource_type` 与 `item_code` 使用固定编码 `key_req_assessment` |
