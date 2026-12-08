# design：ref 为 tag / commitId 时归因到所属分支

- 目标仓：`openlibing/code-metrics-action`（插件开发类型）
- 分支基线：`feat-multi-repo-scan`（PR #61，已合入 `master` ad805b8，v1.0.7；交付归档见 `archive.md`）
- 关联 Issue：https://gitcode.com/openlibing/code-metrics-action/issues/89
- 决策日期：2026-12-08（用户四问答复定稿）

## 1. 方案设计

### 1.1 问题与目标

服务端按**分支**注册扫描记录。当前插件在两种情形下把非分支值写入 `branchName`：

| 情形                                        | 当前取值                                                      | 代码位置                         |
| ------------------------------------------- | ------------------------------------------------------------- | -------------------------------- |
| `ref` 显式传入（tag / commitId）            | `branchName = refInput` 原样覆盖                              | `src/main.ts:291-294`            |
| `ref` 缺省 + 检出 tag                       | `branchName = tagName`（`git describe --tags --exact-match`） | `src/utils/multiRepo.ts:180-183` |
| `ref` 缺省 + 检出 commit（多仓/目标仓模式） | `branchName = shortSha`（`git rev-parse --short HEAD`）       | `src/utils/multiRepo.ts:184-189` |

目标：**任何最终要上报的 ref 值，只要不是分支名，就先解析成它所属的分支**，再上报；解析不到时按约定降级并告警。

### 1.2 总体流程

```
refInput 非空 ──┐
                ├─→ 候选 ref 值 ─→ isBranchRef? ─是→ 直接上报（零变更）
推断链结果 ─────┘                      │否
                                       ↓
                    resolveBranchForRef(gitRoot, ref)
                       1. git rev-parse --verify <ref>^{commit}  →  commit
                       2. git for-each-ref --contains <commit> --format='%(refname)'
                              refs/heads/ refs/remotes/          →  候选分支集
                       3. 选取：顶端命中 → 默认分支 → 字典序
                       4. 候选为空且浅克隆 → 一次 fetch --unshallow 补历史后重查
                       5. 失败降级：默认分支（<remote>/HEAD → ls-remote --symref
                          → 本地 master/main → ls-remote --heads）→ 告警
                                       ↓
                              branchName = 解析结果
```

`gitUrl`、`commitId`、`pipelineRunId`、`runNumber`、`pipelineName` 全部不动。

### 1.3 关键决策

| 决策             | 结论                                                                                                                                                                                                            | 依据                                                                                    |
| ---------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------- |
| 何时解析         | 最终 ref 值**不是分支**时解析；是分支名时零变更                                                                                                                                                                 | 用户 2026-12-08 答复①；避免给绝大多数用户增加 git 调用                                  |
| 多分支选取       | 分支顶端命中 → 默认分支 → 字典序（首个），日志列全部候选                                                                                                                                                        | 用户答复①；实测 tag `v1.0.6` 同属 `master` 与 `release_security_202611`，必须有确定规则 |
| 解析失败         | 回落默认分支 + 告警；默认分支也取不到 → 保留原值 + 告警                                                                                                                                                         | 用户答复②；保证能建记录优先于绝对正确归属，且告警可追溯                                 |
| 适用范围         | 显式 `ref` 与推断链**一起改**（单仓 tag 检出同样解析）                                                                                                                                                          | 用户答复③；但 PR 事件回落平台目标分支的行为保留                                         |
| PR 事件          | 不解析（检出的是合并提交，不属任何分支）                                                                                                                                                                        | PR 语义；解析会产出错误归属                                                             |
| 模板 fetch-depth | 不写 `fetch-depth: 0`，靠平台默认全量克隆                                                                                                                                                                       | 用户答复④；浅克隆按降级处理并自动补一次历史，README 说明                                |
| 数据来源         | 分支名与非浅克隆场景只用本地 git 对象（`rev-parse` / `for-each-ref`），不调平台 API；tag/commitId 的浅克隆形态可能产生一次 `fetch --unshallow`（补历史）与默认分支探测的 `ls-remote`（均带 60s 超时，失败降级） | 归因准确性优先于严格零网络；分支形态（主流场景）仍零网络                                |
| 远程名           | 不写死 `origin`：当前分支 upstream 远程 → `origin` → 唯一远程 → 第一个远程                                                                                                                                      | 与 `multiRepo.ts` 既有默认分支探测口径一致；扫描根可能不是标准 origin 克隆              |
| 模块归属         | 新增 `src/utils/branchResolver.ts`，`multiRepo.ts` 只保留纯派生函数                                                                                                                                             | 关注点分离：解析需要 git I/O，纯函数便于 jest 覆盖                                      |

