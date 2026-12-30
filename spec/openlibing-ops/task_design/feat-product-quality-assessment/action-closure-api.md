# 质量评估措施闭环情况接口文档（前端联调）

> 适用范围：质量评估“措施闭环情况”模块（`QaActionClosureController`）的**手动同步、新增、分页查询、详情查询、修改、批量删除、闭环率统计**能力，共 7 个接口。
>
> 本模块为单表维护，记录措施描述、状态、问题/风险、影响、措施计划与责任人，明细不含评估结论；手动同步、定时同步及自定义数据新增、修改、删除完成后均按措施闭环率自动卷积评估项整体结论，同步维护的数据来源于质量策划措施跟踪（`pq_action_tracking`）。

数据表：`qa_action_closure`（操作日志表 `qa_action_closure_log`）。

## 1. 接口清单

接口基础路径：`/projects/quality-assessment/action-closures`

| 功能             | 请求方式 | 相对路径         | 成功时 `data` 类型                |
| ---------------- | -------- | ---------------- | --------------------------------- |
| 手动同步措施闭环 | POST     | `/sync`          | `Integer`                         |
| 新增措施记录     | POST     | `/add`           | `QaActionClosureResp`             |
| 分页查询         | GET      | `/getPage`       | `PageResult<QaActionClosureResp>` |
| 查询详情         | GET      | `/detail`        | `QaActionClosureResp`             |
| 修改措施记录     | POST     | `/update`        | `QaActionClosureResp`             |
| 批量删除         | POST     | `/delete`        | `null`                            |
| 措施闭环率统计   | GET      | `/closure-stats` | `ActionClosureStatsResp`          |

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

### 2.4 措施闭环对象 `QaActionClosureResp`

| 字段                   | 类型    | 是否可能为 null | 说明                                                 |
| ---------------------- | ------- | --------------- | ---------------------------------------------------- |
| `id`                   | Long    | 否              | 记录 ID                                              |
| `reportId`             | String  | 否              | 质量评估报告编号                                     |
| `actionDescription`    | String  | 否              | 措施描述，最大 65535 字符                            |
| `status`               | String  | 是              | 状态：`OPEN` / `CLOSE`                               |
| `issueRiskDescription` | String  | 是              | 问题/风险描述，最大 65535 字符                       |
| `impact`               | String  | 是              | 影响，最大 65535 字符                                |
| `actionPlan`           | String  | 是              | 措施计划，最大 65535 字符                            |
| `ownerName`            | String  | 是              | 责任人，最大 128 字符                                |
| `sourceId`             | Long    | 是              | 来源行 ID（措施跟踪主键，自定义数据为空）            |
| `customFlag`           | Integer | 否              | 是否自定义：0-否（同步或初始化维护），1-是（默认值） |
| `createBy`             | String  | 否              | 创建人（操作人中文名称）                             |
| `createTime`           | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`                 |
| `updateBy`             | String  | 是              | 最后修改人（操作人中文名称）                         |
| `updateTime`           | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`             |

### 2.5 点灯卷积规则

与其他原子项按明细评估结论卷积不同，本模块明细不含评估结论，**按措施闭环率点灯**：

- 手动同步、定时同步及自定义数据新增、修改、删除完成后均自动卷积评估项整体结论并写入 `qa_assessment_summary`：全部关闭为 `Go`（绿灯），未全部关闭为 `Redirect`（红灯），无数据为 `Reset`（灰灯）
- 汇总结论被人工修改（`conclusion_modify_flag=1`）时不覆盖人工结果；手动同步后立即联动卷积报告整体评估结论，定时同步只卷积评估项结论，报告整体结论由定时同步编排统一卷积
- **恢复整体评估结论适配**：`POST /projects/quality-assessment/summaries/revert` 恢复本原子项结论时同样按措施闭环率恢复——未全部关闭为 `Redirect`（红灯），全部关闭为 `Go`（绿灯），无数据为 `Reset`（灰灯），不会误恢复为灰灯
- 手动新增、修改、删除记录会按措施闭环率重新卷积 `qa_assessment_summary` 的自动结论并联动报告整体结论（结论未变化时不重复写入）；整体点灯结论统一通过 `GET /projects/quality-assessment/summaries/detail`（原子项编码 `measure_close_status`）查询

### 2.6 通用错误响应

