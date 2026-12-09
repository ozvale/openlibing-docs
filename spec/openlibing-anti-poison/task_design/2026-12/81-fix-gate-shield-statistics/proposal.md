# 81-fix-gate-shield-statistics — 需求背景与验收标准

## 背景

防投毒门禁（PR）与版本级扫描在"屏蔽→重新扫描→审批"闭环中存在多处状态不一致问题，用户在 openlibing-test/sca-action PR #153/#154 上验证发现：

1. 屏蔽结果未体现在门禁结论中：明细已继承屏蔽（status=2），但任务列表仍显示"未解决 1 / 不通过"。
2. Web 审批通过 / 评论触发批量过审后，问题数量变化了，但任务表"是否通过（is_pass）"不翻转；撤销屏蔽后也不回退。
3. 明细查询接口返回重复行：明细表仅 1 条记录，`/shield/getResultDetail` 返回 2 条（count=2），根因是规则库多版本记录被 `$lookup + $unwind` 展开。
4. 版本级撤销接口前端调用 404：前端调用 `/shield/auditRevoke`，后端映射为 `/auditPassRevoke`。
5. 屏蔽接口审批人由"用户名 + userId"拼接导致解析错位，审批人找不到（issue #81）。

关联业务 Issue：openlibing/openlibing-anti-poison#81、#80、#78
关联业务 PR：openlibing/openlibing-anti-poison!163（`dsq_202612` → master）

## 需求范围

- 门禁 solveCount 统计改查 PR 明细集合（SCAN_PR_RESULT_DETAILS）
- 审批/批量过审/撤销后按最新统计回写任务 is_pass（PR 级 + 版本级共 5 处）
- 规则 lookup 改为 pipeline 形式仅取最新一条规则
- 版本级撤销接口路径改为 `/shield/auditRevoke`
- 屏蔽审批人姓名解析修复；hash 未命中时屏蔽继承兜底

## 验收标准

- [x] 已屏敷新扫描继承后，任务列表"未解决 0 / 通过"（solveCount 统计正确）
- [x] Web 审批通过 / 评论 `/malicious-code-review-pass` 过审后 is_pass 翻转为通过；撤销后回退为不通过
- [x] 规则库存在同名多版本规则时，明细查询不复制行（count 与明细条数一致）
- [x] 前端撤销操作不再 404
- [ ] beta 环境端到端回归：投毒验证分支扫描 → 评论过审 → 重新触发 → 门禁通过（待部署后验证）

## 风险

- 规则 lookup 按 `_id` 倒序取最新，依赖规则同步按插入顺序递增 `_id`；若规则库后续改为 update 原地更新，需改为按 `update_time` 排序。
- is_pass 回写仅在审批/撤销动作时触发，不补偿历史脏数据；历史任务需重新触发扫描刷新。