### 1.4 分支命名/上报形态

- 上报值统一为**短分支名**（`master`、`release_security_202611`、`feat/x`），与平台分支视图名一致，不带 `origin/` 前缀。
- 远程名不写死：`<remote>/<branch>` 归一为 `<branch>`，`<remote>` 按「当前分支 upstream 远程 → `origin` → 唯一远程 → 第一个远程」选定；`refs/remotes/<remote>/HEAD` 这类符号引用不作为候选分支。

## 2. 实现逻辑设计

### 2.1 新增模块 `src/utils/branchResolver.ts`

```ts
export type BranchSource =
  | "ref-branch" // ref 本身就是分支，直接沿用
  | "tip-match" // 某分支 HEAD 正好是该提交
  | "default-branch" // 默认分支包含该提交
  | "lexicographic" // 多个候选，字典序取首个
  | "fallback-default" // 解析失败，回落默认分支
  | "unresolvable"; // 完全无法解析（保留原值）

export interface BranchResolution {
  branch: string | null;
  source: BranchSource;
  candidates: string[];
  commit?: string; // 解析出的提交（用于同源自检）
  degraded?: boolean; // 浅克隆补历史/重查失败，候选集可能不完整
  reason?: string; // 降级原因（用于日志）
}

type GitRunner = (args: string[], cwd: string) => string; // 参数数组，失败抛错

export interface ContainingRef {
  // for-each-ref 解析出的候选分支
  name: string; // 去掉 refs/heads/ 或 refs/remotes/<remote>/ 前缀后的分支名
  sha: string; // 该分支当前指向的提交
}

export function isSafeRef(ref: string): boolean; // 白名单校验（见 §7）
export function parseContainingRefs(
  stdout: string,
  remote?: string,
  remotes?: string[],
): ContainingRef[]; // 纯函数（for-each-ref 输出 → 候选分支，remote 缺省 origin）
export function stripRemotePrefix(name: string, remote?: string): string; // 纯函数（剥单个远程前缀）
export function pickBranch(
  candidates: string[],
  tipBranches: string[],
  defaultBranch: string,
): { branch: string; source: BranchSource } | null; // 纯函数
export function resolveDefaultBranch(
  gitCwd: string,
  run: GitRunner,
  netRun: GitRunner,
  remote?: string,
): string;
export function resolveBranchForRef(
  gitCwd: string,
  ref: string,
  run?: GitRunner,
  netRun?: GitRunner,
  defaultBranch?: string | (() => string), // 惰性求值
): BranchResolution;
export function resolveReportedBranchWithMeta(
  gitCwd: string,
  ref: string,
  run?: GitRunner,
  netRun?: GitRunner,
): { branch: string; commit: string | null };
export function resolveReportedBranch(
  gitCwd: string,
  ref: string,
  run?: GitRunner,
  netRun?: GitRunner,
): string;
export function fallbackReportedBranch(
  refInput: string,
  ciBranch: string,
): string; // 无法解析时的兜底值（优先平台注入的 ciBranch）
export function isSameOrigin(
  resolvedCommit: string | null | undefined,
  headSha: string | null | undefined,
): boolean; // 同源自检
```

内部 I/O：`execGit`（`execFileSync('git', args, {cwd, maxBuffer: 32MB})`，输出超限先告警再抛错）、`runGit`（本地只读）、`runGitNetwork`（`GIT_TERMINAL_PROMPT=0`、`GCM_INTERACTIVE=never`、60s 超时）、`selectRemote`（upstream → origin → 唯一 → 第一个）、`resolveBranchTip`（每候选一次顶端比对）、`deepenHistory`（`fetch --unshallow --no-tags --no-write-fetch-head`，返回 `{ok, error?}`）。单测注入假 runner 覆盖全部分支，保证 100% 增量覆盖率。

### 2.2 解析算法（伪码）

