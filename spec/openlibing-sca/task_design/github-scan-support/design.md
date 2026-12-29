# github-scan-support — 技术设计

## 1. 方案概述

新增 GitHub 平台适配层，以统一 URL 解析、凭证提供和 `PlatformApiClient` 路由替代散落的 Gitee/GitCode 二元分支。版本扫描和 PR 扫描继续复用既有 MQ、下载、扫描、入库与结果查询主流程，平台差异在适配层内完成。

本期只接入 GitHub.com。对 GitHub API 的分页、数量上限、文件大小和限流采用“有界请求 + 完整性显式表达 + 本地 Git 兜底/明确失败”的策略，禁止用空结果掩盖不完整响应。

## 2. 当前代码约束与改造点

| 当前位置                                                                   | 当前行为                                                               | 本设计改造                                                      |
| -------------------------------------------------------------------------- | ---------------------------------------------------------------------- | --------------------------------------------------------------- |
| `ProjectConstant.RepoPlatform`                                             | 仅 gitee/gitcode/gitlab                                                | 增加 `PLATFORM_GITHUB`                                          |
| `IntegrationApiServiceImpl#checkUrl/buildRepoUrl/buildPersonScanRequestVO` | PR 路径按 `/pull` 或 `/pulls` 分割，GitHub `/pull/{n}` 易误解析        | 统一使用解析后的仓库坐标和 PR 号，不再重复 split                |
| `getPrParams/getDetailParams`                                              | PR detail 只适配 Gitee/GitCode                                         | GitHub detail 完整映射到现有 `PersonScanRequestPo` 必填字段     |
| `buildFileCheckUrl/getPrFileSize`                                          | 文件数只取一页，GitHub URL 为空                                        | 复用有界分页 client，文件计数和下载共用完整性结果               |
| `downloadCodeFiles/downloadVersionFiles/processScanossFiles`               | 下载、token、分支校验只有 Gitee/GitCode 分支                           | 接入平台路由；非 GitCode 不再默认落入 Gitee                     |
| `ScanCommonServiceImpl`                                                    | files/commits/compare/contents 的 token 和 URL 均为二元选择            | 迁移到 client；统一分页、状态和错误语义                         |
| `DownLoadFilesUtils`                                                       | Git refSpec 可复用，但无条件 Basic、工作区写死 gitcode、只清理 GitCode | 匿名不注入认证；目录平台化；通用清理；保留 `refs/pull/{n}/head` |
| `OpenScanServiceImpl#buildApiUrl`                                          | 非 GitCode 默认 Gitee                                                  | 结果源码查看接入平台 client                                     |
| `PlatformUtil`                                                             | 只有 Gitee/GitCode token/user，项目账号可空指针                        | 增加 GitHub 全局/项目 PAT，处理无账号和匿名场景                 |

## 3. 平台适配架构

### 3.1 组件

```text
GithubUrlUtil
  └─ 解析并校验 RepoCoordinates(owner, repo, prNumber?, cloneUrl)

PlatformUtil / PlatformCredentialProvider
  └─ 按 projectId + platform 提供全局或项目级凭证

PlatformApiClientRegistry
  ├─ GiteeApiClient    （存量行为等价迁移）
  ├─ GitcodeApiClient  （存量行为等价迁移）
  └─ GithubApiClient   （新增）
        ├─ PR detail/files/commits
        ├─ compare / contents / raw
        ├─ repo metadata / branch
        └─ 分页、状态、限流和完整性处理
```

SPI 是控制新增平台复杂度的架构决策，不是改变对外接口的前提。迁移前先补 Gitee/GitCode 行为表征测试；迁移过程中不得顺带修改既有业务语义。

### 3.2 内部模型

统一模型至少包括：

