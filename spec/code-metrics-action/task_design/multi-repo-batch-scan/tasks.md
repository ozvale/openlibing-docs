# tasks：多仓批量并发代码度量扫描（multi-repo-batch-scan）

> 分支：`feat-multi-repo-scan`（基于 `upstream/master` @ 0e68ebf 创建；remote 已规范化，本地 master 与 upstream/master 同点）
> 目标版本：v1.0.7

## 0. 前置（P2 编码开始前）

- [x] 0.1 remote 规范化（用户已批准，2026-12-03 执行完毕）：`origin`=个人 fork（唯一可写）、`upstream`=主仓（push=no_push_allowed）、`github`/`scansrc` 均 no_push_allowed（E2E 推 GitHub 镜像时临时放行、推完复位）
- [x] 0.2 分支重建：reset 到 `upstream/master` 干净重建（cb77100 生成器版已弃置）；编码提交 b764e90 → 修复提交 1fcdf07，均已推 fork 与 GitHub 镜像

## 1. 插件改造（code-metrics-action）

> **历史中间形态说明（2026-12-07 五点修订后作废）**：1.1-1.3 与 3.1-3.3 记录的是初版实现（输入名 `repo-url`/`repo-branch`/`scan-root`、path 缺省按 repo-url basename 派生子目录、commitId 仅 repo-url 非空时取扫描根 HEAD、10 用例 / 92 tests）。**终态以 6.1-6.7 为准**：输入名 `repository`/`ref`/`path`、不再做 basename 派生、commitId 无条件取扫描根 HEAD、105 tests。保留原记录仅作演进留痕。

- [x] 1.1 `action.yml`：新增 `repo-url` / `repo-branch` / `scan-root` 三个可选输入（**default 全部留空**——GitCode runner 会注入 default，`'./'` 默认值会短路派生链，附录A 实测，1fcdf07 修复），description 写清覆盖语义与 commitId 派生规则；版本号 1.0.6 → 1.0.7
- [x] 1.2 `src/main.ts`：
  - [x] `sourceDir` 三段派生（scan-root 归一化 `'./'`/`'.'` 后非空 → resolve+存在性校验；否则 repo-url 非空 → basename 去 `.git`；否则 `'./'` 现行为）——派生逻辑提取为 `src/utils/multiRepo.ts` 纯函数（jest collectCoverageFrom 排除 main.ts，新逻辑必须独立模块才能计入覆盖率）
  - [x] `repo-url` 非空时 `gitUrl` 覆盖（过 `extractCleanGitUrl` 凭证剥离，与推断值同口径）
  - [x] `repo-branch` 非空时 `branchName` 覆盖（优先级最高）
  - [x] `repo-url` 非空时 `commitId` 优先 `git rev-parse HEAD`（cwd=`findGitRoot(sourceDir) || process.cwd()`），失败 warning 回落 `ciEnv('sha')`
- [x] 1.3 日志行补充：`scan-root` / `repo-url`（过 sanitize）输出，便于排查归因异常（多仓模式额外打印 targetHeadSha 探测 warning）
- [x] 1.4 `README.md`：输入表新增三输入；新增「统一 CI 仓多仓批量扫描」章节（GitCode 静态 include 直接维护 + GitHub repos.json/动态矩阵双平台用法 + GitCode 默认分支注册提示）；既有 uses 引用升 @v1.0.7

## 2. 统一 CI 仓资产（双平台示例模板，按平台各用最优形态）

> 注：2.x 的 examples/ 文件未随本编码轮落仓——测试仓（security-scan-test / openlibing-metrics-test）中的 workflow 已是实测过的权威形态，examples 收敛随 Phase 4.5 发布收尾轮统一落仓（与 README 章节联动，避免双处维护漂移）。spec 附录B 与 supplement 为设计权威。

- [ ] 2.1 `examples/multi-repo-metrics-scan.gitcode.yml`：静态 include 模板样例（`repository`=完整 `.git` URL + `ref`（分支/tag/commitId）两字段直存、`path` 可选缺省不写，字段名与 checkout 参数一致；checkout/插件直接 `${{ matrix.repository }}` 引用（2026-12-07 五点修订定稿，不再 format() 构造）；公开仓匿名；头部注释写清「扫描范围在此直接维护」与默认分支注册提示；插件输入全缺省走推断（可注释示例显式透传形态））
- [ ] 2.2 `examples/multi-repo-metrics-scan.github.yml` + `examples/repos.json`：动态矩阵模板样例（setup job checkout 本仓 → 内联 `node -e` 解析 + repository/ref 白名单与非空校验 → 派生 `repo_name` 展示名 → `$GITHUB_OUTPUT` 裸条目数组；scan job `matrix.include: ${{ fromJSON(needs.setup.outputs.matrix) }}`；`repos.json` 条目字段与 checkout 键名一致（`repository` 存 owner/name 短写、`ref` 存分支/tag/commitId）；改配置只动 repos.json；**正式样例按公开插件仓：远程 uses、目标仓不传 path、插件输入全缺省，与 GitCode 版同形；私有插件仓本地引用形态仅作 supplement 附注**）
- [ ] 2.3 模板硬约束自检：无 `max-parallel`、无 job/step name 表达式（**GitHub 除外：scan job 显式 `name: scan-${{ matrix.repo_name }}`**）、无 marker 步骤（2026-12-07 用户确认双平台去除）、`fail-fast: false`、GitCode cron 6 段 / GitHub 5 段、**GitCode 版 matrix 直存完整 URL（2026-12-07 用户定稿：job 名带 URL 已知悉接受）**、path 缺省不写（checkout 落 ./，job 级隔离）

