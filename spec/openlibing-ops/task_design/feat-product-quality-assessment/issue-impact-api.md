# 质量评估遗留ISSUE影响分析统一接口文档（前端联调）

> 适用范围：质量评估《DFX可靠性遗留ISSUE影响分析》《DFX性能遗留ISSUE影响分析》《DFX网络安全遗留ISSUE影响分析》《DFX兼容性遗留ISSUE影响分析》《资料遗留ISSUE影响分析》5 个模块（统一由 `QaDfxIssueImpactController` 提供）的**新增、分页查询、详情查询、修改、批量删除**能力，以及 **Excel 导入与模板下载** 能力（位于 `QaImportController`），共 7 个接口。
>
> 5 个模块原先各自暴露 5 个影响分析接口（合计 25 个），现已合并为同一组接口，前端通过 Query 参数 `itemCode` 指定归属模块。各模块的业务逻辑、数据库表、操作日志表与错误提示均保持不变，仅接口入口合并。
>
> 各模块的评估记录接口仍保留在原模块文档中；影响分析不再参与点灯卷积。

## 1. itemCode 与模块映射

接口基础路径：`/projects/quality-assessment/issue-impacts`

| `itemCode`             | 模块名称                    | 影响分析日志表          | 原接口基础路径                                              |
| ---------------------- | --------------------------- | ----------------------- | ----------------------------------------------------------- |
| `dfx_reliability`      | DFX可靠性遗留ISSUE影响分析  | `qa_reliability_log`    | `/projects/quality-assessment/dfx-reliability`              |
| `dfx_performance`      | DFX性能遗留ISSUE影响分析    | `qa_performance_log`    | `/projects/quality-assessment/dfx-performance`              |
| `dfx_network_security` | DFX网络安全遗留ISSUE影响分析 | `qa_security_log`       | `/projects/quality-assessment/dfx-network-security`         |
| `dfx_compatibility`    | DFX兼容性遗留ISSUE影响分析  | `qa_compatibility_log`  | `/projects/quality-assessment/dfx-compatibility`            |
| `material`             | 资料遗留ISSUE影响分析       | `qa_documentation_log`  | `/projects/quality-assessment/documentation`                |

`itemCode` 必填且只接受上表中的 5 个值，传入其他值返回 `40001`：`不支持的评估项编码：<itemCode>，仅支持 dfx_reliability、dfx_performance、dfx_network_security、dfx_compatibility、material`。

## 2. 接口清单

| 功能             | 请求方式 | 相对路径     | 成功时 `data` 类型                    |
| ---------------- | -------- | ------------ | ------------------------------------- |
| 新增影响分析     | POST     | `/add`       | `QaIssueImpactResp`                   |
| 分页查询影响分析 | GET      | `/getPage`   | `PageResult<QaIssueImpactResp>`       |
| 查询影响分析详情 | GET      | `/detail`    | `QaIssueImpactResp`                   |
| 修改影响分析     | POST     | `/update`    | `QaIssueImpactResp`                   |
| 批量删除影响分析 | POST     | `/delete`    | `null`                                |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

所有接口均通过 Query 参数 `reportId` 指定当前质量评估报告编号，通过 Query 参数 `itemCode` 指定归属模块。新增会校验报告存在且未删除；分页/详情查询按 `reportId` 过滤，仅返回未删除数据。

> 影响分析还支持 Excel 批量导入：`POST /projects/quality-assessment/imports/excel?reportId=<reportId>&itemCode=<itemCode>`（`QaImportController`），详见 4.6。
>
> 导入模板可通过 `GET /projects/quality-assessment/imports/template?itemCode=<itemCode>`（`QaImportController`）下载，详见 4.7。

## 3. 通用约定

### 3.1 身份认证

接口要求请求携带有效的 `token` Cookie，服务端从 JWT 中读取用户身份。

- 不接收通过 Query 参数或请求体传递的用户身份。
- token 缺失、无效或无法解析出用户 ID 时，返回业务状态码 `403`。

### 3.2 统一响应结构

所有业务响应使用产品质量模块专用 `Result<T>`：

