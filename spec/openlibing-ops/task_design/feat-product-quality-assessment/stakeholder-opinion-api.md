# 质量评估周边评估意见接口文档（前端联调）

> 适用范围：质量评估“周边评估意见”模块（`QaStakeholderOpinionController`）的**新增、分页查询、详情查询、修改、批量删除**能力，共 5 个接口。
>
> 本模块为单表维护，记录周边/内部角色、代表、评估结论与评估意见；评估项编码由后端固定为 `surrounding_assessment_opinion_item`（对应 `QaItemCodeConstants.SURROUNDING_ASSESSMENT_OPINION_ITEM.getItemCode()`），前端无需传入 `itemCode`。

数据表：`qa_stakeholder_opinion`（操作日志表 `qa_stakeholder_opinion_log`）。

## 1. 接口清单

接口基础路径：`/projects/quality-assessment/stakeholder-opinions`

| 功能         | 请求方式 | 相对路径   | 成功时 `data` 类型                     |
| ------------ | -------- | ---------- | -------------------------------------- |
| 新增评估意见 | POST     | `/add`     | `QaStakeholderOpinionResp`             |
| 分页查询     | GET      | `/getPage` | `PageResult<QaStakeholderOpinionResp>` |
| 查询详情     | GET      | `/detail`  | `QaStakeholderOpinionResp`             |
| 修改评估意见 | POST     | `/update`  | `QaStakeholderOpinionResp`             |
| 批量删除     | POST     | `/delete`  | `null`                                 |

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

### 2.4 周边评估意见对象 `QaStakeholderOpinionResp`

| 字段                   | 类型    | 是否可能为 null | 说明                                                                                          |
| ---------------------- | ------- | --------------- | --------------------------------------------------------------------------------------------- |
| `id`                   | Long    | 否              | 意见 ID                                                                                       |
| `reportId`             | String  | 否              | 质量评估报告编号                                                                              |
| `communityRole`        | String  | 否              | 周边角色，最大 128 字符                                                                       |
| `internalRole`         | String  | 是              | 内部角色，最大 128 字符                                                                       |
| `representative`       | String  | 是              | 代表，最大 128 字符                                                                           |
| `conclusion`           | String  | 是              | 评估结论：`Go` / `Go With Risk` / `Redirect` / `Reset`，空表示未评估                          |
| `conclusionModifyFlag` | Integer | 否              | 评估结论是否人工修改：`0` 否，`1` 是                                                          |
| `deleteFlag`           | Integer | 否              | 是否可删除：`0`-可删除，`1`-不能删除（初始化生成的意见为 `1`，仅 `0` 可通过批量删除接口删除） |
| `evaluationOpinion`    | String  | 是              | 评估意见，最大 65535 字符                                                                     |
| `createBy`             | String  | 否              | 创建人（操作人中文名称）                                                                      |
| `createTime`           | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`                                                          |
| `updateBy`             | String  | 是              | 最后修改人（操作人中文名称）                                                                  |
| `updateTime`           | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`                                                      |

### 2.5 点灯卷积规则

每次意见新增、修改、删除后，服务端按固定评估项编码 `surrounding_assessment_opinion_item` 自动执行一次公共点灯卷积：

| 条件                                     | 整体结论       |
| ---------------------------------------- | -------------- |
| 意见列表为空，或所有意见均未评估         | `Reset`        |
| 存在 `Redirect`（红灯）                  | `Redirect`     |
| 无 Redirect，存在 `Go With Risk`（黄灯） | `Go With Risk` |
| 只有 `Go`（绿灯）                        | `Go`           |

- 卷积结果写入 `qa_assessment_summary`，记录不存在时自动插入。
- 若整体结论已被人工修改（`conclusionModifyFlag=1`），卷积不再覆盖，保持人工结果。
- 卷积产生的结论变更会写入 `qa_operation_log`。

### 2.6 通用错误响应

