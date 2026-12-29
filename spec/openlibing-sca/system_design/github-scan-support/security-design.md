# 安全设计：github-scan-support

## 1. 资产与信任边界

### 1.1 保护对象

GitHub PAT、私有仓源码/diff、项目与仓库映射、PR 作者标识、扫描结果、内部网络信息和扫描资源为本次新增外部链路的主要资产。详细数据流见同目录 `threat-model.md`。

### 1.2 边界决策

| 决策                                       | 实现位置                                   | 验证                                       |
| ------------------------------------------ | ------------------------------------------ | ------------------------------------------ |
| GitHub API 与 Git 服务是唯一新增外部信任域 | `GithubUrlUtil`、`GithubApiClient`、下载层 | URL 单测、外发 mock、部署白名单检查        |
| API/clone 响应均按不可信输入处理           | client 解析、文件复制、本地 diff           | 畸形 JSON、路径、分页、大小和 symlink 测试 |
| 临时工作区属于敏感数据边界                 | `DownLoadFilesUtils`、本地 fallback        | 成功/失败清理、路径穿越和磁盘预算测试      |

选择固定 GitHub.com 而非任意 Enterprise 域名，原因是多域 API、凭证和 redirect 信任模型尚未设计完整；后续若支持 Enterprise 必须重新威胁建模。

## 2. STRIDE 威胁建模决策

| 威胁重点         | 设计决策                                       | 对应任务      |
| ---------------- | ---------------------------------------------- | ------------- |
| 身份伪造与越权   | 精确 host、项目/PAT/仓库绑定、未知平台默认拒绝 | Task 2/3/4    |
| 数据篡改与不完整 | 显式完整性、分页上限、本地 Git 校验、失败关闭  | Task 6/8      |
| 信息泄露         | PAT 主机绑定、环境注入、日志/异常最小化        | Task 3/5/9/11 |
| 拒绝服务         | HTTP/分页/文件/磁盘/重试预算，遵守 rate limit  | Task 5/6/8    |
| 抵赖             | scanId/projectId 关联的操作和外部调用审计      | Task 11/12    |

被否决的方案：继续增加第三个 if/else、任意 host 透传、URL 拼接 token、以空 List 表示失败、无限重试、为绕过 API 上限而无预算全量 clone。

## 3. 认证与授权设计

### SEC-02：PAT 最小权限和项目隔离

- 使用 fine-grained PAT，限定选定仓库，只授予 Contents(read) 和 Pull requests(read)；私有仓需要时启用，公共仓可匿名。
- 优先读取当前 projectId 的 `github_token/github_login`，其次全局 `sca.github.token`，最后匿名；不得查询或借用其他项目账号。
- repo、projectId、platform 必须在扫描入口一致校验；账号记录不存在或字段为空时按空值处理，不抛未处理空指针。
- PAT 由管理员签发，设置到期时间；泄露时先吊销，再轮换配置并触发必要扫描失败排查。
- 备选方案 GitHub App 具有更好的额度和短寿命凭证，但涉及新授权模型，本期不引入。

验证：`PlatformUtilTest` 覆盖优先级、空账号和跨项目；gamma 使用两个项目验证 PAT 不串用。对应 Task 3/12。

### SEC-03：凭证传输与主机绑定

- REST 仅向 `api.github.com` 发送 `Authorization: Bearer <PAT>`。
- Git 仅向标准化 `https://github.com/<owner>/<repo>.git` 发送 Basic，用户固定 `x-access-token`；通过 `GIT_CONFIG_*` 注入，不写 remote URL、命令行或 `.git/config`。
- 无 PAT 时不发送 Authorization/Basic，避免空 `":"` 凭据。
- 禁止自动跨域转发 Authorization；重定向默认关闭，确需允许时仅同 host HTTPS 且重新校验。

验证：mock 检查请求头、redirect 和 clone 环境；扫描日志与保存的 Git config。对应 Task 3/5/9。