| 字段        | 类型    | 说明                            |
| ----------- | ------- | ------------------------------- |
| `code`      | Integer | 业务状态码，成功固定为 `200`    |
| `messageCn` | String  | 中文消息，成功为 `成功`         |
| `messageEn` | String  | 英文消息，成功为 `success`      |
| `data`      | T/null  | 业务数据；异常响应通常为 `null` |

前端应根据响应体中的 `code` 判断业务是否成功，不要只依赖 HTTP 状态码。

### 3.3 分页结构 `PageResult<T>`

| 字段       | 类型    | 说明                 |
| ---------- | ------- | -------------------- |
| `records`  | Array   | 当前页数据           |
| `total`    | Integer | 满足条件的记录总数   |
| `page`     | Integer | 当前页码，从 `1` 开始 |
| `pageSize` | Integer | 每页条数             |

### 3.4 影响分析对象 `QaIssueImpactResp`

| 字段               | 类型    | 是否可能为 null | 说明                                     |
| ------------------ | ------- | --------------- | ---------------------------------------- |
| `id`               | Long    | 否              | 影响分析 ID                              |
| `reportId`         | String  | 否              | 质量评估报告编号                         |
| `issueNo`          | String  | 否              | ISSUE 编号                               |
| `issueDescription` | String  | 是              | 问题描述                                 |
| `priority`         | String  | 是              | 优先级                                   |
| `status`           | String  | 是              | 状态：`OPEN` / `CLOSE`      |
| `resultImpact`     | String  | 是              | 结果影响                                 |
| `causeAnalysis`    | String  | 是              | 原因分析                                 |
| `createBy`         | String  | 否              | 创建人（操作人中文名称）                            |
| `createTime`       | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`     |
| `updateBy`         | String  | 是              | 最后修改人（操作人中文名称）                        |
| `updateTime`       | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss` |

### 3.5 请求体字段 `QaIssueImpactSaveReq`

| 字段               | 类型   | 必填 | 说明                                       |
| ------------------ | ------ | ---- | ------------------------------------------ |
| `issueNo`          | String | 是   | ISSUE 编号，最大 128 字符                  |
| `issueDescription` | String | 否   | 问题描述，最大 65535 字符                  |
| `priority`         | String | 否   | 优先级，最大 32 字符                       |
| `status`           | String | 否   | `OPEN` / `CLOSE`；空表示未填写 |
| `resultImpact`     | String | 否   | 结果影响，最大 65535 字符                  |
| `causeAnalysis`    | String | 否   | 原因分析，最大 65535 字符                  |

### 3.6 通用错误响应

| `code`  | `messageCn`                                            | 触发场景                                 |
| ------- | ------------------------------------------------------ | ---------------------------------------- |
| `40001` | `质量评估报告不存在或已被删除`                         | `reportId` 对应报告不存在                 |
| `40001` | `不支持的评估项编码：<itemCode>，仅支持 ...`           | `itemCode` 不在 5 个受支持编码内          |
| `40001` | `<模块名>遗留ISSUE影响分析记录不存在或已被删除`        | 详情/修改/删除时记录不存在                |
| `40001` | `新增<模块名>遗留ISSUE影响分析失败`                    | 写入影响分析失败                         |
| `40001` | `修改<模块名>遗留ISSUE影响分析失败，记录不存在或已被删除` | 修改时记录已被其他请求删除            |
| `40001` | `删除<模块名>遗留ISSUE影响分析失败，记录不存在或已被删除` | 删除时记录已被其他请求删除            |
| `40001` | `记录<模块名>操作日志失败`                             | 修改/删除时写日志失败，事务整体回滚      |
| `40001` | 具体校验提示                                           | 请求参数未通过校验                       |
| `403`   | `用户身份无效，无权限访问<模块名>`                     | 查询类接口 token 缺失或无效              |
| `403`   | `用户身份无效，无权限维护<模块名>`                     | 新增/修改/删除接口 token 缺失或无效      |
| `500`   | `系统异常`                                             | 未被其他处理器捕获的系统异常             |

上表中 `<模块名>` 由 `itemCode` 决定，与合并前各模块的错误提示完全一致。

## 4. 接口详情

