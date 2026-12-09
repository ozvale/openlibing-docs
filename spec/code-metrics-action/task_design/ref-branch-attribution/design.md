# design：ref 只支持分支名，tag / commitId 仅扫描不上报

- 目标仓：`openlibing/code-metrics-action`（插件开发类型）
- 分支基线：`feat-branch-ref-only`（基于 `master` ad805b8，v1.0.7 之后）
- 关联 PR：https://gitcode.com/openlibing/code-metrics-action/merge_requests/62
- 关联 Issue：https://gitcode.com/openlibing/code-metrics-action/issues/89
- 修正日期：2026-12-09（同一需求修正，**不升级版本号**）
- 变更记录：v1「tag/commitId 推断所属分支」方案已废弃（实现与验证明细见本文件历史版本 / `archive.md`）。v1 的推断存在无法消除的归属歧义（多分支包含同一提交、浅克隆候选不全），且需要 `fetch --unshallow` 等网络开销；2026-12-09 用户决定**只接受分支名**，非分支 ref 只扫描、不上报。

## 1. 方案设计

### 1.1 问题与目标

服务端按**分支**登记扫描记录。`ref` 允许用户传任意 git 引用，tag / commitId 在服务端无法稳定映射到某个分支视图：

- 同一提交可能同时属于多个分支，选择哪个分支都是猜测；
- 浅克隆下候选分支集不完整，推断结果可能指向错误分支；
- 推断需要额外 git 调用（最坏一次 `fetch --unshallow`），与插件「零网络、低开销」的定位冲突。

目标：**只把分支名上报**。当 `ref` 传入 tag / commitId / 无法确认的引用时，扫描照常执行、结果照常打印，但**跳过上报**并打 warning 说明原因与替代做法，让用户在 workflow 输出里能看到总体结果，同时避免污染平台数据。

### 1.2 总体流程

```
refInput 非空 ─→ 读取本地 ref 清单（git for-each-ref） ─→ classifyRef
                                                              │
        ┌─────────────────────────────────────────────────────┼──────────────────┐
        ↓ branch                                              ↓ tag/commit/unknown/illegal
  branchName = 归一名（剥 remote 前缀）                 skipUploadReason = 文案
  skipUploadReason = ''                                        branchName = 原始 ref（仅用于展示）
        ↓                                                     ↓
  扫描（lizard/scc）→ 上报（OBS + report API）            扫描（lizard/scc）→ **不上报**
                                                              ↓
                                                    输出「本次未上报：<原因>」
```

- `refInput` 为空：沿用既有推断链（CI 平台注入分支 → tag / 短 sha），分支形态行为不变；但若检出点本身就是 tag / 短 sha（detached HEAD），同样按非分支处理——扫描照常、跳过上报并打 warning（与 `action.yml` 描述一致）。
- PR 事件：沿用既有「回落到平台目标分支」行为，不进入本流程。
- 无 `.git`（未 checkout 或扫描根不是 git 仓）：保留原有告警并跳过干净仓自动推断，`ref` 按 best effort 直接作为分支名使用（见 §附录 B）。

### 1.3 关键决策

| 决策                | 结论                                                                                                         | 依据                                                     |
| ------------------- | ------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------- |
| 支持范围            | `ref` 只支持分支名；tag / commitId 不再推断                                                                  | 用户 2026-12-09 决定；推断无法保证归属唯一               |
| tag / commitId 处理 | 扫描照常、**上报直接跳过**，打 warning                                                                       | 用户要求：不阻断扫描，让用户在 workflow 输出看到总体结果 |
| 无法确认的 ref      | 本地清单查不到（拼错、未检出、`refs/tags/*`、`HEAD` 等）一律跳过上报                                         | 宁可不报，也不把数据挂到错误分支                         |
| 归一口径            | `<remote>/<branch>` 命中清单才剥成短名；不在清单中的前缀**不剥**                                             | 避免把 `origin/x` 静默上报成不存在的 `x`                 |
| 提示文案            | 两条路径分别取证：显式 ref 为「ref=<值> <原因>」；未传 ref 的 detached tag/短 sha 为「检出引用 <值> <原因>」 | 日志可读性；E2E 取证点；与 §2.5 一致                     |
| 网络                | 零网络：只读本地 ref 清单，删除 `ls-remote` / `fetch --unshallow`                                            | 性能与安全；清单缺失时降级为 best effort                 |
| 版本                | 同一需求修正，**不升级版本号**                                                                               | 用户明确要求                                             |
| PR 事件             | 不进入本流程                                                                                                 | PR 检出的是合并提交，语义与分支扫描不同                  |

### 1.4 与 v1 的差异（删除项）

