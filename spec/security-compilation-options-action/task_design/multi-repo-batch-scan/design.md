# design：多仓批量并发安全编译选项扫描（multi-repo-batch-scan）

> 基线：master @ 4c6289b（v1.0.3）｜目标版本：v1.0.4｜测试基线：node --test（Node 内置 runner）｜姊妹变更：code-metrics-action `multi-repo-batch-scan`
>
> 文档与模板权威：本文件 `spec/security-compilation-options-action/task_design/multi-repo-batch-scan/design.md` 为设计唯一来源；度量模板与 `repos.json` 字段格式见 `spec/code-metrics-action/task_design/multi-repo-batch-scan/design.md` §2.3 + 附录 B/D。

## 1. 方案设计

### 1.1 需求定位（用户已确认，2026-12-03）

- 该能力**面向用户、可选**：新增「统一 CI 仓多仓批量扫描」配置方式；既有**单仓配置方式完全保留**，两种方式同时支持。
- **openlibing 社区仓保持之前的单仓配置模式**，不因本变更迁移；**不设置生产统一 CI 仓**。
- 交付物 = 插件能力（可选归因输入）+ 双平台示例模板（随本变更设计归档交付，见本目录两份 workflow：GitCode 静态 include 模板 + GitHub 动态矩阵模板，每仓只描述「仓库 + OBS 产物」，2026-12-08 修订为产物模式）+ README 与 docs 文档；统一 CI 仓模式在测试仓（GitCode security-scan-test / GitHub openlibing-metrics-test）完成 E2E 验证。

### 1.2 总体方案

- **插件侧（本变更核心，2026-12-07 五点修订后形态）**：新增 1 个可选输入 `repository`——**命名与 checkout 插件参数一致**（姊妹变更同名约定，matrix 字段可直传）；缺省（不传）时**归到工作流所在仓**（本次运行所属仓；统一 CI 仓只是其中一种形态，2026-12-10 措辞泛化）。2026-12-09 归因口径调整：不再按目标仓 `git remote` 推断——产物模式不 checkout，扫描根 `.git` 本就指向工作流所在仓；目标仓与 CI 仓同域名时可用 `owner/name` 短写，跨域名（自建实例 / GHES）必须传完整 URL。多仓场景归因缺口只有 `gitUrl` 一项（payload 无 branch/commit 字段），多产物扫描能力（`artifact-path` 多行）既有。
- **用户统一 CI 仓侧（2026-12-08 产物模式定稿）**：每仓一格只描述「仓库 + 产物」三元组（`repository` 完整 `.git` URL / `artifact-url` OBS 链接 / `artifact-file` 文件名），产物由各目标仓自己的流水线构建并上传 OBS；统一 CI 仓不 checkout、不构建，只做「下载 → 扫描 → 上报」。配置形态按平台各用最优（2026-12-03 用户拍板）：GitCode 静态 include 人工维护（`repository` 直存完整 `.git` URL）；GitHub `scan-config/repos.json` + setup job + fromJSON 动态展开（`repository` 用 `owner/name` 短写，host 取 CI 仓 host；目标仓与 CI 仓不同域名时请用完整 URL）。job 用 slim 规格，与度量流水线 cron 错峰；网页 job 名拼矩阵值即定位锚点（GitCode 矩阵值不再放 URL，见附录 A）。
- **分层原则**：插件只认 `artifact-path`（多产物，既有）+ `repository`（归因，可选覆盖）；仓库属性（构建命令、产物路径模式）属于 workflow 矩阵，不进插件。

### 1.3 关键决策