### 4.1 新增影响分析

```http
POST /projects/quality-assessment/issue-impacts/add?itemCode=dfx_reliability&reportId=QA20261119000001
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

| 参数       | 位置  | 类型   | 必填 | 说明                                                       |
| ---------- | ----- | ------ | ---- | ---------------------------------------------------------- |
| `itemCode` | Query | String | 是   | 评估项编码，取值见第 1 节                                  |
| `reportId` | Query | String | 是   | 质量评估报告编号                                           |

请求体字段见 3.5。服务端处理规则：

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
    "createBy": "张三",
    "createTime": "2026-11-23 17:00:00",
    "updateBy": "张三",
    "updateTime": "2026-11-23 17:00:00"
  }
}
```

### 4.2 分页查询影响分析

```http
GET /projects/quality-assessment/issue-impacts/getPage?itemCode=dfx_performance&reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                               |
| ---------- | ----- | ------- | ---- | ---------------------------------- |
| `itemCode` | Query | String  | 是   | 评估项编码，取值见第 1 节          |
| `reportId` | Query | String  | 是   | 质量评估报告编号                   |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数         |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回未删除数据。

### 4.3 查询影响分析详情

```http
GET /projects/quality-assessment/issue-impacts/detail?itemCode=dfx_network_security&reportId=QA20261119000001&id=601
```

| 参数       | 位置  | 类型   | 必填 | 说明                        |
| ---------- | ----- | ------ | ---- | --------------------------- |
| `itemCode` | Query | String | 是   | 评估项编码，取值见第 1 节   |
| `reportId` | Query | String | 是   | 质量评估报告编号            |
| `id`       | Query | Long   | 是   | 影响分析 ID，须为正整数     |

### 4.4 修改影响分析

```http
POST /projects/quality-assessment/issue-impacts/update?itemCode=dfx_compatibility&reportId=QA20261119000001&id=601
Content-Type: application/json

