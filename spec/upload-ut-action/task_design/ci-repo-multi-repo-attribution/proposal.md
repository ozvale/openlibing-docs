# proposal：upload-ut-action 支持统一 CI 仓多仓批量上报

- 关联业务 Issue：[openlibing/upload-ut-action#37](https://gitcode.com/openlibing/upload-ut-action/issues/37)
- 关联业务 PR：[#27](https://gitcode.com/openlibing/upload-ut-action/pull/27)（已合入，tag `v1.0.3`）
- FE 需求：openlibing插件支持CI仓配置运行

## 背景

平台已支持「统一 CI 仓多仓批量扫描」形态（`code-metrics-action` v1.0.7、`security-compilation-options-action` v1.0.4、`upload-sarif-action` v1.0.3 已按此改造）。`upload-ut-action` v1.0.2 的归因字段全部取自平台上下文（`ATOMGIT_*` / `GITHUB_*`）：在一个 CI 仓用 `strategy.matrix` 并发处理多个目标仓时，每个 job 的覆盖率都会被记到 CI 仓名下，OBS 路径仓名也取 CI 仓，平台侧无法区分目标仓。

## 目标

1. 在统一 CI 仓里用一个 matrix 并发上报多个目标仓的 UT 覆盖率，每个 job 的 `gitUrl` / `branchName` / `commitId` 与 OBS 路径仓名归因到该 job 的目标仓；
2. 单仓存量用法零回归：三个新输入全缺省时，payload 与 OBS 对象键与 v1.0.2 逐字段一致；
3. 与 `code-metrics-action` v1.0.7 的 ref 口径保持一致：只接受分支名，tag / commitId 不上报。

## 范围

| 项   | 内容                                                                                                                                 |
| ---- | ------------------------------------------------------------------------------------------------------------------------------------ |
| 输入 | 新增 `repository` / `ref` / `path` 三个可选输入（命名对齐 `actions/checkout`）                                                       |
| 归因 | 新增 `src/utils/attribution.js`（编排）、`refKind.js`（ref 判定）、`gitRun.js`（git 执行器）、`repository.js`（仓库身份与 OBS 仓名） |
| OBS  | 多仓对象键在 `runId` 后追加 owner 段；单仓不变                                                                                       |
| 文档 | README「统一 CI 仓多仓模式」章节、`action.yml` 输入说明                                                                              |
| 不做 | 不改变回调协议字段、不改变单仓键结构、不引入网络 git 调用                                                                            |

## 验收标准

1. 三输入缺省、单仓自扫：标准 JSON 与 OBS 路径与 v1.0.2 逐字段一致（对象键逐字符相同）；
2. 显式 `repository`：`gitUrl` / OBS 仓名归因到目标仓，仓名段仍为纯仓名（不并入 owner）；
3. 多仓矩阵：对象键在 `runId` 后带 owner 段，不同 owner 的同名仓得到不同键与不同回调 `obsUrl`；
4. 源码模式：扫描根即目标仓工作副本时 `commitId` 取目标仓 HEAD；跨主机同名仓不互相借用；
5. `ref` 为分支名：归一后上报；`ref` 为 tag / commitId / 非法 / 有工作副本但本地查不到：完成扫描后跳过 OBS 上传与回调（`result=success`），日志给出原因；
6. 产物模式（无目标仓工作副本）：分支按声明值 best-effort 上报并告警「未能本地校验」；
7. 单测 + 增量行覆盖率 100%（Action 插件仓门槛）。

## 风险与对策

| 风险                                                       | 对策                                                                                                 |
| ---------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| 不同 owner 的同名仓在矩阵里算出同一对象键，后写覆盖先写    | 多仓键追加 owner 段（见 design §4）                                                                  |
| 猜 tag / commitId 所属分支导致覆盖率挂错分支               | 按 v1.0.7 口径跳过上报，不猜（见 design §3）                                                         |
| 凭证随 git 报错或仓库 URL 进日志                           | 仓库 URL 走 `extractCleanGitUrl` + `describeRepoRef`，其余日志走 `scrub` / `logSafe`（见 design §6） |
| `path` 指向子目录时相对 `report_path` 找不到报告、静默成功 | 报告扫描按「工作目录 → 扫描根」回退（见 design §5）                                                  |