## 3. 测试（P3，全部为提交推送前置）

- [x] 3.1 jest 单测（`test/multiRepo.test.ts` 10 用例）：三输入缺省回归；覆盖优先级矩阵（含 scan-root 缺省 basename 去 `.git` 派生、`'./'`/`'.'` 注入归一化）；commitId 派生分支；全套 14 suites / 92 tests 全绿
- [x] 3.2 增量行覆盖率：`multiRepo.ts`（全部新逻辑）Stmts/Branch/Funcs/Lines **100%**；`main.ts` 接线行为不计入（jest collectCoverageFrom 既有排除约定，仓口径如此），以 `node dist` 冒烟字段级断言替代验证（正例三输入派生 + 负例 scan-root 不存在报错）——测量限制已如实说明
- [x] 3.3 `npm run package` 重建 dist（2317kB）；`node dist/index.js` + `INPUT_*` 环境变量本地模拟 CI（多仓正例 + 缺省回归 + scan-root 负例三组冒烟全过；GitCode default 注入形态 `INPUT_SCAN_ROOT='./'` 复现与修复验证）
- [x] 3.4 pre-commit 全部 Passed（b764e90 与 1fcdf07 两轮提交均过，remote hook PASSED）
- [ ] 3.5 本地预检视（多子代理多轮，末轮零新增意见）
- [ ] 3.6 GitHub 模板 `branch` 缺省实现形态实测定稿：a) setup job 预解析（ls-remote / REST default_branch）填值 vs b) checkout `ref` 空串原生回退（免 ref 检出默认分支已实测可行，run `47083964217`）——选定后更新 examples GitHub 模板与 README

## 4. E2E 双平台联调（推送后）

- [x] 4.1 GitCode security-scan-test：静态 include multi-repo workflow 合入 main（125872e → 82aca3c → bbf1cdf → 281e9ff）→ dispatch run `b0a1f8a3` **全绿**：sourceDir=basename 派生、gitUrl/branchName/commitId=目标仓真实值（0e68ebf3/c347b93）、OIDC 上报成功 recordId+detailLink、真实度量值（Avg LOC 16.3/22.58）。前两轮（ef84f2cb/1494781437）暴露 GitCode default 注入陷阱 → 1fcdf07 修复。repo 完整 URL 双域名验证（82aca3c）：run `4d9a15d2` 两 job 分域名全绿。无 marker 形态（bbf1cdf）：run `cd5caca3` 全绿。**矩阵短名 + format() 中间形态**（281e9ff，2026-12-07 用户要求 GitCode job 名去 URL；后被「matrix 直存完整 URL」取代，见 6.4）：run `1a97dd6b` **全绿**——矩阵值仅 owner/name/branch/path 短名，URL 由 with 块 `format()` 构造，checkout/插件归因/度量/recordId（2129793692739063809/2129793692260913153）逐项正确，网页 job 名素材无 URL
- [x] 4.2 GitHub openlibing-metrics-test：repos.json + setup + fromJSON 动态 workflow（test-multi-repo-dynamic 分支 9067057 → 57fecfc → 902facb）push 触发 run `47734343069` **全 job success**（含 checkout-plugin 私有插件仓本地引用模式修正；首轮 47734118263 证实远程 uses 私有仓不可行）。**repo 完整 URL 形态**（8f3a48c/57fecfc）：run `47738529594` checkout-target 三 job failure（完整 URL 直传 actions/checkout 不被接受，附录A）→ setup 派生 repository 短写字段后 run `47738777218` **全 job success**。**无 marker + job 名只展示仓名最终形态**（用户 2026-12-07 要求，a3be684 → 6e6b19f）：矩阵改 `repo_name` 键（=path 仓名约定校验）→ run `47745538015` 全绿；加 `name: scan-${{ matrix.repo_name }}` 显式 job 名 → run `47745666035` **全 job success**（job 名仅 `scan-code-metrics-action` 等仓名，URL 与其余矩阵值不再显示）。**matrix.include 裸数组形态**（d7ab03c）：run `47816650352` 全绿。**公开插件仓终态**（b59017c，插件仓临时公开 → 远程 uses + 目标仓不传 path + `repos.json` 字段改 `repository`/`ref`）：run `47817821487` setup + 3 矩阵 job **全 success**，逐 job 归因核验通过（短 sha 条目 `branchName=713991a` 走推断链）
- [x] 4.3 归因核验（口径修正）：E2E 上报走生产 APIG 端点，BETA 只读库无这批记录（最新停在 12-01）→ **BETA 核验不适用**；证据 = 插件日志字段级输出（payload 同源变量）+ 服务端 recordId/detailLink 回执（GitCode run3 两 recordId 已取）
- [ ] 4.4 存量单仓工作流回归（v1.0.7 缺省输入跑一次既有 workflow——security-scan-test 的 code-metrics-action.yml 夜扫即存量形态，可作回归观察点）

