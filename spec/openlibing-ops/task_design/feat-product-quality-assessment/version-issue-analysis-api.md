# 质量评估版本ISSUE分析接口文档（前端联调）

> 适用范围：质量评估“版本ISSUE分析”模块（`QaVersionIssueAnalysisController`）的**新增、分页查询、详情查询、修改、批量删除**能力，共 5 个接口。
>
> 本模块为单表维护，仅保存 ISSUE 分析详情富文本，**不包含评估结论，不参与点灯卷积**。

数据表：`qa_version_issue_analysis`（操作日志表 `qa_version_issue_analysis_log`）。

## 1. 接口清单

接口基础路径：`/projects/quality-assessment/version-issue-analysis`

| 功能         | 请求方式 | 相对路径   | 成功时 `data` 类型                          |
| ------------ | -------- | ---------- | ------------------------------------------- |
| 新增分析记录 | POST     | `/add`     | `QaVersionIssueAnalysisResp`                |
| 分页查询     | GET      | `/getPage` | `PageResult<QaVersionIssueAnalysisResp>`    |
| 查询详情     | GET      | `/detail`  | `QaVersionIssueAnalysisResp`                |
| 修改分析记录 | POST     | `/update`  | `QaVersionIssueAnalysisResp`                |
| 批量删除     | POST     | `/delete`  | `null`                                      |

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

| 字段       | 类型    | 说明                 |
| ---------- | ------- | -------------------- |
| `records`  | Array   | 当前页数据           |
| `total`    | Integer | 满足条件的记录总数   |
| `page`     | Integer | 当前页码，从 `1` 开始 |
| `pageSize` | Integer | 每页条数             |

### 2.4 分析对象 `QaVersionIssueAnalysisResp`

| 字段           | 类型   | 是否可能为 null | 说明                                      |
| -------------- | ------ | --------------- | ----------------------------------------- |
| `id`           | Long   | 否              | 分析记录 ID                               |
| `reportId`     | String | 否              | 质量评估报告编号                          |
| `analysisHtml` | String | 是              | ISSUE 分析详情，富文本，最大 16777215 字符 |
| `createBy`     | String | 否              | 创建人用户 ID                             |
| `createTime`   | String | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`      |
| `updateBy`     | String | 是              | 最后修改人用户 ID                         |
| `updateTime`   | String | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`  |

### 2.5 点灯卷积规则

本模块**不参与点灯卷积**，新增、修改、删除均不会触发 `qa_assessment_summary` 的自动结论计算，也不会写入卷积操作日志。

### 2.6 通用错误响应

| `code`  | `messageCn`                                      | 触发场景                       |
| ------- | ------------------------------------------------ | ------------------------------ |
| `40001` | `质量评估报告不存在或已被删除`                   | `reportId` 对应报告不存在       |
| `40001` | `版本ISSUE分析记录不存在或已被删除`              | 详情/修改/删除时记录不存在      |
| `40001` | `新增版本ISSUE分析失败`                          | 写入分析记录失败               |
| `40001` | `修改版本ISSUE分析失败，记录不存在或已被删除`    | 修改时记录已被其他请求删除      |
| `40001` | `删除版本ISSUE分析失败，记录不存在或已被删除`    | 删除时记录已被其他请求删除      |
| `40001` | `记录版本ISSUE分析操作日志失败`                  | 修改/删除时写操作日志失败      |
| `40001` | 具体校验提示                                     | 请求参数未通过校验             |
| `403`   | `用户身份无效，无权限访问版本ISSUE分析`          | 查询接口 token 缺失或无效       |
| `403`   | `用户身份无效，无权限维护版本ISSUE分析`          | 新增/修改/删除接口 token 缺失或无效 |
| `500`   | `系统异常`                                       | 未被其他处理器捕获的系统异常    |

错误响应示例：

```json
{
  "code": 40001,
  "messageCn": "版本ISSUE分析记录不存在或已被删除",
  "messageEn": "params invalid",
  "data": null
}
```

## 3. 版本ISSUE分析接口

### 3.1 新增分析记录

```http
POST /projects/quality-assessment/version-issue-analysis/add?reportId=QA20261119000001
Content-Type: application/json

{
  "analysisHtml": "<p>本版本共分析 12 个 ISSUE，其中 3 个为严重问题，已全部闭环。</p>"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

请求体：

| 字段           | 类型   | 必填 | 说明                                      |
| -------------- | ------ | ---- | ----------------------------------------- |
| `analysisHtml` | String | 否   | ISSUE 分析详情，富文本，最大 16777215 字符 |

服务端处理规则：

- 新增前校验报告存在且未删除。
- 新增成功后 `createBy`、`updateBy` 取当前用户 ID，`createTime`、`updateTime` 取服务端标准时间。
- 新增不写操作日志，不触发点灯卷积。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 501,
    "reportId": "QA20261119000001",
    "analysisHtml": "<p>本版本共分析 12 个 ISSUE，其中 3 个为严重问题，已全部闭环。</p>",
    "createBy": "user-1",
    "createTime": "2026-11-23 16:00:00",
    "updateBy": "user-1",
    "updateTime": "2026-11-23 16:00:00"
  }
}
```

### 3.2 分页查询分析记录

```http
GET /projects/quality-assessment/version-issue-analysis/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                               |
| ---------- | ----- | ------- | ---- | ---------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                   |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数         |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

### 3.3 查询分析记录详情

```http
GET /projects/quality-assessment/version-issue-analysis/detail?reportId=QA20261119000001&id=501
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 分析记录 ID，须为正整数 |

### 3.4 修改分析记录

```http
POST /projects/quality-assessment/version-issue-analysis/update?reportId=QA20261119000001&id=501
Content-Type: application/json

{
  "analysisHtml": "<p>本版本共分析 12 个 ISSUE，已全部闭环并验证。</p>"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 分析记录 ID，须为正整数 |

请求体字段同“新增分析记录”，为全量覆盖。修改会记录 `qa_version_issue_analysis_log`（`resourceType=ANALYSIS`、`operationType=UPDATE`，包含修改前/后完整快照），不触发点灯卷积。

### 3.5 批量删除分析记录

```http
POST /projects/quality-assessment/version-issue-analysis/delete?reportId=QA20261119000001
Content-Type: application/json

[501, 502]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                   |
| ---------- | ----- | ---------- | ---- | -------------------------------------- |
| `reportId` | Query | String     | 是   | 质量评估报告编号                       |
| `ids`      | Body  | List<Long> | 是   | 分析记录 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条记录不存在、删除或日志写入失败，整批回滚。删除会为每条记录写入 `qa_version_issue_analysis_log`（`resourceType=ANALYSIS`、`operationType=DELETE`，包含删除前完整快照），不触发点灯卷积。

## 4. 操作日志说明

| 日志表                         | 记录范围                                                                 |
| ------------------------------ | ------------------------------------------------------------------------ |
| `qa_version_issue_analysis_log` | 分析记录的修改、删除操作，`resourceType` 固定为 `ANALYSIS`；保存修改前完整快照与修改后快照（删除时 `newData` 为空） |
