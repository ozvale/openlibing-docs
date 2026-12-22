# 措施跟踪接口文档（前端联调）

> 适用范围：`ProductQualityActionTrackingController` 的手动同步、分页查询、详情查询和修改接口。
>
> 本文以当前代码和 `V20261221__quality_action_tracking.sql` 为依据，示例数据仅用于说明结构。

## 1. 接口清单

统一基础路径：`/projects/product-quality/action-trackings`

| 功能     | 请求方式 | 相对路径   | 成功时 `data` 类型          |
| -------- | -------- | ---------- | --------------------------- |
| 手动同步 | POST     | `/sync`    | `Integer`                   |
| 分页查询 | GET      | `/getPage` | `PageResult<ActionTrackingResp>` |
| 单条详情 | GET      | `/detail`  | `ActionTrackingResp`        |
| 修改     | POST     | `/update`  | `ActionTrackingResp`        |

## 2. 通用约定

### 2.1 身份认证与权限

所有接口均要求请求携带有效的 `token` Cookie，服务端从 JWT 中读取用户身份，并通过产品质量策划权限白名单校验读写权限。查询接口要求读权限，修改和手动同步接口要求写权限。

### 2.2 公共 Query 参数

| 参数          | 位置  | 类型 | 必填 | 说明                                            |
| ------------- | ----- | ---- | ---- | ----------------------------------------------- |
| `milestoneId` | Query | Long | 是   | 里程碑 ID，对应 `pq_milestone.id`，必须为正整数 |

数据查询、修改和同步均限定在该里程碑内；记录不存在、已删除或不属于该里程碑时，返回业务失败提示。

### 2.3 统一响应结构

与度量指标策划一致，使用产品质量模块专用 `Result<T>`：成功 `code = 200`、`messageCn = 成功`、`messageEn = success`；业务异常与参数校验失败返回 `code = 40001`，`messageCn` 为具体场景提示。

常见失败提示：

| `code`  | `messageCn`                                        | 触发场景                                   |
| ------- | -------------------------------------------------- | ------------------------------------------ |
| `40001` | `措施跟踪数据不存在或已被删除`                     | 查询或修改时记录不存在或已被逻辑删除       |
| `40001` | `修改措施跟踪数据失败，记录不存在或已被删除`       | 修改落库失败（并发下记录已被删除）         |
| `40001` | `回写历史经验数据失败，来源记录不存在或已被删除`   | 同步行修改后回写历史经验来源行失败         |
| `40001` | `回写目标差距分析数据失败，来源记录不存在或已被删除` | 同步行修改后回写目标差距来源行失败       |
| `40001` | `项目 ID 格式不正确，必须为数字`                   | 里程碑关联的项目 ID 不是合法数字（同步）   |
| `403`   | `没有权限`                                         | token Cookie 缺失、无效，或用户无对应读写权限 |
| `500`   | `系统异常`                                         | 未被其他处理器捕获的系统异常               |

## 3. 接口明细

### 3.1 手动同步 POST `/sync?milestoneId={milestoneId}`

按里程碑从两个来源模块对齐同步行（幂等，可重复执行）：

- 来源 1：历史经验导入（`pq_historical_experience`，全部行），来源文案 `公共策划->Step1 策划导入->质量策划导入->历史经验导入`
- 来源 2：目标差距分析及分解（`pq_quality_objective`，全部行），来源文案 `公共策划->Step2 目标与风险策划->目标策划->目标差距分析及分解`

字段映射：

| 措施跟踪字段      | 历史经验导入来源       | 目标差距分析及分解来源 |
| ----------------- | ---------------------- | ---------------------- |
| `problemRiskCase` | `experienceName`       | `gapRiskAnalysis`      |
| `measure`         | `implementationMeasure`| `keyMeasure`           |
| `ownerName`       | `ownerName`            | `measureOwner`         |
| `plannedFinishTime` | `plannedFinishTime`  | `plannedFinishTime`    |
| `status`          | `status`               | `completionStatus`     |
| `progress`        | `progress`             | `progress`             |
| `progressDescription` | `progressDescription` | `progressDescription` |

同步规则：

- 存量同步行（`customFlag=0`）按来源行刷新映射字段与实际关闭时间
- 来源表新增行补齐插入（`customFlag=0`，来源写入来源模块固定文案）
- 来源表已删除行对应的同步行逻辑删除
- 自定义行（`customFlag=1`）整行跳过
- 实际关闭时间：状态变为 `CLOSE` 且原值为空时写入当前时间；状态重新打开时置空

**里程碑结束跳过**：里程碑已实际结束（`pq_milestone.actual_time` 非空）时不再执行同步，静默返回 `data = 0`，不报错。

成功响应：`data` 为实际同步条数（更新 + 补齐插入 + 清理）。

```json
{ "code": 200, "messageCn": "成功", "messageEn": "success", "data": 12 }
```

### 3.2 分页查询 GET `/getPage?milestoneId={milestoneId}&page={page}&pageSize={pageSize}`

