# design：统一 CI 仓多仓批量上传 SARIF（ci-repo-multi-repo-attribution）

> 基线：`openlibing/upload-sarif-action` master @ v1.0.2｜实现版本：v1.0.3（tag `v1.0.3` 指向 `894e6af`）｜当前主仓：v1.1.0（多仓模式 README 口径 v1.1.0+）｜测试基线：node --test + c8
> 口径来源：`spec/code-metrics-action/task_design/multi-repo-batch-scan/`（三输入契约 / 多仓判定）、`spec/code-metrics-action/task_design/ref-branch-attribution/`（tag/commit → 分支）、`spec/security-compilation-options-action/task_design/multi-repo-batch-scan/`（`repository` 单输入与产物模式）

## 1. 方案设计

### 1.1 需求定位

- 可选能力：新增「统一 CI 仓多仓批量上传」配置方式，单仓方式完全保留；三输入全缺省且扫描根身份判为单仓（remote 与平台仓一致或不可解析）时与 v1.0.2 逐字段一致；remote 指向其他仓时按多仓从扫描根 git 推断。
- 社区仓不迁移、不设生产统一 CI 仓；统一 CI 仓形态只在测试仓 E2E。
- 插件只关心「这次上报属于哪个仓、哪个分支、哪个提交」，并发调度与平台差异全部留在 workflow 模板层。

### 1.2 总体方案

- **插件侧**：新增 3 个可选输入 `repository` / `ref` / `path`（命名对齐 `actions/checkout` 参数），**推断优先、显式覆盖**：
  - `repository` 非空 → 覆盖回调 `repoUrl` 与 OBS 路径中的仓名；
  - `ref` 非空 → 覆盖回调 `branch`（有工作副本时只接受本地可见分支名，tag / 未知 ref → 跳过上报 `result=skipped`；40 位 commitId 一律跳过；无工作副本时按声明值上报并告警；`isSafeRef` 失败则告警并忽略 ref，`branch` 回落平台分支继续上报）；
  - `path` 非空 → 覆盖扫描根（用于 git 推断、SARIF uri 归一化根、`source_path` 兜底根）；
  - 三者全缺省且判为单仓 → 保持 v1.0.2 行为（平台上下文）；remote 可解析且与平台仓不同时按多仓推断（见门控）。
- **多仓判定门控**（决定「是否启用扫描根 git 推断」，避免单仓行为漂移）：
  `repository` 显式提供 **或** 扫描根 `git remote get-url origin` 可解析为完整 URL 且其 `owner/repo` 路径（忽略 `.git` 后缀、scheme、大小写与主机差异）≠ 平台 `*_REPOSITORY`。
  仅 `path` 显式**不算**多仓信号（单仓 monorepo 传 path 时仍走平台值）；三输入全缺省时若扫描根 remote 与平台仓路径一致（或 remote 不可解析），判为单仓，与 v1.0.2 一致。
- **用户统一 CI 仓侧**：GitCode = workflow 静态 `matrix.include` 人工维护；GitHub = `scan-config/repos.json` + setup job + `fromJSON` 动态矩阵；每仓一个 job，`fail-fast: false`。两种形态均支持「源码模式」（checkout 目标仓后现场扫描）与「产物模式」（下载已构建的 SARIF）。

### 1.3 关键决策

