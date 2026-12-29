# 手动同步时间查询接口文档（前端联调）

按原子项编码 / 指标编码查询对应同步日志表中最近一次同步记录的最后时间，供前端展示"上次同步时间"。

变更记录：

| 日期       | 变更说明                                   |
| ---------- | ------------------------------------------ |
| 2026-12-21 | 首次提供，质量评估、质量策划两侧各一个接口 |

## 1. 接口清单

| 接口                       | 方法 | 路径                                           | 响应对象             |
| -------------------------- | ---- | ---------------------------------------------- | -------------------- |
| 查询原子项最近一次同步时间 | GET  | `/projects/quality-assessment/sync-times/last` | `QaLastSyncTimeResp` |
| 查询指标最近一次同步时间   | GET  | `/projects/product-quality/sync-times/last`    | `LastSyncTimeResp`   |

## 2. 通用约定

### 2.1 身份认证

所有接口均要求请求携带有效的 `token` Cookie，服务端从 JWT 中读取用户身份。

### 2.2 统一响应结构

| 字段        | 类型    | 说明                       |
| ----------- | ------- | -------------------------- |
| `code`      | Integer | 业务状态码，成功固定 `200` |
| `messageCn` | String  | 中文提示                   |
| `messageEn` | String  | 英文提示                   |
| `data`      | Object  | 响应对象                   |

错误码：

| 错误码  | 场景                                        |
| ------- | ------------------------------------------- |
| `40001` | 参数校验失败（编码为空 / 原子项编码不合法） |

### 2.3 查询规则

- 按 `itemCode` 路由到对应同步日志表中的记录：质量评估侧查 `qa_sync_log`（原子项编码为记录的 `item_code`），质量策划侧查 `pq_sync_log`（指标编码为记录的 `item_code`）；
- 取该编码下**最近一次**同步记录：`order by sync_start_time desc limit 1`；
- 只返回同步的最后时间（`lastSyncTime`，即记录的 `sync_end_time`）：记录处于同步中或尚无同步记录时为 `null`；
- 手动同步与定时同步共用日志表，可通过响应中的 `syncBy` 区分（定时同步为 `SYSTEM`）。

## 3. 查询原子项最近一次同步时间（质量评估）

按原子项编码查询 `qa_sync_log` 中最近一次同步记录。仅支持质量策划同步五项：

| 原子项编码                       | 原子项名称       |
| -------------------------------- | ---------------- |
| `quality_target_achieved_status` | 质量目标达成情况 |
| `quality_req_pass_status`        | 质量要求通过情况 |
| `deliverable_completed_status`   | 交付件完成情况   |
| `metric_target_achieved_status`  | 度量指标达成情况 |
| `measure_close_status`           | 措施闭环情况     |

```
GET /projects/quality-assessment/sync-times/last?itemCode={itemCode}&reportId={reportId}
```

请求参数：

| 参数       | 类型   | 必填 | 说明                                                                                        |
| ---------- | ------ | ---- | ------------------------------------------------------------------------------------------- |
| `itemCode` | String | 是   | 原子项编码，仅支持上表五项，其余编码返回 `40001`                                            |
| `reportId` | String | 否   | 质量评估报告 ID，传入时仅统计该报告内的同步记录，不传则查询该原子项编码下所有报告的同步记录 |

成功响应示例（已有同步记录）：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "itemCode": "metric_target_achieved_status",
    "moduleName": "度量指标达成情况",
    "lastSyncTime": "2026-12-21 16:00:00",
    "syncBy": "zhangsan",
    "syncStatus": 1
  }
}
```

尚未同步过或同步进行中时 `lastSyncTime` 为 `null`，`syncBy` / `syncStatus` 同步进行中时可能为 `null` / `0`。

## 4. 查询指标最近一次同步时间（质量策划）

按指标编码查询 `pq_sync_log` 中最近一次同步记录。当前已有指标编码：

| 指标编码           | 指标模块名称 |
| ------------------ | ------------ |
| `BASIC_METRIC`     | 基础指标     |
| `metric_plan`      | 度量指标策划 |
| `measure_tracking` | 措施跟踪     |

> `metric_plan`（手动同步度量指标）与 `measure_tracking`（手动同步措施跟踪）在同步前写入 `pq_sync_log`（同步范围记录里程碑名称），完成后回填结束时间与状态；里程碑已实际结束跳过同步时不产生日志。

```
GET /projects/product-quality/sync-times/last?itemCode={itemCode}
```

请求参数：

| 参数       | 类型   | 必填 | 说明                                                                                                 |
| ---------- | ------ | ---- | ---------------------------------------------------------------------------------------------------- |
| `itemCode` | String | 是   | 指标编码，支持 `BASIC_METRIC`、`metric_plan`、`measure_tracking`；其余编码返回"未同步"结果（不报错） |

成功响应示例：

```json
{
  "code": 200,
  "messageCn": "成功",
  "messageEn": "success",
  "data": {
    "itemCode": "BASIC_METRIC",
    "moduleName": "基础指标",
    "lastSyncTime": "2026-12-21 15:30:00",
    "syncBy": "lisi",
    "syncStatus": 1
  }
}
```

## 5. 响应对象字段说明

`QaLastSyncTimeResp` / `LastSyncTimeResp` 字段一致：

| 字段           | 类型        | 说明                                            |
| -------------- | ----------- | ----------------------------------------------- |
| `itemCode`     | String      | 请求传入的原子项/指标编码                       |
| `moduleName`   | String/null | 原子项/指标模块名称，无同步记录时为 `null`      |
| `lastSyncTime` | String/null | 最近一次同步结束时间，同步进行中或未同步为 null |
| `syncBy`       | String/null | 最近一次同步操作人，定时同步为 `SYSTEM`         |
| `syncStatus`   | Integer     | 同步状态：0-同步中，1-同步完成，2-同步失败      |