- `RepoCoordinates`：owner、repo、可选 PR 号、标准化 clone URL。
- `PlatformPrDetail`：base/head SHA 和 ref、源/目标 owner/repo、clone URL、创建者 login、标题及现有请求必填字段。
- `PlatformPrFile`：filename、previousFilename、统一 status、additions/deletions/changes、patch、patchAvailable、binary。
- `PageResult<T>`：items、page、hasNext、complete、incompleteReason；不能只返回 List。
- `DiffResult`：files、complete、incompleteReason、base/head；`files=[]` 仅在服务端明确返回完整空结果时成立。
- `FileContent`：bytes、size、encoding、truncated=false；文本转换由调用方显式执行，二进制不强制转字符串。
- `RepoMetadata`：sizeKb、visibility、defaultBranch、cloneUrl。

`PlatformApiClient` 方法覆盖 PR detail/files/commits、compare、contents、repo metadata 和 branch 查询。版本 scanoss 配置读取复用 contents 能力，不再构造平台私有 URL。

## 4. URL 与 GitHub API 适配

### 4.1 URL 解析

仅接受 HTTPS 且 host 精确等于 `github.com`。仓库路径为 `/<owner>/<repo>` 或 `/<owner>/<repo>.git`，PR 路径为 `/<owner>/<repo>/pull/<positive-int>`。

拒绝 userinfo、query、fragment、相似域名、额外路径段、空 owner/repo、路径穿越和非法 PR 号。API URL 由解析后的 path segment 编码构造，不使用输入 URL 的 host、userinfo 或任意 `download_url` 作为外发地址。

### 4.2 REST 映射

| 能力       | GitHub REST API                                       | 适配要求                                                                                |
| ---------- | ----------------------------------------------------- | --------------------------------------------------------------------------------------- |
| PR 详情    | `GET /repos/{owner}/{repo}/pulls/{n}`                 | 映射 head/base、user.login、head.repo/base.repo 和 clone_url；head.repo=null 时明确失败 |
| PR 文件    | `GET .../pulls/{n}/files?per_page=100&page=x`         | 有界分页、状态归一、patch 可用性和 3000 文件上限检测                                    |
| PR commits | `GET .../pulls/{n}/commits?per_page=100&page=x`       | 有界分页；250 commits 上限之外不能误判 force-push                                       |
| compare    | `GET .../compare/{base}...{head}?per_page=100&page=x` | 处理分页、300 文件上限及 files 缺失/为空语义                                            |
| 文件内容   | `GET .../contents/{path}?ref={sha}`                   | 小文件 JSON/base64，大文件 raw；path 按段编码                                           |
| 仓库元数据 | `GET /repos/{owner}/{repo}`                           | 读取 size(KB)、visibility、default_branch、clone_url                                    |
| 分支       | `GET .../branches/{branch}`                           | branch 按段编码，404 与请求失败分开处理                                                 |

请求使用 `Accept: application/vnd.github+json` 和固定 API version header；有 PAT 时使用 `Authorization: Bearer <PAT>`，无 PAT 时不发送 Authorization。

## 5. 版本扫描设计

### 5.1 入口与平台来源

| 场景         | 真实入口                              | 平台来源                                                           |
| ------------ | ------------------------------------- | ------------------------------------------------------------------ |
| 普通版本扫描 | `POST /scan/version`                  | repoUrl 经 `GithubUrlUtil` 识别，并与 `repo_info` 核对             |
| 手动登记     | `POST /version/scan/save`             | `ManualVersionScanServiceImpl#addRepo` 从 `repoInfo.platform` 复制 |
| 手动启动     | `POST /version/scan/startVersionScan` | 已登记的 `tbl_manual_version_scan.platform`                        |
| 定时扫描     | 既有调度入口                          | 已登记的 `tbl_manual_version_scan.platform`                        |
| 结果查询     | `GET /scan/version/result`            | 既有契约不变                                                       |

### 5.2 大小查询的三种语义

| 场景                 | GitHub size 的用途 | 必须保持的语义                                                               |
| -------------------- | ------------------ | ---------------------------------------------------------------------------- |
| 定时版本扫描         | `queryRepoSizeKb`  | `>102400KB` 跳过并写 `is_oversize=1`；大小未知沿用既有 fail-open 并记录原因  |
| 手动启动             | 大/小 MQ 分流      | 大仓不因此跳过；查询失败进大队列                                             |
| 普通 `/scan/version` | 大/小 MQ 分流      | GitHub 使用 repo metadata，避免递归 tree；Gitee/GitCode 行为不在本需求中重写 |