| 决策                                                                                                              | 理由                                                                                                                                                                                                                                                                                                                                                                      |
| ----------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 仅 1 个输入（比姊妹变更少 ref/path；命名对齐 checkout：`repository`）                                             | 已读 payload 组装：`CicdUploader` 无 branchName/commitId 字段，`gitUrl` 是唯一归因缺口；产物扫描对象由 `artifact-path` 显式给定，无扫描根歧义。`repository` 支持完整 `.git` URL（GitCode）与 `owner/name` 短写（GitHub）两形态（2026-12-07 用户五点修订：参数名与使用形态均对齐 checkout 习惯）                                                                           |
| ~~`build-cmd` 进 matrix 而非插件输入~~（2026-12-08 撤销：产物取自 OBS，模板不再构建；构建由各仓自己的流水线负责） | 统一 CI 仓统一扫描的定位是「批量扫描已有产物」，每仓现场构建既重复耗时又把构建环境依赖搬进扫描流水线                                                                                                                                                                                                                                                                      |
| ~~构建类 job 用 `["codearts-hosted","ubuntu-latest","x64","large"]`~~（已撤销，2026-12-08 产物模式）              | 模板不构建、不 checkout 目标仓，产物下载 + 扫描用 `slim` 即可；§2.3 / 附录 A / design-review.html 同口径                                                                                                                                                                                                                                                                  |
| ~~生成器渲染~~（已否决，2026-12-03 用户评审）与共享模板权威                                                       | GitCode 静态 include 人工维护即唯一真源；GitHub 用平台原生动态矩阵（POC run 46573063944 实测 101 job 全绿）。**模板权威（2026-12-08 明确）**：本变更（scoa）的产物模式模板以本目录 `security-compilation-options-action-workflow*.yml` 为唯一权威；姊妹变更仓 `code-metrics-action` 的 `examples/` 仅权威其度量模板与 `repos.json` 字段格式，两处不互抄实现细节，避免漂移 |

## 2. 实现逻辑设计

### 2.1 现状与缺口（基于 master @ 4c6289b 代码事实）

| #   | 现状                                                                                                                                           | 多仓场景问题                                                                                                                                                    |
| --- | ---------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | `src/index.js` `gitUrl = execSync('git remote get-url origin')`（cwd=process.cwd()），正则剥 URL 内嵌凭证，**只用于数据归因**（不 clone）      | 多仓构建场景下工作目录是 CI 仓，gitUrl 归因到 CI 仓——源码注释明确写着「多仓构建场景下，产物无法与具体代码仓直接关联，统一使用工作流所在代码仓」，即要废除的假设 |
| 2   | `artifact-path` 多行多产物循环扫描（`scanTargets[]`，每 target 独立 `SecOptionScanner.scan()` + 独立 result JSON + `perKeyStats` 按 key 累加） | 能力既有，无需改动                                                                                                                                              |
| 3   | `pipelineRunId/runNumber/pipelineName` 取平台上下文                                                                                            | 语义为「扫描在哪条流水线跑」，保留 CI 值，**不改**                                                                                                              |
| 4   | cicdUrl 硬编码 `https://apig.openlibing.com:443`（gitleaks:allow）                                                                             | 不动                                                                                                                                                            |

### 2.2 输入契约与派生规则（action.yml v1.0.3 → v1.0.4；输入名对齐 checkout，2026-12-07 五点修订）

新增 1 个可选输入，**缺省 = 上报工作流所在仓地址（统一 CI 仓形态下即 CI 仓；不再做目标仓 `git remote` 推断）**：

| 输入         | 类型   | 默认 | 语义                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| ------------ | ------ | ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `repository` | string | 空   | 目标仓标识，**两种形态**：完整 `.git` URL（GitCode 形态）或 `owner/name` 短写（GitHub 形态，与 `actions/checkout` 的 `repository` 参数同口径）。**非空时**：完整 URL 归一化后作为上报 `gitUrl`；短写的 host 取 **工作流所在仓 host**（运行上下文 → 平台 server URL → `github.com` / `gitcode.com` 兜底），不再受工作目录 `git remote` 影响——因此目标仓与 CI 仓不同域名（自建实例 / GHES）时必须用完整 URL。协议仅接受 `https` / `ssh`（含 `git+ssh` / `ssh+git`），`http`、`git+https`、`git` 明确拒绝。缺省（空）：上报 `gitUrl` 取 **工作流所在仓**（本次运行所属仓；依次读 `ATOMGIT_REPOSITORY` / `GITHUB_REPOSITORY` / `GIT_REPOSITORY` / `ATOMGIT_REPO` + 平台域，全部取不到才回落工作目录 `git remote`）；统一 CI 仓只是其中一种形态。**不再**按目标仓 `git remote` 推断（2026-12-09 归因口径调整，见 §8.1、§8.4 与兼容矩阵）。两种来源同样过既有凭证剥离正则 |

