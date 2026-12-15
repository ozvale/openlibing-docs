# 需求开发自验证：winmac-binary-sec-option-scan（openlibing-cicd 后端）

> 关联 Issue: https://gitcode.com/openlibing/security-compilation-options-action/issues/76

## 验证环境

- 本地后端：localhost:8077（local direct mode，无 auth）
- 测试制品：mutilple.zip（ELF 1 + PE 5 + Mach-O 1）

## 验证项

| #   | 验证项                                                                | 结果 | 证据                                |
| --- | --------------------------------------------------------------------- | ---- | ----------------------------------- |
| 1   | 上传 mutilple.zip 到 localhost:8077                                   | ✅   | HTTP 200，生成 scan record          |
| 2   | 29 keys 全部出现在 overviewData.options                               | ✅   | ELF 14 + PE 8 + Mach-O 7 = 29       |
| 3   | optionOrder 数组顺序正确                                              | ✅   | ELF 14 → PE 8 → Mach-O 7            |
| 4   | 每条 fileDetail 含全部 29 keys（N/A 填充）                            | ✅   | 7 个文件 × 29 keys                  |
| 5   | platform 字段正确（elf/pe/macho）                                     | ✅   | ELF→elf, PE→pe, Mach-O→macho        |
| 6   | scanned 字段精度                                                      | ✅   | Mach-O-only → PE keys scanned=false |
| 7   | 导出 Sheet1 平台列 + 跳过 unscanned                                   | ✅   | 只含 scanned=true 选项              |
| 8   | 导出 Sheet2 动态列 + NO 标红生效                                      | ✅   | 动态列，NO 值红色高亮               |
| 9   | 备案查询 UNION 29 keys                                                | ✅   | 查询返回正确结果                    |
| 10  | 单元测试 88 个测试方法（83 @Test + 5 @ParameterizedTest，105 次执行） | ✅   | 0 failures                          |
| 11  | 增量覆盖率 93.51%                                                     | ✅   | ≥80% 阈值                           |
