# 硬编码 URL 扫描 GitCode CI 插件 — 技术设计

## 方案概述

纯 Node 实现的自包含扫描器：遍历指定工作区目录，用内置高信噪比正则规则逐行提取 URL，经排除与豁免过滤后按严重级别阈值判定三态结果，逐条打印完整 URL 并写入 step 输出。零第三方运行时依赖，`using: node16`。

工程形态按 C19/C21 标准：手写源码在 `src/index.js`（单文件自包含，与 supplement 内嵌版语义一致），ncc 构建出 `dist/index.js`，`action.yml` 的 `runs.main` 指向 `dist/index.js`。两版当前存在已知版本差：`report-file` 隐式排除与 `hasOwnProperty` 阈值守卫为 supplement 先行，插件仓 `src/index.js` 随 v0.1.1 对齐（tasks.md 评审整改挂账），对齐前评审对照以 supplement 为准。

## 逻辑概述

```text
输入参数（scan-dirs / exclude-patterns / allowlist / severity-threshold / report-file）
        │
        ▼
参数校验（非法阈值 → error/3）
        │
        ▼
目录解析（相对工作区根；不存在 → missing）
        │
        ▼
递归遍历（默认排除 .git、node_modules 与 report-file 自身；跳过符号链接）
        │
        ▼
逐文件读取（>2MB 或含 NUL 字节 → skipped；读取失败 → failures 并继续）
        │
        ▼
逐行规则匹配（2 条规则；同一行同规则逐条提取 URL，按 ruleId+url 去重）
        │
        ▼
allowlist 过滤（URL 前缀豁免，大小写不敏感）
        │
        ▼
阈值判定（severity >= threshold 即阻断）
        │
        ├── status=blocked → exit 1
        ├── status=pass    → exit 0
        ├── status=skipped → exit 2
        └── 配置错误        → exit 3
        │
        ▼
输出：控制台逐条打印 + 可选 JSON 报告 + ATOMGIT_OUTPUT step 输出
```

## 处理步骤

| 步骤            | 做什么                                                                          | 失败如何表现                                              |
| --------------- | ------------------------------------------------------------------------------- | --------------------------------------------------------- |
| 1. 读取参数     | 命令行参数优先，其次 `INPUT_*`（兼容连字符/下划线），最后默认值                 | 阈值非法 → `status=error`，exit 3                         |
| 2. 解析扫描目录 | 逗号分隔并归一化；`statSync` 判断是否为目录                                     | 目录不存在 → 记入 `missing`，不中断；全部不存在 → skipped |
| 3. 递归遍历     | `readdirSync({withFileTypes})`；跳过符号链接与排除项（含 report-file 隐式排除） | 单目录读取失败 → 记入 `failures`，继续其余目录            |
| 4. 读取文件     | 先取 `stat.size`，再读 Buffer                                                   | 超大/二进制 → 记入 `skipped`；读取异常 → `failures`       |
| 5. 规则匹配     | 每行对每条规则 `exec` 循环取全部匹配，`trimUrl()` 剥离尾部标点                  | 单文件异常不影响其他文件（步骤 4 已隔离）                 |
| 6. 去重         | 同一行同规则同 URL 只记 1 条                                                    | 纯逻辑，无失败路径                                        |
| 7. 豁免过滤     | URL 以任一 `allowlist` 前缀开头（大小写不敏感）即豁免                           | 语法非法条目被忽略（不阻断扫描）                          |
| 8. 阈值判定     | `SEVERITY_ORDER[finding.severity] >= SEVERITY_ORDER[threshold]`                 | —                                                         |
| 9. 输出         | 控制台逐条打印 → 可选 JSON 报告 → `ATOMGIT_OUTPUT`                              | 报告写入失败 → 降级为 skipped，exit 2                     |

## 状态与退出码

