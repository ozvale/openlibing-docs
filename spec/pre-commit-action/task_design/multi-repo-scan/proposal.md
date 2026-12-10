# pre-commit-action 多仓扫描支持

- 变更名：`multi-repo-scan`
- 仓：`openlibing/pre-commit-action`（JS + ncc）
- 参考实现：`openlibing/code-metrics-action` PR #61（v1.0.6 → v1.0.7）
- 模式：Standard（单仓单模块，新增可选输入与输出，无鉴权/数据模型变化）

## 1. 背景

`code-metrics-action` 已支持「统一 CI 仓多仓批量扫描」：CI 仓用 matrix 并发 checkout 多个目标仓，逐仓调用插件并归因到目标仓（`repository` / `ref` / `path` 三个可选输入，与 checkout 参数同名）。

`pre-commit-action` 目前只能扫描「流水线所在仓」：

1. 扫描根由 `repo_workspace` 或自动查找 `.git` 决定，无法显式指定；
2. PR 事件用 `ATOMGIT_BASE_REF` 构造 `--from-ref/--to-ref`，该值属于 CI 仓，与目标仓无关；
3. 只输出 `sarif-files`，不产出目标仓归属信息，下游 `upload-sarif-action` 只能按平台上下文（CI 仓）归因。

因此在统一 CI 仓 matrix 场景下，pre-commit 无法正确扫描目标仓，也无法为后续上传提供归属依据。

## 2. 目标

1. 新增可选输入 `repository` / `ref` / `path`，语义与 `code-metrics-action` 同名输入一致。
2. 多仓模式下检查范围固定为全量（`--all-files`），不使用与目标仓无关的 `ATOMGIT_BASE_REF`；本次只支持全量形态，不提供目标仓增量能力。
3. 新增输出 `git-url` / `branch-name` / `commit-id`，供下游上传步骤做目标仓归属（本期不改 upload-sarif）。
4. 三个输入全缺省时，单仓行为与当前版本完全一致。

## 3. 非目标

- 不修改 `upload-sarif-action`，不实现上传归属闭环（另立需求 / PR）。
- 不改变 PR 事件的失败语义：检查不通过仍以非零退出让流水线失败。
- **不做多仓增量**：PR 事件下的 `--from-ref/--to-ref` 仅保留给单仓现状，多仓一律全量。
- 不引入 `repos.json` 配置解析、不改变 SARIF 生成与解析逻辑。
- 不修改 `extra_args` 的既有优先级。

## 4. 验收标准

| 编号 | 场景                                                     | 预期                                                                                            |
| ---- | -------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| A1   | 单仓、三个新输入均不传                                   | 扫描根、检查范围、失败语义与当前版本一致（回归基线）                                            |
| A2   | 多仓，传 `repository` + `ref` + `path`，工作区根为目标仓 | 在 `path` 目录执行检查；全量 `--all-files`；输出 `git-url/branch-name/commit-id` 为目标仓真实值 |
| A3   | 多仓，仅传 `path`（不传 `repository`）                   | 按单仓处理（与 code-metrics 门控一致）；不因 `path` 单独启用多仓全量                            |
| A4   | 多仓 + PR 事件（`ATOMGIT_BASE_REF` 存在）                | 忽略 `ATOMGIT_BASE_REF`，仍全量扫描（本期不做多仓增量）                                         |
| A5   | `repository` 形态非法（残缺 URL / 非 owner/name）        | 扫描前直接失败，退出码非 0，错误信息回显用户输入（剥凭证）                                      |
| A6   | `path` 不存在 / 解析到工作区外                           | 扫描前直接失败，不静默扫描错误目录                                                              |
| A7   | 扫描根无 git 元数据                                      | 扫描继续；`warning` 提示归属信息不可用，三个输出为空（fail-open）                               |
| A8   | 显式传 `extra_args`                                      | 沿用既有优先级：`extra_args` 覆盖插件自动构造的检查范围                                         |

## 5. 兼容性与风险

- **兼容**：三个输入均 `required: false`、默认空串；不新增必填项，不改既有输出 `sarif-files`。
- **唯一行为差异**：命中多仓门控且未传 `extra_args` 时，PR 事件不再做增量，改为全量。
- **风险与缓解**：
  - 路径越界 → `realpath` + 工作区前缀校验，异常直接失败；
  - `repository` / `ref` 注入 → 仅作参数数组元素与日志内容，不拼 shell；入口形态校验；日志剥凭证后 sanitize；
  - git 推断失败 → fail-open（warn + 空输出），不阻断扫描。
- **版本**：发版时 `package.json` 与 `action.yml` 同步递增次版本号（如 1.1.x → 1.2.0），本阶段不改版本号。
