# 技术设计：pre-commit-action 多仓扫描

## 1. 总体方案

对齐 `code-metrics-action` PR #61 的语义，但**只改 pre-commit-action**，且多仓场景固定全量扫描。

| 文件                                                       | 动作                                                        |
| ---------------------------------------------------------- | ----------------------------------------------------------- |
| `src/utils/multi-repo.js`                                  | 新增：路径 / URL / 仓标识 / ref / commit 的纯函数           |
| `src/utils/branch-resolver.js`                             | 新增：把为目标仓的 ref 解析成"应上报的分支名"               |
| `src/utils/sanitize.js`                                    | 新增：从 `index.js` 迁出 `sanitizeLogValue`，原位置改为引用 |
| `src/index.js`                                             | 修改：读新输入、解析扫描根、多仓门控、参数构造、写三个输出  |
| `action.yml`                                               | 修改：新增 3 输入 / 3 输出（版本号发版时递增）              |
| `README.md`                                                | 修改：输入输出表、多仓 workflow 示例、约束说明              |
| `test/multi-repo.test.js` / `test/branch-resolver.test.js` | 新增单测                                                    |
| `dist/index.js`                                            | 由 `npm run build` 重建                                     |

## 2. 扫描根解析（`path`）

解析顺序（前者命中即返回）：

1. `path` 显式传入（去除首尾引号后不是 `''` / `'.'` / `'./'`）：
   - `abs = path.resolve(WORKSPACE, pathInput)`；
   - 必须 `existsSync` 且 `statSync().isDirectory()`；
   - `realpathSync(abs)` 必须仍在 `realpathSync(WORKSPACE)` 之内（前缀 + 分隔符边界），防 `../` 与符号链接逃逸；
   - 任一条不满足 → `core.setFailed` + 非零退出，错误回显用户输入前先剥凭证并 `sanitizeLogValue`（与 §7 日志口径一致）。
2. `repo_workspace`（现有逻辑）：`WORKSPACE/<repo_workspace>` 存在则用。
3. 自动定位：在工作区内有限深度查找 `.git`（现有 `findRepoRoot` 行为）。
4. 兜底：`WORKSPACE` 或 `process.cwd()`（维持现状）。

`path` 只决定"在哪里扫"，**单独传入不改变单仓/多仓判定**。

## 3. 多仓门控

```text
multiRepo =
  repository !== ''
  || ( remoteUrl 可解析为完整 git URL
       && 平台仓标识为 owner/repo 形态
       && repoFullFromUrl(remoteUrl) !== 平台仓标识 )
```

- 仅 `path` 显式不算多仓（与 code-metrics 一致）。
- remote 不可解析（本地路径 / `file://` / SCP 风格 SSH 形式 `git@host:owner/repo.git`）或平台仓标识异常 → 保守按单仓处理。SSH 形态的处置口径：**显式排除在多仓自动判定外**（`isFullGitUrl` 仅识别 `http(s)://`，SSH remote 不参与「remote 跨仓」判定，不归一化、也不因此判扫描失败；SSH 形态作 `repository` 输入的口径见 §6）；确属跨仓场景需显式传 `repository` 进入多仓模式。
- 平台仓标识来源：`ATOMGIT_REPOSITORY` → `ATOMGIT_REPO` → `GIT_REPOSITORY`（GitHub 侧取 `GITHUB_REPOSITORY`）。

## 4. 检查范围构造

优先级从高到低（`buildAutoArgs()` 内实现）：

1. `extra_args` 非空 → 完全沿用现有逻辑，插件不追加任何参数；
2. `multiRepo === true` → `--all-files`（忽略 `ATOMGIT_BASE_REF`，不做增量）；
3. `isPrEvent() === true` → 现有 `--from-ref <base> --to-ref HEAD`（**仅单仓**）；
4. 其余 → `--all-files`（现状）。

> 本期范围只覆盖全量形态：多仓一律第 2 条；多仓增量（目标仓 PR 的 `--from-ref/--to-ref`）不在本次实现内。单仓第 3 条保持现状、不做改动。

## 5. 归属信息与输出

| 输出          | 计算                                                                                                                                                                                                                                                |
| ------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `git-url`     | `repository` 非空：完整 URL 剥凭证 / 尾斜杠；短写用扫描根 remote 的 host 拼完整 URL。`repository` 为空：扫描根 remote 剥凭证。都取不到 → 空                                                                                                         |
| `branch-name` | `ref` 非空 → 直接使用（短路推断）。否则 `resolveRefFromGit(gitRoot)`：分支名 → detached 精确 tag → 短 sha（仅多仓启用；单仓保持现状的 tag 行为），再经 `resolveReportedBranch()` 归一为分支名；GitHub 的 PR ref 允许走 API 反查分支，失败则回落原值 |
| `commit-id`   | 扫描根 `git rev-parse HEAD`；取不到 → 平台 `ATOMGIT_SHA` / `GITHUB_SHA`；仍取不到 → 空                                                                                                                                                              |