派生规则（`src/index.js` 改动点，一行覆盖）：

```text
gitUrl = getInput('repository') ? (完整 URL 归一化 || 短写拼工作流所在仓 host)（凭证剥离；协议白名单 https/ssh）
      : (工作流所在仓地址：有运行上下文取平台仓库变量，本地调试取工作目录 git remote；+ 凭证剥离)
```

`SecOptionScanner` / `CicdUploader` / payload 组装 / 多产物循环 / setOutput / ATOMGIT_OUTPUT 中文概览全部不动。

> 归因错位实证（2026-12-03 演示，security-scan-test main）：**有 self-checkout 的旧形态**下工作区根 .git 属于 CI 仓，`git remote get-url origin` 推断将上报 CI 仓 URL；标准形态（无 self-checkout、checkout 落 `./`）下根 .git 即目标仓，推断天然正解，`repository` 仅为显式覆盖。

### 2.3 用户统一 CI 仓 workflow 形态（2026-12-08 修订：产物取自 OBS，无 checkout、无现场构建）

GitCode：静态 include 直接维护（每仓一格：`repository` 完整 `.git` URL + `artifact-url` OBS 链接 + `artifact-file` 文件名，YAML 即唯一真源）。每仓一个矩阵 job，步骤链两平台相同：

```text
下载产物（curl 矩阵 artifact-url → artifacts/<artifact-file>，写 $ATOMGIT_OUTPUT）
→ uses openlibing/security-compilation-options-action@v1.0.4
   （artifact-path + artifact-download-url: ${{ matrix.artifact-url }} + repository: ${{ matrix.repository }}）
```

产物由各目标仓自己的流水线构建并上传 OBS；统一 CI 仓只做「下载 → 扫描 → 上报」，因此：不 checkout 目标仓（工作区里没有目标仓源码，也不产生跨仓 token 需求）、不现场构建（100 个仓不重复构建 100 次）、不含 `build-cmd` / `artifact-pattern` 字段，job 用 slim 规格即可。产物链接需要鉴权时在下载步骤自行带入凭证（预签名/带时效链接；**不要把产物桶设为公开读**），插件不接触下载凭证。

模板要点：矩阵字段即「仓库 + 产物」三元组（`repository` / `artifact-url` / `artifact-file`），按需增删即改配置；`artifact-download-url` 与下载用同一个链接（上报的平台下载入口，不必维护两份）；`repository` 缺省时上报工作流所在仓地址（统一 CI 仓形态下即 CI 仓，见 §8.1）；要归因到目标仓**必须显式传**（完整 `.git` URL 或 `owner/name` 短写）；`fail-fast: false` 保证单仓产物缺失不中断其余仓；与度量流水线 cron 错峰调度；无 marker 步骤（网页 job 名拼矩阵值即定位锚点）；一仓多产物时 `artifact-path` 可多行传入。

## 3. 类设计

