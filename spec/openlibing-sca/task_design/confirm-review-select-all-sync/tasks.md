# Tasks: confirm-review-select-all-sync

- **业务 Issue**: openlibing/openlibing-sca#184
- **业务分支**: ms_thread（业务仓，目标 release_20261130-bugfix）；spec-openlibing-sca-confirm-review-select-all-sync（docs 仓）

## T1 单测（TDD：先 RED 后 GREEN）

- [x] T1.1 `selectAllShouldRunQueriesAndEnrichmentSequentiallyOnCallerThread`：记录 4 次查询的执行线程并断言等于调用线程，`InOrder` 校验列表 → 总数 → Mongo → 仓库信息
- [x] T1.2 `selectAllShouldBuildApproveInfoWhenLicenseOrCopyrightFailed`：license / copyright FAIL 时 `approveInfo` 拼装
- [x] T1.3 `selectAllShouldSkipEnrichmentWhenListIsEmpty`：空列表短路，Mongo / 仓库信息 `never()`

## T2 实现

- [x] T2.1 `ConfirmReviewServceImpl#selectAll`：列表 / 总数查询去掉 `CompletableFuture.supplyAsync` + `join()`，改为顺序同步调用
- [x] T2.2 `ConfirmReviewServceImpl#selectAll`：ScanIssue / 仓库信息补充去掉 `CompletableFuture.runAsync` + `allOf().join()`，改为顺序同步调用
- [x] T2.3 `CompletableFuture` import 仍被 `getOperatePRMerged` 使用，保留不动

## T3 验证

- [x] T3.1 `ConfirmReviewServceImplTest#selectAll*` 4 个用例通过
- [x] T3.2 pre-commit 门禁（spotless / checkstyle / spotbugs / pmd）通过
- [x] T3.3 commit（Fixes #184）

## T4 交付

- [x] T4.1 业务 PR !411（ms_thread → release_20261130-bugfix，`ai-assisted` 标签，Fixes #184），2026-12-08 合入
- [x] T4.2 master 对应 PR !410，2026-12-08 合入
- [ ] T4.3 docs PR（spec 三件套归档 openlibing-docs）

## T5 人工验收

- [ ] T5.1 本地启动服务，验证「我的申请」「待我审核」「历史」页签的列表、总数、审核提示与仓库信息正常
- [ ] T5.2 模拟查询异常，确认接口按原始异常类型返回错误信息
