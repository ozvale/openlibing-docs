# 81-fix-gate-shield-statistics — 实现步骤

## 修复批次（已全部合入业务 PR !163）

- [x] PR 任务记录补齐 repo_id / project_id / branch / executor 等字段（cc53822 前置）
- [x] 审批权限校验数据源切换为 getShieldById/getPRShieldById（db851a7 前置）+ 守卫测试补 stub
- [x] 屏蔽审核人姓名按最后空格拆分修复（issue #81，24422b9）
- [x] hash 未命中时按「文件+规则+问题代码」兜底继承屏蔽状态（1a09632）
- [x] updatePRStatus 携带实体类型避免集合混写（12ebcc6）
- [x] solveCount 统计改查 SCAN_PR_RESULT_DETAILS（getPRCountByStatus，b3103f6）
- [x] PR 审批/评论过审/撤销 3 处回写 is_pass（06dd8fd）
- [x] 版本审批/撤销 2 处回写 is_pass（6dafef3）
- [x] 规则 lookup 改 pipeline 取最新一条，明细不再复制行（0f2ec97）
- [x] 版本撤销接口路径改为 /shield/auditRevoke（20cc5fb）
- [x] 单测补齐：PoisonResultOperationTest / ShieldResultDetailOperationTest / ProblemShieldServiceImplTest / ScanResultDetailOperationTest

## 后续（部署验证）

- [ ] 部署 beta
- [ ] 端到端回归：sca-action 投毒验证分支 PR → 扫描 → 评论过审 → 重新触发 → 门禁通过
- [ ] 存量脏数据清理：anti_check_rule 同名旧版本记录删除（保留 update_time 最大）
- [ ] 历史任务 is_pass 不补偿，重新触发扫描刷新