| status    | 触发条件                                               | 退出码 | 语义                             |
| --------- | ------------------------------------------------------ | ------ | -------------------------------- |
| `pass`    | 有可扫描文件，且无达到阈值的命中                       | 0      | 扫描完成且门禁通过               |
| `blocked` | 存在达到阈值的命中                                     | 1      | 门禁不通过，应阻断流水线         |
| `skipped` | 扫描目录全部不存在，或扫描文件数为 0，或报告写入失败   | 2      | **未完成有效扫描**，不能当作通过 |
| `error`   | 输入配置非法（如 `severity-threshold` 取值不在枚举内） | 3      | 配置错误，需修正 workflow        |

> `skipped` 刻意使用非零退出码：按"未扫描"与"已扫描且通过"必须区分的口径，静默返回 0 会让用户误以为门禁生效。

## 扫描规则集与 URL 提取口径

| ruleId             | 严重级别 | 匹配对象                   | 示例                                                                                                                     |
| ------------------ | -------- | -------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| `http-url`         | medium   | `http://` / `https://` URL | `https://example.com/api/v1`                                                                                             |
| `other-scheme-url` | low      | 其它 `scheme://` 协议      | `ftp://`, `ws://`, `wss://`, `git://`, `ssh://`, `file://`, `rtsp://`, `ldap://`, `jdbc://`, `mongodb://`, `redis://` 等 |

**提取口径**：

- 正则：`\bhttps?:\/\/[^\s"'<>()\\]+`（http-url）；`\b(?:ftp|ws|wss|git|ssh|file|rtsp|rtmp|ldap|ldaps|svn|jdbc|mongodb|mysql|postgres|redis|amqp|kafka|grpc):\/\/[^\s"'<>()\\]+`（other-scheme-url）。两条规则均带 `i` 标志（大小写不敏感；RFC 3986 scheme 大小写不敏感，`HTTP://EXAMPLE.com` 同样命中 http-url）。
- **尾部标点剥离**：`trimUrl()` 反复剥离结尾的 `,` `;` `.` `:` `!` `?` `)` `]` `}` `>` `"` `'` 等非 URL 字符（如 `https://a.com,` → `https://a.com`）。
- **计数口径**：同一行同一规则逐条提取所有 URL；以 `ruleId|url` 为键在同一行内去重；同一行命中不同规则分别计数。
- 整行/整文件注释不特判：URL 出现在注释或字符串中都会被报告（扫描器面向"地址硬编码"场景，注释里的地址同样是审查对象）。

## 输入参数匹配语义

### exclude-patterns（对齐 .gitignore 心智）

1. 归一化：转 `/`、剥 `./` 前缀、剥首尾 `/`（**先剥尾部再判断是否含 `/`**）。
2. 不含 `/`：按名称在任意层级匹配，支持 `*`（不跨 `/`）、`**`、`?`。
3. 含 `/`：从工作区根锚定匹配完整相对路径。
4. 不支持 `!` 反向规则（保持规则正交，避免隐式魔法）。
5. 内置默认排除：`.git`、`node_modules`（不提供关闭开关，保持输入最小化）。
6. `report-file` 隐式排除（确定性行为，不可关闭）：配置了 `report-file` 时，扫描器把 `path.resolve(workspace, report-file)` 解析出的绝对路径作为隐式排除项，与内置排除同级、按精确路径比较生效。原因：报告 JSON 自身含命中 URL，不排除时落在扫描目录内的报告（如默认 `scan-dirs: .`）会在下一轮被当作源码重新计数，`total-findings` 逐轮递增、破坏幂等性；隐式排除后无论报告落在扫描目录内还是外，同一目录连续多次运行结果一致（验证计划第 7 条覆盖）。

| 写法       | 生效范围                                |
| ---------- | --------------------------------------- |
| `test`     | 任意层级名为 `test` 的文件或目录        |
| `*.min.js` | 任意层级匹配该名字的文件                |
| `test/**`  | 仅工作区根下 `test/` 及其子路径         |
| `docs/`    | 等价 `docs`，任意层级名为 `docs` 的目录 |