| 决策                   | 结论                                                                                                                                                                                                                                          | 理由                                                                    |
| ---------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------- |
| 输入命名               | `repository` / `ref` / `path`，与 checkout 同名                                                                                                                                                                                               | 与 cm/scoa 一致，矩阵字段可直传；用户已有心智模型                       |
| 缺省语义               | 全部缺省且扫描根 remote 与平台仓一致（或不可解析）→ 单仓 = v1.0.2 行为；remote 指向其他仓 → 多仓推断                                                                                                                                          | 单仓存量工作流零改动；插件仓兼容性硬要求（C44）                         |
| git 推断是否无条件启用 | 否，多仓判定门控                                                                                                                                                                                                                              | 单仓 PR 事件（合并提交、detached）不能被误判为多仓而改走扫描根 git 推断 |
| `commitId` 取值        | `target`：扫描根 `git rev-parse HEAD`；`platform` / `other` / `none`：平台 sha                                                                                                                                                                | 产物模式可能无 checkout；单仓零回归                                     |
| OBS 仓名               | `repository` 派生（完整 URL 取末段、短写取 name）→ 否则平台仓名                                                                                                                                                                               | 否则多仓产物在 OBS 混在 CI 仓目录，无法按仓追溯                         |
| 分支归因               | `ref` 只接受本地可见分支名（`refs/heads/*`、`refs/remotes/<remote>/*`）；有工作副本时 tag / 未知 ref 跳过上报并告警，无工作副本时按声明值上报并告警；40 位 commitId 一律跳过；`isSafeRef` 失败则告警并忽略 ref，`branch` 回落平台分支继续上报 | 平台按分支归档；与 code-metrics-action v1.0.7 同口径，零网络            |
| 归因失败语义           | fail-open：warning + 回落，不中断上传                                                                                                                                                                                                         | 上传是主流程，归因是附加信息；与现行为一致                              |
| 实现结构               | 归因派生抽为纯函数模块（`repository.js` / `refName.js` / `attribution.js`），`index.js` 只做接线                                                                                                                                              | 覆盖率门禁（插件仓 100%）需要可单测边界                                 |
| 版本                   | 1.0.2 → 1.0.3（多仓归因实现；后续版本号升至 1.1.0，tag `v1.1.0` 指向 `2aa4da9`）                                                                                                                                                              | 新增可选输入、向后兼容；按用户 2026-12-09 口径递增补丁号                |

## 2. 实现逻辑设计

### 2.1 现状与缺口（v1.0.2 代码事实）

| #   | 现状                                                     | 位置                                               | 多仓问题                               |
| --- | -------------------------------------------------------- | -------------------------------------------------- | -------------------------------------- |
| 1   | `repoUrl` 取平台仓                                       | `src/index.js:431-506`（`buildCallbackRepoUrl`）   | 恒为 CI 仓                             |
| 2   | `branch` 取平台 ref                                      | `src/index.js:457-468`（`resolveBranch`）          | 恒为 CI 仓分支                         |
| 3   | `commitId` 取平台 sha                                    | `src/index.js:474-484`                             | 恒为 CI 仓提交                         |
| 4   | OBS 路径仓名取平台仓                                     | `src/index.js:1032-1036`（`resolveRepoBaseName`）  | 多仓产物互相混淆                       |
| 5   | 扫描根 = workspace（`WORKSPACE`/`GITHUB_WORKSPACE`/cwd） | `src/index.js:488-491`、`822`（`resolveRepoRoot`） | 目标仓 checkout 到子目录时归一化根错位 |

既有 `resolveRepoRoot` 用 `find -maxdepth 3 -name .git` 向下查找；新增 `findGitRoot` 同为向下（先看起点 `.git`，再向下最多 3 层），不向上回溯，不引入新依赖。

### 2.2 输入契约与派生规则（action.yml v1.0.2 → v1.0.3 引入；当前主仓 1.1.0）

新增 3 个可选输入，**默认一律留空**（GitCode runner 会把 `default` 注入 `INPUT_*`，非空 default 会以字面量短路插件内推断，见 cm design 附录 A）：