| `code`  | `messageCn`                                              | 触发场景                                     |
| ------- | -------------------------------------------------------- | -------------------------------------------- |
| `40001` | `质量评估报告不存在或已被删除`                           | `reportId` 对应报告不存在                    |
| `40001` | `措施闭环情况记录不存在或已被删除`                       | 详情/修改/删除时记录不存在                   |
| `40001` | `新增措施闭环情况失败`                                   | 写入记录失败                                 |
| `40001` | `修改措施闭环情况失败，记录不存在或已被删除`             | 修改时记录已被其他请求删除                   |
| `40001` | `删除措施闭环情况失败，记录不存在或已被删除`             | 删除时记录已被其他请求删除                   |
| `40001` | `同步维护的措施闭环数据不允许删除，仅支持删除自定义数据` | 批量删除时包含同步维护数据（`customFlag=0`） |
| `40001` | `质量评估报告未关联里程碑，无法同步措施闭环数据`         | 手动同步时报告未关联里程碑                   |
| `40001` | `同步刷新措施闭环数据失败`                               | 手动同步刷新存量同步行失败                   |
| `40001` | `同步插入措施闭环数据失败`                               | 手动同步插入缺失同步行失败                   |
| `40001` | `清理失效措施闭环同步数据失败`                           | 手动同步清理失效同步行失败                   |
| `40001` | `记录措施闭环情况操作日志失败`                           | 修改/删除时写操作日志失败                    |
| `40001` | 具体校验提示                                             | 请求参数未通过校验                           |
| `403`   | `用户身份无效，无权限访问措施闭环情况`                   | 查询接口 token 缺失或无效                    |
| `403`   | `用户身份无效，无权限维护措施闭环情况`                   | 新增/修改/删除接口 token 缺失或无效          |
| `500`   | `系统异常`                                               | 未被其他处理器捕获的系统异常                 |

错误响应示例：

```json
{
  "code": 40001,
  "messageCn": "措施闭环情况记录不存在或已被删除",
  "messageEn": "params invalid",
  "data": null
}
```

## 3. 措施闭环情况接口

### 3.1 新增措施记录

```http
POST /projects/quality-assessment/action-closures/add?reportId=QA20261119000001
Content-Type: application/json

{
  "actionDescription": "关键性能指标不达标问题闭环",
  "status": "OPEN",
  "issueRiskDescription": "高并发场景下响应时间超过目标值",
  "impact": "影响核心业务体验，存在客户投诉风险",
  "actionPlan": "11 月底前完成性能优化并回归验证",
  "ownerName": "张三"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

请求体：

| 字段                   | 类型   | 必填 | 说明                           |
| ---------------------- | ------ | ---- | ------------------------------ |
| `actionDescription`    | String | 是   | 措施描述，最大 65535 字符      |
| `status`               | String | 否   | `OPEN` / `CLOSE`；空表示未填写 |
| `issueRiskDescription` | String | 否   | 问题/风险描述，最大 65535 字符 |
| `impact`               | String | 否   | 影响，最大 65535 字符          |
| `actionPlan`           | String | 否   | 措施计划，最大 65535 字符      |
| `ownerName`            | String | 否   | 责任人，最大 128 字符          |

服务端处理规则：

- 新增前校验报告存在且未删除。
- `actionDescription` 统一去除首尾空白；`status` 传入空白字符串时按未填写（`null`）保存。
- 新增不写操作日志；新增完成后按措施闭环率重新卷积点灯（含联动报告整体结论）。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 601,
    "reportId": "QA20261119000001",
    "actionDescription": "关键性能指标不达标问题闭环",
    "status": "OPEN",
    "issueRiskDescription": "高并发场景下响应时间超过目标值",
    "impact": "影响核心业务体验，存在客户投诉风险",
    "actionPlan": "11 月底前完成性能优化并回归验证",
    "ownerName": "张三",
    "createBy": "张三",
    "createTime": "2026-11-23 16:00:00",
    "updateBy": "张三",
    "updateTime": "2026-11-23 16:00:00"
  }
}
```

### 3.2 分页查询措施记录

```http
GET /projects/quality-assessment/action-closures/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                                |
| ---------- | ----- | ------- | ---- | ----------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                    |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数          |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

### 3.3 查询措施记录详情

```http
GET /projects/quality-assessment/action-closures/detail?reportId=QA20261119000001&id=601
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 记录 ID，须为正整数 |

### 3.4 修改措施记录

```http
POST /projects/quality-assessment/action-closures/update?reportId=QA20261119000001&id=601
Content-Type: application/json

{
  "actionDescription": "关键性能指标不达标问题闭环",
  "status": "CLOSE",
  "issueRiskDescription": "高并发场景下响应时间超过目标值",
  "impact": "无",
  "actionPlan": "已完成性能优化并回归验证",
  "ownerName": "张三"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 记录 ID，须为正整数 |

请求体字段同“新增措施记录”，为全量覆盖。修改会记录 `qa_action_closure_log`（`resourceType=ACTION`、`operationType=UPDATE`，包含修改前/后完整快照），修改完成后按措施闭环率重新卷积点灯（含联动报告整体结论）。

### 3.5 批量删除措施记录

```http
POST /projects/quality-assessment/action-closures/delete?reportId=QA20261119000001
Content-Type: application/json