### allowlist（URL 前缀豁免）

格式：多条用 `;` 分隔，单条为一个 URL 前缀。命中判定：`finding.url` 以某前缀开头（**大小写不敏感**）即豁免。

| 写法                    | 豁免范围                                                  |
| ----------------------- | --------------------------------------------------------- |
| `https://example.com`   | URL 以 `https://example.com` 开头的所有命中（含其子路径） |
| `http://localhost:8080` | 本地开发地址（大小写不敏感）                              |

- 前缀是纯字符串 startsWith 匹配，不解析 URL、不做 glob、不含通配符。
- **边界**：`https://example.com` 会同时豁免 `https://example.com.evil.com/x`（字符串开头即命中）；需要把豁免收窄到该主机时，前缀应以 `/` 结尾（如 `https://example.com/`）。文档与 README 均按此口径给出示例。
- 条目为空的写法（`;;`）自动忽略；不阻断扫描。

### severity-threshold（阻断语义）

- 枚举：`high` / `medium` / `low`，默认 `medium`。
- 判定：`SEVERITY_ORDER[finding.severity] >= SEVERITY_ORDER[threshold]` 即计入阻断。
- 默认 `medium`：`http-url`（medium）命中即阻断，`other-scheme-url`（low）仅打印。
- 想"仅打印不阻断"：设 `severity-threshold: high`（无任何规则达到 high，永不阻断，但仍逐条打印并输出 `total-findings`）。

## 模块职责（src/index.js 内部函数）

运行时仅使用 Node 内置模块（`fs`、`path`），无 `dependencies`；`@vercel/ncc` 为 devDependency 用于构建。

| 函数                                                                 | 职责                                                     |
| -------------------------------------------------------------------- | -------------------------------------------------------- |
| `getInput` / `readOptions`                                           | 参数读取：argv 优先，其次 `INPUT_*`（连字符/下划线兼容） |
| `parseCsv`                                                           | 逗号分隔解析                                             |
| `normalizePattern` / `globToRegExp` / `buildExcludes` / `isExcluded` | glob 归一化、转换、排除匹配                              |
| `parseAllowlist` / `isAllowlisted`                                   | URL 前缀豁免                                             |
| `trimUrl`                                                            | 剥离 URL 尾部标点                                        |
| `scanFile`                                                           | 逐行匹配、去重、收集 finding                             |
| `walk`                                                               | 目录递归遍历                                             |
| `writeOutputs`                                                       | 写入 `ATOMGIT_OUTPUT`                                    |
| `main`                                                               | 编排：校验 → 扫描 → 过滤 → 判定 → 输出 → 退出码          |

## 关键决策

| 决策       | 选择                                                | 理由                                                                                                                                                                          |
| ---------- | --------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 扫描引擎   | 内置正则规则，不封装外部工具                        | 零下载、Node16 直接运行、可复现                                                                                                                                               |
| 输入参数   | 5 个（4 个业务 + 1 个可选报告路径）                 | 与团队既有 secret-scan 契约一致，覆盖需求且不额外膨胀                                                                                                                         |
| URL 完整性 | 逐条提取（同一行多条 URL 全打印），不做整行单条截断 | 满足"逐条打印"的核心诉求                                                                                                                                                      |
| 豁免语义   | URL 前缀匹配，替代 ruleId:pathGlob:fingerprint      | URL 本身即定位锚点，前缀豁免比指纹更直观；指纹对 URL 无意义                                                                                                                   |
| 打印策略   | URL 完整打印、不做脱敏                              | URL 非凭证；脱敏会破坏"逐条打印"用途（与 secret-scan 的脱敏策略有意区分）                                                                                                     |
| 阈值与开关 | 只保留 `severity-threshold`；`high` 即"仅打印"      | 避免再引入 `fail-on-found` 造成语义重叠                                                                                                                                       |
| 工程形态   | `src/index.js` + ncc `dist/index.js`                | 符合 C19/C21 标准；supplement 内嵌版与 src 语义一致，评审可对照；`report-file` 隐式排除与 `hasOwnProperty` 守卫为 supplement 先行、src 随 v0.1.1 对齐，对齐前对照须计该版本差 |
| 退出码     | 0/1/2/3 四态                                        | 区分通过、阻断、未扫描、配置错误                                                                                                                                              |
| 报告路径   | 相对工作区根并相对化                                | 下游按路径关联时不带 CI 临时目录前缀                                                                                                                                          |
| 报告自排除 | `report-file` 解析后绝对路径作为隐式排除项          | 报告 JSON 含命中 URL，落在扫描目录内会被自扫描导致计数逐轮递增；隐式排除为确定性契约，幂等不依赖使用方自觉                                                                    |

