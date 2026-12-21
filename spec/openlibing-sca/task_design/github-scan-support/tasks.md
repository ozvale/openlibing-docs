# github-scan-support — 实现计划

> 当前状态：设计待实施。所有任务均未完成，不得将本文档当作交付或测试通过证据。

**Goal：** 在不改变对外扫描契约和存量平台行为的前提下，让版本扫描与 PR 扫描支持 GitHub.com。

**Architecture：** 统一 URL 与凭证解析，使用 `PlatformApiClient` 收敛外部 API 差异；GitHub 分页和上限显式表达完整性，必要时使用有预算的本地 Git 兜底。

**Tech Stack：** Java 21、Spring Boot、Apache HttpClient、JGit/Git、MyBatis、JUnit 5、Mockito。

## 进度: 0/12 complete

### Task 1：补存量行为表征测试

**Files：**

- Modify: `src/test/java/com/openlibing/sca/dm/service/impl/IntegrationApiServiceImplTest.java`
- Modify: `src/test/java/com/openlibing/sca/dm/service/impl/ScanCommonServiceImplTest.java`
- Modify: `src/test/java/com/openlibing/sca/analysis/utils/security/DownLoadFilesUtilsTest.java`

**Steps：**

- [ ] 为 Gitee/GitCode 的 URL、PR detail、文件计数、files/commits/compare/contents、版本下载和清理补表征用例。
- [ ] 记录真实端点为 `/scan/pr`、`/scan/version`、`/version/scan/*`，不新增 platform 请求字段的契约测试。
- [ ] 先运行目标测试并保存通过基线，再开始 SPI 迁移。

Run: `python scripts/run-mvn.py "-Dtest=IntegrationApiServiceImplTest,ScanCommonServiceImplTest,DownLoadFilesUtilsTest" test`

### Task 2：实现 GitHub URL 与平台标识

**Files：**

- Modify: `src/main/java/com/openlibing/sca/common/constants/ProjectConstant.java`
- Create: `src/main/java/com/openlibing/sca/common/utils/GithubUrlUtil.java`
- Create: `src/test/java/com/openlibing/sca/common/utils/GithubUrlUtilTest.java`
- Modify: `src/main/java/com/openlibing/sca/dm/service/impl/IntegrationApiServiceImpl.java`

**Steps：**

- [ ] RED：覆盖仓/PR URL、`.git`、相似域名、userinfo、query、fragment、路径穿越、额外段和非法 PR 号。
- [ ] GREEN：实现 URI host/path 白名单解析和 `RepoCoordinates`，替换重复 split。
- [ ] 接入 `checkUrl/buildRepoUrl/buildPersonScanRequestVO/getCodeHostingPlatformFlag/getVersionReposId`。
- [ ] 安全约束 SEC-01：外发地址只能由解析后的 owner/repo/PR 构造。

Run: `python scripts/run-mvn.py "-Dtest=GithubUrlUtilTest,IntegrationApiServiceImplTest" test`

### Task 3：实现 GitHub 凭证解析与匿名认证

**Files：**

- Modify: `src/main/java/com/openlibing/sca/common/utils/PlatformUtil.java`
- Modify: `src/main/java/com/openlibing/sca/analysis/entity/open/ProjectCommonAccountInfoEntity.java`
- Modify: `src/main/resources/mapper/analysis/ProjectCommonAccountInfoMapper.xml`
- Modify: `src/main/java/com/openlibing/sca/analysis/utils/security/DownLoadFilesUtils.java`
- Modify: `src/test/java/com/openlibing/sca/common/utils/PlatformUtilTest.java`
- Modify: `src/test/java/com/openlibing/sca/analysis/utils/security/DownLoadFilesUtilsTest.java`

**Steps：**

- [ ] RED：覆盖全局 PAT、项目 PAT 覆盖、账号记录不存在、空 token、跨项目隔离和匿名。
- [ ] GREEN：实现项目级 > 全局 > 匿名的凭证优先级；Git 用户固定 `x-access-token`。
- [ ] 匿名时不生成 Basic `":"`，有 PAT 时仅通过 `GIT_CONFIG_*` 注入。
- [ ] 安全约束 SEC-02/03/04：PAT 加密、项目隔离、URL/日志/异常均不得泄露。

Run: `python scripts/run-mvn.py "-Dtest=PlatformUtilTest,DownLoadFilesUtilsTest" test`

### Task 4：建立 SPI、统一 DTO 和注册表

**Files：**

- Create: `src/main/java/com/openlibing/sca/common/client/PlatformApiClient.java`
- Create: `src/main/java/com/openlibing/sca/common/client/PlatformApiClientRegistry.java`
- Create: `src/main/java/com/openlibing/sca/common/client/model/`（统一 DTO）
- Create: `src/main/java/com/openlibing/sca/common/client/gitee/GiteeApiClient.java`
- Create: `src/main/java/com/openlibing/sca/common/client/gitcode/GitcodeApiClient.java`
- Create: `src/test/java/com/openlibing/sca/common/client/PlatformApiClientRegistryTest.java`

