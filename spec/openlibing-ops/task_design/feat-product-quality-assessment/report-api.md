# 质量评估报告接口文档（前端联调）

> 适用范围：`QaReportController` 的报告接口，以及与该报告绑定的 `QaCatalogController` 目录接口。
>
> 本轮已提供报告创建、报告列表、报告改名、报告删除和质量评估目录查询/初始化。创建报告按"先备数据、再定结论"顺序编排：先初始化质量评估目录与各评估项业务表明细数据，再初始化全部评估项汇总结论，随后自动同步质量策划四张表数据（质量目标、质量要求、交付件、度量指标）并刷新对应评估项灯色，最后按评估结论和描述汇总表卷积报告整体评估结论并同步评估全景结论；评估项结果录入能力后续补充。

## 1. 接口清单

报告接口基础路径：`/projects/quality-assessment/reports`

| 功能             | 请求方式 | 相对路径   | 成功时 `data` 类型         |
| ---------------- | -------- | ---------- | -------------------------- |
| 创建质量评估报告 | POST     | `/add`     | `QaReportResp`             |
| 分页查询报告列表 | GET      | `/getPage` | `PageResult<QaReportResp>` |
| 修改报告名称     | POST     | `/rename`  | `QaReportResp`             |
| 批量删除报告     | POST     | `/delete`  | `null`                     |

目录接口基础路径：`/projects/quality-assessment/catalogs`

| 功能                   | 请求方式 | 相对路径 | 成功时 `data` 类型    |
| ---------------------- | -------- | -------- | --------------------- |
| 查询报告左侧目录树     | GET      | `/tree`  | `List<QaCatalogResp>` |
| 初始化报告目录（幂等） | POST     | `/init`  | `Integer`             |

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

分页接口的 `data` 为 `PageResult<T>`：

| 字段       | 类型    | 说明           |
| ---------- | ------- | -------------- |
| `records`  | List<T> | 当前页数据列表 |
| `total`    | Integer | 总记录数       |
| `page`     | Integer | 当前页码       |
| `pageSize` | Integer | 每页大小       |

### 2.3 报告对象 `QaReportResp`

| 字段            | 类型    | 是否可能为 null | 说明                                                     |
| --------------- | ------- | --------------- | -------------------------------------------------------- |
| `reportId`      | String  | 否              | 报告编号，规则 `QA + yyyyMMdd + 6 位序号`                |
| `projectId`     | Integer | 否              | 项目 ID，取自里程碑绑定项目                              |
| `projectName`   | String  | 否              | 项目名称，取自里程碑                                     |
| `milestoneId`   | Long    | 否              | 里程碑 ID                                                |
| `milestoneName` | String  | 否              | 里程碑名称                                               |
| `reportName`    | String  | 否              | 报告名称                                                 |
| `conclusion`    | String  | 否              | 报告整体评估结论：`Go`/`Go With Risk`/`Redirect`/`Reset` |
| `createBy`      | String  | 否              | 创建人（操作人中文名称）                                 |
| `createTime`    | String  | 否              | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`                     |
| `updateBy`      | String  | 否              | 最后修改人（操作人中文名称）                             |
| `updateTime`    | String  | 否              | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`                 |

> 报告整体评估结论 `conclusion` 由服务端根据报告 ID 从评估结论和描述汇总表查询全部有效评估项结论后自动卷积，规则与评估项整体评估结论一致（有 `Redirect` 为红灯，无红灯有 `Go With Risk` 为黄灯，只有 `Go` 为绿灯，无数据为灰灯 `Reset`），前端不可直接修改。**若评估全景（`assessment_panorama_item`）整体结论被人工修改，则报告整体评估结论直接采用该人工结论，不再卷积，报告点灯同步刷新**（详见 [assessment-summary-api.md](./assessment-summary-api.md)）。 手动修改评估项结论、各模块结果录入或手动同步后会立即刷新；定时任务同步时各模块只刷新评估项结论，待该报告全部模块同步完成后统一刷新报告整体评估结论。

### 2.4 目录对象 `QaCatalogResp`

