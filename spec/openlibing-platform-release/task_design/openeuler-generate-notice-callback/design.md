# openeuler-generate-notice-callback — 技术设计

## 1. 方案概述

将 openEuler「生成 CVE 安全公告」的状态推进从「触发后直接成功」改为「触发置执行中 + Jenkins 任务回调更新终态」：

```text
前端 generateNotice(reviewId, userId, flag)
  ├─ 校验权限 / CVE 列表 / 解析 update_yyyyMMdd
  ├─ 按逗号拆分 reviewId（trim + 过滤空值）
  ├─ 逐个 updateNoticeResult(EXECUTING, flag)  // 写状态 + 操作历史
  ├─ 异步 triggerCveSecurityBulletin(reviewId, cveNumMap, date, flag)
  │    └─ 请求体增加 review_id、flag；日志打印 flag 与参数
  └─ 返回 200 / EXECUTING 给前端轮询

Jenkins 任务执行完成
  └─ POST /publish/externalInterface/callbackGenerateNoticeResult
       CallbackResultModel { id=reviewId串, code=结果码, data=flag, msg=错误信息 }
       ├─ 参数校验/解析
       ├─ 按逗号拆分 reviewId 逐个 updateGenerateSafeNoticeResult
       └─ 返回 200 + 更新后状态；参数非法返回 400（可回写失败终态）
```

## 2. 关键决策

### 2.1 状态更新时机

- **触发阶段**：`generateNotice` 开头对每个 `reviewId` 调用 `updateNoticeResult(reviewId, EXECUTING, userId, productMap, flag)`，同时写入 `generateSafeNoticeResult` 与执行历史。
- **异步触发成功**：只调用 `triggerCveSecurityBulletin`，不再循环置 `EXECUTE_SUCCESS`，等待 Jenkins 回调。
- **异步触发异常**：捕获 `BusinessException | IOException | RuntimeException`，循环调用 `updateNoticeResult(EXECUTE_FAILED)` 记录失败状态与历史。
- **回调阶段**：根据 `CallbackResultModel.code` 更新状态，不重复查询评审单/CVE，不写操作历史（简化职责，避免重复历史）。

### 2.2 回调参数模型

复用 `CallbackResultModel`（与 `saveCveCallbackResult` 一致）：

| 字段   | 含义                         | 处理                                                                                                |
| ------ | ---------------------------- | --------------------------------------------------------------------------------------------------- |
| `id`   | 评审单 id，可为逗号分隔多 id | 为空返回 400；否则按逗号拆分、trim、过滤空值                                                        |
| `code` | 结果状态码                   | 与 `ResponseEnum.RESPONSE_SUCCESS_CODE`（200）比较，相等为 `EXECUTE_SUCCESS`，否则 `EXECUTE_FAILED` |
| `data` | 公告来源 `flag`              | 支持数字或数字字符串；无法解析返回 null                                                             |
| `msg`  | 错误信息                     | 记录日志（`LogInjection.commonEncodeForLog` 转义）                                                  |

参数异常处理：

- `callbackResultModel == null` 或缺整个 body：返回 400，不更新。
- `id` 为空：返回 400，不更新（无可更新的评审单）。
- `code` 为空或 `flag` 无法解析：无法确定成功/失败或公告来源，按 `EXECUTE_FAILED` 回写（`flag` 无法解析时按 0），返回 400，避免任务永久停留在 `EXECUTING`。

### 2.3 多 reviewId 支持

- `generateNotice` 对逗号分隔的 reviewId 做 trim 和空值过滤，传给 Jenkins 的 `review_id` 保持前端传入串；
- 回调拆分 `id` 并逐个调用 `openEulerJenkinsOperation.updateGenerateSafeNoticeResult(reviewId, status, flag)`，保证即使 Jenkins 回调整串也能更新所有评审单。

### 2.4 接口与分层

