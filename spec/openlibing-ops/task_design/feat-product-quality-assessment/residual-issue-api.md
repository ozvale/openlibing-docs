# 质量评估遗留问题接口文档（前端联调）

> 适用范围：`QaResidualIssueController` 中项目内共享遗留问题的 **新增、修改、删除、查询** 4 类能力，共 5 个接口。
>
> 上阶段遗留问题只读查询接口见 `previous-stage-residual-issue-api.md`。

## 1. 接口清单

统一基础路径：`/projects/quality-assessment/residual-issues`

| 功能             | 请求方式 | 相对路径   | 成功时 `data` 类型                |
| ---------------- | -------- | ---------- | --------------------------------- |
| 新增遗留问题     | POST     | `/add`     | `QaResidualIssueResp`             |
| 分页查询遗留问题 | GET      | `/getPage` | `PageResult<QaResidualIssueResp>` |
| 查询遗留问题详情 | GET      | `/detail`  | `QaResidualIssueResp`             |
| 修改遗留问题     | POST     | `/update`  | `QaResidualIssueResp`             |
| 批量删除遗留问题 | POST     | `/delete`  | `null`                            |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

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

### 2.4 遗留问题对象 `QaResidualIssueResp`

| 字段                    | 类型    | 是否可能为 null | 说明                                                                    |
| ----------------------- | ------- | --------------- | ----------------------------------------------------------------------- |
| `id`                    | Long    | 否              | 遗留问题 ID                                                             |
| `projectId`             | Integer | 否              | 项目 ID，遗留问题的归属项目                                             |
| `issueDescription`      | String  | 否              | 遗留问题描述                                                            |
| `sourceType`            | String  | 否              | 来源类型：`MANUAL` 手工录入 / `QUALITY_EVALUATION` 质量评估，由前端传入 |
| `sourceName`            | String  | 是              | 来源名称，由前端传入；未传时默认 `手工录入`                             |
| `proposerName`          | String  | 是              | 提出人姓名；新增为空时默认填充创建人，修改时直接取传入值                |
| `proposedMilestoneId`   | Long    | 否              | 提出阶段里程碑 ID，由前端传入                                           |
| `proposedMilestoneName` | String  | 否              | 提出阶段里程碑名称，由前端传入                                          |
| `closureRequired`       | Integer | 否              | 提出阶段是否要求闭环：`0` 否，`1` 是                                    |
| `ownerName`             | String  | 否              | 责任人                                                                  |
| `plannedFinishTime`     | String  | 否              | 计划完成日期                                                            |
| `status`                | String  | 否              | 状态：`OPEN` 打开 / `CLOSE` 关闭                                        |
| `progressDescription`   | String  | 是              | 进展说明                                                                |
| `createBy`              | String  | 否              | 创建人（操作人中文名称）                                                |
| `createTime`            | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`                                    |
| `updateBy`              | String  | 否              | 最后修改人（操作人中文名称）                                            |
| `updateTime`            | String  | 否              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`                                |

### 2.5 通用错误响应

| `code`  | `messageCn`                              | 触发场景                                     |
| ------- | ---------------------------------------- | -------------------------------------------- |
| `40001` | `遗留问题不存在或已被删除`               | 目标记录不存在、已删除或不属于该项目         |
| `40001` | `新增遗留问题失败`                       | 写入遗留问题失败                             |
| `40001` | `修改遗留问题失败，记录不存在或已被删除` | 修改时记录已被其他请求删除                   |
| `40001` | `删除遗留问题失败，记录不存在或已被删除` | 批量删除时任一记录已被其他请求删除，整批回滚 |
| `40001` | `记录遗留问题操作日志失败`               | 修改/删除时写操作日志失败，事务整体回滚      |
| `40001` | 具体校验提示                             | 请求参数未通过校验                           |
| `403`   | `用户身份无效，无权限访问遗留问题`       | 查询接口 token 缺失或无效                    |
| `403`   | `用户身份无效，无权限维护遗留问题`       | 新增/修改/删除接口 token 缺失或无效          |
| `500`   | `系统异常`                               | 未被其他处理器捕获的系统异常                 |

错误响应示例：

```json
{
  "code": 40001,
  "messageCn": "遗留问题不存在或已被删除",
  "messageEn": "params invalid",
  "data": null
}
```

## 3. 新增遗留问题

### 3.1 请求

