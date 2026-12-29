# openeuler-generate-notice-callback — 归档

- 归档日期：2026-12-29
- 目标仓：`openlibing/openlibing-platform-release`
- 分支：`dev_202611_iter2`
- 关联 PR：[!302](https://gitcode.com/openlibing/openlibing-platform-release/merge_requests/302)（合并提交 `840ff915`）

## 1. 交付摘要

将 openEuler 生成 CVE 安全公告的评审单状态更新改造为回调驱动：触发请求携带 `review_id` 与 `flag`，触发阶段置 `EXECUTING` 并写操作历史，Jenkins 任务完成后再通过新回调接口回写 `EXECUTE_SUCCESS` / `EXECUTE_FAILED`，支持多评审单与异常参数兜底。

## 2. 提交记录

| 提交                                                                                                                     | 说明                                                                                                                     |
| ------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------ |
| [`5d0d4101`](https://gitcode.com/openlibing/openlibing-platform-release/commit/5d0d4101f08f11d562521fa53d2bbea2e4099980) | `chore(openeuler): add flag to cve security bulletin trigger log` — 触发参数传递并打印 `flag`                            |
| [`92d99d91`](https://gitcode.com/openlibing/openlibing-platform-release/commit/92d99d91a24514b78607ba238727f49427aaf0af) | `feat(openeuler): update generate notice status via callback` — 新增回调接口与触发参数                                   |
| [`b694af40`](https://gitcode.com/openlibing/openlibing-platform-release/commit/b694af406ea4fd967b057cd447aaaab25667abfd) | `refactor(openeuler): simplify generate notice result callback` — 回调仅更新公告状态                                     |
| [`e5fa25a1`](https://gitcode.com/openlibing/openlibing-platform-release/commit/e5fa25a1152162be95fdea645f9c0fb203a95178) | `feat(openeuler): record executing history on generate notice start` — 触发阶段记录执行中历史                            |
| [`2a9d4a6d`](https://gitcode.com/openlibing/openlibing-platform-release/commit/2a9d4a6d6e377be585ba0368703d63d7585788cf) | `fix(openeuler): require flag in generate notice callback` — 回调 `flag` 必填                                            |
| [`847ad286`](https://gitcode.com/openlibing/openlibing-platform-release/commit/847ad2867cd0950c2a17ce13d726bb4937d932bb) | `refactor(openeuler): use CallbackResultModel for generate notice callback` — 统一回调入参模型                           |
| [`a0cc68da`](https://gitcode.com/openlibing/openlibing-platform-release/commit/a0cc68da6b0fb4e342bedcb0dd85ded8c45df80e) | `fix(openeuler): handle multi reviewId and failure callback states` — 多 reviewId 更新、异常回调写失败终态、检视意见修复 |

## 3. 验证结果

- `PlatformreleaseDelegateImplTest`：16/16 通过（含本次新增的 generateNotice 等待回调、请求体字段、回调成功/失败/非法参数/多 reviewId 用例）
- `ExternalinterfaceDelegateImplTest`：新增回调委托/异常降级 2 个用例通过
- PR #302 检视意见 3 条全部修复并 resolve（提交 `a0cc68da`）

## 4. 遗留与后续

- Jenkins 任务 `trigger-query-cve-security-bulletin` 需同步适配：接收 `review_id`、`flag`，执行完成后回调 `callbackGenerateNoticeResult` 并原样返回。
- 如 Jenkins 任务长时间未回调，当前会停留在 `EXECUTING`，后续可评估增加超时兜底扫描。
- 触发时传给 Jenkins 的 `review_id` 可能是逗号分隔多 id，回调实现已支持整串拆分更新。