- Controller：`ExternalinterfaceController` 新增 `POST /publish/externalInterface/callbackGenerateNoticeResult`，入参 `@RequestBody CallbackResultModel`。
- Delegate：`ExternalinterfaceDelegate` / `ExternalinterfaceDelegateImpl` 增加委托方法，异常捕获后返回 `MultiResponse().code(500).message("Failed to callback generate notice result")`。
- 业务实现：`PlatformreleaseDelegateImpl.callbackGenerateNoticeResult` 负责校验、日志、拆分更新并返回 `MultiResponse`。
- 触发接口：`triggerCveSecurityBulletin(String reviewId, Map<String, Set<String>> cveNumMap, String date, Integer flag)`，请求体增加 `review_id`、`flag`，日志补充 `flag`。

## 3. 涉及文件

| 文件                                                                                                 | 操作 | 说明                                                                         |
| ---------------------------------------------------------------------------------------------------- | ---- | ---------------------------------------------------------------------------- |
| `src/main/java/com/openlibing/platformrelease/openeuler/controller/ExternalinterfaceController.java` | 修改 | 新增 `callbackGenerateNoticeResult` 回调接口                                 |
| `src/main/java/com/openlibing/platformrelease/openeuler/delegate/ExternalinterfaceDelegate.java`     | 修改 | 新增回调委托方法声明                                                         |
| `src/main/java/com/openlibing/platformrelease/openeuler/impl/ExternalinterfaceDelegateImpl.java`     | 修改 | 委托调用 `platformreleaseDelegateImpl`，异常降级返回 500                     |
| `src/main/java/com/openlibing/platformrelease/openeuler/impl/PlatformreleaseDelegateImpl.java`       | 修改 | `generateNotice` 状态流转、`triggerCveSecurityBulletin` 参数与日志、回调实现 |
| `src/test/java/com/openlibing/platformrelease/openeuler/impl/ExternalinterfaceDelegateImplTest.java` | 修改 | 新增回调委托/异常用例                                                        |
| `src/test/java/com/openlibing/platformrelease/openeuler/impl/PlatformreleaseDelegateImplTest.java`   | 修改 | 新增 generateNotice 等待回调、请求体字段、回调成功/失败/非法参数/多 id 用例  |

## 4. 接口契约

**Endpoint**：`POST /publish/externalInterface/callbackGenerateNoticeResult`

**Request Body**：

```json
{
  "id": "reviewId1,reviewId2",
  "code": "200",
  "data": 1,
  "msg": ""
}
```

**Response 示例**：

```json
{
  "code": 200,
  "message": "success",
  "result": "EXECUTE_SUCCESS"
}
```

参数非法示例：`code=400`，`message="reviewId, resultCode or flag is blank or invalid"`；委托层异常：`code=500`，`message="Failed to callback generate notice result"`。

## 5. 验证

- `PlatformreleaseDelegateImplTest`：16/16 通过，覆盖：
  - `generateNotice` 置 `EXECUTING` 并写历史，等待回调不提前成功；
  - `triggerCveSecurityBulletin` 请求体包含 `review_id`、`flag`；
  - 回调成功/失败/参数为空/flag 非法/多 reviewId/resultCode 为空。
- `ExternalinterfaceDelegateImplTest` 新增回调委托与异常降级 2 个用例。
- PR 检视意见修复（`a0cc68da`）后定向单测通过。

## 6. 风险与缓解

| 风险                                       | 缓解                                                                                      |
| ------------------------------------------ | ----------------------------------------------------------------------------------------- |
| Jenkins 任务未回调导致状态长期 `EXECUTING` | 任务侧需适配回调；触发失败路径已有 `EXECUTE_FAILED` 兜底；后续可考虑超时兜底任务          |
| 回调参数异常导致状态卡住                   | `code` 为空/`flag` 非法时回写 `EXECUTE_FAILED` 再返回 400                                 |
| 多 reviewId 状态漏更新                     | 回调拆分逗号并逐个更新，补充多 id 单测                                                    |
| 回调重复请求                               | 状态更新为幂等赋值；`flag` 与 `reviewId` 需由任务原样回传                                 |
| 外部接口安全                               | 沿用 `/publish/externalInterface` 既有鉴权与日志脱敏（`LogInjection.commonEncodeForLog`） |
