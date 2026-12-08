# 质量评估整体评估结论和评价描述接口文档（前端联调）

> 适用范围：`QaAssessmentSummaryController` 提供的**所有质量评估原子项共用**的整体评估结论和评价描述 **查询、人工修改、恢复** 能力，以及**质量评估全景查询**，共 4 个接口。
>
> 原子项接口面向全部原子项，前端**必须传入 `itemCode`** 以区分具体原子项，后端据此定位 `qa_assessment_summary.item_code`，不会影响其他原子项。`itemCode` 取值须属于 `QaItemCodeConstants` 中的合法编码，否则返回参数错误。质量评估全景查询接口只需传入 `reportId`，返回报告内全部评估项汇总（不含评估全景自身）。

## 1. 接口清单

基础路径：`/projects/quality-assessment/summaries`

| 功能                           | 请求方式 | 相对路径    | 成功时 `data` 类型              |
| ------------------------------ | -------- | ----------- | ------------------------------- |
| 查询整体评估结论和评价描述     | GET      | `/detail`   | `QaAssessmentSummaryResp`       |
| 人工修改整体评估结论和评价描述 | POST     | `/update`   | `QaAssessmentSummaryResp`       |
| 查询质量评估全景               | GET      | `/panorama` | `List<QaAssessmentSummaryResp>` |
| 恢复整体评估结论               | POST     | `/revert`   | `QaAssessmentSummaryResp`       |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

除 `/panorama` 外，所有接口均通过 Query 参数 `reportId` 指定当前质量评估报告编号，通过 Query 参数 `itemCode` 指定原子项；`/panorama` 只需传入 `reportId`。报告不存在或已删除时返回参数错误。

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

### 2.3 整体结论对象 `QaAssessmentSummaryResp`