| 输入         | 类型   | 默认 | 语义                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| ------------ | ------ | ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `repository` | string | 空   | 目标仓标识：完整 `.git` URL（GitCode 形态）或 `owner/name` 短写（GitHub 形态）。非空时作为回调 `repoUrl` 与 OBS 仓名来源；完整 URL 剥内嵌凭证与尾部斜杠；短写按扫描根 remote host 拼完整 URL（推断不出按平台上下文兜底）。非上述两形态即入口 fail-fast                                                                                                                                                                                           |
| `ref`        | string | 空   | 目标仓引用，**只接受分支名**。有目标仓工作副本时，本地 `refs/heads/<ref>` 或 `refs/remotes/<remote>/<ref>` 可见即原样作为回调 `branch`；tag / 未知 ref 跳过上报（不上传 OBS、不回调，`result=skipped`）并告警；无工作副本（产物模式 / 无 `.git`）时按声明值上报并告警（tag 与分支名不可区分，由调用方保证），40 位 commitId 一律跳过（规则见 §2.4）。须为合法 git 引用名，非法值不进入 git 参数（告警并忽略 ref，`branch` 回落平台分支继续上报） |
| `path`       | string | 空   | 扫描根目录（相对 workspace）。缺省 `workspace`（现行为）；`'./'` 与 `'.'` 归一化为未提供。目录不存在、或 realpath 后越出工作区即报错                                                                                                                                                                                                                                                                                                             |

派生规则（`src/index.js` 接线，**推断优先、输入仅覆盖**）：

```text
workspaceRoot = WORKSPACE || GITHUB_WORKSPACE || cwd              # 现行为
scanRoot      = path 归一化后非空 ? resolve(workspaceRoot, path)（校验存在 + 在工作区内）
                                  : workspaceRoot
gitRoot       = findGitRoot(scanRoot)   # 先看 scanRoot/.git，再向下最多 3 层；不做向上回溯
platformIdentity = { host: 平台 repoUrl 的 host, owner/repo: *_REPOSITORY }
scanRootIdentity = remote 为完整 URL ? { host, owner/repo } : null
targetIdentity   = repository 非空 ? { host（短写按扫描根/平台 host 补全）, owner/repo } : null
multiRepo     = repository 非空
                || (gitRoot 且 remoteUrl 可解析为完整 URL 且 ≠ 平台仓标识)
gitRootRelation = none | target | platform | other
                # target   : 身份与 targetIdentity 严格相等（host + owner/repo）；
                #            或未显式 repository 且判定为 multiRepo（扫描根即目标仓）
                # platform : 未显式 repository 且扫描根即平台仓（单仓）
                # other    : 显式 repository 但扫描根不是它（产物模式下 CI 仓被 checkout）
                # 跨主机同名仓（host 不同）不算同一仓：isRepoUrlOf 只比路径，不能用于该判定

inferredTargetUrl = gitRootRelation == 'target' 且 remote 可解析 ? remote 归一化 : ''
repoUrl   = repository ? resolveGitUrl(repository, remoteUrl||平台值, IS_GITHUB)
                       : inferredTargetUrl || buildCallbackRepoUrl()   # 单仓仍为现行为
skipReport = ref 为 40 位 sha
             || (isSafeRef(ref) 且 relation ∈ {target, platform} 且 ref 非 isLocalBranchName(gitRoot, ref))
             # isSafeRef 失败：告警并忽略 ref，branch 保持平台分支（不走 target 的扫描根分支推断），不置 skipReport
             # 有目标仓工作副本时校验分支名；无工作副本（other/none）无法校验，按声明值上报
branch    = 平台分支（初值）
if ref 非空:
  isSafeRef 失败               → 告警；branch 保持平台分支（不置 skipReport）
  40 位 sha                    → skipReport=true；branch 保持平台分支（仅日志展示）
  relation ∈ {other, none}     → branch = ref（按声明值上报并告警）
  isLocalBranchName 未命中     → skipReport=true；branch 保持平台分支
  否则                         → branch = ref
else if relation == 'target'   → branch = 扫描根当前分支（abbrev-ref；detached → 平台分支 + 告警）
else                           → branch = 平台分支（platform / other / none）
commitId  = relation == 'target' ? (git rev-parse HEAD @ gitRoot) || 平台 sha
                                 : 平台 sha
obsRepoName = repository ? 从 repository 解析 owner/repo 末段（净化后）
                         : inferredTargetUrl ? 从 inferredTargetUrl 解析末段（净化后）
                                             : resolveRepoBaseName()     # 现行为
obsOwner  = multiRepo ? 目标仓 owner（净化后） : ''                     # OBS 键区分段，见 §2.3
```

约束：