**Steps：**

- [ ] 定义包含 `complete/incompleteReason` 的 `PageResult/DiffResult`，以及完整 PR detail、文件内容和仓库元数据模型。
- [ ] 将 Gitee/GitCode 存量逻辑小步等价迁移，保持 Task 1 表征测试通过。
- [ ] 未注册平台必须明确失败，禁止非 Gitee 默认落入 GitCode 或 Gitee。
- [ ] 安全约束 SEC-06：不完整响应不能被转换成正常空集合。

Run: `python scripts/run-mvn.py "-Dtest=PlatformApiClientRegistryTest,IntegrationApiServiceImplTest,ScanCommonServiceImplTest" test`

### Task 5：实现 GithubApiClient HTTP 基座

**Files：**

- Create: `src/main/java/com/openlibing/sca/common/client/github/GithubApiClient.java`
- Create: `src/test/java/com/openlibing/sca/common/client/github/GithubApiClientTest.java`

**Steps：**

- [ ] RED：mock 401、403、404、429、5xx、超时、rate limit、跨域 redirect 和畸形 JSON。
- [ ] GREEN：实现固定 host、Bearer/匿名、connect/read/overall 超时、最多 2 次网络重试和有界限流退避。
- [ ] 长等待不在 MQ 线程休眠；失败返回可诊断但不泄露内部信息的错误。
- [ ] 安全约束 SEC-03/04/05：不转发跨域凭证，不记录 token 或响应原文。

Run: `python scripts/run-mvn.py "-Dtest=GithubApiClientTest" test`

### Task 6：实现 GitHub PR detail、files 和 commits

**Files：**

- Modify: `src/main/java/com/openlibing/sca/common/client/github/GithubApiClient.java`
- Modify: `src/test/java/com/openlibing/sca/common/client/github/GithubApiClientTest.java`

**Steps：**

- [ ] RED：准备 detail/fork/head.repo=null、多页 files/commits、3000 文件、250 commits、重复页和状态 fixture。
- [ ] GREEN：映射现有请求必填字段，完成状态归一和有界分页，返回完整性状态。
- [ ] renamed 保留 previousFilename，removed 不复制，copied/unchanged 按 design 处理。
- [ ] 安全约束 SEC-06/08：不静默截断，只持久化必要 PR 元数据。

Run: `python scripts/run-mvn.py "-Dtest=GithubApiClientTest" test`

### Task 7：接入 PR 提交、文件计数和 MQ 分流

**Files：**

- Modify: `src/main/java/com/openlibing/sca/dm/service/impl/IntegrationApiServiceImpl.java`
- Modify: `src/test/java/com/openlibing/sca/dm/service/impl/IntegrationApiServiceImplTest.java`

**Steps：**

- [ ] RED：覆盖 GitHub `POST /scan/pr` 入口所需解析、fork、必填字段缺失、多页文件数和队列选择。
- [ ] GREEN：`getPrParams/getDetailParams/buildFileCheckUrl/getPrFileSize` 接入统一 client，不再单独拼 URL。
- [ ] 文件清单不完整时不得直接投 MQ，先进入本地完整清单兜底或明确失败；只有既有大小查询失败才可沿用大队列降级策略，不能将首页大小当全量。
- [ ] 验证 `POST /scan/pr` 和 `GET /scan/result` 请求响应字段不变。

Run: `python scripts/run-mvn.py "-Dtest=IntegrationApiServiceImplTest" test`

### Task 8：实现 compare、contents、force-push 与本地 Git 兜底

**Files：**

- Modify: `src/main/java/com/openlibing/sca/common/client/github/GithubApiClient.java`
- Modify: `src/main/java/com/openlibing/sca/dm/service/impl/ScanCommonServiceImpl.java`
- Modify: `src/test/java/com/openlibing/sca/dm/service/impl/ScanCommonServiceImplTest.java`
- Modify: `src/test/java/com/openlibing/sca/common/client/github/GithubApiClientTest.java`

**Steps：**

- [ ] RED：覆盖 compare 300 文件上限、files 缺失、250 commits 截断、force-push、added/removed、二进制、1–100MB、`>100MB` 和缺 patch。
- [ ] GREEN：实现 compare 分页/完整性、JSON/base64 与 raw 分支；不完整时进入本地 Git fallback。
- [ ] fallback 获取 base/head 与 merge-base 所需历史，按需读 blob，并限制文件数、字节数、磁盘和时长。
- [ ] 安全约束 SEC-06/07：超预算明确失败，临时工作区 always cleanup，绝不以空 diff 放行。

Run: `python scripts/run-mvn.py "-Dtest=ScanCommonServiceImplTest,GithubApiClientTest" test`

### Task 9：适配 PR 下载、平台工作区和清理

**Files：**

