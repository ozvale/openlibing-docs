# 质量评估DFX可靠性评估接口文档（前端联调）

> 适用范围：质量评估“DFX可靠性评估”模块（`QaDfxReliabilityController`）的《DFX可靠性评估》与《DFX可靠性遗留ISSUE影响分析》两个子模块的**新增、分页查询、详情查询、修改、批量删除**能力，共 10 个接口。
>
> 评估记录子模块的评估项编码由后端固定为 `dfx_reliability`（对应 `QaItemCodeConstants.DFX_RELIABILITY.getItemCode()` 与 `getModuleName()`），前端无需传入 `itemCode`。影响分析子模块不参与点灯卷积。整体评估结论和评价说明接口由全部原子项共用，前端**必须传入 `itemCode`**，详见 [test-execution-api.md](./test-execution-api.md) 第 5 节。

## 1. 接口清单

DFX可靠性评估接口基础路径：`/projects/quality-assessment/dfx-reliability`

| 功能                 | 请求方式 | 相对路径                | 成功时 `data` 类型                            |
| -------------------- | -------- | ----------------------- | --------------------------------------------- |
| 新增评估记录         | POST     | `/assessments/add`      | `QaDfxReliabilityAssessmentResp`              |
| 分页查询评估记录     | GET      | `/assessments/getPage`  | `PageResult<QaDfxReliabilityAssessmentResp>`  |
| 查询评估记录详情     | GET      | `/assessments/detail`   | `QaDfxReliabilityAssessmentResp`              |
| 修改评估记录         | POST     | `/assessments/update`   | `QaDfxReliabilityAssessmentResp`              |
| 批量删除评估记录     | POST     | `/assessments/delete`   | `null`                                        |
| 新增影响分析         | POST     | `/issue-impacts/add`    | `QaDfxReliabilityImpactResp`                  |
| 分页查询影响分析     | GET      | `/issue-impacts/getPage` | `PageResult<QaDfxReliabilityImpactResp>`     |
| 查询影响分析详情     | GET      | `/issue-impacts/detail` | `QaDfxReliabilityImpactResp`                  |
| 修改影响分析         | POST     | `/issue-impacts/update` | `QaDfxReliabilityImpactResp`                  |
| 批量删除影响分析     | POST     | `/issue-impacts/delete` | `null`                                        |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

所有接口均通过 Query 参数 `reportId` 指定当前质量评估报告编号。评估记录与影响分析的新增会校验报告存在且未删除；分页/详情查询按 `reportId` 过滤，仅返回未删除数据。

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

### 2.4 评估记录对象 `QaDfxReliabilityAssessmentResp`

| 字段                     | 类型    | 是否可能为 null | 说明                                              |
| ------------------------ | ------- | --------------- | ------------------------------------------------- |
| `id`                     | Long    | 否              | 评估记录 ID                                       |
| `reportId`               | String  | 否              | 质量评估报告编号                                  |
| `assessmentItem`         | String  | 否              | 评估项                                            |
| `assessmentContent`      | String  | 是              | 评估内容                                          |
| `conclusion`             | String  | 是              | 评估结论：`Go` / `Go With Risk` / `Redirect` / `Reset`，空表示未评估 |
| `conclusionModifyFlag`   | Integer | 否              | 评估结论是否人工修改：`0` 否，`1` 是               |
| `evaluationDescription`  | String  | 是              | 评价说明                                          |
| `descriptionModifyFlag`  | Integer | 否              | 评价说明是否人工修改：`0` 否，`1` 是               |
| `applicationScenario`    | String  | 是              | 应用场景                                          |
| `createBy`               | String  | 否              | 创建人用户 ID                                     |
| `createTime`             | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`              |
| `updateBy`               | String  | 是              | 最后修改人用户 ID                                 |
| `updateTime`             | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`          |

### 2.5 影响分析对象 `QaDfxReliabilityImpactResp`

