> **v2 修正（2026-12-09，同一需求、不升版本）**：tag / commitId 只扫描不上报，`ref` 仅接受分支名。
> §1–§5 记录的是 v1「推断所属分支」的实现（`branchResolver.ts` 已删除，仅作历史留存）；
> **当前有效实现在 §7**，设计与验证据此为准。

# tasks：ref 为 tag / commitId 时归因到所属分支

> 目标仓 `repos/code-metrics-action`，分支 `feat-multi-repo-scan`（PR #61 追加提交，v1.0.7 不升版本）。
> 门禁：P1 评审签核 → 编码 → 单测/覆盖率 100% → pre-commit → 本地预检视（多轮收敛）→ E2E → 追加 commit 推 fork。

## 0. 准备

- [x] 0.1 工作分支 `feat-multi-repo-scan` 与 `origin` 同步；`upstream/master` 为 PR base（0e68ebf3）
- [x] 0.2 读 `src/main.ts:240-320`、`src/utils/multiRepo.ts:157-217`、`test/multiRepo.test.ts` 现状，确认接线点无漂移
- [x] 0.3 复核 README `:134` / `:266` / `:285` 三处文案位置

## 1. 新增解析模块 `src/utils/branchResolver.ts`

- [x] 1.1 纯函数：`isSafeRef` / `parseContainingRefs(stdout, remote?, remotes?)` / `stripRemotePrefix(ref, remotes)` / `pickBranch(candidates, tips, defaultBranch|null)`
- [x] 1.2 I/O：`execGit`（`execFileSync('git', args)` 参数数组、`maxBuffer` 32MB、ENOBUFS 先告警再抛错）、`runGit` / `runGitNetwork`（60s 超时、`GIT_TERMINAL_PROMPT=0`、`GCM_INTERACTIVE=never`）
- [x] 1.3 远程名变量化：`selectRemote`（upstream → origin → 唯一 → 第一个）+ `resolveBranchTip(gitCwd, branch, run, remote)`
- [x] 1.4 `resolveDefaultBranch(gitCwd, run, netRun, remote)`：`<remote>/HEAD` → `ls-remote --symref` → 本地 master/main → `ls-remote --heads`（docstring 顺序与实现一致）
- [x] 1.5 `deepenHistory(gitCwd, netRun, remote)`：`fetch --unshallow --no-tags --no-write-fetch-head <remote> '+refs/heads/*:refs/remotes/<remote>/*'`，返回 `{ok, error?}`
- [x] 1.6 `resolveBranchForRef(gitCwd, ref, run?, netRun?, defaultBranch?)`：`getDefaultBranch` 惰性记忆化（分支形态零网络）、`failOrFallback`、浅克隆补历史 + `degraded` 标志
- [x] 1.7 `resolveReportedBranch(gitCwd|null, ref)`、`resolveReportedBranchWithMeta`、`logBranchResolution`（degraded 走 warning）
- [x] 1.8 安全校验：`isSafeRef` 按 `git check-ref-format` 口径（不以 `-`/`/` 开头、不以 `/`/`.` 结尾、不含 `//` / 单 `@` / `.` 开头段 / `.lock` 结尾）；非法值不进 argv
- [x] 1.9 所有 git 调用失败不抛出（try/catch → 降级），扫描主流程不中断
- [x] 1.10 模块导出（CommonJS，与本仓风格一致）

## 2. main.ts 接线

- [x] 2.1 `if (refInput)`：非法 → `sanitize(refInput)` 并告警跳过；合法 → `resolveReportedBranchWithMeta`，结果为空时上报 `sanitize(refInput)`（不再二次探测默认分支）
- [x] 2.2 推断链分支：`branchName === tagName || branchName === shortSha` 时解析；`ciBranch` 兜底值不解析
- [x] 2.3 `gitRoot` 为空时跳过解析（沿用上游告警），不改 `branchName`
- [x] 2.4 `commitId` / `pipelineRunId` / `runNumber` / `pipelineName` / `gitUrl` 赋值顺序未受影响；新增同源自检（解析提交 ≠ 扫描根 HEAD → warning，`commitId` 以扫描根为准）

## 3. 单测

- [x] 3.1 `test/branchResolver.test.ts`：纯函数全分支 + 8 条 source 路径 + 浅克隆（补历史成功/失败/重查失败）+ 默认分支惰性求值（netRun 零调用）+ 非 origin 远程（upstream / 无远程 / 多远程）+ ENOBUFS 告警 + git 抛错
- [x] 3.2 `test/sanitize.test.ts`：URL 内嵌凭证剥离（https / 含 `%40` 密码 / `git@` 保留）
- [x] 3.3 接线用例：显式 ref=tag / ref=sha / ref=branch / 无 ref + tag 检出 / PR 事件不解析
- [x] 3.4 `npx jest`：15 suites / **195 tests 全通过**（HEAD `fc91d54`）
- [x] 3.5 `npx tsc --noEmit` 无输出

## 4. 文档

