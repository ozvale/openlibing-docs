# 任务清单

- [x] task-1: Liquibase changeSet + Entity/VO 加 branchName 字段（测试：ConvertUtils 映射/实体字段存在）— 4bb80b2b
- [x] task-2: ReleaseRepoTagHandleServiceImpl.resolveBranchByCommit 解析 commit 所属分支（测试：mock HttpRequestUtil，成功/失败/不支持平台）— 14140fc9
- [x] task-3: 保存链路填充 branchName（tagSource=1 同步；tagSource=2 异步回填）（测试：ReleaseBaseServiceImplTest 用例）— b7c40260
- [x] task-4: ScaClient 追加 getLatestScanPendingNum 方法 — 204462fc
- [x] task-5: QualityServiceImpl 合法合规统计 + QualitySummaryVo.compliancePendingNum + 预热（测试：mock ScaClient，成功/失败/无制品/缓存命中）— 1471799d
- [x] task-6: addReleaseReview 保存也触发统计 + releaseDecision/retryArtifact 触发后预热（测试：验证调用）— 1a7ee760
- [x] task-7: 质量门禁（compile/test/spotless/checkstyle/spotbugs/pmd）全绿 — 全量1325测试0失败