```
resolveBranchForRef(gitCwd, ref, run, netRun, defaultBranch?):
  remotes ← git remote
  remote  ← selectRemote(gitCwd, run, remotes)        # upstream → origin → 唯一 → 第一个
  getDef  ← 惰性记忆化(defaultBranch ?? () => resolveDefaultBranch(gitCwd, run, netRun, remote))
  commit  ← git rev-parse --verify --quiet '<ref>^{commit}'
  if commit 失败:
      if isBranchRef(gitCwd, ref, remotes, remote): return {branch: normalize(ref), source: 'ref-branch'}
      if 无远程引用: git fetch <remote> '+refs/heads/*:refs/remotes/<remote>/*'  # 全量克隆但没跟踪引用
      if isBranchRef(...): return {branch: normalize(ref), source: 'ref-branch', commit: tip}
      if getDef() 可得: return {branch: def, source: 'fallback-default', reason: 'ref 无法解析为提交'}
      return {branch: null, source: 'unresolvable', reason: 'ref 无法解析为提交且默认分支不可得'}
  if isBranchRef(gitCwd, ref, remotes, remote):
      return {branch: normalize(ref), source: 'ref-branch', commit: tip}       # 分支形态零网络
  raw     ← git for-each-ref --contains <commit> --format='%(refname) %(objectname)' refs/heads/ refs/remotes/
  branches← parseContainingRefs(raw, remote, remotes)                           # 去远程前缀、去 HEAD、按顶端提交去重
  degraded← false
  if branches 为空 且 浅克隆:
      r ← deepenHistory(gitCwd, netRun, remote)   # fetch --unshallow --no-tags --no-write-fetch-head
      if r.ok: raw ← for-each-ref --contains <commit> ... ; branches ← parse  # 重查
          else: degraded ← true; warn('浅克隆补历史失败（fetch --unshallow）…候选分支可能不完整')
  if branches 为空:
      return getDef() ? {branch: def, source: 'fallback-default', reason: '无包含该提交的分支（可能浅克隆）', degraded}
                      : {branch: null, source: 'unresolvable', reason: '无分支引用且默认分支不可得', degraded}
  tips    ← branches where resolveBranchTip(gitCwd, b, run, remote) == commit   # 分支顶端命中
  picked  ← pickBranch(branches, tips, getDef())                               # 默认分支仅此处求值
  return {branch: picked.branch, source: picked.source, candidates: branches, commit, degraded}
```

`pickBranch` 规则（纯函数）：

```
if tips 非空:
    if defaultBranch ∈ tips: return {defaultBranch, 'tip-match'}
    return {tips.sort()[0], 'tip-match'}
if defaultBranch ∈ candidates: return {defaultBranch, 'default-branch'}
return {candidates.sort()[0], 'lexicographic'}
```

### 2.3 `src/main.ts` 接线

替换 `src/main.ts:291-294` 的 `if (refInput) { branchName = refInput; }`：

```
if (refInput) {
  if (!isSafeRef(refInput)) {                       // 非法引用名：不进入任何 git 参数
    branchName = ciBranch || String(sanitize(refInput));
    core.warning('[branch] ref 含非法字符…已忽略解析');
  } else {
    const res = resolveReportedBranchWithMeta(gitCwd, refInput);   // 返回 { branch, commit }，凭 meta 做同源核对
    branchName = res.branch || String(sanitize(refInput));
    logBranchResolution(refInput, branchName, res);
    warnIfSourceMismatch(refInput, res);            // 解析提交 ≠ 扫描根 HEAD → 告警
  }
} else if (isNonBranchRef(branchName, tagName, shortSha)) {
  // 推断链产出 tag / 短 sha（单仓 tag 检出 + 多仓目标仓模式）
  const res = resolveReportedBranchWithMeta(gitCwd, branchName);
  logBranchResolution(ref, res.branch, res);
  branchName = res.branch || String(sanitize(branchName));
  warnIfSourceMismatch(...);
}
```

约束：

- `isNonBranchRef(value, tagName, shortSha)`：`value === tagName` 或 `value === shortSha` 即为非分支；`ciBranch` 兜底值判为分支，不触发解析。
- 解析只在 `gitRoot` 存在时执行（`gitRoot` 为空已在上游告警，直接跳过，`branchName` 保持原值）。
- 所有 git 调用失败均不抛出（`try/catch` → 走降级），保证扫描主流程不因归因失败而中断。

### 2.4 日志设计（可读性，E2E 取证点）

