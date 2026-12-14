# 制品仓分支字段与 SCA 合法合规统计

## 背景

制品仓 `release_artifact_info` 当前仅记录 `tagSourceData`（分支名或 commitId 的原始值），无法稳定表达"发布代码所属分支"。同时质量管理汇总（缺陷/资料/需求交付率/病毒扫描/验签）缺少**合法合规（SCA）待处理告警数**维度，openlibing-sca 服务已提供按 repoId+branch 查询最新扫描待处理告警数的批量接口。

## 需求

1. `release_artifact_info` 新增字段 `branch_name`（分支名）：
   - 保存/更新制品时填充：tagSource=1（分支来源）时直接取 `tagSourceData`；tagSource=2（commitId 来源）时**异步**调用 GitCode/Gitee API 解析 commit 所属分支后回填；
   - 查询接口（评审单详情等）返回该字段；
   - **表格导入（Excel）接口不改**（前端表单传值/后端计算，Excel 模板暂无分支列）。
2. 保存、发起评审、触发（发布决策/失败重试）接入合法合规 SCA 统计：Feign 调 openlibing-sca `POST /open/scan/scanLatest/pendingNum`，传参 `repoId + branch`（源码仓 commitId 场景使用解析出的分支）。
3. 质量信息汇总 `queryCriticalIssuesSummary` 返回合法合规统计字段；**明细接口不做合法合规**。

## SCA 接口契约（ms_platform 分支）

- `POST /openlibing-sca/open/scan/scanLatest/pendingNum`
- 请求体：`[{"repoId": Integer, "branch": String}]`（均必填）
- 响应：`{"code": 200, "data": [{"repoId", "branch", "scanId", "pendingNum": Long}]}`，无扫描记录的组合不在 data 中（按 0 计）。

## 验收标准

1. 保存/更新制品后，tagSource=1 的记录 `branch_name = tagSourceData`；tagSource=2 的记录异步回填解析出的分支名（解析失败留空并记日志，不阻塞保存）。
2. `queryReleaseReviewDetail` 返回的制品列表含 `branchName`。
3. 保存、发起评审、发布决策、失败重试均会异步预热合法合规统计（不阻塞主流程）。
4. `queryCriticalIssuesSummary` 返回 `compliancePendingNum`：制品 (repoId, branch) 去重求和；无制品/无可统计组合返回 -1；SCA 调用失败返回 -1 且不影响其他指标。
5. `queryCriticalIssuesDetail` 行为不变。
6. 质量门禁全绿：`mvn compile`、`mvn test`、`mvn spotless:check checkstyle:check`、SpotBugs、PMD。
