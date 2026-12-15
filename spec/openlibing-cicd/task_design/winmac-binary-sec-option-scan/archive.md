# 交付归档：winmac-binary-sec-option-scan（openlibing-cicd 后端）

> 关联 Issue: https://gitcode.com/openlibing/security-compilation-options-action/issues/76

## 业务 PR

| 仓                                          | PR                                                                                 | merge commit | 合入时间         | base   |
| ------------------------------------------- | ---------------------------------------------------------------------------------- | ------------ | ---------------- | ------ |
| openlibing-cicd                             | [#729](https://gitcode.com/openlibing/openlibing-cicd/pulls/729)                   | `3556ed4a`   | 2026-12-14 15:04 | master |
| security-compilation-options-action（插件） | [#53](https://gitcode.com/openlibing/security-compilation-options-action/pulls/53) | `ea6dd02`    | 2026-12-14 16:15 | master |
| openlibing-cicd-web（前端）                 | [#217](https://gitcode.com/openlibing/openlibing-cicd-web/pulls/217)               | `3424a81`    | 2026-12-14 09:27 | master |

## 验证结论

- **单元测试**：83 @Test + 5 @ParameterizedTest（22 组参数）= 105 次执行、88 个测试方法（`SecOptionScanServiceImplTest`）
- **增量覆盖率**：93.51%（≥80% 阈值，`--ignore-absent`）
- **本地联调**：localhost:8077 上传 mutilple.zip（ELF 1 + PE 5 + Mach-O 1），29 keys 全部验证通过
- **pre-commit**：CheckStyle + SpotBugs + PMD + Gitleaks 全 Passed

## 覆盖度结论

- SPEC 设计点 35 个：已覆盖 29 个 + 非阻塞性偏差 4 个（validateOptionKeys 实现为非空+≤64 字符校验，设计为 per-record whitelist；上报入口 key 数/格式校验未落地；platform 归一化未落地，原样透传；Sheet2 空值 `--` vs `N/A`）+ 不适用 2 个（前端适配项在后端 spec 中标记为「不适用」，属前端 PR #217 范围）
- 设计外增强 13 个：scanned 字段精度、Map-value filter、optionOrder 保留等

## 设计偏差

1. Sheet2 导出空值：设计为 `N/A`，实现为 `--`（可接受偏差，视觉一致）
2. `validateOptionKeys`：设计为 per-record whitelist（按 record overviewData 的 optionOrder/keySet 校验，§2.5），实现为非空 key + 长度 ≤64 字符校验（后续增强，不阻塞）
3. platform 归一化：设计为落库前归一化小写+非枚举值置 null（§4.2/§7.3），实现为原样透传 `dto.getPlatform()`（后续增强，不阻塞）
4. 上报入口 key 校验：设计为 saveScanResult 入库前校验 key 数 ≤64+格式（§2.5），实现为无上报入口校验（后续增强，不阻塞）
