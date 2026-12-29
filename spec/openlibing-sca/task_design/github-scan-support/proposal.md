# github-scan-support — 版本扫描与 PR 扫描支持 GitHub

## 需求背景

OpenLibing SCA 的版本扫描和 PR 增量扫描当前深度绑定 Gitee/GitCode。社区上游项目托管在 GitHub 时，平台无法完成仓库识别、PR 详情解析、增量文件下载、diff 获取和结果源码查看，需要人工线下处理。

需求来源于 [Issue #183](https://gitcode.com/openlibing/openlibing-sca/issues/183) 第 3 项“版本扫描与 PR 扫描接入 GitHub”。本文是基于现有需求设计说明书和当前代码重新核实的实施 spec，**当前处于设计待实施状态，不代表功能已经交付**。

## 目标

- 支持 `https://github.com/<owner>/<repo>` 仓库及 `https://github.com/<owner>/<repo>/pull/<n>` PR。
- 覆盖普通版本扫描、手动版本扫描、定时版本扫描和 PR 增量扫描主链路。
- 复用现有扫描、MQ、入库、审核和结果查询能力，对外请求/响应结构保持兼容。
- 支持全局 GitHub PAT、项目级 PAT 覆盖和公有仓匿名访问；私有仓必须使用有权限的凭证。
- 对分页、API 上限、force-push、大文件、限流和网络失败给出明确且可验证的处理，不静默产生不完整扫描结果。

## 功能描述

### 做

1. 新增 `github` 平台标识和严格的 GitHub URL 解析，统一提取 owner、repo、PR 号和 clone URL。
2. 引入平台 API 适配层，将 PR detail/files/commits、compare、contents、仓库元数据和分支查询收敛到 `PlatformApiClient`。
3. 新增 `GithubApiClient`，完成 GitHub 响应到现有内部模型的映射，包括文件状态、fork PR 和空字段处理。
4. 打通版本扫描的仓库大小查询、分支校验、代码下载、scanoss 配置获取和扫描执行。
5. 打通 PR 扫描的详情解析、文件计数、MQ 分流、增量下载、compare、force-push 兜底、工作区清理和结果源码查看。
6. API 分页必须有界且携带完整性状态；超过 GitHub 上限或响应不完整时进入本地 Git 兜底，无法保证完整性则明确失败。
7. PAT 通过配置中心和既有项目公共账号机制提供；API 使用 Bearer，Git 使用 `x-access-token` Basic 认证；匿名访问不发送空认证头。
8. 增加 URL/SSRF、凭证隔离、日志脱敏、限流、资源上限和存量平台回归测试。
9. 按配套威胁模型和安全设计落实安全约束，编码完成后执行事后安全审查。

### 不做

- 不支持 GitHub Enterprise 或其他自定义 GitHub 域名；本期只允许 `github.com` 和 `api.github.com`。
- 不新增 `/scan/pr`、`/scan/version` 等对外端点，不新增 `platform` 请求字段；平台由 URL 和 `repo_info.platform` 获取。
- 不实现 GitHub PR 评论回写、状态检查回写、自动合入或门禁编排，这些由调用方负责。
- 不修改 license、copyright、漏洞和 scanoss 的判定规则。
- 不引入 GitHub 官方 SDK；复用现有 Apache HttpClient、JGit 和 Git 命令。
- 不在本需求中实施 framework、前端门户和部署平台的改动，只定义必要联动契约。
- 不保证匿名公仓在共享出口 IP 下始终可用；匿名访问只是受限降级能力。

## 验收标准

- [ ] AC1：合法 GitHub 仓 URL（含 `.git` 后缀）和 PR URL 可正确解析；相似域名、userinfo、非 HTTPS、路径穿越、非法 PR 号和非 GitHub URL 被拒绝。
- [ ] AC2：预登记 `repo_info.platform=github` 后，`POST /version/scan/save` 无需新增平台字段即可保存；`POST /version/scan/startVersionScan` 可触发手动版本扫描。
- [ ] AC3：`POST /scan/version` 对 GitHub 仓完成分支校验、浅克隆、扫描和结果入库；`GET /scan/version/result` 可查询结果。
- [ ] AC4：定时版本扫描复用 `size`（KB）门禁，`>102400` 时跳过并写 `is_oversize=1`；手动启动的大小查询只用于 MQ 分流，不误写为统一 100MB 拒绝逻辑。
- [ ] AC5：`POST /scan/pr` 接收 GitHub PR URL，正确映射 head/base、创建者、源仓和目标仓，完成增量下载、扫描和入库；`GET /scan/result` 可查询结果。
- [ ] AC6：PR 文件计数和 MQ 分流使用完整分页结果，不再只取首页；fork PR 可处理，head repo 已删除或必填字段缺失时返回明确错误。
- [ ] AC7：PR files、PR commits 和 compare 均处理分页与 GitHub 上限；达到上限、缺页、缺少 `files` 或文本 patch 不可用时，不被解释成“空 diff”。
- [ ] AC8：超过 API 上限时，本地 Git 兜底能获取 base/head 及必要历史，生成完整文件清单和 diff；超出本地资源预算时扫描失败并说明原因。
- [ ] AC9：force-push 场景使用 contents/raw 或本地 blob 获取两侧内容，文本执行 MyersDiff；added/removed、二进制、1–100MB 和 `>100MB` 文件均有明确行为。
- [ ] AC10：GitHub 文件状态映射为内部统一状态，renamed 保留旧路径，removed 不复制，copied/unchanged 不错误漏扫或重复扫描。
- [ ] AC11：全局 PAT 和项目级 PAT 按优先级生效；公仓无 PAT 可匿名访问，私仓/无权限仓返回“仓库不存在、私有或当前凭证无权限”的可诊断错误，不武断区分为某一种情况。
- [ ] AC12：401、403、404、429、5xx 和网络超时有区分处理；限流退避有界，不无限等待或重试，不将失败响应写成空扫描结果。
- [ ] AC13：GitHub PR 临时仓和工作区在成功及失败路径均清理；结果详情中的源码查看使用 GitHub contents/raw，不再落入 Gitee API。
- [ ] AC14：日志、异常、MQ 消息和 Git 配置中不出现 PAT；跨域重定向不携带 PAT，凭证不会发送到非 GitHub 主机。
- [ ] AC15：Gitee/GitCode 既有 URL、下载、diff、扫描和结果行为回归通过；GitHub 单测、契约测试、集成测试及 gamma 端到端用例通过。
- [ ] AC16：安全测试覆盖 SSRF、路径注入、跨项目 PAT、日志泄露、限流、超大 PR/文件和本地兜底资源上限；完成后通过 `gitcode-security-check`。

## 影响范围

| 维度       | 影响                                                                                                                                                              |
| ---------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 平台与 URL | `ProjectConstant`、新增 `GithubUrlUtil`、版本/PR 入口 URL 解析                                                                                                    |
| 平台适配   | 新增 `PlatformApiClient`、注册表、统一 DTO、Gitee/GitCode 等价迁移和 `GithubApiClient`                                                                            |
| PR 扫描    | `IntegrationApiServiceImpl`、`ScanCommonServiceImpl`、`DownLoadFilesUtils`                                                                                        |
| 版本扫描   | `IntegrationApiServiceImpl`、`ManualVersionScanServiceImpl`、分支/下载/大小查询链路                                                                               |
| 结果详情   | `OpenScanServiceImpl` 的 GitHub 文件内容获取                                                                                                                      |
| 凭证       | `PlatformUtil`、项目公共账号实体和 Mapper；全局 `sca.github.token` 配置                                                                                           |
| 测试       | `IntegrationApiServiceImplTest`、`ScanCommonServiceImplTest`、`DownLoadFilesUtilsTest`、`ManualVersionScanServiceImplTest`、`PlatformUtilTest` 及新增 GitHub 测试 |
| SCA 数据库 | `platform=github` 可复用现有字符串字段，无本仓 schema 变更；项目级 PAT 依赖 framework 账号字段扩展                                                                |
| 部署       | 新增 GitHub API/Git 出网白名单和加密 PAT 配置，不新增中间件                                                                                                       |

## 跨仓与外部依赖

| 依赖                 | 必要性与契约                                                                                                   |
| -------------------- | -------------------------------------------------------------------------------------------------------------- |
| openlibing-framework | `repo_info` 能登记 `platform=github`；项目级 PAT 覆盖要求账号表提供 `github_login/github_token` 及项目隔离查询 |
| 前端门户             | 运营通过门户登记仓库或配置项目 PAT 时，平台选项和账号配置需支持 GitHub；直接 REST 验收不依赖前端               |
| 部署平台             | 允许访问 `api.github.com:443` 和 `github.com:443`，配置加密 PAT；不允许把 PAT 写入镜像或仓内文件               |
| GitHub               | REST API、Git smart HTTP、`refs/pull/{n}/head` 可用；外部服务可用性和限流作为残余风险监控                      |

## 配套文档

- 技术设计：同目录 `design.md`
- 实施任务：同目录 `tasks.md`
- 威胁模型：`spec/openlibing-sca/system_design/github-scan-support/threat-model.md`
- 安全设计：`spec/openlibing-sca/system_design/github-scan-support/security-design.md`