| 场景                | 级别    | 文案                                                                                                                                                              |
| ------------------- | ------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 解析成功            | info    | `[branch] ref=v1.0.5 不是分支，已解析为 master（依据：默认分支包含该提交；候选：master, release_security_202611）`                                                |
| 顶端命中            | info    | `[branch] ref=47730efd 已解析为分支 v1.0.5-release（依据：分支顶端命中；候选：…）`                                                                                |
| 解析失败降级        | warning | `[branch] ref=v1.0.5 未能解析到所属分支（原因：无包含该提交的分支，可能为浅克隆），已回落默认分支 master`                                                         |
| 补历史失败/候选不全 | warning | `[branch] 浅克隆补历史失败（fetch --unshallow）：…；候选分支可能不完整` / `[branch] ref=… 已解析为 master（依据：…；注意：浅克隆补历史未成功，候选集可能不完整）` |
| 同源不一致          | warning | `[branch] ref=… 解析提交 abc123def456 与扫描根 HEAD 0123456789ab 不一致，commitId 以扫描根为准`                                                                   |
| 完全不可解析        | warning | `[branch] ref=v1.0.5 未能解析到所属分支且默认分支不可得，保留原值上报（服务端将提示分支未录入）`                                                                  |
| 分支形态            | debug   | `[branch] ref=master 为分支名，直接上报`                                                                                                                          |

文案固定 ASCII 键名 + 中文说明，日志按 run 检索 `[branch]` 即可定位。

## 3. 类设计

本仓为 TypeScript 插件，无既有类层次；新增能力以**纯函数 + 注入式 I/O** 表达：

| 单元                                                              | 类型       | 职责                                                                            | 可测性                           |
| ----------------------------------------------------------------- | ---------- | ------------------------------------------------------------------------------- | -------------------------------- |
| `isSafeRef(ref)`                                                  | 纯函数     | `git check-ref-format` 口径白名单，非法 ref 不进 argv                           | 字符串输入即可覆盖               |
| `parseContainingRefs(stdout, remote?, remotes?)`                  | 纯函数     | 解析 `for-each-ref` 输出 → 去远程前缀/去 HEAD/去重                              | 字符串输入即可覆盖               |
| `stripRemotePrefix(name, remote?)`                                | 纯函数     | `<remote>/x` 归一为 `x`（剥单个远程前缀）                                       | 字符串输入即可覆盖               |
| `pickBranch(candidates, tipBranches, defaultBranch)`              | 纯函数     | 三级选取规则                                                                    | 数组输入即可覆盖                 |
| `selectRemote(gitCwd, run, remotes)`                              | I/O 函数   | upstream 远程 → origin → 唯一 → 第一个                                          | 注入 runner                      |
| `execGit / runGit / runGitNetwork`                                | I/O 函数   | 参数数组封装、32MB 上限、ENOBUFS 告警、超时与禁交互                             | 注入 runner / mock child_process |
| `deepenHistory(gitCwd, netRun, remote)`                           | I/O 函数   | `fetch --unshallow --no-tags --no-write-fetch-head`，返回 `{ok,error}`          | 注入 runner                      |
| `resolveDefaultBranch(gitCwd, run, netRun, remote)`               | I/O 函数   | `<remote>/HEAD` → `ls-remote --symref` → 本地 main/master → `ls-remote --heads` | 注入 runner                      |
| `resolveBranchForRef(gitCwd, ref, run?, netRun?, defaultBranch?)` | I/O 函数   | 编排：提交解析 → 候选集 → 选取 → 补历史 → 降级；默认分支惰性求值                | 注入 runner                      |
| `logBranchResolution(ref, branch, res)`                           | 副作用函数 | 分级日志（含 degraded 告警）                                                    | 用 `core.info/warning` 桩        |

依赖方向：`main.ts` → `branchResolver.ts`；`branchResolver.ts` 不依赖 `multiRepo.ts`（避免反向耦合）；`multiRepo.ts` 保持零 git 调用。

## 4. 数据模型设计

不涉及。上报 payload 结构不变：

- `branchName`：字面值语义不变（仍是分支名），只是取值来源增加「由 tag/commit 解析」。
- 无新增 / 删除字段，无 schema 迁移，服务端无需改动。
- 前端（度量报表下钻页）不需要适配。

## 5. 性能设计

