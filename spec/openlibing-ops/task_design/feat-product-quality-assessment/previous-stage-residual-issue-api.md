# 上阶段遗留问题接口文档（前端联调）

> 适用范围：`QaResidualIssueController` 中 **上阶段遗留问题** 只读查询，共 1 个接口。
>
> 本模块只提供查询，不提供新增、修改、删除。遗留问题维护接口见 `residual-issue-api.md`。

## 1. 接口清单

统一基础路径：`/projects/quality-assessment/residual-issues`

| 功能                   | 请求方式 | 相对路径                  | 成功时 `data` 类型                |
| ---------------------- | -------- | ------------------------- | --------------------------------- |
| 分页查询上阶段遗留问题 | GET      | `/previous-stage/getPage` | `PageResult<QaResidualIssueResp>` |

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

### 2.3 分页结构 `PageResult<T>`

| 字段       | 类型    | 说明                 |
| ---------- | ------- | -------------------- |
| `records`  | Array   | 当前页数据           |
| `total`    | Integer | 满足条件的记录总数   |
| `page`     | Integer | 当前页码，从 `1` 开始 |
| `pageSize` | Integer | 每页条数             |

### 2.4 遗留问题对象 `QaResidualIssueResp`

| 字段                    | 类型    | 是否可能为 null | 说明                                       |
| ----------------------- | ------- | --------------- | ------------------------------------------ |
| `id`                    | Long    | 否              | 遗留问题 ID                                |
| `projectId`             | Integer | 否              | 项目 ID                                    |
| `milestoneId`           | Long    | 否              | 关联里程碑 ID                              |
| `issueDescription`      | String  | 否              | 遗留问题描述                               |
| `sourceType`            | String  | 否              | 来源类型：`MANUAL` / `QUALITY_EVALUATION`   |
| `sourceName`            | String  | 是              | 来源名称                                   |
| `sourceReportId`        | String  | 是              | 来源质量评估报告编号                       |
| `sourceItemCode`        | String  | 是              | 来源固定评估项编码                         |
| `proposerId`            | String  | 否              | 提出人用户 ID                              |
| `proposerName`          | String  | 否              | 提出人姓名                                 |
| `proposedMilestoneId`   | Long    | 否              | 提出阶段里程碑 ID                          |
| `proposedMilestoneName` | String  | 否              | 提出阶段里程碑名称                         |
| `closureRequired`       | Integer | 否              | 提出阶段是否要求闭环：`0` 否，`1` 是       |
| `ownerName`             | String  | 否              | 责任人                                     |
| `plannedFinishTime`     | String  | 否              | 计划完成日期                               |
| `status`                | String  | 否              | 状态：`OPEN` 打开 / `CLOSED` 关闭          |
| `progressDescription`   | String  | 是              | 进展说明                                   |
| `createBy`              | String  | 否              | 创建人用户 ID                              |
| `createTime`            | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`       |
| `updateBy`              | String  | 否              | 最后修改人用户 ID                          |
| `updateTime`            | String  | 否              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`   |

### 2.5 通用错误响应

| `code`  | `messageCn`                        | 触发场景                                |
| ------- | ---------------------------------- | --------------------------------------- |
| `40001` | `里程碑不存在或已被删除`           | `milestoneId` 对应里程碑不存在          |
| `40001` | `项目 ID 格式不正确，必须为数字`   | 里程碑绑定的项目 ID 无法转换为整数      |
| `40001` | 具体校验提示                       | 请求参数未通过校验                      |
| `403`   | `用户身份无效，无权限访问遗留问题` | token 缺失、无效                        |
| `500`   | `系统异常`                         | 未被其他处理器捕获的系统异常            |

## 3. 分页查询上阶段遗留问题

### 3.1 查询口径

以**当前里程碑的创建时间**为基准：

1. 取当前里程碑绑定的项目 `project_id`。
2. 在 `qa_residual_issue` 中筛选同一项目、未逻辑删除的记录。
3. 通过 `proposed_milestone_id` 关联 `pq_milestone`，仅保留 `pq_milestone.create_time` **早于**当前里程碑 `create_time` 的记录。
4. 即：只返回在当前里程碑之前创建的各里程碑提出的遗留问题；当前里程碑自身提出的记录不返回。

返回顺序：按提出阶段里程碑创建时间倒序，同一里程碑内按遗留问题 `id` 倒序。

### 3.2 请求

```http
GET /projects/quality-assessment/residual-issues/previous-stage/getPage?milestoneId=7&page=1&pageSize=20
```

Query 参数：

| 参数          | 位置  | 类型    | 必填 | 说明                                                       |
| ------------- | ----- | ------- | ---- | ---------------------------------------------------------- |
| `milestoneId` | Query | Long    | 是   | 当前里程碑 ID，服务端据此确定项目与"上阶段"的时间基准       |
| `page`        | Query | Integer | 否   | 页码，从 `1` 开始，默认 `1`                                |
| `pageSize`    | Query | Integer | 否   | 每页条数，默认 `20`，最大 `200`                            |

### 3.3 成功响应

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "records": [
      {
        "id": 8,
        "projectId": 1001,
        "milestoneId": 5,
        "issueDescription": "回归测试范围不足",
        "sourceType": "QUALITY_EVALUATION",
        "sourceName": "质量评估报告",
        "sourceReportId": "QA20261015000001",
        "sourceItemCode": "TEST_EXECUTION",
        "proposerId": "u10086",
        "proposerName": "u10086",
        "proposedMilestoneId": 5,
        "proposedMilestoneName": "里程碑A",
        "closureRequired": 1,
        "ownerName": "王五",
        "plannedFinishTime": "2026-11-30",
        "status": "OPEN",
        "progressDescription": "已补充回归用例",
        "createBy": "u10086",
        "createTime": "2026-10-15 09:30:00",
        "updateBy": "u10088",
        "updateTime": "2026-11-01 14:20:00"
      }
    ],
    "total": 1,
    "page": 1,
    "pageSize": 20
  }
}
```

### 3.4 空结果

当前项目不存在更早里程碑遗留问题时，返回空列表：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "records": [],
    "total": 0,
    "page": 1,
    "pageSize": 20
  }
}
```