| 字段            | 类型                | 是否可能为 null | 说明                                 |
| --------------- | ------------------- | --------------- | ------------------------------------ |
| `id`            | Long                | 否              | 报告目录记录 ID                      |
| `reportId`      | String              | 否              | 所属质量评估报告 ID                  |
| `catalogId`     | Long                | 否              | 基础目录 ID，用于父子层级关联        |
| `parentId`      | Long                | 是              | 父目录的基础目录 ID，根目录为 `null` |
| `catalogEnName` | String              | 否              | 目录英文名称，作为固定评估项编码     |
| `catalogCnName` | String              | 否              | 目录中文名称                         |
| `catalogLevel`  | Integer             | 否              | 目录层级                             |
| `sortNo`        | Integer             | 否              | 同级排序号                           |
| `optionalFlag`  | Integer             | 否              | 是否可选目录：0 否，1 是             |
| `children`      | List<QaCatalogResp> | 否              | 子目录列表，无子目录时为空数组       |
| `createBy`      | String              | 否              | 创建人（操作人中文名称）             |
| `createTime`    | String              | 否              | 创建时间                             |
| `updateBy`      | String              | 是              | 更新人（操作人中文名称）             |
| `updateTime`    | String              | 是              | 更新时间                             |

### 2.5 通用错误响应

业务失败统一返回 `40001`（参数异常）或 `403`（身份无效），`messageCn` 为具体场景提示，前端可直接展示 `messageCn`：

| `code`  | `messageCn`                                    | 触发场景                                           |
| ------- | ---------------------------------------------- | -------------------------------------------------- |
| `40001` | `里程碑不存在或已被删除，无法创建质量评估报告` | 创建报告时里程碑不存在                             |
| `40001` | `同一里程碑下已存在同名质量评估报告`           | 创建或改名时同一里程碑下已有同名有效报告           |
| `40001` | `项目 ID 格式不正确，必须为数字`               | 里程碑绑定的项目 ID 无法转换为整数                 |
| `40001` | `当日质量评估报告数量已达上限`                 | 当日报告编号序号超过 `999999`                      |
| `40001` | `质量评估报告创建失败，请稍后重试`             | 报告编号连续冲突导致重试次数用尽                   |
| `40001` | `质量评估报告不存在或已被删除`                 | 改名或删除时报告不存在                             |
| `40001` | `里程碑不存在或已被删除，无法修改质量评估报告` | 改名时报告关联的里程碑不存在                       |
| `40001` | `质量评估报告名称不能为空`                     | 改名时报告名称为空                                 |
| `40001` | `质量评估报告不存在或已被删除，无法初始化目录` | 初始化目录时报告不存在                             |
| `40001` | 具体校验提示                                   | 请求参数未通过校验，`messageCn` 与 `data` 均为原因 |
| `403`   | `用户身份无效，无权限维护质量评估报告`         | token 缺失、无效，或执行创建/改名/删除             |
| `403`   | `用户身份无效，无权限访问质量评估报告`         | token 缺失、无效，或执行报告列表查询               |
| `403`   | `用户身份无效，无权限维护质量评估目录`         | token 缺失、无效，或执行目录初始化                 |
| `403`   | `用户身份无效，无权限访问质量评估目录`         | token 缺失、无效，或执行目录查询                   |
| `500`   | `系统异常`                                     | 未被其他处理器捕获的系统异常                       |

错误响应示例：

```json
{
  "code": 40001,
  "messageCn": "同一里程碑下已存在同名质量评估报告",
  "messageEn": "params invalid",
  "data": null
}
```

## 3. 创建质量评估报告

### 3.1 请求

```http
POST /projects/quality-assessment/reports/add?milestoneId=7
Content-Type: application/json

{
  "reportName": "项目A-里程碑A-质量评估报告"
}
```

Query 参数：

| 参数          | 位置  | 类型 | 必填 | 说明                                                                          |
| ------------- | ----- | ---- | ---- | ----------------------------------------------------------------------------- |
| `milestoneId` | Query | Long | 是   | 里程碑 ID，对应 `pq_milestone.id`；前端应传正整数并在发起请求前校验非空和格式 |

请求体：

| 字段         | 类型   | 必填 | 说明                                                            |
| ------------ | ------ | ---- | --------------------------------------------------------------- |
| `reportName` | String | 否   | 报告名称，最大 255 字符；为空时服务端自动生成                   |
|              |        |      | 自动生成规则：`项目名称-里程碑名称-质量评估报告-yyyyMMddHHmmss` |