| 字段                    | 类型    | 是否可能为 null | 说明                                                                                   |
| ----------------------- | ------- | --------------- | -------------------------------------------------------------------------------------- |
| `id`                    | Long    | 是              | 汇总记录 ID；汇总尚未落库时为空                                                        |
| `reportId`              | String  | 否              | 质量评估报告编号                                                                       |
| `itemCode`              | String  | 否              | 前端传入的评估项编码，用于区分原子项                                                   |
| `itemName`              | String  | 是              | 固定评估项名称，如 `测试执行完成`；历史数据未回填时为空                                |
| `categoryCode`          | String  | 否              | 评估项所属大类编码，如 `key_quality_target`                                            |
| `categoryName`          | String  | 是              | 评估项所属大类名称，如 `关键质量目标`                                                  |
| `sortNo`                | Integer | 否              | 评估项排序号，用于汇总表展示                                                           |
| `conclusion`            | String  | 否              | 整体结论：`Go` / `Go With Risk` / `Redirect` / `Reset`                                 |
| `conclusionModifyFlag`  | Integer | 否              | 结论是否人工修改：`0` 否，`1` 是                                                       |
| `descriptionHtml`       | String  | 是              | 评估描述富文本                                                                         |
| `descriptionModifyFlag` | Integer | 否              | 描述是否人工修改：`0` 否，`1` 是                                                       |
| `updateBy`              | String  | 是              | 最后修改人（操作人中文名称，按 `user_id` 查询 `openlibing.user_basic_info.user_name`） |
| `updateTime`            | String  | 是              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`                                               |

> 说明：业务表 `qa_assessment_summary` 已增加 `custom_flag` 列（`TINYINT NOT NULL DEFAULT 1`，是否自定义：0-否（同步或初始化维护），1-是（默认值），实体字段 `customFlag`）。点灯卷积、初始化或整体结论不存在时自动创建产出的汇总行写 `0`，人工修改汇总时保留原值；该字段由服务端维护，`QaAssessmentSummaryResp` 暂未透出，前端无需传参与展示。

### 2.4 恢复整体评估结论规则

恢复用于撤销人工修改过的整体评估结论，恢复为该评估项明细数据的自动卷积结果。

- **仅当整体结论被人工修改（`conclusionModifyFlag=1`）时才执行恢复**；未人工修改或汇总记录不存在时返回参数错误 `评估项整体结论未被人工修改，无需回退`。
- 恢复时按该评估项对应的明细评估结论重新卷积，规则如下：

| 条件                                     | 恢复后的整体结论 |
| ---------------------------------------- | ---------------- |
| 明细列表为空，或所有明细均未评估         | `Reset`          |
| 存在 `Redirect`（红灯）                  | `Redirect`       |
| 无 Redirect，存在 `Go With Risk`（黄灯） | `Go With Risk`   |
| 只有 `Go`（绿灯）                        | `Go`             |

- 各评估项的明细结论来源如下，未列出的评估项（如版本ISSUE分析、措施闭环情况、评估全景等）不参与明细卷积，恢复后整体结论为 `Reset`：

| 评估项编码                            | 明细结论来源         |
| ------------------------------------- | -------------------- |
| `test_execution_completed`            | 测试执行完成指标     |
| `outstanding_issue_problem`           | 遗留ISSUE问题指标    |
| `key_req_assessment`                  | 关键需求评估记录     |
| `dfx_reliability`                     | DFX-可靠性评估记录   |
| `dfx_performance`                     | DFX-性能评估记录     |
| `dfx_network_security`                | DFX-网络安全评估记录 |
| `dfx_compatibility`                   | DFX-兼容性评估记录   |
| `material`                            | 资料评估记录         |
| `quality_target_achieved_status`      | 质量目标达成情况     |
| `quality_req_pass_status`             | 质量要求通过情况     |
| `deliverable_completed_status`        | 交付件完成情况       |
| `metric_target_achieved_status`       | 度量指标达成情况     |
| `surrounding_assessment_opinion_item` | 周边评估意见         |

- 恢复仅重置整体结论与 `conclusionModifyFlag`，**不修改** `descriptionHtml` 与 `descriptionModifyFlag`。
- 恢复会写入 `qa_operation_log`（`resourceType` 与 `itemCode` 均为前端传入的 `itemCode`，`operationType=UPDATE`，包含恢复前/后完整快照）。
- 恢复完成后立即刷新 `qa_report.conclusion`（报告整体评估结论），刷新规则与评估项整体结论卷积规则一致。
- 报告整体评估结论卷积/刷新时，按 `report_id` 查询当前报告下全部有效评估项结论，并**剔除评估全景（`assessment_panorama_item`）自身**，避免评估全景记录重复参与统计；随后同步更新 `qa_report.conclusion` 与 `qa_assessment_summary` 中 `assessment_panorama_item` 记录的 `conclusion`，两张表始终一致；评估全景汇总记录不存在时自动创建。
- 若恢复时记录已被其他请求修改（不再满足 `conclusionModifyFlag=1`），返回参数错误 `回退评估项整体结论失败，记录不存在或已被修改`，前端应重新查询后再操作。
- 评估全景（`assessment_panorama_item`）整体结论被人工修改时，报告整体评估结论直接采用该人工结论，不再卷积，报告点灯同步刷新；恢复后恢复为按除评估全景自身外的全部评估项卷积。

### 2.5 评估项与大类对应关系

`qa_assessment_summary` 记录所属大类，供“评估结论和描述汇总表-质量评估全景”按大类展示：

| 大类编码                         | 大类名称       | 固定评估项                                                                         |
| -------------------------------- | -------------- | ---------------------------------------------------------------------------------- |
| `key_quality_target`             | 关键质量目标   | 测试执行完成、遗留ISSUE问题                                                        |
| `product_package_result_quality` | 产品包结果质量 | 关键需求评估、DFX-可靠性、DFX-性能、DFX-网络安全、DFX-兼容性、资料                 |
| `key_process_control`            | 关键过程控制   | 版本ISSUE分析                                                                      |
| `plan_task_close`                | 策划任务闭环   | 质量目标达成情况、质量要求通过情况、交付件完成情况、度量指标达成情况、措施闭环情况 |
| `surrounding_assessment_opinion` | 周边评估意见   | 周边评估意见                                                                       |

同一报告的汇总项统一按 `report_id + sort_no + id` 升序查询展示；15 个原子评估项的排序号依次为：测试执行完成 1、遗留ISSUE问题 2、关键需求评估 3、DFX-可靠性 4、DFX-性能 5、DFX-网络安全 6、DFX-兼容性 7、资料 8、版本ISSUE分析 9、质量目标达成情况 10、质量要求通过情况 11、交付件完成情况 12、度量指标达成情况 13、措施闭环情况 14、周边评估意见 15。

> `assessment_panorama_item`（评估全景）作为固定评估项同步落库，排序号 0，大类编码与名称均取自身；其人工结论直接决定报告整体评估结论，且自动卷积时会与 `qa_report.conclusion` 保持同步。创建报告时服务端会在初始化目录与各评估项业务表明细数据之后，初始化 15 个原子评估项与评估全景自身共 16 条 `qa_assessment_summary` 记录（结论 `Reset`，已存在不重复写入），避免质量评估全景缺少原子项展示。质量评估全景查询接口（`/panorama`）返回报告内除评估全景自身外的全部有效评估项，按 `sort_no` 升序排列，无需传入 `itemCode`。`assessment_panorama` 等目录级编码不属于上述叶子评估项，统一以自身编码作为大类编码兜底。

### 2.6 通用错误响应

| `code`  | `messageCn`                                       | 触发场景                                         |
| ------- | ------------------------------------------------- | ------------------------------------------------ |
| `40001` | `质量评估报告不存在或已被删除`                    | `reportId` 对应报告不存在                        |
| `40001` | `评估项编码不合法`                                | `itemCode` 不属于 `QaItemCodeConstants` 合法编码 |
| `40001` | `评估结论只能为Go、Go With Risk、Redirect或Reset` | 人工修改整体结论时取值非法                       |
| `40001` | `评估项整体结论未被人工修改，无需回退`            | 回退时汇总记录不存在或未人工修改                 |
| `40001` | `回退评估项整体结论失败，记录不存在或已被修改`    | 回退时记录已被其他请求修改                       |
| `40001` | 具体校验提示                                      | 请求参数未通过校验                               |
| `403`   | `用户身份无效，无权限访问质量评估汇总`            | 查询接口 token 缺失或无效                        |
| `403`   | `用户身份无效，无权限维护质量评估汇总`            | 修改/回退接口 token 缺失或无效                   |
| `500`   | `系统异常`                                        | 未被其他处理器捕获的系统异常                     |

错误响应示例：

```json
{
  "code": 40001,
  "messageCn": "评估项整体结论未被人工修改，无需回退",
  "messageEn": "params invalid",
  "data": null
}
```

### 2.7 操作日志说明

整体评估结论与评价描述的卷积更新、人工修改、回退均写入 `qa_operation_log`，`resource_type` 与 `item_code` 使用前端传入的 `itemCode`，`operation_type` 为 `CREATE` 或 `UPDATE`，`old_data` / `new_data` 保存变更前/后完整快照。

## 3. 接口详情

### 3.1 查询整体评估结论和评价描述

```http
GET /projects/quality-assessment/summaries/detail?reportId=QA20261119000001&itemCode=deliverable_completed_status
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明                                                                                    |
| ---------- | ----- | ------ | ---- | --------------------------------------------------------------------------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号                                                                        |
| `itemCode` | Query | String | 是   | 评估项编码，用于区分原子项；须为 `QaItemCodeConstants` 中的合法编码，非法时返回参数错误 |