v1 的 `src/utils/branchResolver.ts`（提交 → 候选分支 → 选取 → 补历史 → 降级）及其单测已整体删除，改为 `src/utils/refKind.ts` 的纯判定 + 归因计划；不再有 `fetch --unshallow`、`ls-remote --symref`、默认分支探测、同源自检。相应 README「分支归因」章节同步改写为「只支持分支名」口径。

## 2. 实现逻辑设计

### 2.1 模块 `src/utils/refKind.ts`

```ts
export type RefKind = "branch" | "tag" | "commit" | "unknown" | "illegal";

export interface RefInventory {
  branches: string[]; // 短名（refs/heads/x、refs/remotes/<remote>/x）
  tags: string[]; // 短名
  remotes: string[]; // 远程名（如 origin / upstream）
}

export interface RefPlan {
  branchName: string; // 上报用分支名；跳过上报时为用户原值（仅展示）
  skipUploadReason: string; // 空串表示正常上报
}

export function isSafeRef(ref: string): boolean; // 白名单（见 §7）
export function isCommitSha(value: string): boolean; // 40 位 hex
export function stripRemotePrefix(name: string): string; // 剥 refs/heads/、refs/remotes/<r>/、refs/tags/、<r>/
export function needsInventory(ref: string): boolean; // 只有可能落在清单上的 ref 才读清单
export function parseRefInventory(stdout: string): RefInventory; // for-each-ref 输出 → 清单
export function classifyRef(
  ref: string,
  inventory: RefInventory | null,
): RefKind;
export function buildUnsupportedRefMessage(kind: RefKind): string;
export function planRefAttribution(
  refInput: string,
  inventory: RefInventory | null,
  ciBranch: string,
): RefPlan;
```

内部常量：`MAX_REF_LENGTH`（255）、`INVISIBLE_CHARS_RE`（控制/零宽/双向覆写/变体选择符/Hangul 填充）。

### 2.2 判定算法

```
classifyRef(ref, inventory):
  value ← trim(ref)
  if !isSafeRef(value)            → 'illegal'     # 非法字符，绝不进 argv
  if isCommitSha(value)           → 'commit'      # 40 位 hex，无需清单
  if value 是 HEAD/符号引用        → 'unknown'
  if value 以 refs/tags/ 开头      → 'tag'
  if inventory 为空               → 'branch'      # best effort，交由扫描与用户核对
  if value ∈ inventory.branches   → 'branch'
  if value 以 <remote>/ 开头:
       short ← 去前缀
       if short ∈ branches        → 'branch'
       if short ∈ tags            → 'tag'
  name ← stripRemotePrefix(value)
  if name ≠ value:
       if name ∈ branches         → 'branch'
       if name ∈ tags             → 'tag'
  if value ∈ tags                 → 'tag'
  → 'unknown'                     # 拼错/未检出，不猜
```

`planRefAttribution`（空 `ref` 不在本函数内判定，由调用方按推断链结果处理）：

```
if refInput 为空: return { branchName: ciBranch || '', skipUploadReason: '' }   # 仅兜底，见 2.3
kind ← classifyRef(value, inventory)
if kind == 'branch': return { branchName: resolveBranchName(value, inventory), skipUploadReason: '' }
return { branchName: value, skipUploadReason: buildUnsupportedRefMessage(kind) }
```

> 空 `ref` 不走本函数：调用方按推断链结果处理——推断为分支则正常上报；推断为 detached tag / 短 sha 则同 `tag`/`commit` 分支跳过上报（§2.3 `else if`），推断值不作为 ref 原值回填。

`resolveBranchName`：命中 `branches` 直接返回；命中 `<remote>/<branch>` 且短名在 `branches` 中才归一；`stripRemotePrefix` 后的名字在 `branches` 中才采用；否则原样返回。

### 2.3 `src/main.ts` 接线

```ts
const { needsInventory, planRefAttribution } = require("./utils/refKind");
// ...
let branchName = /* 既有推断链结果（平台分支 / tag / 短 sha） */;
let skipUploadReason = "";
if (refInput) {
  // 完整 sha / 非法 / refs/tags/* / HEAD 时 needsInventory=false，不读清单（0 次 git 调用）
  const inventory = needsInventory(refInput) ? readRefInventory(gitRoot) : null;
  const plan = planRefAttribution(refInput, inventory, ciBranch);
  branchName = plan.branchName;
  skipUploadReason = plan.skipUploadReason;
  if (skipUploadReason) {
    // 显式 ref 带 ref=<值> 前缀；推断路径文案自带「检出引用」主语（见 §2.5）
    core.warning(sanitize(refInput ? `ref=${refInput} ${skipUploadReason}` : skipUploadReason));
  }
} else if (gitRoot && branchName && (branchName === tagName || branchName === shortSha)) {
  // 未显式传 ref 但检出 detached tag / 短 sha：同样跳过上报，仅扫描并输出
  const kind = branchName === tagName ? "tag" : "commit";
  skipUploadReason = `检出引用 ${sanitize(branchName)} ${buildUnsupportedRefMessage(kind)}`;
}
// ...
await scanner.scan({ ..., skipUpload: Boolean(skipUploadReason) });
```

