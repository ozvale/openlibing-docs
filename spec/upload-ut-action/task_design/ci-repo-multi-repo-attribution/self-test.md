# self-test：upload-ut-action v1.0.3 多仓归因与 ref 口径

- 被测版本：`openlibing/upload-ut-action@v1.0.3`（附注 tag，指向 `a126039`）
- 测试仓：`openlibing-test/security-scan-test`（流水线所在仓，runner 可读自身）
- 用例形态：`e2e-ut-single`（U01–U08，8 job）、`e2e-ut-multi`（U09–U10，2 job）

## 1. 本地验证证据（已执行）

| 项           | 结论                                           | 证据                      |
| ------------ | ---------------------------------------------- | ------------------------- |
| 单元测试     | 163 tests / 163 pass / 0 fail                  | `node --test`             |
| 增量行覆盖率 | 1115/1115 = **100%**（Action 插件仓门槛 100%） | `incremental_coverage.py` |
| pre-commit   | 全部 Passed                                    | `pre_commit run --files`  |
| 产物一致性   | `dist/index.js` 由 src 重建（ncc）             | `npm run build`           |
| 本地预检视   | 三轮收敛，末轮零新增实质问题                   | 7 子代理 × 16 维度        |

## 2. E2E 场景与判定点

| ID  | 场景                               | 输入                                                          | 预期 result | 预期 OBS key                                                                                    | 判定点                                                                                                             |
| --- | ---------------------------------- | ------------------------------------------------------------- | ----------- | ----------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| U01 | 单仓零回归                         | 无三输入                                                      | success     | `ut-coverage-action/security-scan-test/<date>.<HH>/<runId>/ut-coverage.json`（无 owner）        | `模式=单仓`、`[commit] 来源=platform`                                                                              |
| U02 | 单仓显式自指                       | `repository=<本仓 URL>`                                       | success     | 同 U01（不追加 owner）                                                                          | 扫描根身份 `platform`；commitId 仍为平台 sha                                                                       |
| U03 | `path` 子目录 + 相对 `report_path` | `path=sub`、`report_path=coverage/lcov.info`                  | success     | 单仓键                                                                                          | 日志出现「改按扫描根解析」                                                                                         |
| U04 | `ref`=tag                          | checkout 目标仓，`ref=v1.0.2`                                 | success     | 不产生                                                                                          | 「跳过上报：…指向 tag」且「扫描已完成（lineCoverage=…）」                                                          |
| U05 | `ref`=40 位 sha                    | `ref=<sha>`                                                   | success     | 不产生                                                                                          | 「为 commitId…跳过上报」                                                                                           |
| U06 | `ref` 非法                         | `ref=a..b`                                                    | success     | 不产生                                                                                          | 「不是合法的 git 分支名…跳过上报」                                                                                 |
| U07 | 产物模式 + 分支 ref                | `repository=z_awei/test04`、`ref=main`                        | success     | `.../test04/.../z_awei/ut-coverage.json`                                                        | 「未能本地校验 ref=main（扫描根不是目标仓工作副本），按分支名 best-effort 上报」                                   |
| U08 | 日志脱敏                           | `repository=https://oauth2:FAKE@…`                            | success     | 同 U07                                                                                          | 日志**不含** `FAKE`，`[repo]` 打印已脱敏 URL                                                                       |
| U09 | 多仓源码（不同仓名）               | `security-scan-test` + `z_awei/test04`                        | success ×2  | 显式自指的 `security-scan-test` 键同单仓、不带 owner 段；`z_awei/test04` 键带 owner 段 `z_awei` | 自指 job：`模式=单仓`、`[commit] 来源=platform`；`z_awei/test04`：`模式=多仓`、`commitId=目标仓 HEAD（scan-root）` |
| U10 | 同名仓隔离（核心）                 | `openlibing/upload-ut-action` + `cuishiying/upload-ut-action` | success ×2  | 仓名段同为 `upload-ut-action`，owner 段分别为 `openlibing` / `cuishiying`                       | 两键**不相同**；相同即判失败                                                                                       |

## 3. 执行记录（跑完后回填）

| ID  | run 链接 | result | OBS key（从日志抄） | 判定 | 备注 |
| --- | -------- | ------ | ------------------- | ---- | ---- |
| U01 |          |        |                     |      |      |
| U02 |          |        |                     |      |      |
| U03 |          |        |                     |      |      |
| U04 |          |        |                     |      |      |
| U05 |          |        |                     |      |      |
| U06 |          |        |                     |      |      |
| U07 |          |        |                     |      |      |
| U08 |          |        |                     |      |      |
| U09 |          |        |                     |      |      |
| U10 |          |        |                     |      |      |

## 4. 已知差异与注意事项

1. 跳过上报时本插件输出 `result=success`，`upload-sarif-action` 输出 `result=skipped`（待对齐）；
2. tag 场景若浅克隆未取到 `refs/tags/*`，tag 会被判 `unknown` 并跳过——结果同为跳过，但日志原因不同（`在本地未找到对应分支` / `指向 tag`），记录时注明实际原因；
3. 矩阵目标必须是公开仓或流水线自身仓（`action-bot` 无私有仓读权限）；
4. `path` 场景要求报告位于扫描根下、工作目录下无同名有效报告，才能验证回退分支。

## 5. 结论

本地验证全部通过（单测 / 覆盖率 / pre-commit / 产物一致性 / 预检视），E2E 结果待第 3 节回填后补最终结论。