## 涉及文件

| 文件                                                   | 操作     | 说明                                                                                                                                |
| ------------------------------------------------------ | -------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| `action.yml`                                           | 新增     | inputs 声明、`using: node16`、入口 `dist/index.js`                                                                                  |
| `package.json`                                         | 新增     | `"test": "node --test"`、`"build": "ncc build src/index.js -o dist"`、`engines.node >= 16`、零 dependencies（ncc 为 devDependency） |
| `src/index.js`                                         | 新增     | 自包含扫描器（与 supplement 内嵌版语义一致；版本差见方案概述）                                                                      |
| `test/*.test.js`                                       | 新增     | 纯函数（URL 提取/trim/exclude/allowlist）、契约（默认值与非法阈值）、端到端（三态 + 重复运行幂等）                                  |
| `dist/index.js`                                        | 构建产物 | ncc 输出，`node -c` 校验语法，禁止手改                                                                                              |
| `README.md`                                            | 新增     | 输入输出、匹配语义对照表、退出码、权限说明                                                                                          |
| `.gitcode/workflows/self-test.yml`                     | 新增     | 插件仓自测（正向 + 负向独立 workflow）                                                                                              |
| `openlibing-docs/.../task_design/hardcoded-url-scan/*` | 新增     | 本文档包                                                                                                                            |

## 验证计划

1. `npm ci` 安装 devDependency。
2. `node --test` 跑单测（纯函数 / 契约 / 端到端三态）。
3. `npm run build` 后 `node -c dist/index.js` 验产物语法。
4. 源码模式 `node src/index.js` + `ATOMGIT_WORKSPACE` fixture 冒烟（正向：命中打印；负向：blocked/1 与 skipped/2）。
5. 增量覆盖率（C64：`-action` 仓 ≥100%）。
6. 端到端：`openlibing-cicd-test` 自测分支跑真实流水线（公用执行机 + 自定义执行机 + 私仓）正向与负向用例。
7. 幂等用例：`report-file` 落在扫描目录内（如默认 `scan-dirs: .`）时，同一目录连续运行两次，第二次 `total-findings` 与第一次一致（报告自身被隐式排除，不参与计数）。

## 风险与缓解

| 风险                         | 缓解                                                                                                                                                     |
| ---------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 正则误报导致门禁噪音         | 规则限定 `scheme://` 形态与高信噪比协议清单；`other-scheme-url` 定为 low，默认阈值不阻断                                                                 |
| URL 尾随代码符号被误截       | `trimUrl()` 剥离尾部非 URL 字符；单测覆盖 `,` `)` `"` 等收尾场景                                                                                         |
| 大仓库遍历慢                 | 默认排除 `.git`/`node_modules`；跳过 >2MB 与二进制文件；用户可限定 `scan-dirs`                                                                           |
| 扫描目录配置错误导致"假通过" | 目录不存在或扫描文件为 0 时返回 `skipped`（exit 2），显式失败                                                                                            |
| Node16 与高版本行为差异      | 只用 ES2019 语法与内置模块；Phase 3 增加 node16 加载兼容用例                                                                                             |
| 豁免误放行                   | allowlist 为显式前缀（startsWith）匹配且大小写不敏感，文档明确边界并建议以 `/` 收尾；前缀不解析 URL 避免隐式模糊匹配（C85）                              |
| report-file 自包含误报       | 已缓解（确定性）：`report-file` 解析后绝对路径作为隐式排除项（排除语义第 6 条），报告落在扫描目录内也不参与计数，重复运行结果一致（验证计划第 7 条覆盖） |