| 字段               | 类型    | 是否可能为 null | 说明                                     |
| ------------------ | ------- | --------------- | ---------------------------------------- |
| `id`               | Long    | 否              | 影响分析 ID                              |
| `reportId`         | String  | 否              | 质量评估报告编号                         |
| `issueNo`          | String  | 否              | ISSUE 编号                               |
| `issueDescription` | String  | 是              | 问题描述                                 |
| `priority`         | String  | 是              | 优先级                                   |
| `status`           | String  | 是              | 状态：`OPEN` / `CLOSED` / `DELAYED`      |
| `resultImpact`     | String  | 是              | 结果影响                                 |
| `causeAnalysis`    | String  | 是              | 原因分析                                 |
| `createBy`         | String  | 否              | 创建人用户 ID                            |
| `createTime`       | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`     |
| `updateBy`         | String  | 是              | 最后修改人用户 ID                        |
| `updateTime`       | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss` |

### 2.6 点灯卷积规则

每次评估记录新增、修改、删除后，服务端按固定评估项编码 `dfx_reliability` 自动执行一次公共点灯卷积：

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

| `code`  | `messageCn`                                            | 触发场景                                 |
| ------- | ------------------------------------------------------ | ---------------------------------------- |
| `40001` | `质量评估报告不存在或已被删除`                         | `reportId` 对应报告不存在                 |
| `40001` | `DFX可靠性评估记录不存在或已被删除`                    | 评估记录详情/修改/删除时记录不存在        |
| `40001` | `新增DFX可靠性评估失败`                                | 写入评估记录失败                         |
| `40001` | `修改DFX可靠性评估失败，记录不存在或已被删除`          | 修改时记录已被其他请求删除               |
| `40001` | `删除DFX可靠性评估失败，记录不存在或已被删除`          | 删除时记录已被其他请求删除               |
| `40001` | `DFX可靠性遗留ISSUE影响分析记录不存在或已被删除`       | 影响分析详情/修改/删除时记录不存在        |
| `40001` | `新增DFX可靠性遗留ISSUE影响分析失败`                   | 写入影响分析失败                         |
| `40001` | `修改DFX可靠性遗留ISSUE影响分析失败，记录不存在或已被删除` | 修改影响分析时记录已被其他请求删除   |
| `40001` | `删除DFX可靠性遗留ISSUE影响分析失败，记录不存在或已被删除` | 删除影响分析时记录已被其他请求删除   |
| `40001` | `记录DFX可靠性操作日志失败`                            | 修改/删除时写日志失败，事务整体回滚      |
| `40001` | 具体校验提示                                           | 请求参数未通过校验                       |
| `403`   | `用户身份无效，无权限访问DFX可靠性评估`                | 查询类接口 token 缺失或无效              |
| `403`   | `用户身份无效，无权限维护DFX可靠性评估`                | 新增/修改/删除接口 token 缺失或无效      |
| `500`   | `系统异常`                                             | 未被其他处理器捕获的系统异常             |

错误响应示例：

```json
{
  "code": 40001,
  "messageCn": "DFX可靠性评估记录不存在或已被删除",
  "messageEn": "params invalid",
  "data": null
}
```

## 3. DFX可靠性评估记录接口

### 3.1 新增评估记录