- [x] 4.1 README「平台约束」整段替换为「分支归因」：机制、浅克隆 refspec 理由、默认分支四级探测链、开销与约束（degraded 提示、非法 ref 判据）、归因自检
- [x] 4.2 README `ref` 输入描述与输入参数表同步
- [x] 4.3 模板（`code-metrics-action-workflow.yml` / supplement）无「tag/commit 会不建记录」表述

## 5. 质量闸门与交付

- [x] 5.1 `npm run package` 重建 `dist/`（2,424,570 bytes，src 与 dist 一致）
- [x] 5.2 增量覆盖率实测：`branchResolver.ts` 268/268、`multiRepo.ts` 78/78、`sanitize.ts` 5/5 → **351/351 = 100%（PASS）**
- [x] 5.3 `pre-commit run --files <变更文件>` 全 Passed（各轮 commit 前执行，含 gitleaks / detect-private-key）
- [x] 5.4 本地预检视：R1（0/4/10）→ R2（0/2/4 + 0/1/4）→ … → **R13 纯复检 0/0/0 收敛**
- [x] 5.5 E2E GitCode（2026-12-08 run 3）：`multi-repo-metrics-scan.yml` 新增 `ref: v1.0.6`（tag）与 `ref: 47730efd5742287fdc25d9d3b0a1839cb6951f07`（commitId）两条矩阵项 → 4 个 scan job + 聚合 job 全绿；`ref=v1.0.6` 解析为 `master`（候选 master, release_security_202611）、recordId `2130133658497208322`；40 位 sha 解析为 `master`、recordId `2130133697177079810`
- [ ] 5.6 E2E GitHub：`openlibing-test/openlibing-metrics-test` 同类两条（**未执行**：需在 GitHub Actions 侧人工触发，已记入 archive.md 遗留项）
- [x] 5.7 回归：分支形态（ref=master）与 PR 事件 `branchName` 与 v1.0.7 现状一致
- [x] 5.8 commit（单轮一提交，含 trailer）→ 推 `origin feat-multi-repo-scan` → 刷新 PR #61 描述「验证现状」段（PR #61 已合入 `ad805b8`）
- [x] 5.9 远端描述一致性判定（Issue #89 / PR #61）并在交付总结中报告

## 6. Phase 5 交付归档（2026-12-08）

- [x] 6.1 自进化候选池记录（4 条经验，见 archive.md §5）
- [x] 6.2 spec 漂移检测：design.md 回填最终 API / 校验口径 / 覆盖率与 E2E 证据；tasks.md 回填最终结果
- [x] 6.3 新增 `self-test.md`（需求开发自验证，执行留证后版本）与 `archive.md`（交付归档）
- [ ] 6.4 增量 docs PR：分支 `spec-code-metrics-action-ref-branch-attribution-archive` → 待用户确认参数后创建

## 7. v2 修正：ref 只支持分支名（2026-12-09）

- [x] 7.1 删除 v1 推断模块：`src/utils/branchResolver.ts` + `test/branchResolver.test.ts`（推断存在归属歧义且需网络补历史）
- [x] 7.2 新增 `src/utils/refKind.ts`：`isSafeRef` / `isCommitSha` / `stripRemotePrefix` / `needsInventory` / `parseRefInventory` / `classifyRef` / `buildUnsupportedRefMessage` / `planRefAttribution`（纯函数，零 git I/O）
- [x] 7.3 `src/main.ts`：`readRefInventory`（`for-each-ref` 读 branches/tags/remotes，失败返回 null）+ `planRefAttribution`；tag/commit/unknown/illegal 置 `skipUploadReason` 并打 warning（文案补主语「检出引用 … 指向 tag / 为 commitId」）
- [x] 7.4 `src/scanner.ts`：OBS 上传与 report 调用前加 `!options.skipUpload` 门禁；摘要在分支单元格标「（未上报）」、明细行输出「本次未上报：<原因>」，跳过时不输出 recordId
- [x] 7.5 README「分支归因」章节与 `action.yml` 的 `ref` 描述改为「只支持分支名」，写明 tag/commitId 的跳过上报行为与替代做法
- [x] 7.6 单测：15 suites / **148 tests 全绿**（`npx jest`）；`npx tsc --noEmit` 0 错误
- [x] 7.7 增量覆盖率：`incremental_coverage.py --base upstream/master --ignore-absent` → **127/127 = 100%（PASS）**
- [x] 7.8 本地预检视：2 轮（0 阻塞 / 1 重要 / 6 建议 → 修复后纯复检 0 新增），意见已全部修复
- [x] 7.9 `dist/` 重建；`pre-commit` 全部 Passed（含 gitleaks）
- [x] 7.10 E2E（GitCode，run `4455a0c1`）：`master` 上报 recordId `2130589654411661313`；tag / commitId 两条目打印 warning（「检出引用 …」，矩阵只把 ref 传给 checkout、插件 ref 留空）+ 「本次未上报」、无 recordId；显式 `ref` 的「ref=<值> …」文案由单测覆盖；扫描结果均正常输出
- [x] 7.11 交付：PR https://gitcode.com/openlibing/code-metrics-action/merge_requests/62（commit `ac425a3` → `d62b8c2` → `6a2fda6` → `eed17b6`，不升版本号）