| `code`  | `messageCn`                                  | 触发场景                                                     |
| ------- | -------------------------------------------- | ------------------------------------------------------------ |
| `40001` | `质量评估报告不存在或已被删除`               | `reportId` 对应报告不存在                                    |
| `40001` | `周边评估意见记录不存在或已被删除`           | 详情/修改/删除时记录不存在                                   |
| `40001` | `新增周边评估意见失败`                       | 写入意见失败                                                 |
| `40001` | `初始化周边评估意见失败`                     | 分页查询触发首次初始化写入失败                               |
| `40001` | `修改周边评估意见失败，记录不存在或已被删除` | 修改时记录已被其他请求删除                                   |
| `40001` | `删除周边评估意见失败，记录不存在或已被删除` | 删除时记录已被其他请求删除                                   |
| `40001` | `周边评估意见不允许删除`                     | 删除时记录 `deleteFlag` 不为 `0`（初始化生成的意见不可删除） |
| `40001` | `记录周边评估意见操作日志失败`               | 修改/删除时写操作日志失败                                    |
| `40001` | 具体校验提示                                 | 请求参数未通过校验                                           |
| `403`   | `用户身份无效，无权限访问周边评估意见`       | 查询接口 token 缺失或无效                                    |
| `403`   | `用户身份无效，无权限维护周边评估意见`       | 新增/修改/删除接口 token 缺失或无效                          |
| `500`   | `系统异常`                                   | 未被其他处理器捕获的系统异常                                 |

错误响应示例：

```json
{
  "code": 40001,
  "messageCn": "周边评估意见记录不存在或已被删除",
  "messageEn": "params invalid",
  "data": null
}
```

## 3. 周边评估意见接口

### 3.1 新增评估意见

```http
POST /projects/quality-assessment/stakeholder-opinions/add?reportId=QA20261119000001
Content-Type: application/json

{
  "communityRole": "服务端团队",
  "internalRole": "产品经理",
  "representative": "李四",
  "conclusion": "Go With Risk",
  "evaluationOpinion": "整体可交付，需关注遗留性能问题"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

请求体：

| 字段                | 类型   | 必填 | 说明                                                       |
| ------------------- | ------ | ---- | ---------------------------------------------------------- |
| `communityRole`     | String | 是   | 周边角色，最大 128 字符                                    |
| `internalRole`      | String | 否   | 内部角色，最大 128 字符                                    |
| `representative`    | String | 否   | 代表，最大 128 字符                                        |
| `conclusion`        | String | 否   | `Go` / `Go With Risk` / `Redirect` / `Reset`；空表示未评估 |
| `evaluationOpinion` | String | 否   | 评估意见，最大 65535 字符                                  |

服务端处理规则：

- 新增前校验报告存在且未删除。
- `communityRole` 统一去除首尾空白；`conclusion` 传入空白字符串时按未评估（`null`）保存。
- 新增时 `conclusionModifyFlag` 固定为 `0`。
- 新增时 `deleteFlag` 固定为 `0`（可删除），页面新增的意见允许删除。
- 新增成功后立即重新卷积，刷新 `qa_assessment_summary` 中 `surrounding_assessment_opinion_item` 对应的整体结论，并联动刷新 `qa_report.conclusion`（报告整体评估结论）；定时任务由任务在全部模块完成后统一刷新报告结论。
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
    "communityRole": "服务端团队",
    "internalRole": "产品经理",
    "representative": "李四",
    "conclusion": "Go With Risk",
    "conclusionModifyFlag": 0,
    "deleteFlag": 0,
    "evaluationOpinion": "整体可交付，需关注遗留性能问题",
    "createBy": "张三",
    "createTime": "2026-11-23 16:00:00",
    "updateBy": "张三",
    "updateTime": "2026-11-23 16:00:00"
  }
}
```

### 3.2 分页查询评估意见

