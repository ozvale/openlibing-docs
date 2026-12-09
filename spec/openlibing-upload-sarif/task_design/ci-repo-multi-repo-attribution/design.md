# design：统一 CI 仓多仓批量上传 SARIF（ci-repo-multi-repo-attribution）

> 基线：`openlibing/upload-sarif-action` master @ v1.0.2｜目标版本：v1.0.3｜测试基线：node --test + c8
> 口径来源：`spec/code-metrics-action/task_design/multi-repo-batch-scan/`（三输入契约 / 多仓判定）、`spec/code-metrics-action/task_design/ref-branch-attribution/`（tag/commit → 分支）、`spec/security-compilation-options-action/task_design/multi-repo-batch-scan/`（`repository` 单输入与产物模式）

## 1. 方案设计

### 1.1 需求定位

- 可选能力：新增「统一 CI 仓多仓批量上传」配置方式，单仓方式完全保留；三输入全缺省与 v1.0.2 逐字段一致。
- 社区仓不迁移、不设生产统一 CI 仓；统一 CI 仓形态只在测试仓 E2E。
- 插件只关心「这次上报属于哪个仓、哪个分支、哪个提交」，并发调度与平台差异全部留在 workflow 模板层。

### 1.2 总体方案

- **插件侧**：新增 3 个可选输入 `repository` / `ref` / `path`（命名对齐 `actions/checkout` 参数），**推断优先、显式覆盖**：
  - `repository` 非空 → 覆盖回调 `repoUrl` 与 OBS 路径中的仓名；
  - `ref` 非空 → 覆盖回调 `branch`（tag / commitId 先解析为所属分支）；
  - `path` 非空 → 覆盖扫描根（用于 git 推断、SARIF uri 归一化根、`source_path` 兜底根）；
  - 三者全缺省 → 保持 v1.0.2 行为（平台上下文）。
- **多仓判定门控**（决定「是否启用扫描根 git 推断」，避免单仓行为漂移）：
  `repository` 显式提供 **或** 扫描根 `git remote get-url origin` 可解析为完整 URL 且 ≠ 流水线所在仓（平台 `*_REPOSITORY`）。
  仅 `path` 显式**不算**多仓信号（单仓 monorepo 传 path 时仍走平台值）。
- **用户统一 CI 仓侧**：GitCode = workflow 静态 `matrix.include` 人工维护；GitHub = `scan-config/repos.json` + setup job + `fromJSON` 动态矩阵；每仓一个 job，`fail-fast: false`。两种形态均支持「源码模式」（checkout 目标仓后现场扫描）与「产物模式」（下载已构建的 SARIF）。

### 1.3 关键决策

| 决策                   | 结论                                                                                  | 理由                                                     |
| ---------------------- | ------------------------------------------------------------------------------------- | -------------------------------------------------------- |
| 输入命名               | `repository` / `ref` / `path`，与 checkout 同名                                       | 与 cm/scoa 一致，矩阵字段可直传；用户已有心智模型        |
| 缺省语义               | 全部缺省 = v1.0.2 行为                                                                | 单仓存量工作流零改动；插件仓兼容性硬要求（C44）          |
| git 推断是否无条件启用 | 否，多仓判定门控                                                                      | 单仓 PR 事件（合并提交、detached）不能被误改成短 sha     |
| `commitId` 取值        | 多仓模式：扫描根 `git rev-parse HEAD` → `ref` 为 40 位 sha → 平台 sha；单仓：平台 sha | 产物模式可能无 checkout，必须有回落链；单仓零回归        |
| OBS 仓名               | `repository` 派生（完整 URL 取末段、短写取 name）→ 否则平台仓名                       | 否则多仓产物在 OBS 混在 CI 仓目录，无法按仓追溯          |
| 分支归因               | tag / sha → `for-each-ref --contains` 找所属分支，级联选取；失败回落平台分支 + 告警   | 平台按分支归档；与 cm ref-branch-attribution 同款规则    |
| 归因失败语义           | fail-open：warning + 回落，不中断上传                                                 | 上传是主流程，归因是附加信息；与现行为一致               |
| 实现结构               | 归因派生抽为纯函数模块（`repository.js` / `branchResolver.js`），`index.js` 只做接线  | 覆盖率门禁（插件仓 100%）需要可单测边界                  |
| 版本                   | 1.0.2 → 1.0.3                                                                         | 新增可选输入、向后兼容；按用户 2026-12-09 口径递增补丁号 |

