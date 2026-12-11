# 硬编码 URL 扫描 GitCode CI 插件（hardcoded-url-scan-action）

## 需求背景

GitCode 流水线需要在 PR、手动触发或 Nightly 场景中扫描仓库工作区里的硬编码 URL（`http://` / `https://` 及其它 `scheme://` 协议地址），把每条命中逐行打印出来，便于团队发现直接写死在代码/配置里的地址（如测试环境地址、公网地址、占位域名等），并可选择在命中达到指定严重级别时阻断流水线，推动地址收敛到配置/环境变量。

本插件定位为**零运行时依赖、Node16 基线、开箱可跑**的扫描插件：不下载外部二进制，不要求特定执行机环境。

- 业务 Issue：待创建（sky140/hardcoded-url-scan-action）
- 文档仓：`openlibing-docs/spec/hardcoded-url-scan-action/task_design/hardcoded-url-scan/`

## 功能描述

插件通过 action 输入参数对外暴露五类可配置能力，并输出三态结果与结构化概览。

| 输入                 | 作用                                                                              | 默认值                              |
| -------------------- | --------------------------------------------------------------------------------- | ----------------------------------- |
| `scan-dirs`          | 扫描目录（多个用逗号分隔，相对工作区根）                                          | `.`                                 |
| `exclude-patterns`   | 排除项（目录/文件 glob，逗号分隔，.gitignore 心智）                               | 空（仅内置 `.git`、`node_modules`） |
| `allowlist`          | 豁免清单（分号分隔的 URL 前缀；命中前缀的 URL 不计入结果）                        | 空                                  |
| `severity-threshold` | 阻断阈值（`high` / `medium` / `low`）                                             | `medium`                            |
| `report-file`        | 可选，JSON 报告输出路径（相对工作区根；报告自身被扫描器隐式排除，不参与扫描计数） | 空（不写文件）                      |

输出（写入 `ATOMGIT_OUTPUT` / `GITHUB_OUTPUT`；GitCode 平台无需在 `action.yml` 声明 `outputs:`，GitHub 平台需在 `action.yml` 逐键声明后才能经 `steps.<id>.outputs` 消费）：

| 键                  | 含义                                     |
| ------------------- | ---------------------------------------- |
| `status`            | `pass` / `blocked` / `skipped` / `error` |
| `total-findings`    | 豁免过滤后的命中总数                     |
| `blocking-findings` | 达到阈值的命中数                         |
| `scanned-files`     | 实际扫描文件数                           |
| `skipped-files`     | 跳过的文件数（超大/二进制）              |
| `failed-files`      | 读取失败的文件数                         |
| `report-file`       | 实际写出的报告路径（未配置时为空）       |

**逐条打印**：每条命中在日志中打印一行，格式 `[url-scan] <SEVERITY> <ruleId> <file>:<line> <url>`，URL 完整打印（URL 不是凭证，不做脱敏；控制台始终打印完整 URL，`report-file` 仅并行落盘 JSON 报告，不改变控制台输出，"日志摘要化"不在本期能力内）。

## 非目标（明确不做）

| 不做                                           | 原因                                                      |
| ---------------------------------------------- | --------------------------------------------------------- |
| 扫描 Git 历史 commit                           | 需要 clone/鉴权/大仓库遍历，与"零克隆、零依赖"定位冲突    |
| 下载或封装 Semgrep / regex 工具链              | 引入网络下载与执行机兼容风险，开箱可跑是本插件定位        |
| 自动修复或自动替换 URL                         | 超出扫描插件职责，且会改动用户仓库                        |
| 生成并上传 SARIF                               | 后续由使用方接 upload-sarif 类 action，插件不绑定上报链路 |
| 行内注释豁免（如 `url-scan:ignore`）           | 豁免统一走 `allowlist` 参数，避免两套豁免语义             |
| 识别 `mailto:` / `tel:` 等非 `://` 协议        | 范围收窄到 `scheme://` 形态，避免邮箱/电话被误判为 URL    |
| 域名形态但无协议的裸地址（`example.com/path`） | 噪音过大且语义模糊，需要协议的 URL 才被识别               |

## 验收标准

- [ ] `scan-dirs` 指定目录后只扫描该目录；未指定时扫描工作区根目录。
- [ ] `exclude-patterns` 命中路径不参与扫描；裸名称按任意层级匹配，含 `/` 的路径锚定仓库根（.gitignore 心智）。
- [ ] `allowlist` 按 URL 前缀豁免：URL 以某个前缀开头（大小写不敏感）即不计入结果；未命中前缀的同类 URL 仍被报告。
- [ ] 同一行同一规则命中多条 URL 时逐条打印（去重后）。
- [ ] `severity-threshold` 生效：命中级别低于阈值不阻断，达到或超过阈值阻断；设为 `high` 时（无任何规则达到 high）等价于"仅打印不阻断"。
- [ ] 三态输出正确：`pass` / `blocked` / `skipped`，并写入 step 输出。
- [ ] 报告与日志中的 URL 完整打印，文件路径相对工作区根。
- [ ] `report-file` 落在扫描目录内时，报告自身被隐式排除：同一目录连续运行两次，第二次 `total-findings` 与第一次一致（幂等）。
- [ ] 单个文件读取失败不中断整体扫描，计入 `failed-files` 并继续。
- [ ] Node16 可直接运行，无第三方运行时依赖。
- [ ] 在真实 GitCode 流水线（公用执行机 + 自定义执行机 + 私仓）跑通正向与负向用例。

## 影响范围

- 新增插件仓库 `sky140/hardcoded-url-scan-action`：`action.yml`、`package.json`、`src/`、`test/`、`dist/`（构建产物）、`README.md`、`.gitcode/workflows/`。
- 自测仓库 `openlibing-test/openlibing-cicd-test`：新增自测 workflow（自测分支，不进主干）。
- 文档仓 `openlibing-docs`：本目录下 proposal / design / tasks / 三份 yml（后续 Phase 5 补 archive.md）。