- 所有 git 调用失败不抛出：`try/catch` → 告警 → 回落，保证上传主流程不因归因失败中断。
- `repository` 形态入口校验：完整 URL（scheme 白名单 http(s)/ssh/git/git+ssh/ssh+git/git+https + host + ≥2 段路径，且不含 `?`/`#`）或恰好 `owner/name` 两段（拒绝 `.`/`..`/空段/`./x`）；残缺值 fail-fast。
- `path` 工作区边界：`realpath` 消解符号链接后必须位于 `workspaceRoot` 内（拒绝 `/`、`../..`），防把工作区外文件纳入 uri 归一化/片段补齐。
- `repository` 派生出的仓名进入 OBS key 前必须净化：只允许 `[A-Za-z0-9._-]`，拒绝 `/`、`..`，超长截断，非法回落平台仓名并告警（OBS key 注入防护）。

### 2.3 OBS 路径与仓名

- 路径结构：`{toolPrefix}/{repoName}/{yyyyMMdd.HH}/{runId|manual}[/{owner}]/{fileName}`。
- 仅 `repoName` 的**取值来源**扩展（`repository` 显式时取目标仓），桶结构、工具前缀、时间片、runId 规则均不动。
- `{owner}` 段**仅多仓模式追加**：不同 owner 的同名仓在同一次矩阵运行中会算出相同的仓名 / 时间片 / runId / 文件名，不加该段就会写入同一个对象键（后写覆盖先写，两次回调拿到同一份下载地址）。单仓模式不追加，对象键与 v1.0.2 完全一致。
- **关键外部约束（2026-12-09 核实 `openlibing-codecheck`）**：后端 `ObsBucketServiceImpl#validateAccessPolicy` 校验对象键第 2 段（仓名段）必须等于 `scanRun.repo`（即 `repoUrl` 路径末段），并要求段数 ≥5、前缀匹配 `^(tool)-results/`、后缀 `.sarif`。因此 `owner` 只能作为**新增段**，绝不能并入仓名段——否则上传与回调都成功，下载解析会因「对象归属仓库与上报仓库不一致」全部失败。
- 后端按回调 `obsUrl` 下载，`obsUrl` 结构不变；新增 owner 段不改变回调契约。

### 2.4 `ref` 口径（只接受分支名）

口径对齐 `code-metrics-action` v1.0.7（PR #62）：**不推断 tag / commitId 的所属分支**。

```text
isLocalBranchName(gitRoot, ref):
  1. 无 gitRoot → false
  2. git rev-parse --verify --quiet refs/heads/<ref>
  3. git remote → 逐个 git rev-parse --verify --quiet refs/remotes/<remote>/<ref>
  4. 任一命中 → 是分支名；否则 → tag / commitId / 未知
```

- 是分支名：`branch = ref` 原样上报，`commitId` 按 §2.2 取（`target` → HEAD，其余 → 平台 sha）。
- `isSafeRef` 失败（非法引用名，如 `bad-ref~1`）：告警并忽略该 ref，`branch` 回落平台分支并继续上报（`skipReport=false`）；与 tag / 未知 ref 在 target / platform 下跳过上报不同。
- 有工作副本时（target / platform）本地校验非分支（tag / 未知）：**跳过本次上报**（不上传 OBS、不回调，`outputs.result=skipped`）并输出 WARN，提示改填分支名；40 位 commitId 在所有身份下都跳过。
- 只读本地 git 引用，**不发起任何网络 git 操作**（无 `ls-remote`、无 `fetch --unshallow`），与零网络原则一致。
- 无目标仓工作副本（`other` / `none`，产物模式或扫描根无 `.git`）时无本地引用可校验：`ref` **按声明值上报**并告警（tag 与分支名不可区分，由调用方保证）；40 位 commitId 在所有身份下都跳过上报。

### 2.5 日志与可观测性

