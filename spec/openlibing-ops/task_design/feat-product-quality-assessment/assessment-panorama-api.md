# 质量评估全景接口文档（前端联调）

> 适用范围：`QaAssessmentPanoramaController` 提供的**质量评估全景**整体评估结论和评价描述 **查询、人工修改** 能力，共 2 个接口。
>
> 评估全景固定使用评估项编码 `assessment_panorama_item`，前端无需传入 `itemCode`，只需传入报告编号 `reportId`。接口等价于以 `reportId + itemCode=assessment_panorama_item` 调用汇总接口，返回对象与 [assessment-summary-api.md](./assessment-summary-api.md) 完全一致。

## 1. 接口清单

基础路径：`/projects/quality-assessment/panoramas`

| 功能                           | 请求方式 | 相对路径  | 成功时 `data` 类型        |
| ------------------------------ | -------- | --------- | ------------------------- |
| 查询整体评估结论和评价描述     | GET      | `/detail` | `QaAssessmentSummaryResp` |
| 人工修改整体评估结论和评价描述 | POST     | `/update` | `QaAssessmentSummaryResp` |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

所有接口均通过 Query 参数 `reportId` 指定当前质量评估报告编号。报告不存在或已删除时返回参数错误。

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

### 2.3 响应对象 `QaAssessmentSummaryResp`

字段与 [assessment-summary-api.md](./assessment-summary-api.md) 第 2.3 节一致。评估全景固定返回：

| 字段             | 取值                     |
| ---------------- | ------------------------ |
| `itemCode`       | `assessment_panorama_item` |
| `itemName`       | `评估全景`               |
| `categoryCode`   | `assessment_panorama_item` |
| `categoryName`   | `评估全景`               |
| `sortNo`         | `0`                      |

### 2.4 结论与报告点灯联动规则

- 评估全景作为一个独立评估项，与其余原子评估项一样存储在 `qa_assessment_summary` 中，查询、修改、操作日志规则与汇总接口一致。
- **评估全景整体结论被人工修改（`conclusionModifyFlag=1`）后，报告整体评估结论直接采用该人工结论，不再按报告内全部评估项卷积**，`qa_report.conclusion` 同步刷新，报告点灯与评估全景人工结论保持一致。
- 评估全景未人工修改时，报告整体评估结论仍按全部有效评估项卷积（有 `Redirect` 为红灯，无红灯有 `Go With Risk` 为黄灯，只有 `Go` 为绿灯，无数据为灰灯 `Reset`）。
- 仅修改评价描述（`descriptionHtml`）不会改变整体结论人工修改标记，也不会改变报告整体评估结论。
- 评估全景没有明细评估数据来源，因此**不参与回退卷积**；如需撤销人工结论，请通过汇总接口 `/revert` 回退，回退后整体结论为 `Reset`，报告整体评估结论恢复为按全部评估项卷积。

## 3. 接口详情

### 3.1 查询整体评估结论和评价描述

```http
GET /projects/quality-assessment/panoramas/detail?reportId=QA20261119000001
```

Query 参数：

| 参数       | 类型   | 必填 | 说明           |
| ---------- | ------ | ---- | -------------- |
| `reportId` | String | 是   | 质量评估报告编号 |

请求示例：

```bash
curl -X GET 'http://localhost:8098/projects/quality-assessment/panoramas/detail?reportId=QA20261119000001' \
  -H 'Cookie: token=<token>'
```

响应示例（评估全景尚未落库时返回默认值，`id` 为空、`conclusion=Reset`）：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 101,
    "reportId": "QA20261119000001",
    "itemCode": "assessment_panorama_item",
    "itemName": "评估全景",
    "categoryCode": "assessment_panorama_item",
    "categoryName": "评估全景",
    "sortNo": 0,
    "conclusion": "Go With Risk",
    "conclusionModifyFlag": 1,
    "descriptionHtml": "<p>整体交付质量可控，风险已识别并闭环。</p>",
    "descriptionModifyFlag": 1,
    "updateBy": "10001",
    "updateTime": "2026-11-24 10:00:00"
  }
}
```

### 3.2 人工修改整体评估结论和评价描述

```http
POST /projects/quality-assessment/panoramas/update?reportId=QA20261119000001
Content-Type: application/json
```

Query 参数：

| 参数       | 类型   | 必填 | 说明           |
| ---------- | ------ | ---- | -------------- |
| `reportId` | String | 是   | 质量评估报告编号 |

请求体 `QaAssessmentSummaryUpdateReq`：

| 字段              | 类型   | 必填 | 说明                                                         |
| ----------------- | ------ | ---- | ------------------------------------------------------------ |
| `conclusion`      | String | 否   | 人工结论，仅支持 `Go` / `Go With Risk` / `Redirect`；为空表示不修改结论 |
| `descriptionHtml` | String | 否   | 人工评价描述（富文本）；为空表示不修改描述                   |

请求示例：

```bash
curl -X POST 'http://localhost:8098/projects/quality-assessment/panoramas/update?reportId=QA20261119000001' \
  -H 'Content-Type: application/json' \
  -H 'Cookie: token=<token>' \
  -d '{"conclusion":"Go With Risk","descriptionHtml":"<p>整体交付质量可控，风险已识别并闭环。</p>"}'
```

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 101,
    "reportId": "QA20261119000001",
    "itemCode": "assessment_panorama_item",
    "itemName": "评估全景",
    "categoryCode": "assessment_panorama_item",
    "categoryName": "评估全景",
    "sortNo": 0,
    "conclusion": "Go With Risk",
    "conclusionModifyFlag": 1,
    "descriptionHtml": "<p>整体交付质量可控，风险已识别并闭环。</p>",
    "descriptionModifyFlag": 1,
    "updateBy": "10001",
    "updateTime": "2026-11-24 10:00:00"
  }
}
```

修改成功后：

1. 评估全景汇总记录结论置为人工结论（`conclusionModifyFlag=1`），描述置为人工描述（`descriptionModifyFlag=1`）。
2. 写入 `qa_operation_log`（`resource_type`、`item_code` 均为 `assessment_panorama_item`，`operation_type=UPDATE`，保存修改前/后完整快照）。
3. 立即刷新 `qa_report.conclusion` 与报告点灯：评估全景人工修改时直接采用人工结论，不再卷积。

## 4. 通用错误响应

| `code`  | `messageCn`                                       | 触发场景                                        |
| ------- | ------------------------------------------------- | ----------------------------------------------- |
| `40001` | `质量评估报告不存在或已被删除`                    | `reportId` 对应报告不存在                       |
| `40001` | `评估结论只能为Go、Go With Risk、Redirect或Reset` | 人工修改整体结论时取值非法                      |
| `40001` | 具体校验提示                                      | `reportId` 缺失等请求参数未通过校验             |
| `403`   | `用户身份无效，无权限访问质量评估汇总`            | 查询接口 token 缺失或无效                       |
| `403`   | `用户身份无效，无权限维护质量评估汇总`            | 修改接口 token 缺失或无效                       |
| `500`   | `系统异常`                                        | 未被其他处理器捕获的系统异常                    |