- Modify: `src/main/java/com/openlibing/sca/dm/service/impl/IntegrationApiServiceImpl.java`
- Modify: `src/main/java/com/openlibing/sca/analysis/utils/security/DownLoadFilesUtils.java`
- Modify: `src/test/java/com/openlibing/sca/analysis/utils/security/DownLoadFilesUtilsTest.java`

**Steps：**

- [ ] RED：覆盖 GitHub `refs/pull/{n}/head`、匿名 clone、平台目录、removed/renamed 和成功/失败清理。
- [ ] GREEN：`downloadCodeFiles/downloadFileFromUbmc/processAndCopyFiles` 使用一致的平台目录，泛化 `deleteRepoFromGitcode`。
- [ ] 保留现有命令注入、软链接、路径穿越和扩展名防护。
- [ ] 安全约束 SEC-03/07：remote URL 不含 PAT，任何路径都不能写出工作区。

Run: `python scripts/run-mvn.py "-Dtest=DownLoadFilesUtilsTest,IntegrationApiServiceImplTest" test`

### Task 10：接入三类版本扫描

**Files：**

- Modify: `src/main/java/com/openlibing/sca/dm/service/impl/IntegrationApiServiceImpl.java`
- Modify: `src/main/java/com/openlibing/sca/dm/service/impl/ManualVersionScanServiceImpl.java`
- Modify: `src/test/java/com/openlibing/sca/dm/service/impl/IntegrationApiServiceImplTest.java`
- Modify: `src/test/java/com/openlibing/sca/dm/service/impl/ManualVersionScanServiceImplTest.java`

**Steps：**

- [ ] RED：覆盖 repo size、分支、scanoss 配置、普通/手动/定时入口和匿名/PAT clone。
- [ ] GREEN：`downloadVersionFiles/processScanossFiles/queryRepoSizeKb` 接入平台 client，不再默认 Gitee。
- [ ] 保持定时 `>102400KB` 跳过并写 oversize、手动仅 MQ 分流、普通 GitHub 不请求递归 tree 的不同语义。
- [ ] 验证 `/version/scan/save` 从 repo_info 复制平台，无需新增请求字段。

Run: `python scripts/run-mvn.py "-Dtest=IntegrationApiServiceImplTest,ManualVersionScanServiceImplTest" test`

### Task 11：适配结果详情源码查看和可观测性

**Files：**

- Modify: `src/main/java/com/openlibing/sca/analysis/service/impl/OpenScanServiceImpl.java`
- Modify: `src/test/java/com/openlibing/sca/analysis/service/impl/OpenScanServiceImplTest.java`
- Modify: `src/main/java/com/openlibing/sca/common/client/github/GithubApiClient.java`

**Steps：**

- [ ] RED：GitHub 结果详情按 commitId 获取源码，验证不落入 Gitee、不信任外部 download_url。
- [ ] GREEN：复用平台 client contents/raw，保持既有响应契约。
- [ ] 增加 scanId、projectId、platform、host、endpoint 模板、HTTP 状态、耗时、重试和完整性日志；不记录 query token、PR body 或 patch。
- [ ] 安全约束 SEC-04/08/09：日志最小化并可追踪失败原因。

Run: `python scripts/run-mvn.py "-Dtest=OpenScanServiceImplTest,GithubApiClientTest" test`

### Task 12：跨仓联动、全量验证与端到端验收

**Steps：**

- [ ] 核实 framework 的 `repo_info.platform=github` 和项目账号字段；联动未就绪时只验证全局 PAT/匿名，完整验收前必须补做项目级 PAT 隔离与覆盖验证。
- [ ] 核实前端平台选项仅在门户验收时需要，部署仅开放 `github.com/api.github.com:443`。
- [ ] 运行全量单测、构建和 pre-commit；同 commit 对 Gitee/GitCode/GitHub 做扫描结果 A/B。
- [ ] gamma 覆盖公仓匿名/PAT、私仓 PAT、普通/手动/定时版本扫描、PR/fork/force-push、大 PR、结果源码和清理。
- [ ] 执行 SSRF、redirect、跨项目 PAT、日志泄露、API 上限和资源预算安全测试。
- [ ] 安全约束 SEC-10/11：核实无新增 GitHub SDK、出网白名单、加密配置、失败关闭和 PAT 吊销/功能回滚演练。
- [ ] 调用 `gitcode-security-check` 对最终业务 diff 做事后审查，并逐项核对 proposal AC1–AC16。

Run: `python scripts/run-mvn.py clean test`

Run: `python scripts/run-mvn.py compile`

## 实施约束

- 先 RED 后 GREEN，存量平台迁移不得夹带业务语义变化。
- 每轮 AI 编码交付提交一次 commit，不 amend 反馈轮次；单次 commit 新增与删除总行数不得超过 1000。
- 安全约束 SEC-01–SEC-11 必须映射到代码和测试，不得以文档说明代替验证。
- 业务 PR 必须关联 Issue #183 的具体验收范围，并在用户自测确认后创建；spec 不进入业务仓 PR。