`readRefInventory`：`git for-each-ref --format=%(refname) refs/heads/ refs/remotes/ refs/tags/`，失败/无 `.git` 时返回 `null`；`needsInventory(refInput)` 为 false（完整 sha / 非法 / `refs/tags/*` / HEAD）时不执行该命令。

### 2.4 上报门禁与输出契约

- `src/scanner.ts` 在 OBS 上传与 report 调用前判断 `!options.skipUpload`，跳过时两条路径都不执行，扫描结果照常计算与打印。
- 摘要输出：分支单元格追加「（未上报）」；明细行输出 `代码度量指标扫描结果: 本次未上报：<skipUploadReason>`。
- 正常上报仍输出 recordId 与平台链接；跳过时**不出现** recordId。

### 2.5 日志与文案

| 路径                        | ref 形态 | 级别    | 文案                                                                                                                                      |
| --------------------------- | -------- | ------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| 任意                        | branch   | info    | 采集输出 `branchName: <分支短名>`，无额外归因提示                                                                                         |
| 显式 `ref`                  | tag      | warning | `ref=<值> 指向 tag。tag 无法上传到 openLiBing 平台（服务端按分支登记扫描记录），本次仅执行扫描并输出结果，跳过上报；如需上报请改用分支名` |
| 显式 `ref`                  | commitId | warning | `ref=<值> 为 commitId。commitId 无法上传到 openLiBing 平台（…），…跳过上报；…`                                                            |
| 显式 `ref`                  | unknown  | warning | `ref=<值> 在本地未找到对应分支（也不是 tag/commitId）。为避免把数据挂到错误分支，…跳过上报；请确认 ref 为分支名`                          |
| 显式 `ref`                  | illegal  | warning | `ref=<值> 不是合法的 git 分支名（含空格/控制符/不可见字符或超长），…跳过上报`                                                             |
| 未传 `ref`（detached 检出） | tag      | warning | `检出引用 <tag> 指向 tag。…跳过上报；如需上报请改用分支名`                                                                                |
| 未传 `ref`（detached 检出） | 短 sha   | warning | `检出引用 <短sha> 为 commitId。…跳过上报；如需上报请改用分支名`                                                                           |

> 口径：warning 统一经 `core.warning(sanitize(refInput ? `ref=${refInput} ${skipUploadReason}` : skipUploadReason))` 输出；跳过上报时摘要与明细同步标「未上报」。

---

## 3. 类设计

| 单元                          | 类型   | 职责                                                             | 可测性             |
| ----------------------------- | ------ | ---------------------------------------------------------------- | ------------------ |
| `isSafeRef`                   | 纯函数 | 长度 / 空白 / 不可见字符 / `<` `>` 校验                          | 字符串输入即可覆盖 |
| `isCommitSha`                 | 纯函数 | 40 位 hex 判定                                                   | 字符串输入         |
| `stripRemotePrefix`           | 纯函数 | 去 `refs/heads/`、`refs/remotes/<r>/`、`refs/tags/`、`<r>/` 前缀 | 字符串输入         |
| `parseRefInventory`           | 纯函数 | `for-each-ref` 输出 → 去重清单（branches / tags / remotes）      | 字符串输入         |
| `classifyRef`                 | 纯函数 | 五类形态判定，分支优先于同名 tag                                 | 清单注入           |
| `buildUnsupportedRefMessage`  | 纯函数 | 四类跳过原因文案                                                 | 枚举输入           |
| `needsInventory`              | 纯函数 | 是否需要读清单                                                   | 字符串输入         |
| `planRefAttribution`          | 纯函数 | ref → `{branchName, skipUploadReason}`                           | 清单注入           |
| `readRefInventory`（main.ts） | I/O    | 调 git、异常返回 null                                            | E2E / main 接线    |

依赖方向：`main.ts` → `refKind.ts`；`refKind.ts` 不依赖 git、不依赖 `multiRepo.ts`。

## 4. 数据模型设计

不涉及。上报 payload 结构不变：

- `branchName` 仍为字符串，取值不再出现 tag / sha；
- 无新增/删除字段，无 schema 迁移；前端报表无需适配。

## 5. 性能设计

| 场景                                           | 新增 git 调用                        | 耗时    |
| ---------------------------------------------- | ------------------------------------ | ------- |
| `ref` 为分支（主流）                           | 1 次 `for-each-ref`（本地，仅 refs） | < 20 ms |
| `ref` 为完整 sha / 非法 / `refs/tags/*` / HEAD | 0 次（`needsInventory` 短路）        | 0       |
| 无 `.git`                                      | 0 次（清单为 null）                  | 0       |