## 2. 实现逻辑设计

### 2.1 现状与缺口（v1.0.2 代码事实）

| #   | 现状                                                     | 位置                                               | 多仓问题                               |
| --- | -------------------------------------------------------- | -------------------------------------------------- | -------------------------------------- |
| 1   | `repoUrl` 取平台仓                                       | `src/index.js:431-506`（`buildCallbackRepoUrl`）   | 恒为 CI 仓                             |
| 2   | `branch` 取平台 ref                                      | `src/index.js:457-468`（`resolveBranch`）          | 恒为 CI 仓分支                         |
| 3   | `commitId` 取平台 sha                                    | `src/index.js:474-484`                             | 恒为 CI 仓提交                         |
| 4   | OBS 路径仓名取平台仓                                     | `src/index.js:1032-1036`（`resolveRepoBaseName`）  | 多仓产物互相混淆                       |
| 5   | 扫描根 = workspace（`WORKSPACE`/`GITHUB_WORKSPACE`/cwd） | `src/index.js:488-491`、`822`（`resolveRepoRoot`） | 目标仓 checkout 到子目录时归一化根错位 |

已具备的基础：`findGitDir` / `resolveRepoRoot` 可向上找到 `.git`，新增 git 推断只复用该能力，不引入新依赖。

### 2.2 输入契约与派生规则（action.yml v1.0.2 → v1.0.3）

新增 3 个可选输入，**默认一律留空**（GitCode runner 会把 `default` 注入 `INPUT_*`，非空 default 会以字面量短路插件内推断，见 cm design 附录 A）：

| 输入         | 类型   | 默认 | 语义                                                                                                                                                                                                                                                   |
| ------------ | ------ | ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `repository` | string | 空   | 目标仓标识：完整 `.git` URL（GitCode 形态）或 `owner/name` 短写（GitHub 形态）。非空时作为回调 `repoUrl` 与 OBS 仓名来源；完整 URL 剥内嵌凭证与尾部斜杠；短写按扫描根 remote host 拼完整 URL（推断不出按平台上下文兜底）。非上述两形态即入口 fail-fast |
| `ref`        | string | 空   | 目标仓引用：分支 / tag / commitId 三形态。非空时作为 `branch` 归因输入：分支名直接上报；tag / commitId 解析为所属分支后上报（规则见 §2.4）。须为合法 git 引用名，非法值不进入 git 参数                                                                 |
| `path`       | string | 空   | 扫描根目录（相对 workspace）。缺省 `workspace`（现行为）；`'./'` 与 `'.'` 归一化为未提供。目录不存在、或 realpath 后越出工作区即报错                                                                                                                   |

派生规则（`src/index.js` 接线，**推断优先、输入仅覆盖**）：

```text
workspaceRoot = WORKSPACE || GITHUB_WORKSPACE || cwd              # 现行为
scanRoot      = path 归一化后非空 ? resolve(workspaceRoot, path)（校验存在 + 在工作区内）
                                  : workspaceRoot
gitRoot       = findGitDir(scanRoot) ? dirname(...) : ''
multiRepo     = repository 非空
                || (gitRoot 且 remoteUrl 可解析为完整 URL 且 ≠ 平台仓标识)
gitRootIsTarget = gitRoot 且（repository 显式时 remote 与目标仓一致；未显式时 = multiRepo）
                # 产物模式下 CI 仓自身被 checkout 时，工作区 .git 属于 CI 仓，
                # 其 HEAD / 本地分支不能用来做目标仓归因（2026-12-09 测试仓形态暴露）

inferredTargetUrl = multiRepo 且 gitRootIsTarget 且 remote 可解析 ? remote 归一化 : ''
repoUrl   = repository ? resolveGitUrl(repository, remoteUrl||平台值, IS_GITHUB)
                       : inferredTargetUrl || buildCallbackRepoUrl()   # 单仓仍为现行为
branch    = ref ? (gitRootIsTarget ? resolveBranchForRef(gitRoot, ref)   # 分支/tag/sha → 分支
                                  : ref)                                 # 无目标仓副本：按声明值上报
                : (multiRepo 且 gitRootIsTarget) ? 推断链（分支名 → tag → sha → 解析所属分支 → 平台分支）
                                                 : resolveBranch()       # 现行为
commitId  = multiRepo ? (gitRootIsTarget ? git rev-parse HEAD @ gitRoot : '')
                         || (ref 为 40 位 sha ? ref : '')
                         || 平台 sha                                      # 逐级回落 + 日志标来源
                       : 平台 sha                                         # 现行为
obsRepoName = repository ? 从 repository 解析 owner/repo 末段（净化后）
                         : inferredTargetUrl ? 从 inferredTargetUrl 解析末段（净化后）
                                             : resolveRepoBaseName()     # 现行为
```

