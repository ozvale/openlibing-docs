# clean-redundant-log — 实现任务（冗余清理：异常日志 + 冗余接口）

## 进度: 16/16 complete，另含本地预检视修复 commit `6a55fde5`（R1 处置）与 `e03b1083`（R2 处置）；R1/R2/R3 三轮收敛（末轮零新增，台账见 analysis/local-pre-review-ledger.md）。原业务 PR #725 / docs PR #1522 已关闭（关闭前解除与 issue #573 的平台关联），以分支 `clean-redundant-log-573` 与 `spec-openlibing-cicd-clean-redundant-log` 重建 PR（业务 PR https://gitcode.com/openlibing/openlibing-cicd/merge_requests/727 / docs PR #1547）；最终全量单测 2201/2201

### 日志清理（Task 1-13，commit 5f4693c3）

- [x] Task 1: `GlobalExceptionHandler.globalException` 删除 L156-164 首帧行号第二条日志（保留 L155 完整堆栈）
- [x] Task 2: `GlobalExceptionHandler.handlePermissionException` 合并双 warn 为单条（消息 + errorCode + 首帧 class:line）
- [x] Task 3: `SecOptionScanServiceImpl.serializeOverviewData` 改为 `IllegalArgumentException(msg, e)`，删除 log.error
- [x] Task 4: `SSLCipherSuiteUtil.getSecureRandom` 改为 `SecurityException(msg, ex)`（内层异常），删除 log.error
- [x] Task 5: `PipelineServiceImpl.getPipelineRunDetailWithTimeoutForMq` 删除 ConnectionException / RequestTimeoutException 两处 catch 内 log.error（保留 throw）
- [x] Task 6: `WorkflowCoverageServiceImpl.queryOnePage` 与 `ImageServiceImpl.deleteImage` 删除 catch 内 log.error（保留 throw）
- [x] Task 7: `PipelineStatusThirdPartyApiClient` 删除 7 处 catch 内 log.error（getPrLabels / addPrLabel ×2 / deletePrLabel ×2 / pushCommitStatus / getExecLogs，保留 throw）
- [x] Task 8: 新增单测：GlobalExceptionHandler 单条日志断言（ListAppender 捕获 error/warn 事件数）×2（GlobalExceptionHandlerTest 9 个用例全过）
- [x] Task 9: 全量验证：`mvn test` 2207/2207 通过（第一轮基线；评审修复轮后最终 2201/2201）+ `pre-commit run --files <变更文件>` 全部 Passed（gitleaks/spotless/checkstyle/spotbugs/pmd）+ 增量覆盖率报告口径 12/12 可测行全覆盖（--ignore-absent：pom jacoco 排除 exception 包，该包由直测单测覆盖；另 2 处 rethrow cause 包装行（SecOptionScanServiceImpl / SSLCipherSuiteUtil）未覆盖，正确性由 JDK 标准构造器保证）
- [x] Task 10: `PermissionException` 新增 (code, errorCode, message, cause) 构造器（additive）
- [x] Task 11: `AuthInterceptor.preHandle` 删除兜底 error 日志，改 throw PermissionException(..., e)；`GlobalExceptionHandler.handlePermissionException` 新增 cause 分支（error 级全栈单条）；AuthInterceptorTest 补 cause 断言、GlobalExceptionHandlerTest 补 cause 分支用例
- [x] Task 12: `RepoServiceImpl` createRepoWebhook / deleteRepoWebhook、`PipelineServiceImpl` DUPLICATE HwProjectInfo 守卫：本地参数并入异常消息后删守卫日志；RepoServiceImplTest / PipelineServiceImplTest 断言同步
- [x] Task 13: 新增 SSLCipherSuiteUtilTest（SecureRandom 全失败兜底分支 cause 断言）；Issue #573 描述修正（79 处未传异常对象定性为含刻意脱敏，移出范围）

### 接口清理（Task 14-15，commit 16392f9c + 闭环 39ca2caf / e9bd08b5）

- [x] Task 14: 删除 `POST /build/v1/job/status` 死链（BuildController 端点 + BuildService 接口方法 + BuildServiceImpl 实现 + BuildTaskStatusVO + 9 个测试方法），私有校验方法归 searchJobDetail 保留
- [x] Task 15: `POST /project/recordPipelineInfo` 旧路径删除（终审闭环）：CCE 3 个月窗口曾发现 3 条真实调用（含 prId 924 完整参数），「零流量」判定被推翻，一度回退暂缓（39ca2caf）；APIG 迁移负责人 YangPan 终审确认该流量来源的流水线将禁用、后续不再调用旧路径，恢复删除并删回归用例
- [x] Task 16: 评审意见修复（8cededcb）：getPipelineRunDetail ×2、getExecLogs、deleteImage 共 4 处被删日志的独有排障字段（pipelineId、cost、imageIds）并入异常消息，新增 4 个用例锁定字段不丢失

> 方案变更记录：2026-12-04 初版曾回退 AuthInterceptor（理由：专路 handler 不打 cause 链，删日志丢堆栈）；2026-12-07 第二轮在 handlePermissionException 补 cause 分支后恢复修复方案（删除无损），并新增 Task 10-13。接口删除（Task 14-15）同 PR 独立 commit：recordPipelineInfo 旧路径经「删除 → CCE 流量证据回退（39ca2caf）→ 调用方 YangPan 终审确认（e9bd08b5）」闭环，最终两个端点均删除。最终交付：日志 17 处删除 + 2 处合并，接口 2 个端点删除（job/status、recordPipelineInfo 旧路径）。