## 4. 输入与输出安全

### SEC-01：URL、SSRF 和路径白名单

- 只接受 HTTPS `github.com`；拒绝 userinfo、query、fragment、相似域名和额外路径。
- owner/repo 逐段校验并编码，PR 号为正整数；文件 path 按段编码，拒绝绝对路径、`..` 和反斜杠逃逸。
- API 基址由服务端配置，生产固定 `api.github.com`；不得使用请求或 GitHub 响应里的任意 URL 作为下一次外发目标。
- 继续调用既有 SSRF 防护，但不能以通用 URL 校验替代平台 host 白名单。

验证：恶意 URL 矩阵、DNS/redirect mock、结果源码路径测试。对应 Task 2/5/11。

### SEC-04：输出、错误与日志脱敏

- 对调用方返回可操作但不过度暴露的信息，例如“GitHub 仓库/PR 不存在、私有或当前凭证无权限”；不返回 PAT、响应原文、内部地址或堆栈。
- 日志禁止记录 Authorization、token、clone Basic、PR body、源码、patch 和完整 query。
- 可记录 scanId、projectId、platform、host、endpoint 模板、HTTP 状态、耗时、重试次数、分页数、完整性和错误类别。

验证：日志关键字扫描、异常契约测试、HTTP 错误 fixture。对应 Task 5/7/11。

## 5. 数据保护

### SEC-08：最小化与生命周期

- PR detail 只保留扫描所需 login、owner/repo、ref、SHA 和 clone URL；不采集 email、profile、bio 等额外个人数据。
- 私有源码/diff 只进入受控工作区和既有扫描存储，不写入普通日志；临时文件和 Git 配置在成功/失败后均清理。
- 结果查询沿用既有项目权限和字段，不因 GitHub 扩展新增公开数据。
- 全局和项目 PAT 使用既有配置加密机制加密存储（openlibing-common SecurityUtil 密钥解密 + 配置中心加密下发）；jasypt-spring-boot-starter 已按 Issue #174 因 CVE-2026-9370 移除，禁止重新引入。文档和测试只使用占位符。

验证：实体/Mapper 字段审查、数据库与日志抽样、清理测试。对应 Task 3/6/9/11/12。

## 6. 依赖与供应链安全

### SEC-10：复用现有依赖

- 使用现有 Apache HttpClient、JGit/Git 和 JSON 库，不新增 GitHub SDK 或第三方镜像服务。
- GitHub API version 和 media type 在 client 中集中定义；契约测试固定请求，避免升级悄然改变解析。
- 不通过未经批准的代理、gh-proxy 或镜像获取私仓代码；公仓镜像也不在本期范围内。
- 若后续新增 SDK，必须另做依赖漏洞、许可证、维护状态和凭证权限评估。

验证：检查 `pom.xml` 无新增 GitHub 依赖，契约测试覆盖 API header。对应 Task 5/12。

## 7. 部署与运行时安全

### SEC-05：HTTP、限流和重试边界

- connect 5s、read 30s、单请求总预算 60s；网络/5xx 默认最多重试 2 次并采用有界退避。
- 403/429 读取 `retry-after`、`x-ratelimit-remaining`、`x-ratelimit-reset`；遵守服务端等待要求，但超过本地等待预算时明确失败。
- 不在 MQ 消费线程睡眠至小时级 reset，不无限重试；匿名 60 次/小时按出口 IP 计算并记录降级原因。
- 401 不重试，404 不盲重试，解析失败不重试；这些都不能转成空结果。

验证：受控时钟和 mock header，验证最大请求数、耗时和最终错误。对应 Task 5。

### SEC-06：分页、文件与资源预算

- PR files、commits、compare 均设置最大页数/条目并检测重复页；到达 GitHub 上限仍有多余数据时标记 incomplete。
- 本地 fallback 限制文件数、单文件字节、累计读取字节、临时磁盘和执行时长；按需读取 blob，禁止一次性加载全仓。
- 超预算扫描失败并记录类别，不降低文件清单或 diff 完整性要求。