### 5.3 下载与扫描

1. 通过 client 校验分支并获取元数据。
2. 复用 `git clone --depth 1 -b <branch>`；有 PAT 时以 `x-access-token:<PAT>` 生成 Basic 环境变量，无 PAT 时不注入 `GIT_CONFIG_*`。
3. clone URL 只取标准化的 `https://github.com/<owner>/<repo>.git`，不嵌凭证。
4. scanoss 配置通过 GitHub contents 获取，分支不存在或配置读取失败按现有扫描失败语义处理。
5. 后续 WFP、scanoss、scancode、解析和入库完全复用。

## 6. PR 扫描设计

### 6.1 主流程

```text
POST /scan/pr
  → GitHub URL 解析 + repo_info 校验
  → GithubApiClient.getPrDetail
  → 完整分页 listPrFiles → 文件数 → MQ 分流
  → refs/pull/{n}/head 浅 fetch + 增量文件复制
  → PR commits 校验 base SHA
      ├─ base 在提交链：compare(base...head)
      └─ base 不在提交链/force-push：contents 或本地 Git 直接 diff
  → 扫描、入库、自动分析、清理
  → GET /scan/result / 结果详情源码查看
```

PR detail 必须满足现有 `PersonScanRequestPo` 的必填字段。创建者只取 `user.login`，源/目标仓分别取 head/base repo 信息；不得把 GitHub 的 `repo.name` 当成 full name，也不得假设 fork repo 永远存在。

### 6.2 文件状态归一

| GitHub status      | 内部状态与动作                                                 |
| ------------------ | -------------------------------------------------------------- |
| added              | `added`，复制目标文件并参与 diff                               |
| modified / changed | `updated`，复制目标文件并参与 diff                             |
| removed            | `deleted`，不复制文件，保留删除 diff                           |
| renamed            | `renamed`，保留 previousFilename，按既有重命名规则处理目标文件 |
| copied             | 目标文件按 `added` 处理，记录来源路径供诊断                    |
| unchanged          | 不下载、不生成变更行                                           |

patch 缺失不能等价于无修改。二进制文件设置 `patchAvailable=false`；文本文件缺 patch 时进入本地 diff 兜底。

### 6.3 下载、目录与清理

- 继续优先尝试现有 MR ref，再使用 GitHub `refs/pull/{n}/head`；GitHub 最终必须命中后者。
- 工作区按 `platform=github` 构造，不再固定写入 `gitcode` 目录；调用方和复制逻辑使用同一路径。
- 泛化临时 `pr-repo` 清理条件，GitHub 成功和失败路径都执行尽力清理。
- 保留现有软链接、路径穿越和扩展名黑名单防护。

### 6.4 结果源码查看

`OpenScanServiceImpl` 通过平台 client 获取文件内容。GitHub 使用 contents/raw，按 `scanInfo.commitId` 固定 ref；不把 GitHub 请求落到 Gitee，也不直接信任响应中的外部 URL。

## 7. 分页、上限与本地 Git 兜底

### 7.1 完整性规则

| 能力       | GitHub 限制              | 处理                                                       |
| ---------- | ------------------------ | ---------------------------------------------------------- |
| PR files   | 100/页，最多 3000 文件   | 顺序分页；达到上限仍有多余数据时标记 incomplete 并本地兜底 |
| PR commits | 100/页，最多 250 commits | 截断时不得直接判定 force-push；用本地提交链校验            |
| compare    | 文件列表最多 300         | 截断、files 缺失或状态不完整时本地兜底                     |
| 分页通用   | Link/空页/重复页异常     | 有最大页数、最大条目和重复检测；异常失败，不写空结果       |

API 返回完整空数组才表示真实空结果；HTTP 失败、解析失败、被截断和超时都不是空结果。

### 7.2 本地 Git 兜底

现有 PR head `--depth 1` 快照不包含 base 和历史，不能直接承担完整 diff。兜底需使用独立临时工作区：