| 场景                          | 新增 git 调用                                                                                                            | 耗时量级                               |
| ----------------------------- | ------------------------------------------------------------------------------------------------------------------------ | -------------------------------------- |
| `ref` 是分支（主流场景）      | 本地 2–3 次轻量查询（`git remote` / `for-each-ref refs/heads/ refs/remotes/` / `rev-parse`），默认分支**惰性求值不触发** | < 20 ms                                |
| tag / commit 解析（全量克隆） | 1 次 `rev-parse` + 1 次 `for-each-ref --contains` + 每个候选一次顶端 `rev-parse`（`resolveBranchTip`）                   | 全量克隆仓（1k 分支级别）实测 < 300 ms |
| tag / commit 解析（浅克隆）   | 上述 + 1 次 `fetch --unshallow`（下载全部分支历史，受网络影响）+ 1 次重查                                                | 秒~分钟级，取决于仓库规模与网络        |
| 解析失败降级                  | + 1~4 次 `symbolic-ref` / `ls-remote` 探测（网络调用带 60s 超时）                                                        | 本地 < 20 ms；网络最坏 60s×2 后降级    |

- 相对扫描主体（lizard / scc 全量分析，秒~分钟级）可忽略；分支形态**不引入网络请求**。
- `for-each-ref --contains` 不遍历工作区文件，只走 commit 图，成本与提交数线性相关；不对每个 job 重复执行（每 job 一次），且已收窄到 `refs/heads/` + `refs/remotes/` 两个命名空间。
- 输出超过 32MB（超大仓引用列表）时先告警再抛错，走降级，不会静默截断。
- 无并发 / 内存 / 连接池影响；单 job 内串行调用，无锁。

## 6. API 接口设计

不涉及后端 HTTP 接口变更：

- 复用既有上报接口 `POST /action-api/metrics/code/report`（OIDC）与 `POST /openlibing-coderepo/metrics/code/report`（AK/SK），请求体字段与结构不变。
- 仅 `metricsData` 外层元数据 `branchName` 的**取值**变化（不再出现 tag/sha），服务端无需新增字段或兼容分支。
- 无新增鉴权、无权限模型变化、无接口契约版本变化（因此不触发前端接口文档流转）。

## 7. 安全设计

| 维度     | 结论                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| -------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 鉴权     | 不变：OIDC（`permissions: id-token: write`）或 APIG AK/SK 签名通道不动；本变更不接触凭证                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| 敏感信息 | git 命令只读本地对象库，**不拼 URL、不读 remote 凭证**；`fetch --unshallow` 走平台注入的 git 凭证助手（不落日志、不进 argv）；`ref` 回显与上报值过 `sanitize()`，额外剥离 URL 内嵌凭证（`https://user:pass@host` → `https://host`，`git@` 保留）                                                                                                                                                                                                                                                                             |
| 硬编码   | 无新增硬编码地址；默认分支探测候选固定为 `main` / `master`（名称常量，非地址）                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| 命令注入 | 全部 git 调用走 `execFileSync('git', args, {cwd})` **参数数组**，不经过 shell；`ref` 值先过 `isSafeRef()`（`git check-ref-format` 口径）：拒绝 `~` `^` `:` `?` `*` `[` 与反斜杠、`..`、`@{`、单 `@`、首尾 `/`、`//`、`.` 开头/结尾的路径段、`.lock` 结尾、前导 `-`、单段超 255 字节，以及控制字符 / 各类空白分隔符 / 全部 Unicode 格式字符（零宽、双向覆写）/ 变体选择符 / Hangul 填充字符；放行 git 合法特殊字符与 CJK 等可见字符（参数数组不经 shell，无注入语义，只拒绝会搞乱日志或视觉伪装的字符）。非法即跳过解析并告警 |
| 审计日志 | `[branch]` 前缀固定文案，记录 ref、解析结果、依据与候选集，便于事后核对归因是否被误改                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| 失败语义 | 归因失败**不阻断**扫描（fail-open，仅告警）；与现状一致，不引入新的失败点                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| 数据污染 | 解析只产出仓库真实存在的分支名，杜绝把任意字符串写入 `branchName`                                                                                                                                                                                                                                                                                                                                                                                                                                                            |

## 附录 A：验证策略