约束：

- 所有 git 调用失败不抛出：`try/catch` → 告警 → 回落，保证上传主流程不因归因失败中断。
- `repository` 形态入口校验：完整 URL（scheme 白名单 http(s)/ssh/git/git+ssh/ssh+git/git+https + host + ≥2 段路径，且不含 `?`/`#`）或恰好 `owner/name` 两段（拒绝 `.`/`..`/空段/`./x`）；残缺值 fail-fast。
- `path` 工作区边界：`realpath` 消解符号链接后必须位于 `workspaceRoot` 内（拒绝 `/`、`../..`），防把工作区外文件纳入 uri 归一化/片段补齐。
- `repository` 派生出的仓名进入 OBS key 前必须净化：只允许 `[A-Za-z0-9._-]`，拒绝 `/`、`..`，超长截断，非法回落平台仓名并告警（OBS key 注入防护）。

### 2.3 OBS 路径与仓名

- 路径结构不变：`{toolPrefix}/{repoName}/{yyyyMMdd.HH}/{runId|manual}/{fileName}`。
- 仅 `repoName` 的**取值来源**扩展（`repository` 显式时取目标仓），桶结构、工具前缀、时间片、runId 规则均不动。
- 后端按回调 `obsUrl` 消费，不解析路径；仓名变化不影响既有消费方（E2E 核验平台侧展示）。

### 2.4 分支归因（`ref` 为 tag / commitId 时）

```text
resolveBranchForRef(gitRoot, ref):
  1. git rev-parse --verify --quiet <ref>^{commit}
  2. 分支形态（refs/heads|refs/remotes 命中）→ 直接返回分支名（零网络）
  3. git for-each-ref --contains <commit> --format='%(refname) %(objectname)' refs/remotes/ refs/heads/
  4. 候选为空且浅克隆 → 一次 fetch --unshallow --no-tags --no-write-fetch-head 后重查
  5. 选取：分支顶端命中 → 默认分支 → 字典序首个（日志列全部候选）
  6. 失败：回落默认分支（<remote>/HEAD → ls-remote --symref → 本地 master/main → ls-remote --heads）
     → 仍失败则保留原值 + 告警
```

- 只允许本地 git 对象与 git 自身网络操作（补历史 / 探测默认分支），不调用平台 REST。
- 远程名不写死：当前分支 upstream 远程 → `origin` → 唯一远程 → 第一个远程。
- 网络调用 60s 超时、禁交互（`GIT_TERMINAL_PROMPT=0`、`GCM_INTERACTIVE=never`）。

### 2.5 日志与可观测性

| 场景          | 级别    | 文案锚点                                                                   |
| ------------- | ------- | -------------------------------------------------------------------------- |
| 多仓模式输入  | info    | `[repo] repository=… ref=… path=…`（凭证脱敏后）                           |
| 归因结果      | info    | `[branch] ref=v1.0.2 已解析为 master（依据：默认分支包含该提交；候选：…）` |
| 回落          | warning | `[branch] ref=… 未能解析到所属分支，已回落平台分支 <ciBranch>`             |
| commitId 来源 | info    | `[commit] commitId=<sha>（来源：扫描根 HEAD / ref / 平台）`                |
| 仓名净化      | warning | `[obs] repository 派生仓名非法，已回落平台仓名`                            |
| 单仓模式      | debug   | `单仓模式：沿用平台上下文归因`                                             |

