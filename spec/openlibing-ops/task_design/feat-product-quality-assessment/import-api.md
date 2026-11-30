# 质量评估 Excel 导入接口文档（前端联调）

> 适用范围：`QaImportController` 提供的质量评估明细 **Excel 导入** 与 **导入模板下载** 能力，共 2 个接口。
>
> 导入采用统一入口，前端通过 `itemCode` 指定目标评估项，服务端按评估项分发到测试执行完成、遗留ISSUE问题、DFX（可靠性/性能/网络安全/兼容性）、资料等业务模块。`itemCode` 取值须在支持范围内，否则返回参数错误。

## 1. 接口清单

基础路径：`/projects/quality-assessment/imports`

| 功能                | 请求方式 | 相对路径    | 成功时响应                         |
| ------------------- | -------- | ----------- | ---------------------------------- |
| 按评估项导入 Excel  | POST     | `/excel`    | `Result<Integer>`，`data` 为导入行数 |
| 下载 Excel 导入模板 | GET      | `/template` | `.xlsx` 二进制流                    |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

## 2. 通用约定

### 2.1 身份认证

接口要求请求携带有效的 `token` Cookie，服务端从 JWT 中读取用户身份。

- 不接收通过 Query 参数或请求体传递的用户身份。
- token 缺失、无效或无法解析出用户 ID 时，返回业务状态码 `403`。

### 2.2 统一响应结构

`/excel` 使用产品质量模块专用 `Result<T>`：

| 字段        | 类型    | 说明                            |
| ----------- | ------- | ------------------------------- |
| `code`      | Integer | 业务状态码，成功固定为 `200`    |
| `messageCn` | String  | 中文消息，成功为 `成功`         |
| `messageEn` | String  | 英文消息，成功为 `success`      |
| `data`      | T/null  | 业务数据；异常响应通常为 `null` |

前端应根据响应体中的 `code` 判断业务是否成功，不要只依赖 HTTP 状态码。

`/template` 成功时直接返回 Excel 文件流，不使用 `Result<T>` 包装。

## 3. 评估项编码与模板映射

| `itemCode`              | 模块名称     | 导入行模型                            | 模板文件名                       |
| ----------------------- | ------------ | ------------------------------------- | -------------------------------- |
| `test_execution_completed` | 测试执行完成 | `QaTestCaseImportRow`                 | `未执行及未通过用例明细.xlsx`    |
| `outstanding_issue_problem` | 遗留ISSUE问题 | `QaOutstandingIssueImpactImportRow`   | `遗留ISSUE问题影响评估.xlsx`     |
| `dfx_reliability`       | DFX-可靠性   | `QaIssueImpactImportRow`              | `DFX-可靠性遗留ISSUE影响分析.xlsx` |
| `dfx_performance`       | DFX-性能     | `QaIssueImpactImportRow`              | `DFX-性能遗留ISSUE影响分析.xlsx` |
| `dfx_network_security`  | DFX-网络安全 | `QaIssueImpactImportRow`              | `DFX-网络安全遗留ISSUE影响分析.xlsx` |
| `dfx_compatibility`     | DFX-兼容性   | `QaIssueImpactImportRow`              | `DFX-兼容性遗留ISSUE影响分析.xlsx` |
| `material`              | 资料         | `QaIssueImpactImportRow`              | `资料遗留ISSUE影响分析.xlsx`     |

5 个 DFX 与资料模块共用同一套模板列，仅模板文件名按模块区分。

## 4. 按评估项导入 Excel

### 4.1 请求

```http
POST /projects/quality-assessment/imports/excel?reportId=<reportId>&itemCode=<itemCode>
Content-Type: multipart/form-data
```

| 参数       | 位置      | 类型        | 必填 | 说明                                   |
| ---------- | --------- | ----------- | ---- | -------------------------------------- |
| `reportId` | Query     | String      | 是   | 质量评估报告编号，报告不存在或已删除时报错 |
| `itemCode` | Query     | String      | 是   | 评估项编码，取值见第 3 节              |
| `file`     | Form-data | MultipartFile | 是   | Excel 文件，支持 `.xlsx` / `.xls`      |

### 4.2 文件校验规则