## 5. 收尾（P4/P5）

- [x] 5.1 业务 PR 已创建：https://gitcode.com/openlibing/code-metrics-action/pulls/61（关联 Issue #89；R1-R7 轮次记录与六步闸门证据均写入 PR 描述）
- [ ] 5.2 版本 tag v1.0.7 与 dist 发布（**须用户单独授权**）
- [x] 5.3 spec 增量归档 docs PR：https://gitcode.com/openlibing/openlibing-docs/merge_requests/1526；`spec/code-metrics-action/ai_memory.md` 已沉淀（default 注入陷阱 / job name 禁表达式 / checkout 短写 / CI token 不跨仓 / job 级隔离 / 服务端分支视图约束等已验证经验）

## 6. 五点修订工作项（2026-12-07 用户修订，design.md v6；1.x 已完成项为修订前实现，须按下表返工）

- [x] 6.1 输入名对齐 checkout：`action.yml` 三输入改名 `repository` / `ref` / `path`（键名与 checkout `with:` 一致；default 仍全部留空），description 同步两形态/三形态语义与推断优先规则；`main.ts`/`multiRepo.ts` 读取键与派生链同步（§2.2 新派生：path 缺省 './' 不再按 repo-url basename 派生；commitId 无条件 rev-parse HEAD；ref 推断链加 tag/commit 形态；repository 短写拼 host）——commit `e5c8b3a`（推 fork origin）；README 输入表与双平台示例同步终态
- [x] 6.2 单测用例更新（`test/multiRepo.test.ts`）：改名适配 + 新增 repository 两形态（完整 URL/短写拼 host）、ref 三形态推断（分支/tag/commit）、commitId 无条件 rev-parse HEAD（单仓同值回归）用例——99 tests 全绿，`multiRepo.ts` 覆盖率 100%（Stmts/Branch/Funcs/Lines）
- [x] 6.3 dist 重建 + 本地 `node dist` 冒烟（三输入全缺省推断形态 + 显式覆盖形态 + GitCode default 注入归一化回归）——2319kB；四组冒烟（显式覆盖 / 全缺省 + `INPUT_PATH='./'` 注入归一化 / repository 短写拼 host / path 不存在 fail-fast）全部通过
- [x] 6.4 E2E 用例 ①：**最终形态复核**——GitCode security-scan-test 矩阵直存完整 URL + checkout/插件零 path + 插件输入全缺省（commit 7c33c47，run `17a2b71d` 四 job 全绿）：gitUrl/branchName/scanRoot 推断即目标仓、OIDC 上报成功（recordId 2129865409624821762 等）；终态全链已在 3b 轮（run `233e63eb`）用新实现复核
- [x] 6.5 E2E 用例 ②③：**tag / commitId 扫描**——checkout 层（run `17a2b71d`）与新推断链终态（run `233e63eb`，插件 `e5c8b3a`）：tag 条目 `branchName=v1.0.6`、sha 条目 `branchName=<短 sha>`（修正旧链回落平台分支的错值）、`commitId` 恒为被扫 commit；tag/sha 上报返回「分支未录入平台」提示属服务端分支视图约束（设计附录C 已记录）
- [x] 6.6 E2E 用例 ④：**GitCode checkout `path` 缺省落点**（run `17a2b71d`）——落点 = `worker_dir` 下以 CI 仓 `org/repo` 命名的工作区根目录（checkout 前清空、之后 `.git` 即目标仓），与 GitHub `./` 语义一致：模板维持 path 缺省不写，无需兜底回填（附录A 新行已记录）
- [x] 6.7 GitHub 侧最终形态同步（ref 缺省/tag-commit 同语义 + repository 短写推断）E2E 一轮——test-multi-repo-dynamic commit `22f59c2`，run `47791622359` setup + 3 矩阵 job 全 success：短写拼完整 URL 归因、`ref` 分支/40 位 sha 直传、`commitId` 无条件扫描根 HEAD、OIDC 上报成功
- [x] 6.8 修订完成后重跑 3.5 本地预检视与六步闸门重检（新 commit 触发 G2 轮）——本地预检视 R1-R7 多子代理并发多轮，R7 纯复检零新增意见收敛（R1 1/4、R2 1/4、R3 1/2、R4 0/1、R5 0/0、R6 0/1、R7 0/0/0）；修复 commit `b5301ed`/`7659ad8`/`2030c0a`/`cbec860`/`a892562`/`ea6275b`；六步闸门：typecheck 通过、jest 14 suites/105 tests 全绿、dist 重建与提交一致（ncc 2328kB）、`multiRepo.ts` 覆盖率 100%、pre-commit 通过、secret_scan 未命中（5 文件）
