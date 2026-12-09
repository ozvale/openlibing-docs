# 38-comment-shield-loop — 实现步骤

## 修复批次（分支 fix-cve-undici，业务 PR openlibing/malicious-code-scan-action!38）

- [x] GitCode Note 事件识别与评论人解析，action 携带 comment-id 直调后端 auto-confirm（9b31824）
- [x] 默认过审关键词与插件评论命令对齐（/malicious-code-review-pass）
- [x] undici CVE 修复 + fetch 兼容层（c2c006f 基础上）
- [x] 扫描未通过摘要恢复屏蔽提示行（46dec6c）
- [x] 提示行精简：去掉 enable-review 配置说明等冗余文案（ca301bd）
- [x] dist/index.js EOF 换行修复，pre-commit 门禁通过（2719e07）
- [x] 单测补齐与同步（index / anti-poison / fetch-compat / web-globals，86/86）

## 后续（发布与消费）

- [ ] PR !38 合入 release-20261130-rc2 后，同步合入 master
- [ ] 基于合入后的 master 打新 tag（如 v2.1.0），替换 v2.0.0
- [ ] 消费仓 openlibing-test/sca-action 的 malicious-code-pr-scan.yml 将 `openlibing/malicious-code-scan-action@v2.0.0` 更新为新 tag
- [ ] 端到端验证：投毒 PR 扫描未通过 → 评论 /malicious-code-review-pass → 屏蔽生效（审核人为评论者）→ 重新触发扫描 → 门禁通过