[601, 602]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                   |
| ---------- | ----- | ---------- | ---- | -------------------------------------- |
| `reportId` | Query | String     | 是   | 质量评估报告编号                       |
| `ids`      | Body  | List<Long> | 是   | 记录 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条记录不存在、删除或日志写入失败，整批回滚。删除会为每条记录写入 `qa_action_closure_log`（`resourceType=ACTION`、`operationType=DELETE`，包含删除前完整快照），删除完成后按措施闭环率重新卷积点灯（含联动报告整体结论）。

**同步数据删除限制**：同步维护的数据（`customFlag=0`）不允许删除；新增、删除自定义数据（`customFlag=1`）功能保留。

### 3.6 手动同步措施闭环（来源：质量策划措施跟踪）

```http
POST /projects/quality-assessment/action-closures/sync?reportId=QA20261119000001
```

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

按报告关联的里程碑从质量策划措施跟踪拉取数据并按字段映射写入，幂等可重复执行：

| 闭环表字段             | 来源（措施跟踪字段）                        |
| ---------------------- | ------------------------------------------- |
| `actionDescription`    | `measure`（措施）                           |
| `status`               | `status`（状态，统一转换为 `OPEN`/`CLOSE`） |
| `issueRiskDescription` | `problemRiskCase`（问题/风险/案例）         |
| `impact`               | 无来源，人工编辑字段，同步不覆盖            |
| `actionPlan`           | `progressDescription`（进展说明）           |
| `ownerName`            | `ownerName`（责任人）                       |

同步规则：

- **状态归一化**：来源状态为关闭语义（`CLOSE` 忽略大小写或中文"关闭"）时同步为 `CLOSE`，其余同步为 `OPEN`，空值保持为空；不透传"打开/关闭"等原始文案，保证闭环率统计按 `CLOSE` 口径生效
- **同步后自动卷积点灯**：同步完成后按措施闭环率卷积评估项整体结论并写入评估结论汇总（与其他原子项按明细评估结论卷积不同）——全部关闭为 `Go`（绿灯），未全部关闭为 `Redirect`（红灯），无数据为 `Reset`（灰灯）；汇总结论被人工修改（`conclusion_modify_flag=1`）时不覆盖；手动同步后立即联动卷积报告整体评估结论，定时同步只卷积评估项结论，报告整体结论由定时同步编排统一卷积；整体点灯通过统一接口 `GET /projects/quality-assessment/summaries/detail` 查询
- 已有同步数据（`customFlag=0`，按 `sourceId` 绑定措施跟踪行）按来源刷新上述映射字段，`impact` 保持人工编辑值
- 缺失行补齐插入（`customFlag=0`，`impact` 为空）
- 措施跟踪已删除行对应的同步行逻辑清理
- 自定义数据（`customFlag=1`）整行跳过
- 手动同步不写操作日志，但记录同步日志（`qa_sync_log`，原子项编码 `measure_close_status`），供查询原子项最近一次同步时间使用
- **定时同步接入**：该同步已注册为质量评估定时同步任务（任务名"措施闭环情况"），由
  `GET /schedule/quality-assessment/sync`（DolphinScheduler 编排）遍历所有有效报告自动执行，
  操作人记为 `SYSTEM`；报告未关联里程碑时定时同步跳过（不视为失败），手动同步仍返回业务错误
- **里程碑结束跳过**：里程碑已实际结束（`pq_milestone.actual_time` 非空）时不执行同步，手动与定时同步均静默返回 `data = 0`，不视为失败

成功响应：`data` 为实际同步条数（更新 + 补齐插入 + 清理）。

```json
{ "code": 200, "messageCn": "成功", "messageEn": "success", "data": 8 }
```

### 3.7 措施闭环率统计

```http
GET /projects/quality-assessment/action-closures/closure-stats?reportId=QA20261119000001
```

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

响应对象 `ActionClosureStatsResp`：

| 字段          | 类型   | 说明                                                                     |
| ------------- | ------ | ------------------------------------------------------------------------ |
| `total`       | Long   | 措施闭环总数（未删除记录数）                                             |
| `closed`      | Long   | 已关闭数量（状态为 `CLOSE`）                                             |
| `closureRate` | String | 措施闭环率（`close/所有`，百分比字符串，保留 2 位小数）；无数据时为 `--` |

> 整体评估结论点灯不再随本接口返回：同步完成后评估项结论已按闭环率自动卷积，前端统一通过评估结论汇总接口 `GET /projects/quality-assessment/summaries/detail`（原子项编码 `measure_close_status`）查询点灯。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "total": 8,
    "closed": 6,
    "closureRate": "75.00"
  }
}
```

无数据响应示例（`total = 0`）：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "total": 0,
    "closed": 0,
    "closureRate": "--"
  }
}
```

## 4. 操作日志说明

| 日志表                  | 记录范围                                                                                                              |
| ----------------------- | --------------------------------------------------------------------------------------------------------------------- |
| `qa_action_closure_log` | 措施闭环记录的修改、删除操作，`resourceType` 固定为 `ACTION`；保存修改前完整快照与修改后快照（删除时 `newData` 为空） |