{
  "issueNo": "ISSUE-2026-101",
  "issueDescription": "长稳测试中偶现单板复位",
  "priority": "P1",
  "status": "CLOSE",
  "resultImpact": "无影响",
  "causeAnalysis": "电源抖动问题已修复并验证"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                        |
| ---------- | ----- | ------ | ---- | --------------------------- |
| `itemCode` | Query | String | 是   | 评估项编码，取值见第 1 节   |
| `reportId` | Query | String | 是   | 质量评估报告编号            |
| `id`       | Query | Long   | 是   | 影响分析 ID，须为正整数     |

请求体字段同“新增影响分析”，为全量覆盖。修改会写入对应模块的影响分析日志表（`resourceType=IMPACT`、`operationType=UPDATE`，包含修改前/后完整快照），不触发点灯卷积。

### 4.5 批量删除影响分析

```http
POST /projects/quality-assessment/issue-impacts/delete?itemCode=material&reportId=QA20261119000001
Content-Type: application/json

[601, 602]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                      |
| ---------- | ----- | ---------- | ---- | ----------------------------------------- |
| `itemCode` | Query | String     | 是   | 评估项编码，取值见第 1 节                 |
| `reportId` | Query | String     | 是   | 质量评估报告编号                          |
| `ids`      | Body  | List<Long> | 是   | 影响分析 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除。批量删除在同一事务内执行：任一条不存在、删除或日志写入失败，整批回滚。删除会为每条记录写入对应模块影响分析日志表（`resourceType=IMPACT`、`operationType=DELETE`，包含删除前完整快照），不触发点灯卷积。

### 4.6 导入影响分析（Excel）

```http
POST /projects/quality-assessment/imports/excel?reportId=QA20261119000001&itemCode=dfx_reliability
Content-Type: multipart/form-data

file=<DFX可靠性遗留ISSUE影响分析.xlsx>
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明                       |
| ---------- | ----- | ------ | ---- | -------------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号           |
| `itemCode` | Query | String | 是   | 评估项编码，取值见第 1 节  |

Form 参数：

| 参数   | 类型          | 必填 | 说明                       |
| ------ | ------------- | ---- | -------------------------- |
| `file` | MultipartFile | 是   | `.xlsx` 或 `.xls` 格式文件 |

Excel 模板列（第 1 行为表头，列名与顺序必须与模板一致）：

| 列名     | 必填 | 对应字段           | 长度上限 | 取值说明                          |
| -------- | ---- | ------------------ | -------- | -------------------------------------------- |
| ISSUE    | 是   | `issueNo`          | 128      | ISSUE 编号                                   |
| 问题描述 | 否   | `issueDescription` | 65535    |                                              |
| 优先级   | 否   | `priority`         | 32       | P0、P1、P2、P3                               |
| 状态     | 否   | `status`           | 32       | OPEN、CLOSE；`Open` → `OPEN`，`Close` → `CLOSE`，不区分大小写，其他值导入失败 |
| 结果影响 | 否   | `resultImpact`     | 65535    |                                              |
| 原因分析 | 否   | `causeAnalysis`    | 65535    |                                              |

服务端处理规则：

- 导入前校验写权限与报告存在且未删除。
- 导入前校验表头：第 1 行表头名称与顺序必须与模板一致，否则返回 `40001` 并提示具体列，避免表头不一致导致字段被静默忽略、导入后显示为空。
- 导入前逐行校验字段长度，超长时返回 `40001`，提示 `第<N>行ISSUE编号长度不能超过128` 等，避免写入数据库报错。
- 数据行数不能超过 `50000` 行，超过时返回 `40001` 并提示 `Excel数据行数不能超过50000行`；行数在解析阶段边读边计数，超过上限立即中止解析。
- 整行全空的数据行自动跳过；`ISSUE` 为空时返回 `40001`，提示对应 Excel 行号。
- 状态按上表转换，无法识别的值整批导入失败并返回行号：`第<N>行状态只能为OPEN或CLOSE`；字段为空或空白时按未填写处理，允许导入。
- 整批导入在同一事务内执行，任一行失败整批回滚；导入不写操作日志，不触发点灯卷积。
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
GET /projects/quality-assessment/imports/template?itemCode=dfx_reliability
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明                      |
| ---------- | ----- | ------ | ---- | ------------------------- |
| `itemCode` | Query | String | 是   | 评估项编码，取值见第 1 节 |

响应说明：

- 响应为 `.xlsx` 二进制流，`Content-Type` 为 `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`。
- 响应头 `Content-Disposition: attachment;filename=<URL 编码后的模板名>.xlsx`，模板文件名为 `<模块名称>遗留ISSUE影响分析.xlsx`（如 `dfx_reliability` 对应 `DFX-可靠性遗留ISSUE影响分析.xlsx`、`material` 对应 `资料遗留ISSUE影响分析.xlsx`）。
- 5 个模块共用同一套模板列，仅包含第 1 行表头，列与 4.6 的模板列一致；用户填写后通过 4.6 导入接口上传。
- 模板仅对 `状态` 列内置下拉数据验证，取值与列表页下拉一致；其余字段自由填写。
- `itemCode` 为空或不在支持范围内时返回 `40001`。

## 5. 旧接口迁移对照

| 原接口                                                                 | 新接口                                                        |
| ---------------------------------------------------------------------- | ------------------------------------------------------------- |
| `POST /projects/quality-assessment/<模块路径>/issue-impacts/add`        | `POST /projects/quality-assessment/issue-impacts/add`         |
| `GET /projects/quality-assessment/<模块路径>/issue-impacts/getPage`     | `GET /projects/quality-assessment/issue-impacts/getPage`      |
| `GET /projects/quality-assessment/<模块路径>/issue-impacts/detail`      | `GET /projects/quality-assessment/issue-impacts/detail`       |
| `POST /projects/quality-assessment/<模块路径>/issue-impacts/update`     | `POST /projects/quality-assessment/issue-impacts/update`      |
| `POST /projects/quality-assessment/<模块路径>/issue-impacts/delete`     | `POST /projects/quality-assessment/issue-impacts/delete`      |

迁移时在原请求的 Query 参数中补充 `itemCode` 即可，原 `<模块路径>` 与 `itemCode` 的对应关系见第 1 节。原各模块的 `issue-impacts/*` 接口已下线。
