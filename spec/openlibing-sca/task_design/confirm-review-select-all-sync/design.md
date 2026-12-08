# Design: confirm-review-select-all-sync

- **业务 Issue**: openlibing/openlibing-sca#184
- **业务分支**: `ms_thread` → `release_20261130-bugfix`（!411）；同步合入 master（!410）

## 1. 方案总览

去掉线程池依赖，让 4 次阻塞 IO 回到请求线程顺序执行，异常自然以原始类型抛出：

```text
修改前（ForkJoinPool.commonPool）                    修改后（请求线程，顺序执行）
┌─────────────────────────────────────┐          ┌─────────────────────────────────────┐
│ supplyAsync(queryReviewList)      ─┐│          │ queryReviewList                     │
│ supplyAsync(queryReviewTotal)     ─┼─ join()  │ queryReviewTotal                    │
│ runAsync(enrichWithScanIssue)     ─┤          │ enrichReviewListWithScanIssue       │
│ runAsync(enrichWithRepoInfo)      ─┘          │ enrichReviewListWithRepoInfo        │
│ 异常 → CompletionException（被包装） │          │ 异常 → 原始类型（ScaException 等）     │
└─────────────────────────────────────┘          └─────────────────────────────────────┘
```

## 2. 关键设计点

### 2.1 为什么是同步执行，而不是换专用线程池

- `selectAll` 的 4 次查询是「列表 + 总数 + 两次补充」的固定编排。串行后增加的是其余几次查询的耗时之和，均为按 ID 的批量 IN 查询（毫秒级），相对页面渲染开销可忽略。
- 若改用专用线程池，需新增 Bean / 配置 / 队列与拒绝策略，且仍要处理 `CompletionException` 解包，复杂度与收益不匹配。
- 同步执行后 `DefaultExceptionHandler` 直接收到 `ScaException` / `BadSqlGrammarException` 等原始异常，按既有 `@ExceptionHandler` 映射，异常处理层无需改动。

### 2.2 执行顺序

1. `queryReviewList` → `queryReviewTotal`：二者共用 `ReviewQueryPo`，按列表 → 总数顺序保留原 `join()` 顺序语义；
2. 列表为空直接返回 `DPage`（短路），不触发 Mongo / 仓库信息查询，与原逻辑一致；
3. `enrichReviewListWithScanIssue`（Mongo `objectId $in`）→ `enrichReviewListWithRepoInfo`（`queryRepoInfoByRepoIds`，缺失时兜底再查一次）。

### 2.3 测试策略

单测通过 `thenAnswer` 记录每次 mapper / `mongoTemplate` 调用时的 `Thread.currentThread()`，断言全部等于调用线程，并用 `InOrder` 校验调用顺序。从行为上锁定「不依赖线程池」这一约束，而不是断言实现细节（如某个线程池名称）。

## 3. 涉及文件（2 个）

| 文件                                                                                      | 变更                                                                                                             |
| ----------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `src/main/java/com/openlibing/sca/analysis/service/impl/ConfirmReviewServceImpl.java`     | `selectAll` 移除 `CompletableFuture` 并行逻辑，改为顺序同步调用；整理 `CopyrightStatus` / `LicenseStatus` import |
| `src/test/java/com/openlibing/sca/analysis/service/impl/ConfirmReviewServceImplTest.java` | 新增 3 个 `selectAll*` 用例                                                                                      |

`java.util.concurrent.CompletableFuture` import 仍被 `getOperatePRMerged` 使用，保留。

## 4. 风险与缓解

| 风险                                     | 缓解                                                                                                                                                            |
| ---------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 4 次查询由并行改为串行，单次请求延迟增加 | 增加的是总数 + Mongo + 仓库信息 3 次按 ID 批量 IN 查询的耗时之和（毫秒级）；接口行为与返回结构不变。若列表接口成为瓶颈，优先优化 SQL / 索引，而非重新引入线程池 |
| 仓内其他方法仍用默认线程池跑阻塞 IO      | 不在本次范围；记录为后续治理候选                                                                                                                                |

## 5. 跨仓影响

无。

## 6. 验证记录

- `python scripts/run-mvn.py test "-Dtest=ConfirmReviewServceImplTest#selectAll*"` → 4 个用例通过（PR !411 描述）
- pre-commit 门禁通过（spotless / checkstyle / spotbugs / pmd）
- PR !411 CI 通过，带 `lgtm` / `approved` 标签，2026-12-08 11:21 合入 `release_20261130-bugfix`；!410 同日 11:22 合入 master