- 零网络：不再有 `fetch --unshallow` / `ls-remote`。
- `for-each-ref` 只列引用，不遍历工作区；超大仓输出受 `maxBuffer` 限制（沿用 32MB），超限失败即降级为 null。

## 6. API 接口设计

不涉及后端接口变更：复用 `POST /action-api/metrics/code/report`（OIDC）与 `POST /openlibing-coderepo/metrics/code/report`（AK/SK）。跳过上报时请求根本不发出。

## 7. 安全设计

| 维度       | 结论                                                                                                                    |
| ---------- | ----------------------------------------------------------------------------------------------------------------------- |
| 命令注入   | 全部 git 调用走 `execFileSync('git', args, {cwd})` 参数数组；`ref` 先过 `isSafeRef`，非法值不进 argv                    |
| 输入白名单 | 拒绝空白/控制字符、零宽与双向覆写、变体选择符、Hangul 填充、`<` `>`、超长（>255）；放行 git 合法特殊字符与 CJK 可见字符 |
| 敏感信息   | 只读本地引用，不拼 URL、不读凭证、不发起网络请求；日志只输出 ref 短值                                                   |
| 失败语义   | 清单读取失败 → 按 best effort（fail-open，仅告警），不阻断扫描；上报跳过是**显式业务决策**，非异常降级                  |
| 数据污染   | 非分支 ref 一律不上报（含空 `ref` 时推断出 tag / 短 sha 的 detached HEAD），杜绝把 tag/sha 写入 `branchName`            |     |

## 附录 A：验证策略

1. **单测（jest）**：`refKind` 全函数分支（含清单为 null、remote 前缀 tag、`refs/remotes/.../tag`、`needsInventory` 短路、非法字符）；实测 15 suites / **148 用例全绿**（`refKind.test.ts` 31 例）。
2. **增量覆盖率**：Action 插件仓门槛 100%，`incremental_coverage.py --base upstream/master` 实测 **127/127 = 100%**。
3. **E2E（GitCode，已执行）**：`openlibing-test/security-scan-test` 的 `multi-repo-metrics-scan.yml`（run `4455a0c1`）——`master` 上报成功（recordId `2130589654411661313`）；tag 与 commit 两条目只扫描、输出 warning 与「本次未上报」、无 recordId（该矩阵把 tag/commit 只传给 checkout，插件 `ref` 留空，故文案为「检出引用 v1.0.6 / 47730ef…」；显式 `ref` 时的「ref=<值> …」文案由单测覆盖）；扫描结果均正常输出。
4. **回归**：同流水线内 scoa@master 正常上报（recordId `2130589681896935426`），证明跳过逻辑只作用于非分支 ref。
5. **README**：`ref` 输入说明与「分支归因」章节改为只支持分支名，并给出跳过上报的 warning/摘要示例。

## 附录 B：风险与对策

| 风险                     | 影响                                   | 对策                                                           |
| ------------------------ | -------------------------------------- | -------------------------------------------------------------- |
| 用户仍传 tag/commitId    | 无平台记录                             | warning + 摘要明确「未上报」；README 写明；扫描结果仍可见      |
| ref 拼错 / 未检出        | 跳过上报                               | 按 unknown 处理并提示「请确认 ref 为分支名」；不猜测归属       |
| 无 `.git`（未 checkout） | 清单为 null，按 best effort 当分支上报 | 沿用既有告警；建议在 CI 仓统一扫描时使用目标仓 checkout 子目录 |
| 同名分支与 tag 并存      | 误判为 tag 或 branch                   | 清单中**分支优先**；判定规则固定可预测                         |
| 超大仓引用列表           | 清单读取失败                           | 返回 null → best effort + 告警；不阻断                         |

## 附录 C：需求设计自检（requirement-design-check 要点）

| 检查维度                  | 结论                                              | 依据                                |
| ------------------------- | ------------------------------------------------- | ----------------------------------- |
| 跨仓影响面                | 仅 code-metrics-action；scoa 无 `branchName` 字段 | 已读 scoa `CicdUploader.js` payload |
| 网关 / framework / common | 不涉及                                            | 插件经 APIG 直达内部接口            |
| 中间件语义                | 不涉及                                            | 无后端改动                          |
| 数据模型 / 迁移           | 不涉及                                            | payload 结构不变                    |
| 接口授权 / 机机鉴权       | 不涉及                                            | 复用既有 OIDC / AK-SK               |
| 敏感数据全链路            | 不涉及新增采集；日志仅分支名                      | §7                                  |
| 幂等 / 防重放             | 不涉及                                            | 每次扫描一条新记录                  |
| 资源上限                  | 至多 1 次本地 `for-each-ref`，零网络              | §5                                  |
| 文档同步                  | README `ref` 说明与「分支归因」章节               | 附录 A.5                            |
