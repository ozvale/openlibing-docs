# 质量评估评估记录统一接口文档（前端联调）

> 适用范围：质量评估 **DFX可靠性评估、DFX性能评估、DFX网络安全评估、DFX兼容性评估、资料评估** 5 个模块的评估记录能力。原 5 个模块各自的评估接口（共 25 个）已合并为 1 个 `QaDfxAssessmentController`（共 5 个接口），调用时通过 Query 参数 `itemCode` 区分模块。
>
> 各模块业务逻辑、数据表、日志表与点灯卷积规则保持不变，仅收敛 Controller 层接口数量，便于前端统一调用。各模块字段与处理规则详见对应模块文档。

## 1. 接口清单

统一基础路径：`/projects/quality-assessment/assessments`

| 功能         | 请求方式 | 相对路径   | 成功时 `data` 类型             |
| ------------ | -------- | ---------- | ------------------------------ |
| 新增评估记录 | POST     | `/add`     | `QaAssessmentResp`             |
| 分页查询评估 | GET      | `/getPage` | `PageResult<QaAssessmentResp>` |
| 查询评估详情 | GET      | `/detail`  | `QaAssessmentResp`             |
| 修改评估记录 | POST     | `/update`  | `QaAssessmentResp`             |
| 批量删除评估 | POST     | `/delete`  | `null`                         |

`itemCode` 取值与模块对应关系：

| `itemCode`             | 模块            | 评估日志表             | 原基础路径（已下线）                                | 模块文档                                                     |
| ---------------------- | --------------- | ---------------------- | --------------------------------------------------- | ------------------------------------------------------------ |
| `dfx_reliability`      | DFX可靠性评估   | `qa_reliability_log`   | `/projects/quality-assessment/dfx-reliability`      | [dfx-reliability-api.md](./dfx-reliability-api.md)           |
| `dfx_performance`      | DFX性能评估     | `qa_performance_log`   | `/projects/quality-assessment/dfx-performance`      | [dfx-performance-api.md](./dfx-performance-api.md)           |
| `dfx_network_security` | DFX网络安全评估 | `qa_security_log`      | `/projects/quality-assessment/dfx-network-security` | [dfx-network-security-api.md](./dfx-network-security-api.md) |
| `dfx_compatibility`    | DFX兼容性评估   | `qa_compatibility_log` | `/projects/quality-assessment/dfx-compatibility`    | [dfx-compatibility-api.md](./dfx-compatibility-api.md)       |
| `material`             | 资料评估        | `qa_documentation_log` | `/projects/quality-assessment/documentation`        | [documentation-api.md](./documentation-api.md)               |

本地服务端口为 `8098`，`context-path` 为 `/`。其他环境的域名、端口及网关前缀以部署配置为准。

`itemCode` 为必填参数，仅支持上表 5 个取值；传入其他值返回参数校验错误，提示“不支持的评估项编码”。

## 2. 通用约定

- 身份认证、错误响应、点灯卷积等通用规则与各模块文档一致，详见对应模块文档第 2 节。
- 所有接口均需同时传入 `itemCode` 与 `reportId`；新增会校验报告存在且未删除，查询/详情按 `reportId` 过滤，仅返回未删除数据。
- 请求体与响应体为统一结构 `QaAssessmentSaveReq` / `QaAssessmentResp`，字段含义与各模块原有字段一致。

### 2.1 保存请求 `QaAssessmentSaveReq`

| 字段                    | 类型   | 必填 | 说明                                                       |
| ----------------------- | ------ | ---- | ---------------------------------------------------------- |
| `assessmentItem`        | String | 是   | 评估项，最大 255 字符                                      |
| `assessmentContent`     | String | 否   | 评估内容，最大 65535 字符                                  |
| `conclusion`            | String | 否   | `Go` / `Go With Risk` / `Redirect` / `Reset`；空表示未评估 |
| `evaluationDescription` | String | 否   | 评价说明，最大 65535 字符                                  |
| `applicationScenario`   | String | 否   | 应用场景，最大 65535 字符                                  |

### 2.2 评估响应 `QaAssessmentResp`

| 字段                    | 类型    | 说明                           |
| ----------------------- | ------- | ------------------------------ |
| `id`                    | Long    | 评估 ID                        |
| `reportId`              | String  | 质量评估报告 ID                |
| `assessmentItem`        | String  | 评估项                         |
| `assessmentContent`     | String  | 评估内容                       |
| `conclusion`            | String  | 评估结论                       |
| `conclusionModifyFlag`  | Integer | 评估结论是否人工修改：0否，1是 |
| `evaluationDescription` | String  | 评价说明                       |
| `descriptionModifyFlag` | Integer | 评价说明是否人工修改：0否，1是 |
| `applicationScenario`   | String  | 应用场景                       |
| `customFlag`            | Integer | 是否自定义：0否，1是           |
| `createBy`              | String  | 创建人                         |
| `createTime`            | String  | 创建时间                       |
| `updateBy`              | String  | 最后修改人                     |
| `updateTime`            | String  | 最后修改时间                   |

> 说明：`customFlag` 为 5 个模块通用字段，DFX兼容性评估、DFX网络安全评估、DFX性能评估、DFX可靠性评估、资料评估的分页与详情响应均返回该字段；同步或初始化维护的记录为 `0`，人工新增的记录为 `1`。

## 3. 接口详情

### 3.1 新增评估记录