## 3. 类设计

| 单元                                                                                                                                                                                                                           | 文件                                          | 职责                                                                                     | 可测性                     |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------- | ---------------------------------------------------------------------------------------- | -------------------------- |
| `extractCleanGitUrl` / `isFullGitUrl` / `isValidRepoShortName` / `extractHostFromGitUrl` / `isRepoUrlOf` / `resolveGitUrl`                                                                                                     | `src/utils/repository.js`（新增）             | 与 scoa 同款的形态校验、URL 归一化、短写拼 host、remote 与平台仓比较                     | 字符串输入即可覆盖         |
| `sanitizeRepoName` / `repoNameFromInput` / `resolveObsRepoName`                                                                                                                                                                | `src/utils/repository.js`                     | 从 URL 解析 owner/repo 末段并净化；非法回落平台仓名（OBS key 注入防护）                  | 纯函数                     |
| `isSafeRef` / `isSafeRemoteName` / `parseContainingRefs` / `pickBranch` / `selectRemote` / `resolveDefaultBranch` / `isShallowRepository` / `deepenHistory` / `matchBranchRef` / `resolveBranchForRef` / `logBranchResolution` | `src/utils/branchResolver.js`（新增，瘦身版） | ref 白名单、候选分支解析、级联选取、默认分支四级探测、浅克隆补历史、分级日志             | 注入 runner                |
| `execGit` / `runGit` / `runGitNetwork`                                                                                                                                                                                         | `src/utils/branchResolver.js`                 | 参数数组调用、32MB 上限、60s 超时、禁交互                                                | 注入/mock                  |
| `resolveAttribution` / `inferBranchFromGit` / `resolveScanRoot` / `findGitRoot` / `isWithinWorkspace` / `normalizePathInput` / `isFullSha`                                                                                     | `src/utils/attribution.js`（新增）            | 编排：path 校验 → gitRoot → remote → 多仓判定 → repoUrl/branch/commitId/obsRepoName 派生 | 注入 run/netRun + 临时目录 |

依赖方向：`index.js` → `repository.js` / `branchResolver.js`；两个 utils 互不依赖（`repository.js` 不 import `branchResolver.js`）。日志清洗复用既有 `sanitizeLogValue`（`src/index.js:172`），路径处理复用 `sanitizePath`（`:184`）。

## 4. 数据模型设计

不涉及。回调 payload 字段集不变：`repoUrl / pipelineId / pipelineName / pipelineRunId / branch / commitId / obsUrl[] / category / source / sourceRunUrl`。本变更仅扩展 `repoUrl`、`branch`、`commitId` 的**取值来源**；OBS 对象 key 结构与桶不变，仅 `{repoName}` 段取值变化。

## 5. 性能设计

| 场景               | 新增调用                                                         | 量级                                |
| ------------------ | ---------------------------------------------------------------- | ----------------------------------- |
| 单仓（三输入缺省） | 0（保持现状）                                                    | 无变化                              |
| 多仓·分支形态      | `rev-parse` / `for-each-ref` / 可选 `remote` 各 1 次（本地只读） | < 50 ms                             |
| 多仓·tag/sha       | 上述 + 每候选一次顶端比对；浅克隆 +1 次 `fetch --unshallow`      | 全量克隆 < 300 ms；补历史受网络影响 |
| 归因失败           | +0~4 次 `ls-remote`（60s 超时）                                  | 本地 < 20 ms，最坏 60s×2 后降级     |

相对 SARIF 上传主体（OBS 上传 + 回调）可忽略；单 job 串行、无并发与内存影响。

## 6. API 接口设计

- `action.yml`：新增 `repository` / `ref` / `path` 三个可选输入（§2.2），`outputs.result` 不变，`version` → 1.0.3。
- 回调接口（`/openlibing-...`，OIDC + APIG）与 payload 契约**不变**，后端无需改动。
- 输入兼容矩阵：