响应示例（汇总尚未落库时，`id` 为 `null`，`conclusion` 默认 `Reset`）：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 88,
    "reportId": "QA20261119000001",
    "itemCode": "deliverable_completed_status",
    "itemName": "交付件完成情况",
    "categoryCode": "plan_task_close",
    "categoryName": "策划任务闭环",
    "sortNo": 12,
    "conclusion": "Go With Risk",
    "conclusionModifyFlag": 0,
    "descriptionHtml": null,
    "descriptionModifyFlag": 0,
    "updateBy": "张三",
    "updateTime": "2026-11-19 16:20:00"
  }
}
```

### 3.2 人工修改整体评估结论和评价描述

```http
POST /projects/quality-assessment/summaries/update?reportId=QA20261119000001&itemCode=deliverable_completed_status
Content-Type: application/json

{
  "conclusion": "Go With Risk",
  "descriptionHtml": "<p>整体可放行，需跟踪剩余 2 个未通过用例</p>"
}
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明                                                                                    |
| ---------- | ----- | ------ | ---- | --------------------------------------------------------------------------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号                                                                        |
| `itemCode` | Query | String | 是   | 评估项编码，用于区分原子项；须为 `QaItemCodeConstants` 中的合法编码，非法时返回参数错误 |

请求体：

| 字段              | 类型   | 必填 | 说明                                                             |
| ----------------- | ------ | ---- | ---------------------------------------------------------------- |
| `conclusion`      | String | 否   | `Go` / `Go With Risk` / `Redirect` / `Reset`；不传表示不修改结论 |
| `descriptionHtml` | String | 否   | 评估描述富文本，最大 65535 字符；不传表示不修改描述              |

服务端处理规则：