| 场景          | 级别    | 文案锚点                                                                                                                       |
| ------------- | ------- | ------------------------------------------------------------------------------------------------------------------------------ |
| 多仓模式输入  | info    | `[repo] repository=<原始输入，经 describeRepoRef 脱敏> ref=… path=…（扫描根身份：target/platform/other/none）`（短写仍为短写） |
| 归因结果      | info    | `[branch] ref=release_2026 为分支名，直接上报`                                                                                 |
| 非分支跳过    | warning | `[WARN] ref=<ref> 不是本地可见的分支名（tag / 未知 ref）；平台按分支登记扫描记录，本次跳过上报…请改填分支名`                   |
| commitId 来源 | info    | `[commit] commitId=<sha>（来源：scan-root / platform）`                                                                        |
| 仓名净化      | warning | `[obs] repository 派生仓名非法，已回落平台仓名`                                                                                |
| 产物模式缺省  | warning | `[WARN] 未传 ref：branch/commitId 取自流水线仓上下文…可能不属于目标仓 <repo>`                                                  |
| 日志脱敏      | 约定    | 所有回显仓库地址 / 远端地址的日志统一经 `describeRepoRef`（先剥 userinfo 与 query/fragment，再清控制字符），顺序不可颠倒       |
| 单仓模式      | debug   | `单仓模式：沿用平台上下文归因`（显式 `ref` 仍按 §2.4 判定是否为分支名）                                                        |

## 3. 类设计

| 单元                                                                                                                                       | 文件                               | 职责                                                                                     | 可测性                     |
| ------------------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------- | ---------------------------------------------------------------------------------------- | -------------------------- |
| `extractCleanGitUrl` / `isFullGitUrl` / `isValidRepoShortName` / `extractHostFromGitUrl` / `isRepoUrlOf` / `resolveGitUrl`                 | `src/utils/repository.js`（新增）  | 与 scoa 同款的形态校验、URL 归一化、短写拼 host、remote 与平台仓比较                     | 字符串输入即可覆盖         |
| `sanitizeRepoName` / `repoNameFromInput` / `resolveObsRepoName`                                                                            | `src/utils/repository.js`          | 从 URL 解析 owner/repo 末段并净化；非法回落平台仓名（OBS key 注入防护）                  | 纯函数                     |
| `isSafeRef` / `isLocalBranchName` / `runGit`                                                                                               | `src/utils/refName.js`（新增）     | ref 白名单、本地分支判定（只读本地引用）、本地 git 执行                                  | 注入 runner                |
| `runGit`（本地只读）                                                                                                                       | `src/utils/refName.js`             | 参数数组调用、32MB 输出上限、禁交互                                                      | 注入/mock                  |
| `resolveAttribution` / `inferBranchFromGit` / `resolveScanRoot` / `findGitRoot` / `isWithinWorkspace` / `normalizePathInput` / `isFullSha` | `src/utils/attribution.js`（新增） | 编排：path 校验 → gitRoot → remote → 多仓判定 → repoUrl/branch/commitId/obsRepoName 派生 | 注入 run/netRun + 临时目录 |

依赖方向：`index.js` → `repository.js` / `refName.js` / `attribution.js`；utils 互不依赖。日志清洗复用既有 `sanitizeLogValue`（`src/index.js:172`），路径处理复用 `sanitizePath`（`:184`）。

## 4. 数据模型设计

不涉及。回调 payload 字段集不变：`repoUrl / pipelineId / pipelineName / pipelineRunId / branch / commitId / obsUrl[] / category / source / sourceRunUrl`。本变更仅扩展 `repoUrl`、`branch`、`commitId` 的**取值来源**；OBS 对象 key 结构与桶不变，仅 `{repoName}` 段取值变化。

## 5. 性能设计

| 场景                                | 新增调用                                                                                                                                                                       | 量级             |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ---------------- |
| 单仓（三输入缺省，工作区有 `.git`） | 1 次 `git remote get-url origin`（门控判定必需）；无 `.git` 时为 0，另做纯 fs 的扫描根查找                                                                                     | 通常 < 20 ms     |
| 多仓·分支形态                       | 上述 1 次 remote 查询 + 本地引用校验（`rev-parse --verify`，必要时 `git remote` 与每个 remote 一次 `rev-parse`）+ `target` 时 `rev-parse HEAD` / `rev-parse --abbrev-ref HEAD` | < 50 ms          |
| 多仓·tag/sha                        | 上述 1 次 remote 查询；有工作副本的 tag / 未知 ref 另做本地 `rev-parse --verify` 校验；40 位 commitId 直接跳过上报                                                             | 本地只读、无网络 |
| 归因失败                            | 全部为本地只读调用，异常捕获后按 fail-open 回落 / 跳过；不发起 `ls-remote` / `fetch --unshallow`，无 60s 网络超时                                                              | 毫秒级失败回落   |

