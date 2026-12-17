# proposal：统一 CI 仓多仓批量上传 SARIF（ci-repo-multi-repo-attribution）

- FE 需求：openlibing插件支持CI仓配置运行
- 目标仓：`openlibing/upload-sarif-action`（插件开发类型，基线 v1.0.2）
- 关联业务 Issue：https://gitcode.com/openlibing/upload-sarif-action/issues/40
- 变更目录：`spec/openlibing-upload-sarif/task_design/ci-repo-multi-repo-attribution/`
- 需求日期：2026-12-09

## 一、需求背景

平台侧已支持「统一 CI 仓多仓批量扫描」形态：在一个 CI 仓配置一条 workflow，用 `strategy.matrix` 并发扫描多个目标仓（`code-metrics-action` v1.0.7、`security-compilation-options-action` v1.0.4 已按此形态改造）。用户现在要把同样形态用到 SARIF 上传链路上：统一 CI 仓逐仓上传各目标仓的扫描结果。

`upload-sarif-action` 当前把**全部归因字段取自平台上下文**（`ATOMGIT_*` / `GITHUB_*`），而平台上下文恒为「流水线所在仓」。矩阵模式下这意味着：每个目标仓的 SARIF 都被记到 CI 仓名下，违背「上报数据必须归因到被扫仓」的基本要求。

## 二、现状缺口（基于 v1.0.2 代码事实）

| #   | 现状                                                                                                                     | 多仓场景问题                                             |
| --- | ------------------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------- |
| 1   | `src/index.js:1109` 回调 `repoUrl = buildCallbackRepoUrl()`（`ATOMGIT_REPOSITORY_URL` / GitHub `SERVER_URL+REPOSITORY`） | 恒为 CI 仓地址，目标仓信息丢失                           |
| 2   | `src/index.js:457` `resolveBranch()`：PR 取 base ref，其余取 `ATOMGIT_REF_NAME` / `GITHUB_REF_NAME`                      | 恒为 CI 仓分支，按分支归档的扫描结果全部错位             |
| 3   | `src/index.js:477/484` `commitId = GITHUB_SHA / ATOMGIT_SHA`                                                             | 恒为 CI 仓提交，与被扫代码无关                           |
| 4   | `src/index.js:1032-1036` OBS 路径 `{toolPrefix}/{repoBaseName}/{yyyyMMdd.HH}/{runId}/{file}`，`repoBaseName` 取平台仓名  | 多个目标仓的 SARIF 落进 CI 仓目录，互相覆盖/无法按仓追溯 |

既有 `resolveRepoRoot(workspace)`（`src/index.js:822`，基于 `find -maxdepth 3 -name .git` 向下查找）已存在，说明仓库内已有 git 元数据读取能力；新增 `findGitRoot` 同为起点 `.git` + 向下最多 3 层（不向上回溯），加「从扫描根推断归属」的改造成本较低。

## 三、需求定位

- 该能力**面向用户、可选**：新增「统一 CI 仓多仓批量上传」配置方式；**既有单仓上传方式完全保留**，三输入全缺省且扫描根 remote 与平台仓一致（或不可解析、判为单仓）时与 v1.0.2 逐字段一致；remote 指向其他仓时按多仓从扫描根 git 推断。
- **openlibing 社区仓保持单仓模式**，不迁移；**不设置生产统一 CI 仓**；统一 CI 仓形态只在测试仓（GitCode `security-scan-test` / GitHub `openlibing-metrics-test`）做 E2E。
- 交付物 = 3 个可选归因输入 + 双平台示例模板 + README 章节；回调 payload 契约与后端不改。

## 四、验收标准

1. **零回归**：`repository` / `ref` / `path` 三输入全缺省且扫描根 remote 与平台仓一致（或不可解析、判为单仓）时，回调 payload 的 `repoUrl` / `branch` / `commitId` 与 OBS 对象路径与 v1.0.2 逐字段一致（单测 + E2E 各验证一次）；若 remote 指向其他仓，按验收 3 的多仓推断处理。
2. **归因正确**：显式传 `repository` 时，`repoUrl` 为该目标仓真实地址（完整 URL 归一化 / `owner/name` 短写拼 host），OBS 路径中的仓名同步为目标仓。
3. **推断即正确**：多仓标准形态（目标仓 checkout 落工作区根、插件输入全缺省）下，`repoUrl` / `branch` / `commitId` 从扫描根 git 元数据推断，无需显式传参。
4. **`ref` 只接受分支名**：有目标仓工作副本时，本地可见分支名（`refs/heads/*` 或 `refs/remotes/<remote>/*`）原样上报；tag / 未知 ref 不推断所属分支，跳过上报（不上传 OBS、不回调，`result=skipped`）并告警；无工作副本（产物模式）时按声明值上报并告警（tag 与分支名不可区分，由调用方保证）；40 位 commitId 一律跳过。与 `code-metrics-action` v1.0.7 一致。
5. **失败可解释**：`commitId` 取扫描根 HEAD（仅 `target`），其余取平台触发 sha（产物模式下可能是 CI 仓提交）；日志标明来源；`ref` 非分支时明确告警并跳过上报（流水线不失败），归因过程**不发起网络 git 操作**。
6. **输入安全**：非法 `repository` / `path` 在入口 fail-fast；非法 `ref` 拒绝进入 git 参数并告警忽略、回落平台分支继续上报；`repository` 派生出的仓名进入 OBS key 前必须净化，不允许 `../` 等路径段。
7. **测试**：新增单测 + 缺省回归；增量行覆盖率 100%（Action 插件仓门槛）；E2E 用 2 仓矩阵验证逐仓归因与 OBS 路径。
8. **文档**：README 新增「统一 CI 仓多仓模式」章节（含 GitCode 静态 include 与 GitHub `repos.json` 动态两种形态），输入表同步。

## 五、非目标

- 不改回调 payload 字段集、不改后端消费逻辑、不改 OBS 桶结构规范（仅路径中的仓名取值来源变化）。
- 不做「单 job 扫多仓」能力（并发由 workflow matrix 承载）。
- 不改 SARIF 转换 / 归一化 / 指纹 / 片段补齐等既有逻辑。
- 不改 `upload-ut-action`（另立设计，复用本变更的 `repository` / `refName` / `attribution` 模块）。
- 不迁移 openlibing 社区仓到统一 CI 仓模式。
- 不在本次引入 `fetch-depth: 0` 依赖；浅克隆按降级处理并在 README 说明。

## 六、关联

- 姊妹变更（设计口径来源）：`spec/code-metrics-action/task_design/multi-repo-batch-scan/`（三输入契约、双平台矩阵、归因门控）、`spec/code-metrics-action/task_design/ref-branch-attribution/`（tag/commit → 所属分支）、`spec/security-compilation-options-action/task_design/multi-repo-batch-scan/`（产物模式与 `repository` 单输入形态）。
