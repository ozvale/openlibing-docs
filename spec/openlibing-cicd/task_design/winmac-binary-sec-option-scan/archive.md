# 交付归档：winmac-binary-sec-option-scan（openlibing-cicd 后端）

> 关联 Issue: https://gitcode.com/openlibing/security-compilation-options-action/issues/76

## 业务 PR

| 仓                                          | PR                                                                                 | 合入时间         | base   |
| ------------------------------------------- | ---------------------------------------------------------------------------------- | ---------------- | ------ |
| openlibing-cicd                             | [#729](https://gitcode.com/openlibing/openlibing-cicd/pulls/729)                   | 2026-12-14 15:04 | master |
| security-compilation-options-action（插件） | [#53](https://gitcode.com/openlibing/security-compilation-options-action/pulls/53) | 2026-12-14 16:15 | master |
| openlibing-cicd-web（前端）                 | [#217](https://gitcode.com/openlibing/openlibing-cicd-web/pulls/217)               | 2026-12-14 09:27 | master |

## 验证结论

- **单元测试**：103 tests, 0 failures（`SecOptionScanServiceImplTest`）
- **增量覆盖率**：93.51%（≥80% 阈值，`--ignore-absent`）
- **本地联调**：localhost:8077 上传 mutilple.zip（ELF 1 + PE 5 + Mach-O 1），29 keys 全部验证通过
- **pre-commit**：CheckStyle + SpotBugs + PMD + Gitleaks 全 Passed

## 覆盖度结论

- SPEC 设计点 35 个，已覆盖 31 个
- 非阻塞性偏差 2 个：validateOptionKeys 从 per-record whitelist 改为接受非空 key ≤64 字符；Sheet2 空值用 `--` 而非 `N/A`
- 设计外增强 13 个：scanned 字段精度、Map-value filter、optionOrder 保留等

## 设计偏差

1. `validateOptionKeys`：设计为 per-record whitelist（按 record overviewData 的 optionOrder/keySet 校验），实现接受非空 key ≤64 字符（后续增强）
2. Sheet2 导出空值：设计为 `N/A`，实现为 `--`（可接受偏差）
