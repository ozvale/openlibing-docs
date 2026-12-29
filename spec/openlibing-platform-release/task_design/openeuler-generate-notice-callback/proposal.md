# openeuler-generate-notice-callback（openEuler 生成 CVE 安全公告状态回调化改造）

- 日期：2026-12-29
- 目标仓：`openlibing/openlibing-platform-release`
- 开发分支：`dev_202611_iter2`
- 流程模式：Standard

## 1. 背景

openEuler 发布评审中「生成 CVE 安全公告」由 `PlatformreleaseDelegateImpl.generateNotice` 触发 Jenkins 任务 `trigger-query-cve-security-bulletin` 异步执行。原实现存在以下问题：

1. 触发 Jenkins 请求返回后，后端立即把每个评审单的生成公告结果更新为 `EXECUTE_SUCCESS`，未等待 Jenkins 任务真实结果；任务失败或延迟完成时前端展示状态不准确。
2. 触发请求未携带 `review_id`、`flag`，Jenkins 任务无法回调告知具体评审单与公告来源。
3. 缺少生成公告结果回调接口，无法将任务真实执行结果回写评审单。
4. `generateNotice` 支持逗号分隔的多个 `reviewId`，回调需要支持整串回写并在异常参数场景避免状态永久停留在执行中。

## 2. 目标

1. 触发 Jenkins 生成公告任务时请求体增加 `review_id`、`flag`，日志记录 `flag` 与请求参数，便于区分公告来源和排查。
2. `generateNotice` 触发阶段：
   - 对逗号分隔的 `reviewId` 做 trim 与空值过滤；
   - 统一写入 `EXECUTING` 状态并记录执行历史；
   - 异步触发成功后不再直接标记成功，等待任务回调；
   - 触发/执行异常时仍将全部 `reviewId` 更新为 `EXECUTE_FAILED` 并记录历史。
3. 新增回调接口 `POST /publish/externalInterface/callbackGenerateNoticeResult`：
   - 入参复用 `CallbackResultModel`：`id` 为评审单 id（支持逗号分隔）、`code` 为结果状态码、`data` 为 `flag`、`msg` 为错误信息；
   - `code=200` 回写 `EXECUTE_SUCCESS`，其余回写 `EXECUTE_FAILED`；
   - 支持按逗号拆分多个 `reviewId` 逐个更新；
   - `resultCode` 或 `flag` 为空/非法时回写 `EXECUTE_FAILED` 终态并返回 400，避免停留在 `EXECUTING`。

## 3. 非目标

- 不改造 Jenkins 侧任务脚本本身（需任务侧按新参数回调 `callbackGenerateNoticeResult`）。
- 回调接口只更新生成公告结果状态，不做评审单/CVE 二次查询，不写操作历史（触发阶段和触发失败阶段已写）。
- 不调整 `flag` 的既有业务含义（`updateNoticeResult` 中 `flag=1` 写 `generateSafeNoticeResult1`，其余写 `generateSafeNoticeResult`）。

## 4. 验收标准

- [x] `generateNotice` 触发 Jenkins 请求体包含 `cve_num`、`date`、`review_id`、`flag`。
- [x] `generateNotice` 开始时写入 `EXECUTING` 状态并记录执行历史；异步触发成功不直接标记 `EXECUTE_SUCCESS`。
- [x] 异步触发抛出异常时，所有 `reviewId` 更新为 `EXECUTE_FAILED` 并记录历史。
- [x] 新增回调接口，`code=200` 更新 `EXECUTE_SUCCESS`，其他 `code` 更新 `EXECUTE_FAILED`，返回 200 与更新后的状态。
- [x] 回调 `id` 支持逗号分隔多评审单，逐个 trim 更新。
- [x] 回调参数 `id` 为空返回 400 不更新；`code` 为空或 `flag` 无法解析时回写 `EXECUTE_FAILED` 并返回 400。
- [x] 回调入参统一为 `CallbackResultModel`，与既有 `saveCveCallbackResult` 接口风格一致。
- [x] 相关单元测试通过。

## 5. 约束与风险

- 回调接口属于 `/publish/externalInterface` 外部接口，鉴权方式沿用现有外部接口配置。
- Jenkins 任务侧需同步适配：触发请求接收 `review_id`、`flag`，执行完成后回调并原样返回 `review_id`、`flag` 与结果码。
- 触发时传给 Jenkins 的 `review_id` 为前端传入的原始逗号分隔串，因此回调实现支持多 id 拆分更新。