> 早先设计曾包含 `branchResolver.js` 的 `ls-remote` / `fetch --unshallow` 网络探测（最坏约 300s）；该实现已按 v1.0.7 口径删除，本表为最终零网络实现的口径（v1.0.3 引入多仓归因，v1.1.0 同代码）。

相对 SARIF 上传主体（OBS 上传 + 回调）可忽略；单 job 串行、无并发与内存影响。

## 6. API 接口设计

- `action.yml`：新增 `repository` / `ref` / `path` 三个可选输入（§2.2），`outputs.result` 不变；多仓归因自 v1.0.3 引入，当前主仓版本 `version` → 1.1.0。
- 回调接口（`/openlibing-...`，OIDC + APIG）与 payload 契约**不变**，后端无需改动。
- 输入兼容矩阵：

| 使用方式                             | repository | ref        | path | 行为                                                                                                                                                                       |
| ------------------------------------ | ---------- | ---------- | ---- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 存量单仓工作流（v1.0.2 写法）        | 缺省       | 缺省       | 缺省 | 扫描根 remote 与平台仓一致（或不可解析）→ 与 v1.0.2 逐字段一致；remote 指向其他仓 → 按多仓推断                                                                             |
| 多仓·标准形态（checkout 落工作区根） | 缺省或显式 | 缺省或显式 | 缺省 | 扫描根 remote 与平台仓不同（或缺省且 remote 指向目标仓）→ 从扫描根 git 推断                                                                                                |
| 多仓·产物模式（无 checkout）         | **必填**   | 必填分支名 | 缺省 | 无目标仓工作副本：ref 按声明值上报并告警（tag 无法本地区分，40 位 commitId 跳过）；commitId 取平台触发 sha（可能为 CI 仓提交，不代表目标仓；需精确 commitId 请用源码模式） |
| 单仓 monorepo 子路径                 | 缺省       | 缺省       | 显式 | 仅改扫描根，不触发多仓判定                                                                                                                                                 |

## 7. 安全设计

| 维度     | 结论                                                                                                                                                                                                        |
| -------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 鉴权     | 不变：OIDC 免密，`permissions: id-token: write`；不接触用户令牌                                                                                                                                             |
| 敏感信息 | `repository` 过凭证剥离（scheme userinfo / scp 形态 / query-fragment）；**日志回显统一走 `describeRepoRef`（先脱敏后清洗）**，OBS key、payload 只用净化后的 URL/仓名；`codecheck_task_url` 回显同样剥 query |
| 仓库身份 | 归因按「host + 完整 owner/repo」严格比较：跨主机同名仓不被认为同一仓，避免用另一平台的 HEAD/分支给目标仓归因（`isRepoUrlOf` 只比路径，仅用于多仓门控）                                                      |
| 命令注入 | 全部 git 调用走 `execFileSync('git', args)` 参数数组，不经 shell；`ref` 先过 `isSafeRef` 白名单，非法值不进入 argv；`repository` 不参与任何命令拼接                                                         |
| 路径穿越 | `path` realpath 后校验位于工作区内；`repository` 派生仓名净化后进入 OBS key，拒绝 `../`                                                                                                                     |
| 供应链   | 既有 OIDC 客户端版本不动；不新增运行时依赖（git 用 runner 自带）                                                                                                                                            |
| 失败语义 | 归因失败 fail-open（warning + 回落），与现行为一致；上传失败仍 fail-fast（现行为）                                                                                                                          |
| 审计     | `[repo]` / `[branch]` / `[commit]` 固定前缀日志，可事后核对归因是否被误改                                                                                                                                   |

