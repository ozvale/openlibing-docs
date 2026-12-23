# 任务清单

## 灰度发布框架接入（feat-gray-release-architecture）

- [x] task-1: 新增 `ConditionalOnStableVersion` 与 `OnStableVersionCondition`（`com.openlibing.platformrelease.common.config`）— 8249e8f9
- [x] task-2: 新增 `VersionLoadBalancer` / `VersionLoadBalancerConfig` / `VersionLoadBalancerRegistration` — 8249e8f9
- [x] task-3: 5 个定时任务类（PlatformWorkJobs、SyncIssueOwnerJobs、UpdateAutomationJobs、LtsScanTaskJobs、DashboardReportSchedule）加 `@ConditionalOnStableVersion` — 8249e8f9
- [x] task-4: `application.yaml` 增加 Nacos discovery `metadata.version: ${APP_VERSION:stable}` — 8249e8f9
- [x] task-5: `start.sh` 增加 `-DAPP_VERSION="${APP_VERSION:-stable}"` — 8249e8f9
- [x] task-6: 新增 `VersionLoadBalancerTest`、`OnStableVersionConditionTest`、`ConditionalSchedulingTest`，单测通过，spotless/checkstyle/pmd/spotbugs 通过，防投毒本地扫描 0 命中 — 8249e8f9
- [ ] task-7: 业务 PR 创建并关联 issue openlibing-gateway#184（用户自测确认后）
- [ ] task-8: 业务 PR 合入后进行 Phase 5 归档收尾