```http
POST /projects/quality-assessment/dfx-reliability/assessments/add?reportId=QA20261119000001
Content-Type: application/json

{
  "assessmentItem": "可靠性指标达成情况",
  "assessmentContent": "整机 MTBF 达到 12 万小时",
  "conclusion": "Go",
  "evaluationDescription": "可靠性指标满足版本目标",
  "applicationScenario": "运营商核心网场景"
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
| `applicationScenario`   | String | 否   | 应用场景，最大 65535 字符                                 |

服务端处理规则：

- 新增前校验报告存在且未删除。
- `assessmentItem` 统一去除首尾空白；`conclusion` 传入空白字符串时按未评估（`null`）保存。
- 新增时 `conclusionModifyFlag=0`、`descriptionModifyFlag=0`。
- 新增成功后立即重新卷积，刷新 `qa_assessment_summary` 中 `dfx_reliability` 对应的整体结论。
- 新增不写操作日志。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 501,
    "reportId": "QA20261119000001",
    "assessmentItem": "可靠性指标达成情况",
    "assessmentContent": "整机 MTBF 达到 12 万小时",
    "conclusion": "Go",
    "conclusionModifyFlag": 0,
    "evaluationDescription": "可靠性指标满足版本目标",
    "descriptionModifyFlag": 0,
    "applicationScenario": "运营商核心网场景",
    "createBy": "user-1",
    "createTime": "2026-11-23 17:00:00",
    "updateBy": "user-1",
    "updateTime": "2026-11-23 17:00:00"
  }
}
```

### 3.2 分页查询评估记录

```http
GET /projects/quality-assessment/dfx-reliability/assessments/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                               |
| ---------- | ----- | ------- | ---- | ---------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                   |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数         |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

### 3.3 查询评估记录详情

```http
GET /projects/quality-assessment/dfx-reliability/assessments/detail?reportId=QA20261119000001&id=501
```

| 参数       | 位置  | 类型   | 必填 | 说明                  |
| ---------- | ----- | ------ | ---- | --------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号      |
| `id`       | Query | Long   | 是   | 评估记录 ID，须为正整数 |

### 3.4 修改评估记录

```http
POST /projects/quality-assessment/dfx-reliability/assessments/update?reportId=QA20261119000001&id=501
Content-Type: application/json

{
  "assessmentItem": "可靠性指标达成情况",
  "assessmentContent": "整机 MTBF 达到 12 万小时",
  "conclusion": "Go With Risk",
  "evaluationDescription": "部分单板可靠性指标待补齐",
  "applicationScenario": "运营商核心网场景"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                  |
| ---------- | ----- | ------ | ---- | --------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号      |
| `id`       | Query | Long   | 是   | 评估记录 ID，须为正整数 |

请求体字段同“新增评估记录”，为全量覆盖。修改保留原记录的 `createBy`、`createTime`、`conclusionModifyFlag`、`descriptionModifyFlag`，并记录 `qa_reliability_log`（`resourceType=ASSESSMENT`、`operationType=UPDATE`，包含修改前/后完整快照），随后重新卷积。

### 3.5 批量删除评估记录

```http
POST /projects/quality-assessment/dfx-reliability/assessments/delete?reportId=QA20261119000001
Content-Type: application/json

[501, 502]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                    |
| ---------- | ----- | ---------- | ---- | --------------------------------------- |
| `reportId` | Query | String     | 是   | 质量评估报告编号                        |
| `ids`      | Body  | List<Long> | 是   | 评估记录 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条记录不存在、删除或日志写入失败，整批回滚。删除会为每条记录写入 `qa_reliability_log`（`resourceType=ASSESSMENT`、`operationType=DELETE`，包含删除前完整快照），整批删除完成后按固定编码 `dfx_reliability` 重新卷积一次。

## 4. DFX可靠性遗留ISSUE影响分析接口

> 影响分析子模块用于维护《DFX可靠性遗留ISSUE影响分析》，仅记录 ISSUE 信息，不参与点灯卷积；修改与删除会写入日志表 `qa_reliability_log`（`resourceType=IMPACT`）。

### 4.1 新增影响分析

```http
POST /projects/quality-assessment/dfx-reliability/issue-impacts/add?reportId=QA20261119000001
Content-Type: application/json

{
  "issueNo": "ISSUE-2026-101",
  "issueDescription": "长稳测试中偶现单板复位",
  "priority": "P1",
  "status": "OPEN",
  "resultImpact": "影响长稳测试结论，不阻塞版本发布",
  "causeAnalysis": "复位由单板电源抖动引起，已定位根因"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

请求体：

| 字段               | 类型   | 必填 | 说明                                       |
| ------------------ | ------ | ---- | ------------------------------------------ |
| `issueNo`          | String | 是   | ISSUE 编号，最大 128 字符                  |
| `issueDescription` | String | 否   | 问题描述，最大 65535 字符                  |
| `priority`         | String | 否   | 优先级，最大 32 字符                       |
| `status`           | String | 否   | `OPEN` / `CLOSED` / `DELAYED`；空表示未填写 |
| `resultImpact`     | String | 否   | 结果影响，最大 65535 字符                  |
| `causeAnalysis`    | String | 否   | 原因分析，最大 65535 字符                  |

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
    "id": 601,
    "reportId": "QA20261119000001",
    "issueNo": "ISSUE-2026-101",
    "issueDescription": "长稳测试中偶现单板复位",
    "priority": "P1",
    "status": "OPEN",
    "resultImpact": "影响长稳测试结论，不阻塞版本发布",
    "causeAnalysis": "复位由单板电源抖动引起，已定位根因",
    "createBy": "user-1",
    "createTime": "2026-11-23 17:00:00",
    "updateBy": "user-1",
    "updateTime": "2026-11-23 17:00:00"
  }
}
```

### 4.2 分页查询影响分析

```http
GET /projects/quality-assessment/dfx-reliability/issue-impacts/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                               |
| ---------- | ----- | ------- | ---- | ---------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                   |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数         |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