- **实现口径（2026-12-07 落地修订）**：归因派生逻辑抽为纯函数模块 `src/utils/repository.js`（`extractCleanGitUrl` / `isFullGitUrl` / `isValidRepoShortName` / `extractHostFromGitUrl` / `resolveGitUrl`）；`src/index.js` 仅保留 `getInput('repository')`、入口形态 fail-fast 与 `gitUrl = resolveGitUrl(...)` 一行装配。原设计为「无新增模块」，因 Action 插件仓增量行覆盖率门禁（≥100%，entry 主流程由 E2E 覆盖）需要可直接单测的纯函数边界而拆出，属 Phase 3 工具链口径决定，行为契约与设计一致。`dist/` 用 ncc 重建保持 src/dist 一致。
- **凭证剥离补齐（在既有 Ref #38 基础上）**：多 `@`（密码本身含 `@`）、无 scheme 的 scp 形态 userinfo、query/fragment（`?token=`）三类同样剥除；`ssh://` 端口不用于短写拼接 https host。
- **完整 URL 协议白名单**：仅接受 `https` / `ssh`（含 `git+ssh` / `ssh+git`，scheme 大小写不敏感并统一小写）；`http`、`git`、`git+https` 明确拒绝，`javascript:`/`data:` 等非 git 传输协议同样拒绝；带 query/fragment 的 URL 入口即报错（不静默截断），避免不可控内容进入上报 payload。
- 测试：`test/` 新增 `repository` 覆盖用例（node --test 既有 runner），覆盖：非空覆盖归因（完整 URL / `owner/name` 短写两形态）/ 缺省 = 工作流所在仓地址（2026-12-09 归因口径调整）/ URL 内嵌凭证剥离仍生效（含多 `@`、scp 形态、query/fragment）/ 协议白名单与大小写 / ssh 端口不用于短写拼接。

## 4. 数据模型设计

**不涉及**。无表结构/迁移/schema 变更：上报 payload 字段集不变（`gitUrl/pipelineRunId/runNumber/packageName/packagePath/overviewData/fileDetails/detectionStartedAt/CompletedAt/status/artifactDownloadUrl/pipelineName`），本变更仅扩展 `gitUrl` 的**取值来源**（多仓模式取目标仓值）。

## 5. 性能设计

- **服务端（CCE）**：不涉及。插件运行于 CI runner，无服务部署/副本/限额变化；上报为逐产物单次 POST，分布在矩阵并发窗口内。
- **CI 侧**：每仓一个「下载 + 扫描」轻量 job（无 checkout、无构建），单 job 主要开销是产物下载与 ELF 解析；并发行为同姊妹变更平台基线（GitHub 20 / GitCode 稳态 12-13），矩阵规模由扫描配置决定；slim 规格 runner 即可；与度量流水线 cron 错峰避免同峰争抢 runner。

## 6. API接口设计

- **action.yml 输入契约**：`repository`（v1.0.4 新增，命名对齐 checkout；**缺省空 → 上报工作流所在仓地址（统一 CI 仓形态下即 CI 仓）**，不再推断目标仓；要归因目标仓须显式传）；其余输入（artifact-path/output/package-name/artifact-download-url/scan-options/apig-app-key/apig-app-secret）与输出不变；上报 API（`/action-api/build-artifact/sec-option/report` OIDC 通道 / AKSK 通道）与 payload 契约**不变**。
- **README**：新增「场景四：统一 CI 仓多仓批量扫描（可选）」章节，交叉引用姊妹变更仓的双平台模板用法（GitCode 静态 include 维护 / GitHub repos.json + setup + fromJSON）；既有场景一/二章节不动。docs 仓（GitCode openlibing/docs）插件总览同步版本与用法。
- **兼容矩阵**：