验证：3000 文件、250 commits、300 compare 文件、大文件、磁盘和超时 fixture。对应 Task 6/8。

### SEC-07：工作区与命令安全

- clone/fetch 参数使用数组形式并沿用 `CmdInjection` 校验；remote URL 不含凭证。
- 工作区按规范化 project/repo/PR 构造，复制前 normalize，拒绝穿越和危险 symlink。
- 本地 fallback 使用独立临时目录，不能复用其他扫描任务目录；`finally` 清理，失败清理只告警不掩盖原始错误。

验证：命令参数、路径、并发任务隔离和清理测试。对应 Task 8/9。

### SEC-09：审计与可观测

- 每次扫描触发和 GitHub 外部调用可通过 scanId/projectId 关联；审计包含 actor/action/resource/decision/reason 的既有字段。
- 记录 API 成功率、限流、匿名降级、不完整兜底、fallback 超限和清理失败；有既有指标通道时按 platform/endpoint 模板聚合，不引入高基数 URL 标签。
- 日志遵循平台保留策略；不得通过“排障”临时开启 token、响应体或 patch 日志。

验证：日志/trace 抽查、告警事件模拟、敏感字段扫描。对应 Task 11/12。

### 部署约束

- 出网只开放 `api.github.com:443`、`github.com:443` 和受控 DNS/代理；生产 `github.api.url` 启动时校验 allowlist。
- PAT 由配置中心加密下发，不写入镜像、仓内 yaml/properties 或测试 fixture。
- 容器继续非 root 运行，临时卷有容量限制；不新增 privileged 权限或宿主机路径。

## 8. 失败模式与应急

### SEC-11：失败安全

| 失败                | 默认动作               | 禁止行为                       |
| ------------------- | ---------------------- | ------------------------------ |
| PAT 无效/权限不足   | 扫描失败，提示检查凭证 | 匿名重试私仓、借用其他项目 PAT |
| 分页/响应不完整     | 本地 Git 兜底或失败    | 写成空 diff、继续出合规结果    |
| 大文件/大 PR 超预算 | 失败并记录资源类别     | 无限制 clone、读取或重试       |
| GitHub 不可用/限流  | 有界重试后失败         | MQ 线程无限等待、持续打满 API  |
| 工作区异常          | 隔离任务并清理         | 使用其他项目目录或忽略路径穿越 |
| 结果源码获取失败    | 返回既有错误契约       | 落入 Gitee 或信任任意外部 URL  |

PAT 泄露应急：吊销 PAT → 轮换全局/项目配置 → 检查日志、Git config、MQ 和异常是否泄露 → 排查异常仓库访问 → 必要时暂停 GitHub 扫描入口。功能回滚可关闭 GitHub 仓登记/扫描入口，不影响 Gitee/GitCode。

## 9. 验证计划与事后审查

| 层级     | 验证内容                                                    | 对应任务      |
| -------- | ----------------------------------------------------------- | ------------- |
| 单元测试 | URL、PAT、匿名、header、错误、状态、分页、大小、路径和清理  | Task 2–11     |
| 契约测试 | GitHub API、raw media type、rate limit、redirect、完整性    | Task 5/6/8/11 |
| 资源测试 | 大 PR、多页、超长历史、超大文件、磁盘和超时预算             | Task 8/12     |
| 安全测试 | SSRF、跨项目 PAT、日志泄露、路径穿越、跨域 redirect         | Task 12       |
| 回归测试 | Gitee/GitCode 行为等价、GitHub 扫描结果 A/B                 | Task 1/12     |
| 事后审查 | `gitcode-security-check` 按 SEC-01–SEC-11 逐项核查最终 diff | Task 12       |

完成判据不是“代码已接入 GitHub”，而是所有安全约束都有实现位置、测试证据和失败关闭行为；不满足时不得进入业务 PR。