### 4.3 查询影响分析详情

```http
GET /projects/quality-assessment/dfx-reliability/issue-impacts/detail?reportId=QA20261119000001&id=601
```

| 参数       | 位置  | 类型   | 必填 | 说明                        |
| ---------- | ----- | ------ | ---- | --------------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号            |
| `id`       | Query | Long   | 是   | 影响分析 ID，须为正整数     |

### 4.4 修改影响分析

```http
POST /projects/quality-assessment/dfx-reliability/issue-impacts/update?reportId=QA20261119000001&id=601
Content-Type: application/json

{
  "issueNo": "ISSUE-2026-101",
  "issueDescription": "长稳测试中偶现单板复位",
  "priority": "P1",
  "status": "CLOSED",
  "resultImpact": "无影响",
  "causeAnalysis": "电源抖动问题已修复并验证"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                    |
| ---------- | ----- | ------ | ---- | ----------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号        |
| `id`       | Query | Long   | 是   | 影响分析 ID，须为正整数 |

请求体字段同“新增影响分析”，为全量覆盖。修改会记录 `qa_reliability_log`（`resourceType=IMPACT`、`operationType=UPDATE`，包含修改前/后完整快照），不触发点灯卷积。

### 4.5 批量删除影响分析

```http
POST /projects/quality-assessment/dfx-reliability/issue-impacts/delete?reportId=QA20261119000001
Content-Type: application/json

[601, 602]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                      |
| ---------- | ----- | ---------- | ---- | ----------------------------------------- |
| `reportId` | Query | String     | 是   | 质量评估报告编号                          |
| `ids`      | Body  | List<Long> | 是   | 影响分析 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条不存在、删除或日志写入失败，整批回滚。删除会为每条记录写入 `qa_reliability_log`（`resourceType=IMPACT`、`operationType=DELETE`，包含删除前完整快照），不触发点灯卷积。

## 5. 操作日志说明

| 日志表               | 记录范围                                                     |
| -------------------- | ------------------------------------------------------------ |
| `qa_reliability_log` | 评估记录与影响分析的修改、删除操作：评估记录 `resourceType=ASSESSMENT`，影响分析 `resourceType=IMPACT`；保存修改前完整快照与修改后快照（删除时 `newData` 为空） |
| `qa_operation_log`   | 本模块自动卷积 `qa_assessment_summary` 时的整体结论操作，`resource_type` 与 `item_code` 使用固定编码 `dfx_reliability` |
