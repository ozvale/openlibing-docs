# tasks：upload-ut-action 多仓归因与 ref 口径

## 1. 输入与接线

- [x] `action.yml` 新增 `repository` / `ref` / `path` 三个可选输入（`required: false`），version `1.0.2` → `1.0.3`
- [x] `src/index.js` 只接线：调用 `resolveAttribution`，把 `gitUrl` / `branchName` / `commitId` / `repoName` / `owner` 传给标准 JSON 与 `ObsUploader`
- [x] `report_path` 非空校验提前，缺失即 `result=failed`

## 2. 归因模块

- [x] `src/utils/repository.js`：`repoIdentityOf` / `sameRepoIdentity`（host + 完整 owner/repo）、`ownerRepoFromInput`、`isRepoUrlOf`、OBS 仓名派生
- [x] `src/utils/attribution.js`：`resolveScanRoot` / `findGitRoot`（向上回溯 + 向下 3 层 + 同层按 remote 身份排序）/ `resolveAttribution`（门控、四态、三字段、obsOwner：显式自指平台仓为空，否则取目标仓 owner）
- [x] `src/utils/refKind.js`：`isSafeRef` / `isCommitSha` / `parseRefInventory` / `classifyRef` / `planRefAttribution`（零网络）
- [x] `src/utils/gitRun.js`：`execGit` / `runGit` / `runGitNetwork` / `readRefInventory`
- [x] 删除 `src/utils/branchResolver.js`（586 行分支归因 + `fetch --unshallow` / `ls-remote` 网络依赖），按 v1.0.7 口径改为跳过上报

## 3. OBS 对象键

- [x] `ObsUploader.buildObsKey(repoName, runId, date, owner)`：单仓不追加 owner，多仓在 `runId` 后追加
- [x] `uploadAndNotify` 的 `owner` 元数据接线，JSDoc 同步

## 4. 扫描与跳过

- [x] `skipUploadReason` 在「扫描 → 解析 → 汇总」之后判定；跳过时 `result=success`、不 OBS、不回调，日志给出原因
- [x] `report_path` 相对路径：先按工作目录扫，扫不到且扫描根 ≠ 工作目录时按扫描根重扫
- [x] 两处都空：WARN + 日志列出已尝试的工作目录与扫描根

## 5. 安全与可观测

- [x] `extractCleanGitUrl` / `describeRepoRef` / `scrub` / `logSafe` 统一脱敏（仓库 URL、remote、错误回显）
- [x] `[repo]` / `[commit]` / `[branch]` / `[obs]` 日志行标注归因来源

## 6. 测试

- [x] `test/ref-kind.test.js`：isSafeRef / classifyRef / planRefAttribution / parseRefInventory 全分支
- [x] `test/git-run.test.js`：execGit（含 ENOBUFS）、runGit / runGitNetwork 超时环境、readRefInventory 降级
- [x] `test/attribution.test.js`：单仓零回归、四态、跨主机同名仓、向上回溯、同层排序、清单可信性、跳过分支
- [x] `test/run-main-flow.test.js`：主流程、跳过上报仍扫描、`path` 子目录 + 相对 `report_path`、工作目录同名空目录不挡回退
- [x] 删除 `test/branch-resolver.test.js`（模块已移除）
- [x] 增量行覆盖率 100%（1115/1115）

## 7. 文档

- [x] `README.md`：多仓模式章节、归因规则、OBS 路径规则、约束
- [x] `action.yml`：三个输入的 description
- [x] `dist/index.js` 重建（ncc）
- [x] pre-commit 全 Passed

## 8. 检视与发布

- [x] 本地预检视三轮收敛（末轮零新增实质问题）
- [x] PR #27 检视意见闭环（口径对齐、日志脱敏、findGitRoot、report_path、跳过仍扫描、去重用例）
- [x] 合入 `main`（`a126039`）并打附注 tag `v1.0.3`
- [x] 测试仓 `openlibing-test/security-scan-test` 建 2 条 E2E（10 场景：`e2e-ut-single` U01–U08、`e2e-ut-multi` U09–U10），引用固定为 `@v1.0.3`
- [ ] E2E 执行结果回填 `self-test.md`