```http
GET /projects/quality-assessment/stakeholder-opinions/getPage?reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                                |
| ---------- | ----- | ------- | ---- | ----------------------------------- |
| `reportId` | Query | String  | 是   | 质量评估报告编号                    |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数          |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 升序返回，仅返回未删除数据。

首次查询自动初始化：当报告内无有效意见数据时，服务端按固定评估项编码 `surrounding_assessment_opinion_item` 从基础映射表 `qa_assessment_target_relation` 查询映射数据并批量写入 `qa_stakeholder_opinion`，随后返回初始化后的分页数据。映射规则：

| 意见字段          | 取值来源                                                                             |
| ----------------- | ------------------------------------------------------------------------------------ |
| `communityRole`   | 映射表 `target_cn_name`（指标中文名称），为空时回退 `target_en_name`（指标英文名称） |
| `internalRole` 等 | 留空，视为未评估                                                                     |

- 业务表已有有效数据或映射表无该评估项数据时不做任何写入。
- 初始化写入的意见 `deleteFlag` 固定为 `1`（不能删除），页面新增的意见 `deleteFlag` 固定为 `0`（可删除）；前端应根据 `deleteFlag` 控制意见的可删除状态。
- 初始化成功后按最新意见数据重新卷积整体灯色（规则同 2.5）。

### 3.3 查询评估意见详情

```http
GET /projects/quality-assessment/stakeholder-opinions/detail?reportId=QA20261119000001&id=701
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 意见 ID，须为正整数 |

### 3.4 修改评估意见

```http
POST /projects/quality-assessment/stakeholder-opinions/update?reportId=QA20261119000001&id=701
Content-Type: application/json

{
  "communityRole": "服务端团队",
  "internalRole": "产品经理",
  "representative": "李四",
  "conclusion": "Go",
  "evaluationOpinion": "遗留性能问题已闭环，可正常交付"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                |
| ---------- | ----- | ------ | ---- | ------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号    |
| `id`       | Query | Long   | 是   | 意见 ID，须为正整数 |

请求体字段同“新增评估意见”，为全量覆盖。修改会保留原 `conclusionModifyFlag` 值；`deleteFlag` 为系统维护字段，不允许通过修改接口变更（修改保留原值）。前端在发起删除前应依据记录的 `deleteFlag` 判断是否允许删除（`1`-不能删除的记录不发起删除）。记录 `qa_stakeholder_opinion_log`（`resourceType=OPINION`、`operationType=UPDATE`，包含修改前/后完整快照），并重新卷积。

### 3.5 批量删除评估意见

```http
POST /projects/quality-assessment/stakeholder-opinions/delete?reportId=QA20261119000001
Content-Type: application/json

[701, 702]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                   |
| ---------- | ----- | ---------- | ---- | -------------------------------------- |
| `reportId` | Query | String     | 是   | 质量评估报告编号                       |
| `ids`      | Body  | List<Long> | 是   | 意见 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条校验并逻辑删除：

- 删除前校验每条记录的 `deleteFlag` 必须为 `0`（页面新增的意见）；初始化生成的意见（`deleteFlag=1`）不允许删除，校验失败返回 `40001` 错误「周边评估意见不允许删除」。
- 批量删除在同一事务内执行：任一条不存在、`deleteFlag` 校验不通过、删除或日志写入失败，整批回滚。

删除会为每条记录写入 `qa_stakeholder_opinion_log`（`resourceType=OPINION`、`operationType=DELETE`，包含删除前完整快照），整批删除完成后按固定编码 `surrounding_assessment_opinion_item` 重新卷积一次。

## 4. 操作日志说明

| 日志表                       | 记录范围                                                                                                                |
| ---------------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| `qa_stakeholder_opinion_log` | 周边评估意见的修改、删除操作，`resourceType` 固定为 `OPINION`；保存修改前完整快照与修改后快照（删除时 `newData` 为空）  |
| `qa_operation_log`           | 本模块自动卷积 `qa_assessment_summary` 时的整体结论操作，`item_code` 使用固定编码 `surrounding_assessment_opinion_item` |
