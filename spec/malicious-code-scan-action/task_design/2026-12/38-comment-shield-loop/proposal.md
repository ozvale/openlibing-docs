# 38-comment-shield-loop — 需求背景与验收标准

## 背景

malicious-code-scan-action（防投毒门禁插件）在 GitCode PR 门禁场景中，"扫描未通过 → 评论触发屏蔽 → 重新扫描继承屏蔽 → 门禁通过"的闭环存在断点：

1. 用户在 PR 上评论 `/malicious-code-review-pass` 后，后端 `auto-confirm` 接口只把评论人账号当字符串传入，屏蔽单审核人无法解析出真实姓名/身份（配合后端 issue openlibing/openlibing-anti-poison#81 修复）。
2. 插件评论触发的关键词与 action 内部默认关键词不一致（`/malicious-code-review-pass` vs `malicious-code-review-pass`），导致评论无法命中。
3. 扫描未通过的评论摘要里缺少"如何屏蔽"的提示，用户不知道可以评论过审。
4. 依赖 undici 存在 CVE，fetch 兼容层需要修复。
5. `dist/index.js` 末尾缺换行符导致 pre-commit 门禁 `end-of-file-fixer` 失败。

关联业务 PR：openlibing/malicious-code-scan-action!38（`fix-cve-undici` → `release-20261130-rc2`）

## 需求范围

- action 支持 GitCode Note（PR 评论）事件：解析评论人身份，携带 `comment-id`/评论人直调后端 `auto-confirm`，屏蔽单审核人取真实评论人
- 默认过审关键词与插件评论命令对齐（带 `/` 前缀）
- 扫描未通过摘要恢复并精简屏蔽提示行：`> 💡 确认问题无误后，可在 PR 评论 /malicious-code-review-pass 触发屏蔽`
- undici CVE 修复与 fetch 兼容
- dist 产物同步 + EOF 换行修复

## 验收标准

- [x] PR 评论 `/malicious-code-review-pass` 命中触发，扫描报告评论出现屏蔽提示行
- [x] 屏蔽单审核人为评论发起者（非机器人账号）
- [x] pre-commit 门禁（end-of-file-fixer 等）通过
- [x] 单测 86/86 通过（index/anti-poison/fetch-compat 等测试文件）
- [ ] 发布新 tag（当前 v2.0.0 指向旧 commit），消费仓 sca-action 的 `malicious-code-pr-scan.yml` 更新引用后线上生效

## 风险与依赖

- 依赖后端 openlibing-anti-poison 侧 auto-confirm / 审核人解析修复（issue #81，业务 PR !163）同步部署
- 未打新 tag 前线上流水线仍用 v2.0.0 旧逻辑，提示行不生效