服务端处理顺序：

1. 校验 token 身份。
2. 锁定里程碑记录，校验里程碑存在。
3. 校验同一里程碑下不存在同名有效报告。
4. 生成报告编号并写入 `qa_report`；编号冲突时自动重新生成并重试。报告整体评估结论初始为 `Reset`。
5. 按报告 ID 初始化该报告的质量评估目录（幂等；已初始化时不重复写入）。
6. 按评估项编码依次初始化各评估项业务表明细数据，评估项集合为：周边评估意见（`surrounding_assessment_opinion_item`）、测试执行完成（`test_execution_completed`）、遗留ISSUE问题（`outstanding_issue_problem`）、DFX-可靠性（`dfx_reliability`）、DFX-性能（`dfx_performance`）、DFX-网络安全（`dfx_network_security`）、DFX-兼容性（`dfx_compatibility`）、资料（`material`）。各评估项从基础映射表 `qa_assessment_target_relation` 查询映射数据并批量写入对应业务表，业务表已有有效数据或映射表无该评估项数据时跳过。字段映射规则：名称类字段取 `target_cn_name`（为空时回退 `target_en_name`），目标值/内容类字段取 `target_value`，结论类字段留空视为未评估。该步骤只写明细数据，不逐项卷积整体灯色——各评估项结论统一由后续步骤初始化。
7. 初始化该报告的全部评估项汇总结论：为 15 个原子评估项与评估全景自身（`assessment_panorama_item`）共 16 条 `qa_assessment_summary` 记录补齐数据，结论统一初始化为 `Reset`；已存在的评估项不重复写入，保证质量评估全景可展示全部原子项。
8. 调用 `QaPlanningSyncDomainService.syncAll`，按报告所属里程碑依次同步质量目标、质量要求、交付件、度量指标四张策划表，写入同步日志 `qa_sync_log`，并刷新四个评估项的整体灯色。同步失败时整次创建回滚。
9. 汇总该报告当前已落库、**除评估全景（`assessment_panorama_item`）自身外**的全部评估项结论，卷积出报告整体评估结论并写入 `qa_report.conclusion`，同时把该结论同步写入评估全景（`assessment_panorama_item`）汇总记录，保证 `qa_report` 与 `qa_assessment_summary` 两张表点灯一致。
10. 报告的项目与里程碑信息统一取自里程碑本身，前端无需传入。

> 创建成功后，四个模块的分页接口即可直接查询到已同步的数据，前端无需再调用各模块的 `/sync` 接口；后续质量策划数据变化时仍可通过手动同步或每日定时任务刷新。

### 3.2 成功响应

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "reportId": "QA20261119000001",
    "projectId": 100,
    "projectName": "项目A",
    "milestoneId": 7,
    "milestoneName": "里程碑A",
    "reportName": "项目A-里程碑A-质量评估报告",
    "conclusion": "Reset",
    "createBy": "张三",
    "createTime": "2026-11-19 10:00:00",
    "updateBy": "张三",
    "updateTime": "2026-11-19 10:00:00"
  }
}
```

## 4. 分页查询报告列表

### 4.1 请求

```http
GET /projects/quality-assessment/reports/getPage?milestoneId=7&reportName=质量评估&page=1&pageSize=20
```

| 参数          | 位置  | 类型    | 必填 | 说明                                 |
| ------------- | ----- | ------- | ---- | ------------------------------------ |
| `milestoneId` | Query | Long    | 是   | 里程碑 ID，查询该里程碑下的有效报告  |
| `reportName`  | Query | String  | 否   | 报告名称模糊匹配关键字，为空时不过滤 |
| `page`        | Query | Integer | 否   | 页码，从 1 开始，默认 `1`            |
| `pageSize`    | Query | Integer | 否   | 每页大小，默认 `20`，最大 `200`      |

返回结果按报告 ID 倒序排列，仅包含未删除报告。

### 4.2 成功响应

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "records": [
      {
        "reportId": "QA20261119000001",
        "projectId": 100,
        "projectName": "项目A",
        "milestoneId": 7,
        "milestoneName": "里程碑A",
        "reportName": "项目A-里程碑A-质量评估报告",
        "conclusion": "Go With Risk",
        "createBy": "张三",
        "createTime": "2026-11-19 10:00:00",
        "updateBy": "张三",
        "updateTime": "2026-11-19 10:00:00"
      }
    ],
    "total": 1,
    "page": 1,
    "pageSize": 20
  }
}
```