| 使用方式                                                                 | repository | 行为                                                                                                                                                                                                                                                                                                                                                                                  |
| ------------------------------------------------------------------------ | ---------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 存量单仓工作流（v1.0.3 及以前写法；**单仓 = 工作流所在仓即被扫目标仓**） | 缺省       | **取值不变（2026-12-10 核正）**：v1.0.3 注释本意即「上报用 gitUrl：工作流所属代码仓」，`git remote` 只是实现手段；v1.0.4 改用运行上下文，归因对象不变。唯一取值变化的是「目标仓被 checkout 到工作区根 `./`」的反例写法——v1.0.3 会误归目标仓，v1.0.4 归工作流所在仓，属修正（见 §8.4）。证据：v1.0.3 注释语义 + BETA 库 338 行 https/`.git` 核验；存量单仓回归未执行（self-test §5.3） |
| 矩阵模式 · 标准形态（checkout 落工作区根 `./`）                          | 缺省或传   | 缺省 = 工作流所在仓（本场景即 CI 仓）；显式传入则覆盖（完整 URL / `owner/name` 两形态均可）                                                                                                                                                                                                                                                                                           |
| 产物模式（统一 CI 仓，不 checkout 目标仓）                               | 缺省或传   | 缺省 = 工作流所在仓（本场景即 CI 仓）；要归因到各目标仓**必须显式传** `repository`（推荐完整 `.git` URL，短写 host 无 git 上下文时按平台兜底）                                                                                                                                                                                                                                        |

## 7. 安全设计

- **鉴权**：不涉及变化。OIDC/AKSK 上报双通道不动；产物模式不 checkout 任何仓、不需要跨仓 token；产物链接需要鉴权时由下载步骤自行带入凭证（预签名/带时效链接；不要把产物桶设为公开读），插件不接触下载凭证。
- **敏感信息**：`repository` 过既有凭证剥离逻辑（scheme userinfo / scp 形态 / query-fragment 三类）；完整 URL 仅接受 `https` / `ssh`（含 `git+ssh` / `ssh+git`，大小写不敏感），`http` / `git` / `git+https` 及其余协议与 query/fragment 入口 fail-fast，回显前经 `sanitizeRepositoryEcho` 脱敏（剥离 userinfo / query / fragment），不把凭证带入日志；插件日志无新增敏感输出。
- **硬编码**：无新增硬编码地址/凭证；cicdUrl 沿用既有（gitleaks:allow 已登记）。
- **审计日志**：不涉及。归因审计链由 payload `gitUrl` + detailLink 承载（既有机制）。
- **输入校验**：`repository` 是数据字段（不上 run:），信任级别与既有 gitUrl 相同，入口校验完整 URL / `owner/name` 短写两形态；模板不含任何 `run:` 类仓库属性输入（2026-12-08 产物模式：不构建、不 checkout）。

## 附录A 风险与开放问题