## 跨仓影响

| 仓库                                   | 影响                                                                     |
| -------------------------------------- | ------------------------------------------------------------------------ |
| `sky140/hardcoded-url-scan-action`     | 新增插件本体，无存量用户；已决策迁入 `openlibing` 组织（见下方迁入说明） |
| `openlibing-test/openlibing-cicd-test` | 新增自测 workflow，仅自测分支，不合入主干                                |
| `openlibing-docs`                      | 新增 spec 文档，走 docs PR 归档                                          |

无对外接口契约变更，无数据模型变更，无存量调用方（全新插件，C44 无兼容负担；C45 不适用）。

### 仓归属迁入说明（2026-12-11 评审决策）

插件仓归属按检视意见（讨论 2bbf41d7）决策**迁入 `openlibing` 组织**，接入组织统一治理（保护分支、pre-commit 流水线、代码度量）：

- **决策时间点**：2026-12-11，组织仓目标 `openlibing/hardcoded-url-scan-action`。
- **执行状态**：组织仓创建暂受命名空间权限阻塞（`sky140` 在组织内为 `customized` 角色，建仓 API 与 CLI 均返回 422 Forbidden）；迁入准备已在插件仓本地完成 commit（组织治理文件 `.pre-commit-config.yaml` / `.gitleaks.toml` / `.gitcode/workflows/pre-commit.yml` / `code-metrics.yml`、README 接入示例切换 `openlibing/` 引用、pre-commit 全量验证通过），待组织仓就绪后连同全量历史与 tag 一次推送。
- **迁入后同步**：本目录接入示例 `hardcoded-url-scan-action-workflow.yml` 的 `uses:`、本表仓行、插件仓 README 同步切换为 `openlibing/hardcoded-url-scan-action@v0.1.0`；治理配置（默认分支保护 `pusher` 置空、合并仅 `openLiBingCI`、PR 设置、pre-commit 与代码度量流水线）按 `gitcode-repo-create` 规范应用。
- **历史锚点**：业务 Issue #1 / PR #1 保留在原个人仓（原仓保留不删，URL 持续有效，作为交付历史锚点）；tag `v0.1.0`（附注）与 `v0`（浮标）对象随 git 迁移指向同一 commit，不重打。

## P1 条款核销

| 条款 | 落实                                                                                                                |
| ---- | ------------------------------------------------------------------------------------------------------------------- |
| C02  | 接入示例与 supplement 用 `[ 'self-hosted','default' ]`，自测 workflow 按场景选 `codearts-hosted` 池 + `slim` flavor |
| C33  | 仅 5 个输入参数，目录/排除/阈值等可推断项不再额外声明                                                               |
| C38  | 本插件无共享凭证场景，不适用（无 secrets 输入）                                                                     |
| C39  | `exclude-patterns` 对齐 .gitignore 心智；allowlist 用明确前缀语义                                                   |
| C44  | 全新插件，无存量用户；默认值与语义在契约 yml 中固化                                                                 |
| C45  | 无存量破坏性迁移，不适用                                                                                            |
| C50  | 无 AK/SK 类凭证参数                                                                                                 |
| C57  | 插件只读取工作区文件，不请求任何远端接口、不写库                                                                    |
| C79  | 插件内无任何 clone 逻辑                                                                                             |
| C85  | 豁免用 URL 显式前缀（startsWith）匹配，排除用显式 glob，无隐式路径段模糊匹配                                        |
