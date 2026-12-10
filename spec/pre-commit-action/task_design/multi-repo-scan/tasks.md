# 实现任务：pre-commit-action 多仓扫描

> 状态：P2 编码完成，已提交并推送 fork 分支 `feat-multi-repo-scan`，端到端自测已通过；待建 PR。覆盖率本机实测 92.1%，100%（C64）待 Linux CI 复验（门禁未关闭）。

## 0. 闸门

- [x] P1 七份材料用户签核（用户指示「继续完成 pre-commit-action 后续开发」）
- [x] 确认版本递增目标（1.1.0 → 1.2.0，次版本号 +1）

## 1. 纯函数模块

- [x] 新增 `src/utils/sanitize.js`，迁出 `sanitizeLogValue`；`index.js` 改为引用，行为不变
- [x] 新增 `src/utils/multi-repo.js`：`normalizePathInput` / `resolveSourceDir` / `isFullGitUrl` / `isValidRepoShortName` / `extractCleanGitUrl` / `extractRepoFullFromGitUrl` / `resolveGitUrl` / `resolveRefFromGit` / `deriveCommitId` / `isMultiRepoMode`
- [x] 新增 `src/utils/branch-resolver.js`：`resolveReportedBranch` / `pickBranch`（纯函数部分可单测）

## 2. 接线 `src/index.js`

- [x] `getInput('repository' | 'ref' | 'path')`（`readScanInputs()`）
- [x] 扫描根：`path` 优先，失败即退出 1；否则沿用 `repo_workspace` → 自动 `.git` → 兜底（`resolveRepoPath()`）
- [x] `multiRepo` 门控（repository 非空，或 remote 跨仓）（`detectMultiRepo()`）
- [x] `buildAutoArgs()` 增加多仓分支：强制 `--all-files`，`extra_args` 仍最优先；单仓 PR 增量保持现状
- [x] 计算并写出 `git-url` / `branch-name` / `commit-id`（异常 fail-open + warning）（`writeAttributionOutputs()`）
- [x] 日志：剥凭证后 `sanitizeLogValue`

## 3. 契约与文档

- [x] `action.yml` 新增 3 输入 / 3 输出，描述与本目录 `<plugin>.yml` 一致
- [x] `README.md` 输入输出表 + 多仓 matrix 示例 + 归属限制说明

## 4. 测试

- [x] `test/multi-repo.test.js`：URL / 短写 / 路径 / ref / commit / 门控矩阵
- [x] `test/branch-resolver.test.js`：`pickBranch` 精确优先、多分支、空输入
- [x] fixture：临时 git 仓覆盖 branch / tag / detached
- [ ] 新增代码行 / 分支覆盖率 100%（C64）
  - 本机（Windows）实测 92.1%（`diff-cover` vs `origin/master`，缺 12 行）；
  - 缺口为 2 条 Linux 专属用例（`.git` 自动定位、`run()` 全流程）覆盖的行为，本机跳过，待 CI Linux 复验。

## 5. 本地验证（P2 出口）

- [x] `npm test` 全过（32 项：30 pass / 2 skipped[Linux 专属] / 0 fail）
- [x] `npm run build` 后 `node --check dist/index.js` 通过
- [x] fixture 仓冒烟：单仓 / 多仓各跑一次，核对三个输出
  - 已在本仓 `openlibing-test/openlibing-cicd-test` 跑端到端自测（workflow `self-test-pre-commit-multi-repo.yml`，run `765ebd325e0e4e80a9528f35b10fa473`，3 个 job 全 PASS）：
    - 单仓 + 仅 `path`：无多仓日志，`--all-files`，`git-url` 取自 remote、`branch-name=test-pre-commit-multi-repo-selftest`（git 推断）、`commit-id=HEAD`
    - 多仓 + 完整 URL + `ref: main`：`多仓模式已启用`，`--all-files`，`branch-name=main`（ref 短路）
    - 多仓 + `owner/name` 短写 + 缺省 ref：`git-url` 用 remote host 拼完整 URL，`branch-name` 走 git 推断
  - 夹具为本仓 `selftest/fixture`（local hook），避免拉取远端 hook 仓带来的不确定性
- [x] `git diff --stat` 确认 `src/` 与 `dist/` 同步

## 6. 交付

- [x] 版本号递增（`action.yml` + `package.json` 一致为 1.2.0）
- [x] `dist` 重建产物过 pre-commit（`git diff --check` 无行尾空白 / EOF 问题）
- [ ] PR：标题含 `pre-commit-action`，正文按仓库模板，关联 Issue
- [ ] docs 归档 PR（本目录 7 份材料）