## 附录 A 平台能力基线（引用既有结论）

- GitCode：无 `fromJSON`、strategy 处 `needs` 上下文不可用、job/step name 禁表达式、workflow 仅默认分支注册、checkout `repository` 吃完整 URL、无免 ref 回退 → 模板用静态 include，`repository` 直存完整 URL，`ref` 必填。
- GitHub：`fromJSON` 可用、`actions/checkout` 只接受 `owner/name` 短写、检出为 detached HEAD → 模板用 `repos.json` + setup + `fromJSON`，`repository` 存短写。
- 平台实测数据与 run id 见 `spec/code-metrics-action/task_design/multi-repo-batch-scan/design.md` 附录 A/D。

## 附录 B 测试策略

1. **单测**（node --test）：
   - `repository.js`：完整 URL / 短写两形态、残缺 URL 拒绝、凭证剥离（多 `@`、scp、query/fragment）、协议白名单、host 提取、仓名派生与净化（`../`、超长、非法字符）。
   - `refName.js`：`isSafeRef` 全分支；`isLocalBranchName` 覆盖本地命中 / 远程命中 / 无 gitRoot / remote 列表失败；`runGit` 真实调用。
   - `attribution.js`：`isSafeRef` 失败 → 告警并忽略 ref，回落平台分支继续上报；`ref` 为 tag（仅 target/platform）/ 40 位 sha（所有身份）→ `skipReport=true` 并告警；other/none 按声明值上报并告警；本地 / 远程分支名 → 原样上报；`target` 且 detached HEAD → 回落平台分支并告警。
   - `index.js` 接线：三输入缺省回归（扫描根 remote 与平台仓一致时 payload 与 v1.0.2 一致；remote 指向其他仓时按多仓推断）、`repository`/`ref`/`path` 覆盖、多仓判定门控（仅 path 不算）、OBS 仓名随 `repository` 变化；门控的归一化比对由 `isRepoUrlOf` 覆盖（`.git` 后缀 / https / `git@` scp / ssh 形态，见 `test/repository.test.js`）。
2. **本地模拟**：`npm run build` 后 `node dist/index.js` + `INPUT_REPOSITORY`/`INPUT_REF`/`INPUT_PATH` 环境变量跑通；`node -c dist/index.js` 验语法。
3. **E2E**：GitCode `security-scan-test` 2 仓矩阵（产物模式，`repository` + `sarif-url`）+ GitHub `openlibing-metrics-test` 动态矩阵；逐 job 核对回调 payload 与 OBS 路径。
4. **覆盖率**：Action 插件仓增量行覆盖率 ≥100%（c8 报告）。

## 附录 C 风险与对策