| 风险                                                                                                                                                  | 缓解                                                                                                                                                                                                                                                                                                                                              |
| ----------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ~~`build-cmd` 含 YAML 特殊字符导致错位~~（2026-12-08 不适用：模板不构建）                                                                             | 模板为固定结构、值仅经 with/run 插值（GitCode 手工维护同样规则）；GitHub setup job 对 repo/branch 白名单校验，build-cmd 值按字符串块标量维护                                                                                                                                                                                                      |
| 构建时长超平台单 job 上限（GitHub 6h）                                                                                                                | 不适用（2026-12-08：模板不构建，产物由各仓自己的流水线产出）                                                                                                                                                                                                                                                                                      |
| large runner 供给不足导致排队                                                                                                                         | 不适用（模板用 slim runner 做下载 + 扫描）；矩阵规模由扫描配置决定，与度量流水线错峰                                                                                                                                                                                                                                                              |
| 后端对 `gitUrl ≠ CI 仓` 的接受度                                                                                                                      | payload 契约不变，gitUrl 为数据字段；E2E 后 BETA 只读库核验上报行；异常再评估（不阻塞插件开发）                                                                                                                                                                                                                                                   |
| 一仓多产物 `artifact-path` 多行写法平台差异                                                                                                           | 姊妹变更 tasks 4.4 一并 E2E 实测（$ATOMGIT_OUTPUT 多行分隔符写法）                                                                                                                                                                                                                                                                                |
| ~~checkout `repository` 裸仓名 fetch 失败~~（2026-12-08 不适用：模板不 checkout）                                                                     | 已实证规避：GitCode 模板 `repository` 直存完整 `.git` URL 直传（v1/v3 失败 → v4 全绿，姊妹变更附录 A）；矩阵直存完整 URL 后无需 `format()` 构造；公开仓匿名，列表含私有仓时统一写 token 行（对公开仓同样有效）                                                                                                                                    |
| **GitCode 运行时 token 不能跨仓（`permissions: repository: read`）**（2026-12-08：产物模式无跨仓 checkout，本风险不适用；仍作为源码扫描形态结论保留） | 已实证（姊妹变更探针 run `8cda79a3`）：CI 注入 token 仅对本流水线所在仓可用，访问同组织其他私有仓失败（匿名/带 token 均失败）。故私有目标仓必须在 checkout 显式传 PAT（`token: ${{ secrets.GC_TOKEN }}`），不可依赖 CI token                                                                                                                      |
| GitCode checkout `path` 缺省落点 / tag/commitId 扫描                                                                                                  | 已随姊妹变更 E2E 验证（run `17a2b71d`，2026-12-07）：path 缺省落点 = `worker_dir` 下以 CI 仓 `org/repo` 命名的工作区根目录（与 `./` 语义一致，模板维持 path 缺省不写）；`ref` 三形态（分支/tag/裸 sha）checkout 全走通——tag 回落 `refs/tags` 检出、sha 直接按裸 sha fetch（服务端支持）。姊妹仓插件归因新推断链复核后同步；本仓结论与模板形态不变 |

## 附录B 测试策略

1. **单元测试**（node --test，沿用 test/ 结构）：`repository` 非空覆盖（完整 URL / `owner/name` 短写两形态）/ 缺省 → 工作流所在仓地址（**不再**走目标仓 `git remote` 推断）/ 凭证剥离仍生效。
2. **本地模拟 CI**：ncc 重建 dist 后，`INPUT_REPOSITORY` 环境变量（getInput 已兼容连字符/下划线两种形态）直接 `node dist/index.js`，校验日志与 payload 组装。
3. **E2E 双平台（2026-12-08 产物模式）**：GitCode security-scan-test 用 `multi-repo-sec-option-artifact.yml`（matrix 两仓：`repository` + runner 自带 ELF 打包后上传/下载模拟 OBS 产物 + `artifact-url`/`artifact-file`），**无 checkout、无构建、无 token**，插件 `repository` 显式传；验证点：每仓独立 job、产物下载成功、扫描与上报成功、日志 `gitUrl` = 目标仓、BETA 只读库核验上报行 `git_url` 正确。GitHub openlibing-metrics-test 的动态矩阵形态（repos.json + setup + fromJSON）随姊妹变更同日验证。
4. **覆盖率**：Action 插件仓增量行覆盖率 ≥100%（node --test 覆盖率导出；工具链口径 Phase 3 定，必要时 dev-only 引入转换工具，不影响运行时依赖）。

## 设计自检核对表（requirement-design-check）

影响仓清单：

- `security-compilation-options-action`：需代码改动（action.yml、src/index.js、README、dist 重建）
- `code-metrics-action`：需代码改动（姊妹变更；共享资产 examples/（GitCode 静态模板 + GitHub 动态模板 + repos.json 格式）权威在此）
- `docs`（GitCode openlibing/docs）：需文档改动（插件总览版本表 + 多仓配置模式说明）
- `openlibing-docs`：需文档改动（本 spec 归档，走 docs PR）
- `openlibing-gateway` / `openlibing-framework` / `openlibing-common`：**依赖但无需改动**（依据：已读上报链路——插件经华为云 APIG 直达 cicd 服务内部接口，不经 gateway 路由/菜单/鉴权链；无新增接口路径、无共享表变更）
- `openlibing-cicd`（上报消费方）：**依赖但无需改动**（payload 契约不变，gitUrl 为既有数据字段按值归因；BETA 只读核验列入测试策略）