- 文件为空或未上传：返回 `导入文件不能为空`。
- 文件名为空：返回 `导入文件名不能为空`。
- 扩展名不是 `.xlsx` / `.xls`：返回 `仅支持导入 xlsx 或 xls 格式的 Excel 文件`。
- 文件读取失败：返回 `读取Excel文件失败`。
- 文件内容无法按模板解析：返回 `Excel文件解析失败，请检查文件模板`。
- 文件已加密：返回 `Excel文件已加密，无法解析`。
- 表头校验：第 1 行表头名称与顺序必须与导入行模型一致，且模板之外不允许存在有内容的列，否则返回 `Excel表头与模板不一致，第<N>列表头应为“<模板列名>”，实际为“<实际列名>”` 等提示。表头不一致时 EasyExcel 会静默忽略对应列，导致导入后字段为空，因此必须在解析数据时拦截。
- 表头校验与数据解析合并为一次 EasyExcel 读取（在 `ReadListener.invokeHead` 中校验表头），不再额外加载一次工作簿；表头行为空时返回 `Excel表头不能为空，请使用导入模板`。POI 的加密、非 OOXML、内容损坏等非受检异常统一转换为业务异常，不向外抛出 500。
- 数据为空校验：Excel 仅有表头、没有任何数据行时导入失败，返回 `Excel中没有数据，请填写数据后再导入`，不会执行后续落库。
- 数据行数校验：单次导入数据行数不能超过 `50000` 行，超过时返回 `Excel数据行数不能超过50000行`，不会执行后续落库。
- 字段长度校验：每行字段长度不能超过对应数据库列长度，超长时返回 `第<N>行<字段名>长度不能超过<上限>`，避免写入数据库时报错。各字段长度上限见 4.3 节。

### 4.3 模板列

模板第 1 行为表头，第 2 行起为数据行。

#### 4.3.1 未执行及未通过用例明细（`test_execution_completed`）

| 列名         | 字段              | 必填 | 长度上限 | 取值说明                       | 说明                     |
| ------------ | ----------------- | ---- | -------- | ------------------------------ | ------------------------ |
| `用例编号`   | `caseNo`          | 是   | 128      | -                              | 缺失时按 Excel 行号报错  |
| `用例名称`   | `caseName`        | 否   | 255      | -                              |                          |
| `用例类型`   | `caseType`        | 否   | 64       | 功能、性能、安全、可靠性、兼容性 |                          |
| `用例级别`   | `caseLevel`       | 否   | 64       | P0、P1、P2、P3                 |                          |
| `用例执行结果` | `executionResult` | 否   | 64       | 未执行、不通过                 |                          |
| `备注`       | `remark`          | 否   | 65535    | -                              |                          |

#### 4.3.2 遗留ISSUE问题影响评估（`outstanding_issue_problem`）

| 列名         | 字段               | 必填 | 长度上限 | 取值说明          | 说明                                                         |
| ------------ | ------------------ | ---- | -------- | ----------------- | ------------------------------------------------------------ |
| `ISSUE`      | `issueNo`          | 是   | 128      | -                 | 缺失时按 Excel 行号报错                                      |
| `问题描述`   | `issueDescription` | 否   | 65535    | -                 |                                                              |
| `优先级`     | `priority`         | 否   | 32       | P0、P1、P2、P3    |                                                              |
| `状态`       | `status`           | 否   | 32       | OPEN、CLOSE | `Open` 转为 `OPEN`，`Close` / `Closed` 转为 `CLOSE`，其他值导入失败 |
| `是否遗留`   | `residual`         | 否   | -        | 是、否            | `是` 转为 `1`，`否` 转为 `0`，其他值导入失败                 |
| `CCB评审意见` | `ccbReviewOpinion` | 否   | 65535    | -                 |                                                              |
| `影响评估`   | `impactAssessment` | 否   | 65535    | -                 |                                                              |
| `措施及计划` | `actionPlan`       | 否   | 65535    | -                 |                                                              |

#### 4.3.3 DFX 及资料遗留ISSUE影响分析（`dfx_*` / `material`）

| 列名       | 字段               | 必填 | 长度上限 | 取值说明            | 说明                                                         |
| ---------- | ------------------ | ---- | -------- | ------------------- | ------------------------------------------------------------ |
| `ISSUE`    | `issueNo`          | 是   | 128      | -                   | 缺失时按 Excel 行号报错                                      |
| `问题描述` | `issueDescription` | 否   | 65535    | -                   |                                                              |
| `优先级`   | `priority`         | 否   | 32       | P0、P1、P2、P3      |                                                              |
| `状态`     | `status`           | 否   | 32       | OPEN、CLOSE  | `Open` 转为 `OPEN`，`Close` / `Closed` 转为 `CLOSE`，其他原样保存 |
| `结果影响` | `resultImpact`     | 否   | 65535    | -                   |                                                              |
| `原因分析` | `causeAnalysis`    | 否   | 65535    | -                   |                                                              |

### 4.4 处理规则

