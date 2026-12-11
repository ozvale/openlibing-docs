# archive — 优化黄蓝协同安全问题（pr-sync-action）

## 1. 交付概览

| 项         | 内容                                                                               |
| ---------- | ---------------------------------------------------------------------------------- |
| FE 需求    | 优化黄蓝协同安全问题                                                               |
| 目标仓     | `openlibing/pr-sync-action`（GitCode Action 插件仓）                               |
| 流程模式   | Light                                                                              |
| 业务 Issue | https://gitcode.com/openlibing/pr-sync-action/issues/44                            |
| 业务 PR    | https://gitcode.com/openlibing/pr-sync-action/merge_requests/28                    |
| 合入状态   | 已合入 master（2026-12-11 14:57，merge commit `c3e2b60`，合入账号 `openLiBingCI`） |
| 分支       | `fix-cross-region-cancel-msgid`（`0785a0f` 主体 + `9d2344b` prettier 排版修复）    |
| 变更规模   | 15 个文件，+1093 / −64（不含后续格式修复）                                         |

## 2. 需求与实现对齐

需求来自两处线上缺陷：

1. 插件不认 `cancel` 终态 → merge 事件的 job 空转到 3600s 超时，按 TIMEOUT 落 SC-FAIL；
2. 插件轮询不带 `msgId` → 同 PR 并发触发时按 PR 取最新任务，串读他人结果。

实现按 P1 评审材料（本目录 `proposal.md` / `design.md` / `design-review.html` / `tasks.md`）落地，状态口径定为：

| 场景                                            | 结果页 | PR 标签 | 步骤                            |
| ----------------------------------------------- | ------ | ------- | ------------------------------- |
| merge 事件（三重门控全满足）                    | 成功   | SC-SUCC | 成功                            |
| 其余 cancel（非 merge / 不可归因 / 明确 ABORT） | 已取消 | SC-FAIL | 失败（`ignore_failure` 可放行） |
| 存量五态                                        | 不变   | 不变    | 不变                            |

## 3. 验证证据

| 项           | 结果                                                                                                              |
| ------------ | ----------------------------------------------------------------------------------------------------------------- |
| 单测         | `npx jest --ci` → 133 passed / 9 suites                                                                           |
| 增量行覆盖率 | 100%（改动可插桩行全覆盖；注释/类型行不计）                                                                       |
| 构建         | `tsc` + `ncc` + `node -c dist/index.js` 通过；独立重建产物与提交的 `dist/index.js` SHA256 一致                    |
| 门控变异     | 逐个删除事件 / 归因 / 非 ABORT 三条门控，分别 5 / 3 / 2 个用例转红                                                |
| mock 冒烟    | `force=cancel` → cancel + 空 pipelineStatus；`force=abort` → cancel + ABORT；msgId 精查与 PR 维度别名命中同一记录 |
| 回归         | 存量五态（SUCCESS / FAILURE / TIMEOUT / NO_RECORD / SKIPPED）文案、标签、退出码不变                               |
| pre-commit   | CI 锁定 prettier 3.9.5；按该版本复验 10 个钩子全部 Passed（首轮因本地用 3.10.2 误判通过，见 §5）                  |

## 4. 本地预检视轮次记录（收敛判据：末轮新增 = 0）

| 轮次 | 新增意见（阻塞/重要/建议） | 处置                               |
| ---- | -------------------------- | ---------------------------------- |
| R1   | 20（0 / 5 / 15）           | 修 19；1 条 fixture 重构建议记后续 |
| R2   | 9（0 / 2 / 7）             | 全修                               |
| R3   | 6（0 / 0 / 6）             | 全修                               |
| R4   | 7（0 / 1 / 6）             | 全修（含串讲材料重写）             |
| R5   | 4（0 / 1 / 3）             | 纯文档残留，全修                   |
| R6   | 0                          | 定向复核 8 处，零修复 → 收敛       |

## 5. 设计偏差与修正记录（与首版评审材料的差异）

1. **归一判据被证伪后重写（R1 核心产出）**：首版用「`cancel` 且 `pipelineStatus !== "ABORT"` → 归一 SUCCESS」。经查后端 `computeCompositeStatus`（`CrossRegionServiceImpl` L2560-2571）在 build 侧或 MR 侧任一映射为 CANCEL 时都返回 `cancel`，而 `resolvePipelineStatus` 只在 `mr_status` 与最终状态一致时才回传该字段——**build 侧中止时该字段同样为空，与 merge 记录同形**，原判据会把手动中止判成成功（fail-open）。改为三重门控：① 触发事件为 merge；② 终态记录可归属本次运行（`triggerMsgId` 非空且未降级）；③ 非明确 ABORT。
2. **归一后清空 `failReason`**：首版保留原值，与「成功时为空」的输出契约冲突；现归一为 SUCCESS 时置空，原值只写进 info 日志。
3. **msgId 未命中先降级**：首版带 msgId 查不到会直接判 `NO_RECORD`（终态且成功），会把异常静默吞掉；现改为本次运行内降级一次并固定按 PR 维度查询，告警一次。
4. **终态标签只写一次**：避免 cancel 先落 SC-FAIL 再被归一后的 SC-SUCC 覆盖。
5. **文档口径统一**：CANCEL 的表述从「仅手动中止」放宽为「未产生同步结论（含流水线被中止与无法归因的 merge 记录）」。

> 上述偏差均已回填到本目录 `proposal.md` / `design.md` / `design-review.html` / `tasks.md`，与最终实现一致。

## 6. 交付后须知

1. **CI 与本地工具版本必须对齐**：仓库 `pre-commit.yml` 固定 `prettier@3.9.5`，本地用 `npx prettier`（最新版）会误判格式通过，实际 CI 会重排 Markdown 表格并失败。已用 `9d2344b` 修复。
2. **`send-fail-email-action` 引用仍在**：`action.yml` / README 提到该插件，但用户确认该插件不存在（历史误提交）。删除属「移除行为」，需单独授权后另起变更。
3. **版本号未升级**：`action.yml` / `package.json` 仍为 `1.0.2`。若需发布，按 Phase 4.5 走：升 `1.0.3` → 打 annotated tag → 同步 GitCode `openlibing/docs` 仓引用。
4. **新增输出取值**：`PR_SYNC_STATUS` 新增 `CANCEL`（失败类）；纯轮询或触发未返回 msgId 时 merge 记录不再归一，仍输出 `CANCEL`。