- 前端传入的 `itemCode` 用于定位 `qa_assessment_summary.item_code`，决定本次修改作用于哪个原子项，且仅影响该原子项。
- 操作日志 `qa_operation_log.resource_type` 与 `item_code` 均使用前端传入的 `itemCode`。
- 传入 `conclusion` 即视为人工修改，写入后 `conclusionModifyFlag=1`，后续卷积不再覆盖该结论；如需恢复自动结论，调用恢复接口。
- 传入 `descriptionHtml` 即视为人工修改，写入后 `descriptionModifyFlag=1`。
- 两个字段都传时同时更新；都不传时仅记录一次操作日志。
- 人工修改会写入 `qa_operation_log`（包含修改前/后完整快照）。
- 汇总记录不存在时自动创建。
- 人工修改后会按报告维度重新卷积 `qa_report.conclusion`（报告整体评估结论），规则与评估项整体结论一致。

### 3.3 查询质量评估全景

```http
GET /projects/quality-assessment/summaries/panorama?reportId=QA20261119000001
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明             |
| ---------- | ----- | ------ | ---- | ---------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号 |

请求体：无。

服务端处理规则：

- 按 `reportId` 查询 `qa_assessment_summary` 中该报告的全部有效记录，**无需传入 `itemCode`**。
- 查询结果按 `sort_no` 升序排列（`sort_no` 相同时按 `id` 升序）。
- **排除 `itemCode=assessment_panorama_item` 的评估全景记录**，评估全景自身通过 `/detail` 接口查询。
- 报告不存在或已删除时返回参数错误；报告无评估项汇总时返回空数组。

响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": [
    {
      "id": 88,
      "reportId": "QA20261119000001",
      "itemCode": "test_execution_completed",
      "itemName": "测试执行完成",
      "categoryCode": "key_quality_target",
      "categoryName": "关键质量目标",
      "sortNo": 1,
      "conclusion": "Go",
      "conclusionModifyFlag": 0,
      "descriptionHtml": "<p>测试全部通过</p>",
      "descriptionModifyFlag": 0,
      "updateBy": "system",
      "updateTime": "2026-11-24 10:00:00"
    },
    {
      "id": 89,
      "reportId": "QA20261119000001",
      "itemCode": "outstanding_issue_problem",
      "itemName": "遗留ISSUE问题",
      "categoryCode": "key_quality_target",
      "categoryName": "关键质量目标",
      "sortNo": 2,
      "conclusion": "Go With Risk",
      "conclusionModifyFlag": 0,
      "descriptionHtml": "<p>遗留 2 个低风险问题</p>",
      "descriptionModifyFlag": 0,
      "updateBy": "system",
      "updateTime": "2026-11-24 10:00:00"
    }
  ]
}
```

### 3.4 恢复整体评估结论

```http
POST /projects/quality-assessment/summaries/revert?reportId=QA20261119000001&itemCode=deliverable_completed_status
```

Query 参数：

| 参数       | 位置  | 类型   | 必填 | 说明                                                                                    |
| ---------- | ----- | ------ | ---- | --------------------------------------------------------------------------------------- |
| `reportId` | Query | String | 是   | 质量评估报告编号                                                                        |
| `itemCode` | Query | String | 是   | 评估项编码，用于区分原子项；须为 `QaItemCodeConstants` 中的合法编码，非法时返回参数错误 |

请求体：无。

服务端处理规则：

- 仅当该原子项整体结论被人工修改（`conclusionModifyFlag=1`）时执行恢复，否则返回参数错误。
- 按该评估项明细评估结论重新卷积整体结论，并清除人工修改标识（`conclusionModifyFlag=0`）；明细结论来源与卷积规则见 2.4。
- 评价描述 `descriptionHtml` 与 `descriptionModifyFlag` 保持不变。
- 恢复会写入 `qa_operation_log`（`operationType=UPDATE`，包含恢复前/后完整快照）。
- 恢复完成后立即刷新 `qa_report.conclusion`（报告整体评估结论）。

响应示例（恢复后 `conclusionModifyFlag` 为 `0`）：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 88,
    "reportId": "QA20261119000001",
    "itemCode": "deliverable_completed_status",
    "itemName": "交付件完成情况",
    "categoryCode": "plan_task_close",
    "categoryName": "策划任务闭环",
    "sortNo": 12,
    "conclusion": "Go With Risk",
    "conclusionModifyFlag": 0,
    "descriptionHtml": "<p>整体可放行，需跟踪剩余 2 个未通过用例</p>",
    "descriptionModifyFlag": 1,
    "updateBy": "张三",
    "updateTime": "2026-11-24 10:00:00"
  }
}
```
