# code-metrics-action — AI 协作经验记忆

## 多仓归因契约（v1.0.7 起）

- 三个可选输入与 checkout 参数同名：`repository` / `ref` / `path`；**推断优先、输入仅覆盖**——全缺省且单仓自扫时行为与 v1.0.6 等价。
- `repository` 两形态：完整 `.git` URL（GitCode 直接 `${{ matrix.repository }}` 透传）与 `owner/name` 短写（GitHub checkout 只接受短写，插件按扫描根 remote host 拼完整 URL）；残缺 URL（`https://`、`host/owner` 无仓名）入口即 fail-fast。
- `ref` 三形态：分支 / tag / commitId（与 checkout 语义对齐）；显式传值短路推断链。
- `commitId` **无条件**取扫描根 `git rev-parse HEAD`（取不到回落平台 sha）；单仓模式该值与平台 sha 同值，零回归。CI 平台的 `*_SHA` 是流水线所在仓的提交，多仓模式下必然错值。
- **归因门控 fail-closed**：tag 名始终归因（保持 v1.0.6）；短 sha 仅在多仓/目标仓模式启用——`repository` 显式提供，或扫描根 remote 可解析为**完整 URL** 且 ≠ 流水线所在仓。仅 `path` 显式**不算**多仓信号；remote 不可解析（本地路径 / `file://` / 非标准 scp）或平台仓标识非 `owner/repo` 形态时保守按单仓处理。单仓 `pull_request` 事件 detached HEAD 无精确 tag 时仍回落平台目标分支。

## GitCode Actions 平台陷阱（均已实测）

- **runner 会注入 `action.yml` 的 default**：输入 default 写 `'./'` 会短路「缺省即推断」派生链（run `ef84f2cb` / `1494781437` 失败，`1fcdf07` 修复）。结论：可选输入 default 一律留空，插件内把 `'./'` / `'.'` 归一化为未提供。
- **job / step 的 `name` 禁 `${{ }}` 表达式**（workflow_dispatch 400）；`run` / `with` 块可用 matrix 与 `format()`。
- **无 `fromJSON`，`strategy` 处 `needs` 上下文不可用** → 统一 CI 仓动态矩阵不可行，静态 `matrix.include` 是唯一可行形态。
- checkout `path` 缺省落点 = `worker_dir` 下以 CI 仓 `org/repo` 命名的目录（checkout 前清空，之后 `.git` 即目标仓），与 GitHub `./` 语义等价。
- **job 级隔离**：每 matrix job 独立 k8s pod（namespace octopus），多 job 同 checkout 到 `./` 不共享目录。
- **`permissions.repository: read` 仅授予流水线所在仓的读权限**（探针 run `8cda79a3`：本仓 OK，同组织另一私有仓匿名与带 token 均 403）→ 目标仓含私有仓时 checkout 必须显式 `token: ${{ secrets.<PAT> }}`，公开仓可匿名。

## GitHub Actions 平台陷阱（均已实测）

- `actions/checkout` 的 `repository` **不接受完整 URL**（run `47738529594` 三个 job failure）→ 统一传 `owner/name` 短写（host 由 `githubServerUrl` 拼接）。
- **私有仓 action 不能跨仓远程 `uses`**（Set up 阶段解析失败，run `47734118263`）→ 先把插件仓 checkout 到本地固定路径，再本地 `uses: ./.xxx` 引用。
- checkout `ref` 传空串 = 免 ref、原生检出默认分支（run `47083964217`）；显式 40 位 sha 按裸 sha fetch + checkout 可走通。
- job `name` 支持表达式：`name: scan-${{ matrix.repo_name }}` 只展示仓名，避免自动追加全部矩阵值（run `47745666035`）。

## 服务端约束（非插件缺陷，勿当 bug 修）

- 非分支名 ref（tag / commitId）上报返回「当前分支未录入 openLiBing 平台」提示、不建记录：系统按分支维度归档，需平台侧先建立该 ref 的分支视图；插件侧 `gitUrl` / `branchName` / `commitId` 归因已正确（run `233e63eb`）。

## 工程 / 构建

- `dist/` 由 `npm run package`（ncc）生成；改 `src` 必须重建 `dist`，src 与 dist 一致性是提交门禁项（v1.0.7 为 2328kB）。
- jest `collectCoverageFrom` **排除 `main.ts`** → 新增逻辑必须独立成 `src/utils/*.ts` 纯函数才能计入覆盖率（Action 插件仓增量行覆盖率门禁 100%）。
- 归因字段传递链：`scanner → CoderepoUploader`；payload 字段名不变，仅取值来源扩展，后端无契约改动。