| 使用方式                             | repository | ref        | path | 行为                                                 |
| ------------------------------------ | ---------- | ---------- | ---- | ---------------------------------------------------- |
| 存量单仓工作流（v1.0.2 写法）        | 缺省       | 缺省       | 缺省 | 与 v1.0.2 逐字段一致                                 |
| 多仓·标准形态（checkout 落工作区根） | 缺省或显式 | 缺省或显式 | 缺省 | 扫描根即目标仓，推断即正解                           |
| 多仓·产物模式（无 checkout）         | **必填**   | 建议填     | 缺省 | 无 git 上下文时用显式值；commitId 回落 ref(sha)/平台 |
| 单仓 monorepo 子路径                 | 缺省       | 缺省       | 显式 | 仅改扫描根，不触发多仓判定                           |

## 7. 安全设计

| 维度     | 结论                                                                                                                                                |
| -------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| 鉴权     | 不变：OIDC 免密，`permissions: id-token: write`；不接触用户令牌                                                                                     |
| 敏感信息 | `repository` 过凭证剥离（scheme userinfo / scp 形态 / query-fragment）；日志、OBS key、payload 均只用净化后的 URL/仓名                              |
| 命令注入 | 全部 git 调用走 `execFileSync('git', args)` 参数数组，不经 shell；`ref` 先过 `isSafeRef` 白名单，非法值不进入 argv；`repository` 不参与任何命令拼接 |
| 路径穿越 | `path` realpath 后校验位于工作区内；`repository` 派生仓名净化后进入 OBS key，拒绝 `../`                                                             |
| 供应链   | 既有 OIDC 客户端版本不动；不新增运行时依赖（git 用 runner 自带）                                                                                    |
| 失败语义 | 归因失败 fail-open（warning + 回落），与现行为一致；上传失败仍 fail-fast（现行为）                                                                  |
| 审计     | `[repo]` / `[branch]` / `[commit]` 固定前缀日志，可事后核对归因是否被误改                                                                           |

## 附录 A 平台能力基线（引用既有结论）

- GitCode：无 `fromJSON`、strategy 处 `needs` 上下文不可用、job/step name 禁表达式、workflow 仅默认分支注册、checkout `repository` 吃完整 URL、无免 ref 回退 → 模板用静态 include，`repository` 直存完整 URL，`ref` 必填。
- GitHub：`fromJSON` 可用、`actions/checkout` 只接受 `owner/name` 短写、检出为 detached HEAD → 模板用 `repos.json` + setup + `fromJSON`，`repository` 存短写。
- 平台实测数据与 run id 见 `spec/code-metrics-action/task_design/multi-repo-batch-scan/design.md` 附录 A/D。

## 附录 B 测试策略

1. **单测**（node --test）：
   - `repository.js`：完整 URL / 短写两形态、残缺 URL 拒绝、凭证剥离（多 `@`、scp、query/fragment）、协议白名单、host 提取、仓名派生与净化（`../`、超长、非法字符）。
   - `branchResolver.js`：`isSafeRef` 全分支；`pickBranch` 三级选取；`resolveBranchForRef` 注入 runner 覆盖 8 条路径（ref-branch / tip-match / default-branch / lexicographic / fallback-default / unresolvable / 浅克隆补历史成功 / 失败降级）+ 默认分支惰性求值 + 非 origin 远程。
   - `index.js` 接线：三输入缺省回归（payload 与 v1.0.2 一致）、`repository`/`ref`/`path` 覆盖、多仓判定门控（仅 path 不算）、OBS 仓名随 `repository` 变化。
2. **本地模拟**：`npm run build` 后 `node dist/index.js` + `INPUT_REPOSITORY`/`INPUT_REF`/`INPUT_PATH` 环境变量跑通；`node -c dist/index.js` 验语法。
3. **E2E**：GitCode `security-scan-test` 2 仓矩阵（产物模式，`repository` + `sarif-url`）+ GitHub `openlibing-metrics-test` 动态矩阵；逐 job 核对回调 payload 与 OBS 路径。
4. **覆盖率**：Action 插件仓增量行覆盖率 ≥100%（c8 报告）。

## 附录 C 风险与对策