- 任何 git 推断异常：`warning` 记录（sanitize 后），对应输出为空，**不阻断扫描**（fail-open）。
- `repository` 为空且扫描根 remote 为 SCP 风格 SSH 形态（`git@host:owner/repo.git`）时，`git-url` **原样输出该形态**（仅剥凭证 / 尾斜杠），不归一化为 `https://`——「完整 URL」口径仅承诺 `repository` 非空（或 remote 本身为 `http(s)://` 形态）的路径；下游需要稳定 `https` 归因时显式传 `repository`。
- 输出一律通过现有 `setOutput()`（`ATOMGIT_OUTPUT` / `GITHUB_OUTPUT` 双通道）。

## 6. 接口契约

### 输入（新增，全部可选，默认 `""`）

| 名称         | 语义                                                         | 校验                                                                                       |
| ------------ | ------------------------------------------------------------ | ------------------------------------------------------------------------------------------ |
| `repository` | 目标仓完整 `.git` URL（仅 `http(s)://` 形态）或 `owner/name` | 非空时必须匹配两种形态之一，否则失败（SSH / SCP 形态不属任一形态，按非法输入 fail-closed） |
| `ref`        | 目标仓分支 / tag / commitId                                  | 非空时仅作为 `branch-name` 值，禁止含空白与控制字符                                        |
| `path`       | 扫描根，相对 workspace                                       | 存在、目录、工作区内                                                                       |

### 输出（新增）

| 名称          | 说明                                                                                |
| ------------- | ----------------------------------------------------------------------------------- |
| `git-url`     | 目标仓完整 URL（`repository` 为空且 remote 为 SSH 形态的例外见 §5），供下游上传归因 |
| `branch-name` | 目标仓分支名                                                                        |
| `commit-id`   | 目标仓 HEAD 提交 ID                                                                 |

原有 `sarif-files` 不变。

### 失败语义

| 情况                          | 行为                        |
| ----------------------------- | --------------------------- |
| `repository` 形态非法         | 扫描前失败，退出码 1        |
| `path` 不存在 / 越界 / 非目录 | 扫描前失败，退出码 1        |
| git 元数据缺失 / 推断失败     | warning，输出为空，继续扫描 |
| pre-commit 检查不通过         | 维持现状（非零退出）        |

## 7. 安全设计

- 所有 git 调用走 `execFileSync('git', [...])` 参数数组，不拼 shell；`repository` / `ref` 不作为命令字符串。
- URL 剥凭证：`scheme://user:pass@host/...` 与未编码 `@` 的密码都剥掉后再输出 / 记录。
- 日志与错误信息：先剥凭证，再 `sanitizeLogValue`（换行 / 控制字符）。
- 路径边界用 `realpath` 比较，防符号链接逃逸；不做目录内容递归读取。
- 不新增令牌、不写入任何凭证；`ref` 不参与 git 认证。

## 8. 测试计划

| 层次                        | 用例                                                                                                                                                                                                                                                                                                          |
| --------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 纯函数（目标 100% 行/分支） | `normalizePathInput`（空 / `.` / `./` / 引号 / 子路径）、`isFullGitUrl`（残缺 / 端口 / 凭证 / SCP·SSH 形态 → false）、`isValidRepoShortName`、`extractCleanGitUrl`、`resolveGitUrl`（短写拼 host / 非法 / `repository` 为空 + SCP remote 原样输出）、`pickBranch`（精确优先 / 多分支 / 空）、`deriveCommitId` |
| 集成（本地 fixture git 仓） | branch / tag / detached 三种 HEAD；`path` 越界；`repository` 非法（含 SSH / SCP 形态）                                                                                                                                                                                                                        |
| 门控矩阵                    | 无输入；仅 path；repository；repository+PR 事件；remote 跨仓；remote 本地路径；remote SSH（SCP 形态 → 单仓）—— 断言最终 argv                                                                                                                                                                                  |
| 回归                        | 现有 `npm test` 全过；单仓 PR 事件仍增量                                                                                                                                                                                                                                                                      |

> SSH / SCP 形态相关用例为本轮检视补充（口径见 §3 / §5）；业务仓 `test/multi-repo.test.js` 现有 32 例尚未覆盖该形态，待业务仓后续提交补齐（openlibing/pre-commit-action#42）。

## 9. 发布与文档

- README：新增输入输出表、多仓 matrix 示例（与 `pre-commit-action-workflow.yml` 一致）、明确"本期上传归因仍需平台侧支持"。
- 发版：`action.yml` 与 `package.json` 版本同步递增；`dist` 由 `npm run build` 重建后提交。
- 归档：本目录 7 份材料（含 `design-review.html`）随 docs PR 提交；`tasks.md` 勾选与实测结果同步。
