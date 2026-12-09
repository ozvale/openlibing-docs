# 81-fix-gate-shield-statistics — 技术方案

## 根因分析

### 1. solveCount 统计查错集合（b3103f6）

门禁扫描收尾统计已屏蔽数时调用 `PoisonResultOperation.getCountByStatus`，该方法固定查版本扫描明细表 `SCAN_RESULT_DETAILS`；而 PR 扫描明细写入 `SCAN_PR_RESULT_DETAILS`。于是 `solveCount` 恒为 0，`issueCount = results.size() - 0 > 0` → `isPass = false`，即使明细已全部继承屏蔽。

**修复**：新增 `getPRCountByStatus`（按 `status + scan_id` 查 `SCAN_PR_RESULT_DETAILS`，返回 `PRResultEntity`），门禁路径（`ActionPRServiceImpl`）与老门禁路径（`AntiServiceImpl`）的 solveCount 统计替换为该方法。

### 2. 审批/撤销不回写 is_pass（06dd8fd / 6dafef3）

`is_pass` 仅在扫描结束由 `updatePRTask` 写入，此后审批动作只更新屏蔽单与计数，不翻转结论。用户视角：数量变了、"是否通过"不变。

**修复**（5 处落库点统一模式：更新计数后按 `issueCount <= 0` 回写）：

| 链路            | 位置                                         | 动作                             |
| --------------- | -------------------------------------------- | -------------------------------- |
| PR Web 审批     | `ShieldResultDetailOperation.problemPRAudit` | 通过 → is_pass=true              |
| PR 评论批量过审 | `ShieldResultDetailOperation.batchPassPR`    | 全部过审 → is_pass=true          |
| PR 撤销         | `ProblemShieldServiceImpl.prRevoke`          | 重算后仍有未解决 → is_pass=false |
| 版本 Web 审批   | `ShieldResultDetailOperation.problemAudit`   | 通过 → is_pass=true              |
| 版本撤销        | `ProblemShieldServiceImpl.revoke`            | 重算后仍有未解决 → is_pass=false |

注意 `batchPassPR` 原逻辑在无 pending 问题时直接跳过更新，修复后统一走计数 + 回写。

### 3. 规则 lookup 复制明细行（0f2ec97）

`getResultDetail` / `getPRResultDetail` 聚合中 `$lookup(anti_check_rule, rule_name)` + `$unwind`：规则库同一 `rule_name` 存在多版本（如 `password_scan/linux_api_key_reg.yar_all` 2022 与 2025 两条）时，一条明细被复制成 N 行。

**修复**：`getLookup` 改为 pipeline `$lookup`：`$match($expr: rule_name eq $$ruleName)` → `$sort(_id desc)` → `$limit 1`，每条明细只关联一条最新规则元数据。版本级与 PR 级共用该方法，一处修复两链路生效。

### 4. 版本撤销接口 404（20cc5fb）

前端调用 `POST /shield/auditRevoke`，后端映射 `/auditPassRevoke`。仅改 `@PostMapping` 路径为 `/auditRevoke`，service 方法名与逻辑不动。

### 5. 屏蔽继承兜底与审批人解析（1a09632 / 24422b9 / 12ebcc6）

- 重新扫描时 hash 匹配不到屏蔽记录 → 按「文件 + 规则 + 问题代码」兜底继承（`getShieldedByContent`）。
- 屏蔽申请审核人姓名按最后一个空格拆分（用户名含空格场景）。
- 更新明细状态时传入实体类型，避免 PR/版本集合混写。

## 影响范围

- 单仓 openlibing-anti-poison；Mongo 聚合查询、门禁状态回写逻辑
- 无接口契约破坏（仅 auditRevoke 路径对齐前端实际调用）
- 消费方：malicious-code-scan-action（门禁结论读取）、平台前端（明细/撤销页面）

## 测试策略

- 单测：PoisonResultOperationTest（getPRCountByStatus）、ShieldResultDetailOperationTest（is_pass 回写 ×2）、ProblemShieldServiceImplTest（撤销回退）、ScanResultDetailOperationTest（lookup pipeline 断言）
- 端到端：openlibing-test/sca-action `feat-poison-scan-verify-1209` 分支建 PR → 扫描出未解决问题 → 评论 `/malicious-code-review-pass` 过审 → 重新触发扫描 → 预期"未解决 0 / 通过"
