# tasks：统一 CI 仓多仓批量上传 SARIF（ci-repo-multi-repo-attribution）

> 分支：`feat-multi-repo-attribution`（基于 `upstream/main` 切出）｜实现版本：v1.0.3（tag `v1.0.3` 指向 `894e6af`）｜当前主仓 1.1.0（tag `v1.1.0` 指向 `2aa4da9`，README 多仓模式口径 v1.1.0+）｜模式：Standard
>
> 说明：本文件为计划快照，最终实现与验证证据见同目录 `archive.md` / `self-test.md`。

## 0. 前置

- [ ] 0.1 建业务 Issue（upload-sarif-action，标题含 FE 需求名「openlibing插件支持CI仓配置运行」，打 `ai-assisted`，设负责人）
- [ ] 0.2 接入工作区：建 fork → `repos/upload-sarif-action` → `origin`=fork（唯一可写）、`upstream`=主仓（push=`no_push_allowed`）
- [ ] 0.3 `git fetch upstream` → 基于 `upstream/master` 建 `feat-multi-repo-attribution` → 推 `origin` 并修正 upstream 跟踪
- [ ] 0.4 读取仓内 `README.md` / `AGENTS.md`（如有）与既有测试约定

## 1. 契约（action.yml）

- [ ] 1.1 新增 `repository`（可选，默认空，两种形态说明 + 缺省推断语义）
- [ ] 1.2 新增 `ref`（可选，默认空；有工作副本时只接受本地可见分支名，tag / 未知 ref 跳过上报并告警；无工作副本时按声明值上报并告警；40 位 commitId 一律跳过）
- [ ] 1.3 新增 `path`（可选，默认空，缺省 `workspace`；`'./'` 归一化为未提供）
- [ ] 1.4 `version` 1.0.2 → 1.0.3（多仓归因实现；后续升至 1.1.0，与 `package.json` 同步）

## 2. 代码

- [ ] 2.1 新增 `src/utils/repository.js`：`extractCleanGitUrl` / `isFullGitUrl` / `isValidRepoShortName` / `extractHostFromGitUrl` / `resolveGitUrl` / `resolveObsRepoName`（与 scoa 同口径，差异写注释）
- [x] 2.2 新增 `src/utils/refName.js`：`isSafeRef` / `isLocalBranchName` / `runGit`（参数数组、32MB 上限；只读本地引用，零网络）
- [ ] 2.3 `src/index.js` 接线：读取 3 输入 → `scanRoot` 派生与校验 → `gitRoot` → 多仓判定 → `repoUrl` / `branch` / `commitId` / `obsRepoName` 派生；归因失败 warning 不中断
- [ ] 2.4 OBS 路径仓名改为 `obsRepoName`（结构不变）
- [ ] 2.5 日志：`[repo]` / `[branch]` / `[commit]` 固定前缀 + commitId 来源标注
- [ ] 2.6 `npm run build` 重建 `dist/` + `node -c dist/index.js` 验语法（禁止手改 dist）

## 3. 测试（P3）

- [ ] 3.1 单测 `test/repository.test.js`：两形态 / 残缺 URL 拒绝 / 凭证剥离（多 `@`、scp、query）/ 协议白名单 / host 提取 / 仓名净化
- [x] 3.2 单测 `test/ref-name.test.js`：`isSafeRef` 全分支、`isLocalBranchName` 本地/远程/无 gitRoot/remote 失败、`runGit`
- [ ] 3.3 接线回归 `test/attribution.test.js` / `test/run-attribution.test.js`：三输入缺省且扫描根 remote 与平台仓一致时 payload 与 v1.0.2 逐字段一致；仅 path 显式不触发多仓；remote 与平台仓不同时判多仓并按扫描根 git 推断
- [ ] 3.4 覆盖率：`npm test`（c8）增量行覆盖率 100%（出示实测值）
- [ ] 3.5 `npm test` 全量通过 + `node dist/index.js` 模拟 CI 跑通两形态

## 4. E2E（P3/P4）

- [ ] 4.1 GitCode `security-scan-test`：`sarif-full-scenario.yml`（静态 include / 全量场景 T1–T20，含产物模式与失败语义）→ 逐 job 核对回调 `repoUrl` / `branch` / `commitId` 与 OBS `{repoName}` 段
- [ ] 4.2 GitHub `openlibing-metrics-test`：`repos.json` + setup + `fromJSON` 动态矩阵同口径核对
- [ ] 4.3 单仓回归：既有单仓工作流跑一次，payload 与 v1.0.2 一致

## 5. 发布与归档（P5）

- [ ] 5.1 PR（5 步闸门证据 + `Refs #<issue>` + `ai-assisted`）
- [ ] 5.2 版本发布：`v1.0.3` tag 已发布（指向 `894e6af`）；当前主仓已升至 1.1.0（tag `v1.1.0` 指向 `2aa4da9`，多仓模式 README 口径 v1.1.0+）；docs 仓版本引用同步
- [ ] 5.3 交付归档：`archive.md` + `self-test.md` 回填 + `ai_memory.md` 经验沉淀（docs PR）

## 6. 风险检查点

- [ ] 6.1 确认单仓 PR 事件（detached 合并提交）`branch` 仍为平台目标分支（不被误判多仓）
- [ ] 6.2 确认产物模式无 git 时 `commitId` 回落链与日志来源标注正确
- [ ] 6.3 确认 OBS 仓名净化对 `../`、超长、非法字符均回落平台值