| 风险                                 | 影响                                                                                                                               | 对策                                                                                                                                                                   |
| ------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 单仓 PR 事件被误判多仓               | `branch` 被改成短 sha，PR 扫描归因错                                                                                               | 多仓判定门控：仅 `repository` 显式或 remote ≠ 平台仓；remote 不可解析保守按单仓                                                                                        |
| **产物模式下 CI 仓自身被 checkout**  | 工作区 `.git` 属于 CI 仓，若直接取 HEAD/本地分支会把 CI 仓的分支与提交当成目标仓的（静默错值）                                     | 新增 `gitRootIsTarget` 判定（repository 显式时要求 remote 与目标仓一致）：非目标仓工作副本时 `commitId` 回落 ref sha / 平台 sha，`branch` 按 `ref` 声明值上报并打 WARN |
| 产物模式无 git 上下文                | `commitId` 回落平台 sha（CI 仓提交）                                                                                               | 文档要求产物模式显式传 `ref`；日志标明 `commitId` 来源                                                                                                                 |
| 浅克隆无分支历史                     | 无法解析所属分支                                                                                                                   | `fetch --unshallow` 补一次历史；失败回落默认分支 + warning                                                                                                             |
| OBS 仓名与历史数据不一致             | 平台按路径检索的历史产物断档                                                                                                       | 仅显式 `repository` 时改变；单仓零变化；文档说明                                                                                                                       |
| `ref` 为 tag 但提交不在任何分支      | 归因不精确                                                                                                                         | 回落默认分支 + 告警；需要精确归属时传分支名                                                                                                                            |
| 产物模式 SARIF 的 uri 是机器绝对路径 | 产物模式无目标仓 `.git`，`normalizeSarifUriFiles` 只能以 workspace 为根剥离，绝对路径无法归一化 → 告警路径不可读、指纹跨机器不稳定 | 约定产物端输出的 `artifactLocation.uri` 必须是**仓库相对路径**（模板注释写明）；源码模式下插件按扫描根 `resolveRepoRoot` 归一化，天然满足                              |
| GitHub 侧 E2E 依赖外部测试仓         | 验证链路不闭环                                                                                                                     | 沿用既有 `openlibing-metrics-test` 动态矩阵，run id 留档                                                                                                               |

## 设计自检核对表（requirement-design-check）

| 检查项                 | 结论   | 依据或原因                                                                     |
| ---------------------- | ------ | ------------------------------------------------------------------------------ |
| 0.x 跨仓影响面         | 符合   | 仅 upload-sarif-action 代码；后端/网关/framework 不改；docs 仓同步 README 引用 |
| 1-2 筛选/排序/分页     | 不适用 | action 输入为标量参数，非 CRUD 接口                                            |
| 3 页面链接直达         | 不适用 | 无页面改动；`sourceRunUrl` 逻辑不变                                            |
| 4 接口复用三问         | 符合   | 无新增后端接口；输入最小集（3 个）                                             |
| 5 批量支持             | 符合   | 多仓由 workflow matrix 承载；单 job 多 SARIF 文件能力既有                      |
| 6 身份参数注入         | 不适用 | 机机链路，无用户身份参数                                                       |
| 7-9 主键/索引/存量数据 | 不适用 | 无新表、无 schema 迁移；存量上报行为不变                                       |
| 10 可扩展性            | 符合   | 输入命名对齐 checkout，未来单 job 多仓可平滑扩展（当前不做）                   |
| 11-12 口径一致性       | 符合   | `repoUrl` 派生单点变量，payload / OBS key 同源                                 |
| 13 接口授权校验        | 不适用 | 无面向用户的资源接口；输入信任边界 = 统一 CI 仓维护者                          |
| 14 敏感数据全链路      | 符合   | repository 剥凭证；仓名净化；日志无令牌                                        |
| 15 回调/幂等           | 符合   | 回调链路不变；每次上传仍为一次幂等动作                                         |
| 16 容量上限            | 符合   | matrix 平台上限（GH 256）；OBS 单文件大小限制既有                              |
| 17 内部/机机接口       | 符合   | 上报通道鉴权不变；新输入不新增攻击面                                           |
| 18 状态字段自愈        | 不适用 | 无状态机字段                                                                   |