| 检查项                     | 结论   | 依据或原因                                                                                                          |
| -------------------------- | ------ | ------------------------------------------------------------------------------------------------------------------- |
| 0.x 架构与跨仓影响面       | 符合   | 影响面清单如上；无新增接口/表/中间件/部署项                                                                         |
| 1-2 筛选/排序/分页能力     | 不适用 | 非 CRUD 接口需求；action 输入为标量参数                                                                             |
| 3 二级页面链接直达         | 不适用 | 无页面改动；detailLink 服务端单点拼装链路不变                                                                       |
| 4 接口复用三问             | 符合   | 无新增后端接口；插件输入为最小参数集（1 个）                                                                        |
| 5 批量支持                 | 符合   | 多产物单 job 既有；多仓由 workflow matrix 承载                                                                      |
| 6 身份参数注入             | 不适用 | 机机链路，无用户身份参数                                                                                            |
| 7-9 主键/索引/存量数据取值 | 不适用 | 无新表、无 schema/默认值变化；存量上报行为不变                                                                      |
| 10 可扩展性                | 符合   | `repository` 命名与 checkout 对齐（完整 URL 与 `owner/name` 短写均可）；未来无需改插件即可换扫描范围                |
| 11-12 口径一致性           | 符合   | gitUrl 派生单点变量，payload 全链路同源                                                                             |
| 13 接口授权校验            | 不适用 | 无面向用户的资源接口；输入信任边界 = 统一 CI 仓维护者                                                               |
| 14 敏感数据全链路          | 符合   | repository 过凭证剥离；token 仅存 workflow secrets；日志无新增敏感输出                                              |
| 15 回调/幂等               | 符合   | 上报链路无变化；无新增回调                                                                                          |
| 16 容量上限                | 符合   | 产物解压深度/大小限制既有；矩阵规模由扫描配置决定（GitCode include / GitHub repos.json），构建 job 超时风险见附录 A |
| 17 内部/机机接口           | 符合   | 上报通道鉴权/签名不变；新输入不新增攻击面                                                                           |
| 18 状态字段自愈            | 不适用 | 无状态机字段                                                                                                        |

## 8. v2 修正：`repository` 改为可选，缺省归工作流所在仓（2026-12-09；CI 仓为其中一种形态）

### 8.1 变更

- `action.yml` 的 `repository` 保持可选语义，描述改为「不传时归到工作流所在仓」；`src/index.js` 入口在 `repository` 为空时**不再执行 `git remote` 推断**，直接用工作流所在仓地址（`ATOMGIT_REPOSITORY` / `GITHUB_REPOSITORY`，host 取 `ATOMGIT_REPOSITORY_URL` / `GITHUB_SERVER_URL`）。
- 上报 `gitUrl` 统一归一为 `https://<host>/<owner>/<name>.git`：显式 `repository` 的 ssh / scp / 无 `.git` 形态同样转换（后端 `repo_info` 以 `.git` 结尾登记、sec-option 按 `git_url` 精确等值，缺后缀会「上报成功但列表查不到」）。
- `owner/name` 短写的 host 无条件取工作流所在仓 host（不再受显式/隐式分支影响）；错误回显剥离 `token@host/…` 前缀。
- **协议白名单收窄（2026-12-09 复审）**：仅接受 `https` / `ssh`（含 `git+ssh` / `ssh+git`，scheme 大小写不敏感并统一小写）；`http`、`git+https`、`git` 明确拒绝并回显脱敏值（剥离 userinfo / query / fragment）——GitCode 未提供 http 克隆入口，不再为统一端口规则兼容 http。
- **端口规则随之简化**：`https` 保留显式端口；`ssh` 与 `git+ssh` 丢弃显式端口（SSH 默认 22），避免把「脚本形态远程」原样拼成不可达链接。