1. fetch base/head SHA 及 merge-base 所需历史；不能用固定深度“猜”完整性。
2. 用 Git tree/diff 生成 name-status、重命名和完整文件清单。
3. 文本 patch 和文件内容按需读取 blob，避免一次性加载全部文件。
4. 设置最大文件数、单文件字节数、总读取字节数、临时磁盘和超时预算；超限明确失败。
5. 无论成功失败都清理临时工作区，不记录 remote 凭证或 patch 内容。

## 8. 文件内容与 force-push

| 文件大小/类型     | 设计行为                                                         |
| ----------------- | ---------------------------------------------------------------- |
| `<=1MB` 文本      | contents JSON + base64，校验 size 和完整解码                     |
| 1–100MB           | `application/vnd.github.raw+json`；raw 不再按 JSON 解析          |
| `>100MB`          | contents API 不支持，使用本地 blob；超资源预算则明确失败         |
| added/removed     | 允许一侧为空，另一侧必须正确获取，不能因空侧直接回退全量 PR diff |
| 二进制            | 不执行文本 MyersDiff，不参与文本行继承；按既有二进制扫描规则处理 |
| symlink/submodule | 按 GitHub type 和现有工作区安全策略处理，不跟随到仓外路径        |

## 9. 凭证、错误与限流

### 9.1 凭证优先级

1. 项目公共账号中当前 projectId 的 GitHub PAT/login；
2. 全局加密 `sca.github.token`，Git 用户固定为 `x-access-token`；
3. 均无 token 时匿名访问公有仓。

项目账号记录不存在、字段为空或 projectId 不匹配时不得跨项目借用 PAT。项目级字段需要 framework、SCA 实体和 Mapper 同步扩展；联动未就绪前只能使用全局 PAT 或匿名，且不得宣称项目级 PAT 验收完成。

### 9.2 错误处理

| 场景                 | 处理                                                                           |
| -------------------- | ------------------------------------------------------------------------------ |
| 401                  | 凭证无效，扫描失败并提示检查 PAT，不返回响应原文                               |
| 403/429 + rate limit | 读取 `retry-after` / `x-ratelimit-reset`，执行有界退避；不可接受等待时明确失败 |
| 其他 403             | 权限或二级限流，按响应头分类，不当作空结果                                     |
| 404                  | 返回“仓库/PR 不存在、私有或当前凭证无权限”，不声称能区分所有私仓情况           |
| 5xx/网络错误         | 有界重试，最终失败；connect/read/overall 均设置超时                            |
| 解析或字段缺失       | 扫描失败并记录缺失字段，不以默认值伪造完整结果                                 |

网络/5xx 默认最多重试 2 次，connect 5s、read 30s、单请求总预算 60s；rate limit 不在 MQ 线程中长时间睡眠，等待超过预算时结束本次扫描并给出可重试原因。

## 10. 配置与数据模型

| 配置/字段                          | 设计                                                                                                                                                                                                       |
| ---------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `sca.github.token`                 | 全局 PAT，经既有配置加密机制加密存储（openlibing-common SecurityUtil 密钥解密 + 配置中心加密下发）；jasypt-spring-boot-starter 已按 Issue #174 因 CVE-2026-9370 移除，禁止重新引入；默认空表示允许公仓匿名 |
| `github.api.url`                   | 默认 `https://api.github.com`，仅测试环境可指向受控 mock；生产校验 host allowlist                                                                                                                          |
| `github_login/github_token`        | 项目级覆盖，framework 账号表和 SCA 实体/Mapper 联动，token 加密                                                                                                                                            |
| `repo_info.platform`               | 写入 `github`，本仓字符串字段无需 schema 变更                                                                                                                                                              |
| `tbl_manual_version_scan.platform` | 从 repo_info 复制 `github`，本仓无 schema 变更                                                                                                                                                             |

不增加 GitHub Enterprise 域名列表、多域 API 映射或每域凭证配置。

## 11. 安全约束映射

