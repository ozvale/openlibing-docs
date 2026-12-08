# Proposal: confirm-review-select-all-sync

- **业务 Issue**: openlibing/openlibing-sca#184
- **业务分支**: `ms_thread`（目标 `release_20261130-bugfix`）
- **关联 PR**: openlibing/openlibing-sca!411（bugfix 分支，已合入 2026-12-08）；openlibing/openlibing-sca!410（master 分支对应 PR，已合入 2026-12-08）

## 需求背景

人工确认审核工作台列表接口 `ConfirmReviewServceImpl#selectAll`（我的申请 / 待我审核 / 历史）原先用 `CompletableFuture.supplyAsync` / `runAsync`（未指定线程池）并行执行列表、总数、ScanIssue（Mongo）补充和仓库信息补充查询。这 4 次均为阻塞 IO（MySQL / MongoDB），实际运行在 JDK 公共的 `ForkJoinPool.commonPool()` 上，带来三个问题：

1. **阻塞 IO 占用公共线程池**：公共池并行度 = CPU 核数 - 1，工作台并发访问或 SQL 较慢时会占满公共池，影响同一 JVM 内其他依赖 commonPool 的并行任务；公共池繁忙时查询排队，接口响应时间不可控。
2. **异常类型被包装丢失**：异步任务内抛出的异常经 `join()` 以 `CompletionException` 包装抛出，`DefaultExceptionHandler` 未声明该类型，会落入兜底的 `Exception.class` 处理，无法按原始异常类型（`ScaException` / `BadSqlGrammarException` 等）返回对应错误信息。
3. **排查困难**：异常堆栈与查询日志产生在 `ForkJoinPool.commonPool-worker-*` 线程上，与请求线程断开。

## 需求描述

1. `ConfirmReviewServceImpl#selectAll` 改为在请求主线程顺序执行列表 → 总数 → ScanIssue 补充 → 仓库信息补充，移除 `CompletableFuture` 并行逻辑，不再占用 JVM 公共线程池；
2. 查询抛出的异常保持原始类型，由 `DefaultExceptionHandler` 按既有规则映射错误信息；
3. 补充单元测试，覆盖：4 次查询均在调用线程顺序执行、license / copyright 审核失败时 `approveInfo` 拼装、空列表短路跳过补充查询。

## 验收标准

- [x] `selectAll` 中不再出现 `CompletableFuture` / `supplyAsync` / `runAsync` / `join`；4 次查询的执行线程均等于调用线程（单测断言）
- [x] 列表、总数、Mongo、仓库信息 4 次查询按顺序执行（单测 `InOrder` verify）
- [x] license / copyright 为 FAIL 时 `approveInfo` 拼装为 `<licenseRemark>,<copyrightRemark>,请审核`（单测）
- [x] 列表为空时直接返回空页，不触发 Mongo 与仓库信息查询（单测 `never()` verify）
- [x] `ConfirmReviewServceImplTest#selectAll*` 用例全部通过；pre-commit 门禁（spotless / checkstyle / spotbugs / pmd）通过
- [ ] 本地启动服务，打开人工确认审核工作台，验证「我的申请」「待我审核」「历史」页签的列表、总数、审核提示与仓库信息正常

## 影响范围

单仓（openlibing-sca），analysis 层 `ConfirmReviewServceImpl#selectAll` 及 `ConfirmReviewServceImplTest`。无接口契约 / 返回结构变化；无数据模型变化（无 Liquibase）；无鉴权变化；无配置变化。

同类 `CompletableFuture.supplyAsync` 默认线程池用法在 `ConfirmReviewServceImpl#getOperatePRMerged`（PR 合并统计）等方法中仍存在，不在本次范围内，作为后续治理候选。