### 8.2 验证

| 项                                     | 结果                                                                                                                                                    |
| -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 单测                                   | `node --test` 18/18 通过                                                                                                                                |
| 增量覆盖率                             | 行覆盖 **100%**（插件仓门槛）；`repository.js` 行 100% / 分支 96.83%                                                                                    |
| E2E（run `c1c19213`，不传 repository） | 两个 job 的 `gitUrl` 均为 `https://gitcode.com/openlibing-test/security-scan-test.git`（CI 仓）；recordId `2130511142836113408` / `2130511131620544512` |
| 交付                                   | PR https://gitcode.com/openlibing/security-compilation-options-action/merge_requests/51（`7c9f3bd` → `5843f1f` → `82f2867` → `19895f8`）                |

### 8.3 位数 / 编译选项策略按版本绑定（2026-12-09 用户口径修正）

- **结论**：扫描输出与被扫描版本天然绑定——扫 vX 的产物，就必须用 vX 的位数策略（如 x86_64 / aarch64 及其编译选项基线）去判定；用别的版本策略判定 vX，结论没有意义。
- **配置形态**：策略跟着版本走。矩阵每格 = 「仓库 + 产物（含版本）+ 该版本策略」，`scan-options` / 位数策略随条目传入，插件原样透传给扫描器，不跨版本合并、不做并集或去重。
- **修复语义**：某版本只要按该版本配置了正确策略，它的报告就是可修复的完整报告；不存在「某位在别的版本缺失 → 该版本不可修复」的推导。
- **模板要求**：模板注释明确「同一产物的不同版本是不同条目，各自携带本版本策略」；升级版本时新增条目（或改该条目的 artifact 与策略），不复用旧版本的策略值。

### 8.4 归因口径措辞泛化与兼容性核正（2026-12-10 用户口径）

- **语义定义**：本需求的缺省归因对象是**工作流所在仓**（本次运行所属仓）。「统一 CI 仓」只是它的一种形态——工作流恰好放在统一 CI 仓时，表现为「归到 CI 仓」；工作流放在任一业务仓时，归到该业务仓。
- **代码/文本收尾**：`resolveCiRepositoryUrl` → `resolveWorkflowRepositoryUrl`、`resolveCiHost` → `resolveWorkflowHost`；缺省日志 `repository 未提供，扫描结果归到工作流所在仓: …`；`action.yml` 与 README 同步措辞。行为、`repository` 契约、归一化规则、回落链不变。
- **兼容性核正**：上表「存量单仓工作流」原标「行为变更（2026-12-09）」，按实际取值核正为**取值不变**——对「工作流所在仓 = 被扫目标仓」的常规单仓写法，v1.0.4 上报值与 v1.0.3 一致；唯一取值变化出现在「目标仓被 checkout 到工作区根」的反例写法（v1.0.3 误归目标仓 → v1.0.4 归工作流所在仓），须在 release notes 明示。
- **证据边界**：上述「取值不变」由 v1.0.3 注释语义、归一化规则与 BETA 库 338 行（https + `.git`）核验支撑；缺省归因（新语义）E2E 已补（run `c1c19213`，见 §8.2），该 E2E 不与 v1.0.3 上报值对照，不构成「取值不变」的等值证明；**存量单仓 nightly 回归仍未执行**（self-test §5.3 / archive §4），release notes 引用「取值不变」时须注明该前提与「目标仓 checkout 到工作区根」的反例写法；self-test §5.3 的三项待补（多行 `artifact-path`、`$ATOMGIT_OUTPUT` 多行、存量回归）由开发补齐后再更新本节。
- **证据**：提交 `ce656f2`（fork `feat-multi-repo-scan`，命名收尾）→ 新 PR #52 基于 `ab09229`（!51 合入后 master）carry 该提交；`node --test` 18/18、`repository.test.js` 10/10；E2E 在 `ab09229` 上执行（命名前后行为一致）。