| 安全约束                      | 设计落点                                         |
| ----------------------------- | ------------------------------------------------ |
| SEC-01 URL/host 白名单        | GithubUrlUtil、API URL 构造、结果源码查看        |
| SEC-02 PAT 最小权限与项目隔离 | PlatformUtil、项目账号 Mapper、framework 联动    |
| SEC-03 凭证主机绑定           | Bearer/Basic 构造、redirect、clone URL           |
| SEC-04 日志与错误脱敏         | client、下载、MQ、异常处理                       |
| SEC-05 HTTP 与限流边界        | GithubApiClient                                  |
| SEC-06 完整性与资源预算       | 分页、本地 Git fallback、文件读取                |
| SEC-07 工作区安全             | clone/fetch、路径、清理                          |
| SEC-08 数据最小化             | PR detail 映射、日志和持久化                     |
| SEC-09 审计可观测             | scanId/projectId/host/status/duration 日志与指标 |
| SEC-10 依赖与部署             | 复用现有依赖、固定出网白名单                     |
| SEC-11 失败安全与应急         | 失败关闭、PAT 吊销、匿名/限流降级                |

详细依据见配套 `threat-model.md` 和 `security-design.md`。

## 12. 验证策略

1. **表征与单测**：先固定 Gitee/GitCode 行为，再覆盖 GitHub URL、detail、status、分页、上限、文件大小、匿名、PAT、错误和清理。
2. **契约测试**：使用受控 mock 验证 GitHub 请求路径、header、分页、raw media type、rate limit 和响应映射，不访问真实私仓。
3. **本地 Git 测试**：构造多页、force-push、renamed/removed、二进制、超大文本和超预算 fixture，证明无静默截断。
4. **存量回归**：运行 `IntegrationApiServiceImplTest`、`ScanCommonServiceImplTest`、`DownLoadFilesUtilsTest`、`ManualVersionScanServiceImplTest`、`PlatformUtilTest` 及全量测试。
5. **gamma E2E**：公仓匿名和 PAT、私仓 PAT、普通/手动/定时版本扫描、GitHub PR、fork、force-push、大 PR 降级、结果源码查看和清理。
6. **安全验证**：SSRF、跨域 redirect、跨项目 PAT、日志扫描、资源上限和事后 `gitcode-security-check`。

## 13. 风险与缓解

| 风险                                | 缓解                                                         |
| ----------------------------------- | ------------------------------------------------------------ |
| SPI 等价迁移引入 Gitee/GitCode 回归 | 先表征测试，分小步迁移，禁止夹带业务重构                     |
| GitHub 外部可用性和共享匿名额度     | 生产私仓/批量扫描使用 PAT；有界重试和明确失败                |
| 大 PR 本地兜底增加磁盘和耗时        | 独立预算、按需读 blob、超时和清理；超限不伪造结果            |
| 项目级 PAT 跨仓字段未就绪           | 作为明确交付依赖；未就绪时仅全局 PAT/匿名，不读取不存在字段  |
| GitHub 响应字段和限制变化           | 契约测试、完整性状态、解析失败关闭                           |
| 既有扫描结果口径变化                | 只适配平台数据获取，扫描和合规规则不变，做同 commit A/B 对比 |

## 14. 对原需求设计说明书的修正

- 手动版本端点修正为 `/version/scan/*`，不是 `/manual/version/scan/*`。
- “clone 层零改动”修正为“底层 Git 命令可复用，但匿名认证、目录、下载入口和清理必须适配”。
- 增加 PR 文件计数、版本 scanoss/分支、结果源码查看等工作项。
- 100MB 跳过只适用于定时版本扫描，不能泛化为所有版本入口。
- SPI 结果模型增加分页完整性和版本能力，不能只用简单 List/String。
- GitHub Enterprise 移出本期；匿名限流、私仓 404 和大文件边界按真实能力描述。

## 15. 外部参考

- [GitHub REST API：Pull requests](https://docs.github.com/en/rest/pulls/pulls?apiVersion=2022-11-28)
- [GitHub REST API：Compare two commits](https://docs.github.com/en/rest/commits/commits?apiVersion=2022-11-28#compare-two-commits)
- [GitHub REST API：Get repository content](https://docs.github.com/en/rest/repos/contents?apiVersion=2022-11-28#get-repository-content)
- [GitHub REST API：Rate limits](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api?apiVersion=2022-11-28)