`page` 默认 1，`pageSize` 默认 20，最大 200。返回 `PageResult<ActionTrackingResp>`（`records/total/page/pageSize`）。

**空数据自动初始化**：查询前统计里程碑内有效数据总数，若为 0 则自动执行一次同步初始化（逻辑等同 3.1 手动同步：从历史经验导入与目标差距分析及分解对齐同步行），初始化后返回同步得到的数据；里程碑内已有数据（含自定义数据）时不触发初始化。初始化操作人为当前请求用户，幂等可重复。里程碑已实际结束（实际结束时间非空）时跳过初始化，直接返回空数据。

### 3.3 响应对象 `ActionTrackingResp`

| 字段                  | 类型         | 说明                                                                 |
| --------------------- | ------------ | -------------------------------------------------------------------- |
| `id`                  | Long         | 记录主键                                                             |
| `projectId`           | Integer      | 项目 ID                                                              |
| `milestoneId`         | Long         | 里程碑 ID                                                            |
| `milestoneName`       | String/null  | 里程碑名称                                                           |
| `source`              | String/null  | 来源固定文案（历史经验导入 / 目标差距分析及分解），自定义数据为空     |
| `sourceId`            | Long/null    | 来源行 ID（来源表主键）                                              |
| `problemRiskCase`     | String/null  | 问题/风险/案例                                                       |
| `measure`             | String/null  | 措施                                                                 |
| `ownerName`           | String/null  | 责任人                                                               |
| `plannedFinishTime`   | String/null  | 计划解决时间                                                         |
| `status`              | String/null  | 状态                                                                 |
| `progress`            | BigDecimal/null | 进展（百分比，0~100，最多 2 位小数）                              |
| `progressDescription` | String/null  | 进展说明                                                             |
| `actualCloseTime`     | String/null  | 实际关闭时间（状态从打开修改为关闭的时间，重新打开时置空）           |
| `customFlag`          | Integer      | 是否自定义：0-否（同步或初始化维护），1-是（默认值）                 |
| `createBy`            | String       | 创建人名称                                                           |
| `createTime`          | String       | 创建时间，格式 `yyyy-MM-dd HH:mm:ss`                                 |
| `updateBy`            | String/null  | 最后修改人名称                                                       |
| `updateTime`          | String/null  | 最后修改时间，格式 `yyyy-MM-dd HH:mm:ss`                             |

> `source` 与 `sourceId` 由服务端维护，前端不透传、不允许修改。

单条成功响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "id": 101,
    "projectId": 7,
    "milestoneId": 3001,
    "milestoneName": "M3 版本转测",
    "source": "公共策划->Step1 策划导入->质量策划导入->历史经验导入",
    "sourceId": 55,
    "problemRiskCase": "历史上曾出现构建超时问题",
    "measure": "增加构建并发与缓存预热",
    "ownerName": "张三",
    "plannedFinishTime": "2026-12-30",
    "status": "CLOSE",
    "progress": 100.00,
    "progressDescription": "措施已落地并验证通过",
    "actualCloseTime": "2026-12-21 15:30:00",
    "customFlag": 0,
    "createBy": "李四",
    "createTime": "2026-12-21 14:00:00",
    "updateBy": "李四",
    "updateTime": "2026-12-21 15:30:00"
  }
}
```

### 3.4 修改 POST `/update?milestoneId={milestoneId}&id={id}`

请求体为 `ActionTrackingSaveReq`（JSON）：

| 字段                  | 类型         | 必填 | 校验规则                    | 说明                     |
| --------------------- | ------------ | ---- | --------------------------- | ------------------------ |
| `problemRiskCase`     | String       | 否   | 最大 65535 字符             | 问题/风险/案例           |
| `measure`             | String       | 是   | 非空，最大 65535 字符       | 措施                     |
| `ownerName`           | String       | 否   | 最大 128 字符               | 责任人                   |
| `plannedFinishTime`   | String       | 否   | 最大 20 字符                | 计划解决时间             |
| `status`              | String       | 否   | 最大 64 字符                | 状态                     |
| `progress`            | BigDecimal   | 否   | 0~100，最多 2 位小数        | 进展（百分比）           |
| `progressDescription` | String       | 否   | 最大 65535 字符             | 进展说明                 |

修改规则：

- 除来源（`source`/`sourceId`）外其他字段支持修改；来源由服务端保留原值
- 同步行（`customFlag=0`）修改后回写来源行对应映射字段，历史经验导入、目标差距分析及分解与措施跟踪三个模块数据保持一致；实际关闭时间为措施跟踪独有字段，不回写来源
- 状态变为 `CLOSE` 时记录实际关闭时间（已关闭保持原关闭时间），重新打开时置空
- **实际关闭时间联动**：三个模块（历史经验导入、目标差距分析及分解、措施跟踪）中任一修改状态为关闭时，均会更新措施跟踪表的实际关闭时间——来源模块修改经联动刷新写入，措施跟踪自身修改直接写入
- 每次修改保存修改前后的完整快照日志

成功响应：`data` 为修改后的 `ActionTrackingResp`。