```http
POST /projects/quality-assessment/residual-issues/add?projectId=1001
Content-Type: application/json

{
  "issueDescription": "测试用例未覆盖异常分支",
  "sourceType": "QUALITY_EVALUATION",
  "sourceName": "质量评估-遗留ISSUE问题",
  "ownerName": "张三",
  "proposerName": "李四",
  "plannedFinishTime": "2026-12-31",
  "status": "OPEN",
  "progressDescription": "已完成用例补充",
  "closureRequired": 1,
  "proposedMilestoneId": 7,
  "proposedMilestoneName": "里程碑A"
}
```

Query 参数：

| 参数        | 位置  | 类型    | 必填 | 说明                  |
| ----------- | ----- | ------- | ---- | --------------------- |
| `projectId` | Query | Integer | 是   | 项目 ID，必须为正整数 |

请求体：

| 字段                    | 类型    | 必填 | 说明                                                                        |
| ----------------------- | ------- | ---- | --------------------------------------------------------------------------- |
| `issueDescription`      | String  | 是   | 遗留问题描述，最大 65535 字符                                               |
| `sourceType`            | String  | 否   | `MANUAL` / `QUALITY_EVALUATION`，为空/空白默认 `MANUAL`，其他值返回参数错误 |
| `sourceName`            | String  | 否   | 来源名称，最大 255 字符，为空默认 `手工录入`                                |
| `ownerName`             | String  | 是   | 责任人，最大 128 字符                                                       |
| `proposerName`          | String  | 否   | 提出人姓名，最大 128 字符，为空时新增默认填充创建人                         |
| `plannedFinishTime`     | String  | 是   | 计划完成日期，最大 20 字符，建议 `yyyy-MM-dd`                               |
| `status`                | String  | 否   | `OPEN` / `CLOSE`，为空默认 `OPEN`                                           |
| `progressDescription`   | String  | 否   | 进展说明，最大 65535 字符                                                   |
| `closureRequired`       | Integer | 否   | `0` / `1`，为空默认 `0`                                                     |
| `proposedMilestoneId`   | Long    | 是   | 提出阶段里程碑 ID，须为正整数                                               |
| `proposedMilestoneName` | String  | 是   | 提出阶段里程碑名称，最大 255 字符                                           |

服务端处理规则：

1. 校验 token 身份，要求具备写权限。
2. 遗留问题直接归属 `projectId` 对应项目，不再从里程碑反查项目。
3. 来源类型与来源名称由前端传入：`sourceType` 仅允许 `MANUAL` / `QUALITY_EVALUATION`（允许前后空白），为空、空白或未传时默认 `MANUAL`，其他值返回参数错误 `来源类型只能为MANUAL或QUALITY_EVALUATION`；`sourceName` 为空默认 `手工录入`；`proposerName` 取前端传入值，为空时兜底填充当前创建人。
4. 提出阶段里程碑 `proposedMilestoneId` / `proposedMilestoneName` 由前端传入并落库。
5. 创建/修改人写入当前登录用户，创建/修改时间为服务端当前时间。
6. 新增操作不写独立操作日志。

### 3.2 成功响应

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 15,
    "projectId": 1001,
    "issueDescription": "测试用例未覆盖异常分支",
    "sourceType": "QUALITY_EVALUATION",
    "sourceName": "质量评估-遗留ISSUE问题",
    "proposerName": "李四",
    "proposedMilestoneId": 7,
    "proposedMilestoneName": "里程碑A",
    "closureRequired": 1,
    "ownerName": "张三",
    "plannedFinishTime": "2026-12-31",
    "status": "OPEN",
    "progressDescription": "已完成用例补充",
    "createBy": "u10086",
    "createTime": "2026-11-19 10:00:00",
    "updateBy": "u10086",
    "updateTime": "2026-11-19 10:00:00"
  }
}
```

## 4. 分页查询遗留问题

### 4.1 请求

```http
GET /projects/quality-assessment/residual-issues/getPage?projectId=1001&page=1&pageSize=20
```

Query 参数：

| 参数        | 位置  | 类型    | 必填 | 说明                                  |
| ----------- | ----- | ------- | ---- | ------------------------------------- |
| `projectId` | Query | Integer | 是   | 项目 ID，只返回该项目下的有效遗留问题 |
| `page`      | Query | Integer | 否   | 页码，从 `1` 开始，默认 `1`           |
| `pageSize`  | Query | Integer | 否   | 每页条数，默认 `20`，最大 `200`       |

返回顺序：按 `id` 倒序（最新创建的在前）。已逻辑删除的记录不返回。

### 4.2 成功响应

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "records": [
      {
        "id": 15,
        "projectId": 1001,
        "issueDescription": "测试用例未覆盖异常分支",
        "sourceType": "MANUAL",
        "sourceName": "手工录入",
        "proposerName": "李四",
        "proposedMilestoneId": 7,
        "proposedMilestoneName": "里程碑A",
        "closureRequired": 1,
        "ownerName": "张三",
        "plannedFinishTime": "2026-12-31",
        "status": "OPEN",
        "progressDescription": "已完成用例补充",
        "createBy": "u10086",
        "createTime": "2026-11-19 10:00:00",
        "updateBy": "u10086",
        "updateTime": "2026-11-19 10:00:00"
      }
    ],
    "total": 1,
    "page": 1,
    "pageSize": 20
  }
}
```