```http
POST /projects/quality-assessment/assessments/add?itemCode=dfx_reliability&reportId=QA20261119000001
Content-Type: application/json

{
  "assessmentItem": "可靠性指标达成情况",
  "assessmentContent": "整机 MTBF 达到 12 万小时",
  "conclusion": "Go",
  "evaluationDescription": "可靠性指标满足版本目标",
  "applicationScenario": "运营商核心网场景"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                            |
| ---------- | ----- | ------ | ---- | ------------------------------- |
| `itemCode` | Query | String | 是   | 评估项编码，取值见第 1 节映射表 |
| `reportId` | Query | String | 是   | 质量评估报告编号                |

请求体见 2.1。服务端按 `itemCode` 分发到对应模块的新增逻辑：校验报告存在、计算并写入评估结论、重新卷积并联动刷新 `qa_report.conclusion`（定时任务统一在该报告全部模块完成后刷新），按模块规则决定是否写操作日志。

### 3.2 分页查询评估

```http
GET /projects/quality-assessment/assessments/getPage?itemCode=dfx_reliability&reportId=QA20261119000001&page=1&pageSize=20
```

| 参数       | 位置  | 类型    | 必填 | 说明                                |
| ---------- | ----- | ------- | ---- | ----------------------------------- |
| `itemCode` | Query | String  | 是   | 评估项编码，取值见第 1 节映射表     |
| `reportId` | Query | String  | 是   | 质量评估报告编号                    |
| `page`     | Query | Integer | 否   | 页码，默认 `1`，须为正整数          |
| `pageSize` | Query | Integer | 否   | 每页条数，默认 `20`，范围 `1`–`200` |

列表按 `id` 倒序返回，仅返回当前模块未删除数据。

### 3.3 查询评估详情

```http
GET /projects/quality-assessment/assessments/detail?itemCode=dfx_reliability&reportId=QA20261119000001&id=501
```

| 参数       | 位置  | 类型   | 必填 | 说明                            |
| ---------- | ----- | ------ | ---- | ------------------------------- |
| `itemCode` | Query | String | 是   | 评估项编码，取值见第 1 节映射表 |
| `reportId` | Query | String | 是   | 质量评估报告编号                |
| `id`       | Query | Long   | 是   | 评估记录 ID，须为正整数         |

### 3.4 修改评估记录

```http
POST /projects/quality-assessment/assessments/update?itemCode=dfx_reliability&reportId=QA20261119000001&id=501
Content-Type: application/json

{
  "assessmentItem": "可靠性指标达成情况",
  "assessmentContent": "整机 MTBF 达到 12 万小时",
  "conclusion": "Go With Risk",
  "evaluationDescription": "部分单板可靠性指标待补齐",
  "applicationScenario": "运营商核心网场景"
}
```

| 参数       | 位置  | 类型   | 必填 | 说明                            |
| ---------- | ----- | ------ | ---- | ------------------------------- |
| `itemCode` | Query | String | 是   | 评估项编码，取值见第 1 节映射表 |
| `reportId` | Query | String | 是   | 质量评估报告编号                |
| `id`       | Query | Long   | 是   | 评估记录 ID，须为正整数         |

请求体为全量覆盖，字段同 2.1。修改保留原记录的 `createBy`、`createTime` 及人工修改标记，并写入模块日志表后重新卷积，同时联动刷新 `qa_report.conclusion`（定时任务统一在该报告全部模块完成后刷新）。

### 3.5 批量删除评估

```http
POST /projects/quality-assessment/assessments/delete?itemCode=dfx_reliability&reportId=QA20261119000001
Content-Type: application/json

[501, 502]
```

| 参数       | 位置  | 类型       | 必填 | 说明                                       |
| ---------- | ----- | ---------- | ---- | ------------------------------------------ |
| `itemCode` | Query | String     | 是   | 评估项编码，取值见第 1 节映射表            |
| `reportId` | Query | String     | 是   | 质量评估报告编号                           |
| `ids`      | Body  | List<Long> | 是   | 评估记录 ID 数组；不能为空，元素须为正整数 |

对 `ids` 去重后逐条逻辑删除，同一事务内整批回滚；删除写入模块日志表后按 `itemCode` 重新卷积一次，并联动刷新 `qa_report.conclusion`（定时任务统一在该报告全部模块完成后刷新）。同步或初始化维护的评估记录（`custom_flag=0`）不允许删除，`ids` 中任一命中时整批拒绝并返回业务失败提示。

## 4. 分发规则

- 服务端使用 `QaAssessmentService` 按 `itemCode` 查找固定评估项编码（`QaItemCodeConstants`），再调用对应模块原有的 `createAssessment` / `getAssessmentPage` / `getAssessment` / `updateAssessment` / `deleteAssessment`。
- 各模块逻辑除应用场景字段透传外未经修改，评估结论计算、人工修改标记、日志写入、点灯卷积等行为与合并前一致。
- `applicationScenario` 为 5 个模块通用字段，按 `itemCode` 写入对应模块评估表，并在新增/详情/分页/修改响应中原样返回。

## 5. 兼容性说明

原各模块基础路径下的 `/assessments/*` 5 个接口已下线：

- `/projects/quality-assessment/dfx-reliability/assessments/*`
- `/projects/quality-assessment/dfx-performance/assessments/*`
- `/projects/quality-assessment/dfx-network-security/assessments/*`
- `/projects/quality-assessment/dfx-compatibility/assessments/*`
- `/projects/quality-assessment/documentation/assessments/*`

前端需改用 `/projects/quality-assessment/assessments/*` 并补充 `itemCode` 参数。
