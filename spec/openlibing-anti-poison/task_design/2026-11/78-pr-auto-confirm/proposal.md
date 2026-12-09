# PR 评论触发机器人自动确认（anti-poison）

## 需求背景

openlibing-sca 已提供 `POST /open/review/auto-confirm`：PR 作者在 PR 评论区发送指定关键词后，平台机器人自动定位该 PR 最近一次扫描，把全部未确认问题提审并批量批复通过，门禁随即放行。

openlibing-anti-poison 目前只有页面端流程：逐条选择问题 → 填写屏蔽原因 → 指定审核人 → 审核人人工批复。PR 场景下每个 PR 都要走一次人工审批，与 sca 的体验不一致，也拖慢 PR 门禁。

本需求为 anti-poison 提供等价的机机接口。

## 功能描述

新增 `POST /open/review/auto-confirm`，入参 `prUrl` + `commentId`。

处理流程：

1. 校验参数非空；`prUrl` 归一化并做平台白名单 / 字符集 / PR 号校验（防 SSRF）。
2. 按 `prUrl` 定位该 PR **最近一次已完成**的防投毒扫描任务。
3. 用该任务所属项目的公共账号 token 调用平台评论 API，反查 `commentId` 对应的真实评论人与评论内容；`commentId` 必须属于该 PR。
4. 评论内容必须包含关键词 `anti-poison-review-pass`。
5. 评论人必须是该仓库 committer（调 openlibing-framework `get-committer`）。
6. 该扫描下全部未确认问题（`status = 0`）由机器人账号 A 批量提审（`status = 1`，写屏蔽明细）。
7. 机器人账号 B 批量批复通过（`status = 2`）。
8. 返回 `scanId / total / confirmed / remaining`。

### 不做什么

- 不新增页面端入口，不改前端。
- 不改变现有页面端「申请 → 指定审核人 → 批复」流程与其权限模型。
- 不支持按问题 ID 部分确认（本接口语义是「全量确认本次扫描结果」）。
- 不复用 `problemPRAudit` 的「审核人 ≠ 申请人」校验，因为机器人自提自批是本需求的既定语义；改为两个独立机器人账号隔离职责。

## 验收标准

- [ ] `POST /open/review/auto-confirm` 可用；`prUrl` 或 `commentId` 为空返回参数错误
- [ ] `prUrl` 非白名单平台 / 非法字符 / PR 号非数字时拒绝，且不发起任何外部请求
- [ ] `prUrl` 无扫描记录返回「未找到该 PR 的扫描记录」
- [ ] 只匹配 `execution_status = 2`（成功）的任务，且取 `create_time` 最新一条
- [ ] `prUrl` 历史记录为 `.../pull/123/`、`.../pull/123.git` 等变体时能命中同一次扫描
- [ ] `commentId` 不属于该 PR（跨 PR 伪造）时拒绝
- [ ] 评论内容不含 `anti-poison-review-pass` 时拒绝
- [ ] 评论人不是该仓库 committer 时返回 403
- [ ] 校验通过后，该次扫描下全部 `status = 0` 问题变为 `status = 2`，`shield_pr_result_detail` 有对应驳回/屏蔽记录
- [ ] 已是 `status = 1` / `status = 2` 的问题不重复处理，`remaining` 正确反映未确认数
- [ ] 扫描任务的 `solveCount` / `issueCount` 与实际结果一致
- [ ] 单元测试覆盖上述门禁分支（参考 `ProblemShieldServiceImplTest` 的 Mockito 风格）

## 影响范围

- 仓：`openlibing-anti-poison`（单仓）
- 模块：`business/controller`、`business/service`、`business/operation`、`business/mapper`、`common/util`
- 配置：新增两个机器人账号配置项
- 依赖：openlibing-framework `get-committer` 接口（新增 Feign 方法）
- 数据：只写 `scan_pr_result_details`、`shield_pr_result_detail`、`poison_pr_task`，无 schema 变更

## 关联

- 业务 Issue：openlibing/openlibing-anti-poison#78
- 参考实现：openlibing/openlibing-sca `analysis/controller/OpenConfirmReviewController.java`
