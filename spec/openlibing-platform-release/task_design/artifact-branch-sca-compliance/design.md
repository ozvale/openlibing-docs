# 技术方案

## 1. branch_name 字段

- Liquibase：`v1.0.0/release_artifact_info.xml` 追加 changeSet `20261211_add_column_003`，`addColumn branch_name varchar(255)`（该文件已被 db.changelog.xml include，无需注册）。
- `ReleaseArtifactInfoEntity` / `ReleaseArtifactInfoVO` 各加 `branchName` 字段；ConvertUtils 同名自动复制，DAO 层（MyBatis-Plus BaseMapper）零改动，查询接口自动带出。

## 2. branchName 填充（保存链路，ReleaseBaseServiceImpl）

`saveNewReleaseArtifactInfo` / `updateReleaseArtifactInfo` 落库前统一走填充方法 `fillBranchName`：

- tagSource=1：同步 `entity.setBranchName(tagSourceData)`；
- tagSource=2：置空（commitId 可能已变更），由 `addReleaseReview` 在 `saveReleaseArtifactInfoList` 之后调用 `asyncFillBranchName` 异步解析回填；
- tagSource 为空（制品包/流水线模式）：不处理。

## 3. commitId → 分支解析（ReleaseRepoTagHandleServiceImpl）

新增 `resolveBranchByCommit(projectId, repoUrl, commitSha)`：

- 复用现有平台判断 + 令牌解密（gitcode/atomgit → GITCODE，gitee → GITEE）；
- `GET {prefix}repos/{owner}/{repo}/commits/{sha}/branches`（v5 API，返回包含该 commit 的分支数组），取第一个分支名；
- 失败/无分支返回 null，记 WARN 日志。

回填：`asyncFillBranchName` 用 `CompletableFuture.runAsync` 遍历 tagSource=2 且 tagSourceData 非空的制品，逐个解析后 `releaseArtifactInfoDao.updateById` 仅更新 branch_name（异步线程无事务上下文，独立提交）。

## 4. SCA Feign（openeuler/feign/ScaClient 追加方法）

business 依赖 openeuler 包已有先例（QualityServiceImpl 已 import openeuler.enums.SundryConstantName），直接在现有 `@FeignClient(name = "openlibing-sca")` 上追加（避免同 name 双客户端 contextId 冲突）：

```java
@PostMapping("/openlibing-sca/open/scan/scanLatest/pendingNum")
Map<String, Object> getLatestScanPendingNum(@RequestBody List<Map<String, Object>> repos);
```

请求/响应用 Map（与现有 getScanByCommunity 风格一致，零新 DTO）。

## 5. 合法合规统计（QualityServiceImpl）

- `QualitySummaryVo` 新增 `compliancePendingNum`（Long）。
- 新私有方法 `queryCompliancePendingNum(projectId, reviewId, artifacts)`：
  1. 提取制品中 (repoId, branchName) 均非空的组合去重；为空返回 -1（无可统计制品）；
  2. 读 Redis 缓存 `quality:compliance:{projectId}:{reviewId}`（2 分钟，与整单缓存同 TTL）；命中直接返回；
  3. miss 时调 `scaClient.getLatestScanPendingNum`，data 数组按 (repoId, branch) 匹配求和（无记录组合按 0）；code != 200 或异常返回 -1 并记日志；
  4. 成功才写缓存（失败不缓存，下次查询重试）。
- `queryCriticalIssuesSummary` 在无制品分支与其他分支均设置该字段（无制品 -1）。
- `triggerStatisticsForReview` 预热时同步调用该私有方法（保存/发起评审/触发统一入口）。

## 6. 三动作接入

- `addReleaseReview`（保存+发起评审）：`triggerStatisticsForReview` 从仅 IN_REVIEW 扩展为保存/提交均调用；`asyncFillBranchName` 在落库后触发。
- `ReleaseDecisionServiceImpl.releaseDecision` / `retryArtifact`：触发发布成功路径追加 `qualityService.triggerStatisticsForReview(projectId, reviewId)`。

## 7. 影响范围

| 文件                                                       | 变更                         |
| ---------------------------------------------------------- | ---------------------------- |
| db/changelog/v1.0.0/release_artifact_info.xml              | +changeSet branch_name       |
| business/entity/base/ReleaseArtifactInfoEntity.java        | +branchName                  |
| business/vo/base/ReleaseArtifactInfoVO.java                | +branchName                  |
| business/service/impl/ReleaseBaseServiceImpl.java          | 填充+异步解析+保存也触发统计 |
| business/service/impl/ReleaseRepoTagHandleServiceImpl.java | +resolveBranchByCommit       |
| business/service/impl/QualityServiceImpl.java              | +SCA 统计、预热扩展          |
| business/vo/quality/QualitySummaryVo.java                  | +compliancePendingNum        |
| business/service/impl/ReleaseDecisionServiceImpl.java      | 触发后预热统计               |
| openeuler/feign/ScaClient.java                             | +getLatestScanPendingNum     |
| 对应测试                                                   | 新增用例                     |

Excel 链路（ReleaseArtifactExcelServiceImpl）不动。