| 风险                                   | 影响                                                                                                                               | 对策                                                                                                                                                                 |
| -------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 单仓 PR 事件被误判多仓                 | commitId 被改为扫描根 HEAD、branch 走扫描根当前分支（detached 时回落平台分支），与 v1.0.2 不一致                                   | 多仓判定门控：仅 `repository` 显式或扫描根 remote 的 owner/repo 与平台仓不同（忽略 `.git` 后缀、scheme、大小写与主机差异）；remote 不可解析或一致时按单仓            |
| **产物模式下 CI 仓自身被 checkout**    | 工作区 `.git` 属于 CI 仓，若直接取 HEAD/本地分支会把 CI 仓的分支与提交当成目标仓的（静默错值）                                     | `gitRootRelation` 四态（host + 完整 owner/repo 比较）：`other` / `none` 不使用扫描根 HEAD/本地分支，`branch` 按 `ref` 声明值上报并打 WARN，`commitId` 取平台触发 sha |
| 产物模式无目标仓工作副本               | `commitId` 取平台触发 sha（可能是 CI 仓提交），不代表目标仓；`ref` 无法本地校验                                                    | 模板注释与 README 明确：需要精确 `commitId` 请用源码模式 checkout 目标仓；显式 `ref` 分支名只修正 `branch`、不改变 `commitId`；日志标明来源                          |
| 浅克隆无分支历史                       | 有工作副本时本地看不到分支 → 跳过上报                                                                                              | 输出 WARN 提示改填分支名；不补历史、不发起网络                                                                                                                       |
| OBS 仓名与历史数据不一致               | 平台按路径检索的历史产物断档                                                                                                       | 仅显式 `repository` 或扫描根推断为目标仓时改变；单仓零变化；文档说明                                                                                                 |
| `ref` 为 tag 但提交不在任何分支        | 归因不精确                                                                                                                         | 有工作副本时本地校验不到即跳过上报并告警；无工作副本按声明值上报并告警；40 位 commitId 一律跳过；不再推断 tag 所属分支                                               |
| `ref` 为非法引用名（`isSafeRef` 失败） | 传入非法 ref                                                                                                                       | 告警并忽略 ref，`branch` 回落平台分支继续上报（不置 `skipReport`），与 tag / 未知 ref 的跳过不同                                                                     |
| 产物模式 SARIF 的 uri 是机器绝对路径   | 产物模式无目标仓 `.git`，`normalizeSarifUriFiles` 只能以 workspace 为根剥离，绝对路径无法归一化 → 告警路径不可读、指纹跨机器不稳定 | 约定产物端输出的 `artifactLocation.uri` 必须是**仓库相对路径**（模板注释写明）；源码模式下插件按扫描根 `resolveRepoRoot` 归一化，天然满足                            |
| GitHub 侧 E2E 依赖外部测试仓           | 验证链路不闭环                                                                                                                     | 沿用既有 `openlibing-metrics-test` 动态矩阵，run id 留档                                                                                                             |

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

## 附录 D PR #39 检视意见回应（2026-12-09）

| #   | 意见                                                       | 判定                           | 处置                                                                                                                                                                                                                      |
| --- | ---------------------------------------------------------- | ------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | 仓库地址中的凭证写入流水线日志                             | 成立                           | 新增统一日志出口 `describeRepoRef`（`extractCleanGitUrl` → `scrub`），覆盖 `[repo]`、工作副本不匹配 WARN、`codecheck_task_url` 回显；补日志断言用例                                                                       |
| 2   | 不同主机上的同名仓混用分支和提交                           | 成立                           | 新增 `repoIdentityOf` / `sameRepoIdentity`（host + owner/repo）；布尔 `gitRootIsTarget` 升级为 `gitRootRelation` 四态；`isRepoUrlOf` 保留给多仓门控（路径级，容忍镜像仓）                                                 |
| 3   | 矩阵中同名目标仓覆盖彼此的 SARIF 对象                      | 成立，但**不可按建议改仓名段** | 见 §2.3 后端硬约束：owner 作为 runId 之后的**新增段**，仓名段不动；单仓键格式零变化                                                                                                                                       |
| 4   | 产物模式未传 `ref` 时 `branch`/`commitId` 取 CI 仓值       | 成立                           | 保留 fail-open，新增明确 WARN（说明并非目标仓值）+ README 契约说明；不改为报错                                                                                                                                            |
| 5   | 单仓显式 `ref`（tag/SHA）被跳过归因                        | 口径已收敛                     | 与 code-metrics-action v1.0.7 对齐：`ref` 只接受分支名；有工作副本时 tag / 未知 ref 跳过上报并告警，无工作副本时按声明值上报并告警，40 位 commitId 一律跳过（`result=skipped`）；`ref` 缺省在单仓下仍保持平台值（零回归） |
| 6   | README「commitId 三级取」「tag/commitId 解析」与实现不一致 | 成立                           | README / action.yml / 本 §2.2 同步为单仓与多仓分述                                                                                                                                                                        |

设计偏差记录：`design.md` 原 §2.3 断言「后端按 obsUrl 消费，不解析路径」，经核实 `openlibing-codecheck` `ObsBucketServiceImpl#validateAccessPolicy` 会校验对象键第 2 段等于上报仓名，该断言已更正（见 §2.3），并据此否掉了「owner 并入仓名段」的方案。