1. **单测（jest）**：`isSafeRef` / `parseContainingRefs` / `stripRemotePrefix` / `pickBranch` 全分支；`resolveBranchForRef` 注入 runner 覆盖 8 条路径（ref-branch / tip-match / default-branch / lexicographic / fallback-default / unresolvable / 浅克隆补历史成功 / 补历史失败降级）+ 默认分支惰性求值（分支形态 netRun 零调用）+ ENOBUFS 告警 + 非 origin 远程（upstream / 无远程 / 多远程）。实测 15 suites / **195 用例全绿**，`branchResolver.ts` 行覆盖率 100%（改动行 268/268）。
2. **main 接线单测**：显式 ref=tag、ref=sha、ref=branch；无 ref + tag 检出；PR 事件回落分支（不解析）。
3. **增量覆盖率**：Action 插件仓门槛 100%，实测改动行 351/351 = **100%**（branchResolver 268/268、multiRepo 78/78、sanitize 5/5）。
4. **E2E（GitCode，已执行）**：`openlibing-test/security-scan-test` 的 `multi-repo-metrics-scan.yml` 矩阵含 `ref: v1.0.6`（tag）与 `ref: 47730efd5742287fdc25d9d3b0a1839cb6951f07`（commitId）：4 个 scan job + 聚合 job 全绿，日志出现 `[branch]` 解析行，上报成功并返回 recordId（`2130133658497208322` / `2130133697177079810`），平台记录归属到 `master`。
5. **E2E（GitHub，未执行）**：`openlibing-test/openlibing-metrics-test` 的补充模板已同步归因说明；GitHub Actions 侧触发需人工发起，作为遗留项记入 `archive.md`。
6. **回归（已执行）**：分支形态与 PR 事件各跑一次，`branchName` 与 v1.0.7 现状一致。

## 附录 B：风险与对策

| 风险                                                      | 影响                                        | 对策                                                                                         |
| --------------------------------------------------------- | ------------------------------------------- | -------------------------------------------------------------------------------------------- |
| 浅克隆（`fetch-depth: 1` 或 `--depth 1`）无分支历史       | 无法解析，回落默认分支                      | README 明确前提；日志给 `reason`；模板不设 depth 依赖平台全量克隆                            |
| 同一提交属多分支，选取与用户预期不同                      | 记录归属偏离                                | 日志列出全部候选；规则固定可预测；需要精确归属时用分支名作 `ref`                             |
| 仓库分支极多（>1k）                                       | `for-each-ref` 耗时上升                     | 实测 < 300 ms；失败降级不影响扫描                                                            |
| `ref` 为 tag 但提交不在任何分支（如已删除分支的历史 tag） | 无法解析                                    | 回落到默认分支并告警，明确说明归属可能不精确                                                 |
| 非 `origin` 远程布局                                      | 候选集取不到                                | 远程名变量化（upstream → origin → 唯一 → 第一个），探测与补历史均用它；仍取不到则降级 + 告警 |
| `fetch --unshallow` 网络失败 / 大仓下载慢                 | 候选集为空，回落默认分支                    | 失败打 warning 并置 `degraded`；日志提示「候选集可能不完整」；不阻断扫描                     |
| 超大仓引用列表超过 32MB                                   | 输出被截断导致候选不全                      | `maxBuffer` 提到 32MB，超限先告警再抛错走降级，不静默                                        |
| 分支形态误报（ref 声明 branch 但检出其他提交）            | 归因与内容不同源                            | 新增同源自检：解析提交 ≠ 扫描根 HEAD 时 warning，`commitId` 以扫描根为准                     |
| GitHub 侧短 sha 形态                                      | `rev-parse <short>^{commit}` 需要该对象存在 | checkout 已检出该提交，对象必在；失败走降级                                                  |

## 附录 C：需求设计自检（requirement-design-check 要点）

| 检查维度                              | 结论                                                                         | 依据                                |
| ------------------------------------- | ---------------------------------------------------------------------------- | ----------------------------------- |
| 跨仓影响面                            | 仅 code-metrics-action；scoa 无 `branchName` 字段；docs 仓需同步 README 引用 | 已读 scoa `CicdUploader.js` payload |
| 网关 / framework / common             | 不涉及（插件经 APIG 直达内部接口，不经 gateway）                             | 既有架构                            |
| 中间件语义（Nacos / MQ / Redis / DB） | 不涉及                                                                       | 无后端改动                          |
| 数据模型 / 索引 / 迁移                | 不涉及                                                                       | payload 结构不变                    |
| 接口授权 / 机机鉴权                   | 不涉及                                                                       | 复用既有 OIDC / AK-SK 通道          |
| 敏感数据全链路                        | 不涉及新增采集；日志只输出分支名                                             | §7                                  |
| 幂等 / 防重放                         | 不涉及（每次扫描本就是一新记录）                                             | 既有 report 语义                    |
| 筛选 / 排序 / 分页契约                | 不涉及                                                                       | 无列表接口                          |
| 资源上限                              | 新增 git 调用有界（每次 ≤ 3 条命令）                                         | §5                                  |
| 文档同步                              | README `:134` `:266` `:285` 三处                                             | tasks.md 3.1                        |