## 5. 修改报告名称

### 5.1 请求

```http
POST /projects/quality-assessment/reports/rename?reportId=QA20261119000001
Content-Type: application/json

{
  "reportName": "项目A-里程碑A-质量评估报告（修订）"
}
```

| 参数         | 位置  | 类型   | 必填 | 说明                                  |
| ------------ | ----- | ------ | ---- | ------------------------------------- |
| `reportId`   | Query | String | 是   | 报告 ID                               |
| `reportName` | Body  | String | 是   | 新报告名称，不能为空白，最大 255 字符 |

服务端处理顺序：

1. 校验 token 身份。
2. 校验报告存在且未删除。
3. 锁定报告所属里程碑，校验同一里程碑下不存在同名有效报告（排除自身）。
4. 更新报告名称和最后修改人/时间，返回修改后的报告对象。

### 5.2 成功响应

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "reportId": "QA20261119000001",
    "projectId": 100,
    "projectName": "项目A",
    "milestoneId": 7,
    "milestoneName": "里程碑A",
    "reportName": "项目A-里程碑A-质量评估报告（修订）",
    "conclusion": "Go With Risk",
    "createBy": "张三",
    "createTime": "2026-11-19 10:00:00",
    "updateBy": "user-2",
    "updateTime": "2026-11-19 11:00:00"
  }
}
```

## 6. 批量删除报告

### 6.1 请求

```http
POST /projects/quality-assessment/reports/delete
Content-Type: application/json

["QA20261119000001", "QA20261119000002"]
```

| 参数        | 位置 | 类型         | 必填 | 说明                                   |
| ----------- | ---- | ------------ | ---- | -------------------------------------- |
| `reportIds` | Body | List<String> | 是   | 报告 ID 数组；不能为空，元素不能为空白 |

服务端先对报告主表逐条做逻辑删除（`deleted=1`），随后在同一事务内按报告 ID 清理该报告下全部原子项数据：

- 含 `deleted` 字段的业务明细表及 `qa_assessment_summary` 执行逻辑删除（`deleted=1`），包括测试执行完成的指标/用例、遗留 ISSUE 问题的指标/影响评估、关键需求评估、五类 DFX/资料评估与 ISSUE 影响分析、版本 ISSUE 分析详情、措施闭环、周边评估意见。
- 无 `deleted` 字段的 `qa_report_catalog` 原子项目录，以及四张策划同步表（质量目标、质量要求、交付件、度量指标）执行物理删除。
- 操作日志（`qa_report_log`、各模块操作日志、`qa_operation_log`、`qa_sync_log`）与项目级共享遗留问题 `qa_residual_issue` 保留，不做清理。

清理完成后逐条记录删除前完整快照到 `qa_report_log`（`operation_type=DELETE`）。批量删除在同一事务内执行：任一条报告不存在、删除、原子项清理或日志写入失败，整批回滚。

### 6.2 成功响应

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": null
}
```

## 7. 质量评估目录接口

目录按报告维度初始化：创建报告后，服务端自动按报告 ID 初始化目录；前端进入报告详情时可通过以下接口查询目录树或手动触发初始化。

### 7.1 查询目录树

```http
GET /projects/quality-assessment/catalogs/tree?reportId=QA20261119000001
```

| 参数       | 位置  | 类型   | 必填 | 说明    |
| ---------- | ----- | ------ | ---- | ------- |
| `reportId` | Query | String | 是   | 报告 ID |

返回指定报告的完整左侧目录树，对象结构见 2.4。

### 7.2 初始化目录

```http
POST /projects/quality-assessment/catalogs/init?reportId=QA20261119000001
```

| 参数       | 位置  | 类型   | 必填 | 说明    |
| ---------- | ----- | ------ | ---- | ------- |
| `reportId` | Query | String | 是   | 报告 ID |

初始化幂等：目录已存在时返回 `0`；否则从基础目录全量复制并返回实际插入数量。

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": 16
}
```

## 8. 暂未实现能力

以下能力当前阶段不提供接口，前端暂不可调用：

- 报告详情查询（可直接使用列表返回字段）
- 评估项目录结果录入与汇总