- 整行为空的数据行直接跳过，不计入导入数量；若除表头外没有任何数据行，则导入失败并提示 `Excel中没有数据，请填写数据后再导入`。
- 必填列缺失时整批导入失败，并返回具体行号，如 `第3行用例编号不能为空`、`第2行ISSUE不能为空`；行号为 Excel 实际行号（表头为第 1 行）。
- 遗留ISSUE问题影响评估的 `状态`、`是否遗留` 仅允许模板下拉取值，非法值整批导入失败并返回行号：`第<N>行状态只能为OPEN或CLOSE`、`第<N>行是否遗留只能为是或否`。
- 文本统一去除首尾空白，空字符串按 `null` 处理。
- 导入前校验当前用户对该报告的写权限和报告有效性；无权限返回 `403`，报告不存在返回参数错误。
- 导入为批量新增，不覆盖已存在数据；导入成功后返回实际新增行数。

### 4.5 响应示例

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": 12
}
```

`data` 为本次成功导入的数据行数；若 Excel 仅有表头、没有数据行，则导入失败并返回业务码 `40001`，提示 `Excel中没有数据，请填写数据后再导入`。

## 5. 下载 Excel 导入模板

### 5.1 请求

```http
GET /projects/quality-assessment/imports/template?itemCode=<itemCode>
```

| 参数       | 位置  | 类型   | 必填 | 说明                      |
| ---------- | ----- | ------ | ---- | ------------------------- |
| `itemCode` | Query | String | 是   | 评估项编码，取值见第 3 节 |

### 5.2 响应说明

- 响应为 `.xlsx` 二进制流，`Content-Type` 为 `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`。
- 响应头 `Content-Disposition: attachment;filename=<URL 编码后的模板名>.xlsx`，模板文件名见第 3 节。
- 模板仅包含第 1 行表头，列定义与第 4.3 节一致，用户填写后通过 4.1 导入接口上传。
- 仅 `状态`、`是否遗留` 两列内置下拉数据验证（覆盖第 2-1001 行），取值与列表页下拉一致，避免填写值不在可选范围内导致列表展示为空；其余字段为自由填写。
- `itemCode` 为空或不在支持范围内时返回 `40001`。

## 6. 错误说明

| 场景                         | 业务码 | 提示                                                         |
| ---------------------------- | ------ | ------------------------------------------------------------ |
| 文件为空                     | 40001  | `导入文件不能为空`                                           |
| 文件名为空                   | 40001  | `导入文件名不能为空`                                         |
| 文件格式不支持               | 40001  | `仅支持导入 xlsx 或 xls 格式的 Excel 文件`                   |
| 文件读取失败                 | 40001  | `读取Excel文件失败`                                          |
| 文件解析失败                 | 40001  | `Excel文件解析失败，请检查文件模板`                          |
| 文件已加密                   | 40001  | `Excel文件已加密，无法解析`                                  |
| 表头与模板不一致             | 40001  | `Excel表头与模板不一致，第<N>列表头应为“<模板列名>”，实际为“<实际列名>”` / `Excel表头与模板不一致，存在模板之外的列“<列名>”` |
| 表头为空                     | 40001  | `Excel表头不能为空，请使用导入模板`                          |
| 数据为空（仅表头无数据行）    | 40001  | `Excel中没有数据，请填写数据后再导入`                        |
| 数据行数超限                 | 40001  | `Excel数据行数不能超过50000行`                               |
| 状态取值非法                 | 40001  | `第<N>行状态只能为OPEN或CLOSE`                               |
| 是否遗留取值非法             | 40001  | `第<N>行是否遗留只能为是或否`                                |
| 字段超长                     | 40001  | `第<N>行<字段名>长度不能超过<上限>`，如 `第2行用例编号长度不能超过128` |
| 必填列缺失                   | 40001  | `第<N>行用例编号不能为空` / `第<N>行ISSUE不能为空`           |
| `itemCode` 不支持            | 40001  | `不支持的评估项编码：<itemCode>，仅支持 test_execution_completed、outstanding_issue_problem、dfx_reliability、dfx_performance、dfx_network_security、dfx_compatibility、material` |
| 报告不存在或已删除           | 40001  | 按报告模块统一提示                                           |
| 无报告写权限                 | 403    | `无权限操作`                                                 |
| 模板下载生成/输出失败        | 40001  | `生成Excel模板失败` / `下载Excel模板失败`                    |

## 7. 关联文档

- 未执行及未通过用例明细查询与维护：[test-execution-api.md](./test-execution-api.md)
- 遗留ISSUE问题影响评估查询与维护：[outstanding-issue-api.md](./outstanding-issue-api.md)
- DFX 及资料遗留ISSUE影响分析查询与维护：[issue-impact-api.md](./issue-impact-api.md)