## 5. 查询遗留问题详情

### 5.1 请求

```http
GET /projects/quality-assessment/residual-issues/detail?projectId=1001&id=15
```

Query 参数：

| 参数        | 位置  | 类型    | 必填 | 说明        |
| ----------- | ----- | ------- | ---- | ----------- |
| `projectId` | Query | Integer | 是   | 项目 ID     |
| `id`        | Query | Long    | 是   | 遗留问题 ID |

### 5.2 成功响应

`data` 为单个 `QaResidualIssueResp`，结构同 2.4。

## 6. 修改遗留问题

### 6.1 请求

```http
POST /projects/quality-assessment/residual-issues/update?projectId=1001&id=15
Content-Type: application/json

{
  "issueDescription": "测试用例未覆盖异常分支（已补充）",
  "ownerName": "李四",
  "proposerName": "王五",
  "plannedFinishTime": "2027-01-15",
  "status": "CLOSE",
  "progressDescription": "用例已补充完成并验证通过",
  "proposedMilestoneId": 7,
  "proposedMilestoneName": "里程碑A"
}
```

Query 参数：

| 参数        | 位置  | 类型    | 必填 | 说明        |
| ----------- | ----- | ------- | ---- | ----------- |
| `projectId` | Query | Integer | 是   | 项目 ID     |
| `id`        | Query | Long    | 是   | 遗留问题 ID |

请求体字段与新增一致，其中：

- `status` 为空时保留原状态。
- `closureRequired` 在修改时 **不生效**，保持创建时的值。
- 来源信息创建后不可修改。
- 提出人 `proposerName` 直接取前端传入值并更新，不再保留原值。
- 提出阶段里程碑 `proposedMilestoneId` / `proposedMilestoneName` 由前端传入并更新。

服务端处理规则：

1. 校验 token 身份，要求具备写权限。
2. 查询指定项目内的有效记录，不存在返回 `40001`。
3. 更新可修改字段（含提出人与提出阶段里程碑）并刷新 `updateBy` / `updateTime`。
4. 将修改前完整数据写入 `qa_residual_issue_log`（`operation_type=UPDATE`），日志写入失败时事务回滚。

### 6.2 成功响应

`data` 为修改后的 `QaResidualIssueResp`，结构同 2.4。

## 7. 批量删除遗留问题

### 7.1 请求

```http
POST /projects/quality-assessment/residual-issues/delete?projectId=1001
Content-Type: application/json

[15, 16, 17]
```

| 参数        | 位置  | 类型       | 必填 | 说明                       |
| ----------- | ----- | ---------- | ---- | -------------------------- |
| `projectId` | Query | Integer    | 是   | 项目 ID                    |
| `ids`       | Body  | List<Long> | 是   | 遗留问题 ID 数组；不能为空 |

服务端处理规则：

1. 校验 token 身份，要求具备写权限。
2. 对 `ids` 去重后逐条查询指定项目内的有效记录；任一条不存在返回 `40001`。
3. 逐条逻辑删除（`deleted=1`），刷新 `updateBy` / `updateTime`。
4. 每条删除前完整数据写入 `qa_residual_issue_log`（`operation_type=DELETE`，`new_data` 为空）。
5. 批量删除在同一事务内执行：任一条查询、删除或日志写入失败，整批回滚。

### 7.2 成功响应

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": null
}
```
