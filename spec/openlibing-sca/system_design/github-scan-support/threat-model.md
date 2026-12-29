# 威胁模型：github-scan-support

## 1. 范围与假设

本模型覆盖 openlibing-sca 接入 GitHub.com 后的版本扫描、PR 扫描、结果源码查看、本地 Git 兜底和凭证配置。既有网关认证、项目权限、扫描引擎和 Gitee/GitCode 信任模型不变。

假设：

- 生产只允许访问 `github.com` 与 `api.github.com` 的 HTTPS 服务，GitHub Enterprise 不在范围内。
- GitHub PAT 由管理员通过受控配置渠道下发，SCA 不负责签发 PAT。
- 公仓匿名访问受共享出口 IP 限流，不能作为高可用凭证替代方案。
- 调用方负责 PR 评论回写和合入门禁，本模型不包含这些外部动作。

## 2. 资产清单

| 资产                           | 分类          | 责任域                       | 保护要求                                             |
| ------------------------------ | ------------- | ---------------------------- | ---------------------------------------------------- |
| 全局/项目 GitHub PAT           | 机密          | 配置中心、SCA、framework     | 加密存储、最小权限、主机绑定、日志零泄露、可轮换吊销 |
| 私有仓源码、PR diff 和 patch   | 机密/敏感     | GitHub、SCA 工作区、扫描存储 | 仅授权项目访问，限制外发主机，临时文件及时清理       |
| repo_info 与项目账号映射       | 敏感          | framework、SCA               | projectId 隔离，防止跨项目借仓或借凭证               |
| PR 作者 login、源/目标仓元数据 | 内部/个人标识 | GitHub、SCA                  | 只收集扫描所需字段，不收集 email/profile 等额外信息  |
| 扫描结果和审核数据             | 敏感          | MySQL/Mongo/结果页           | 沿用既有权限，不因平台扩展改变可见性                 |
| 内部网络地址和凭证             | 机密          | SCA 部署环境                 | 不因 SSRF、异常或 redirect 泄露到 GitHub 或调用方    |
| 扫描可用性和资源配额           | 内部          | SCA、MQ、工作区              | 限制 API、CPU、内存、磁盘、线程和重试消耗            |
| 审计日志与 trace               | 内部          | SCA/平台日志                 | 可追踪、最小化、脱敏，不记录源码和凭证               |

## 3. 信任边界

```text
调用方/运营
  │ 既有网关认证与项目权限
  ▼
openlibing-sca ── MySQL/Mongo/RabbitMQ（既有内部信任域）
  │
  ├─ 外部边界 B1：api.github.com（PR/detail/diff/contents/metadata）
  ├─ 外部边界 B2：github.com（clone/fetch/blob）
  ├─ 配置边界 B3：配置中心/framework（全局/项目 PAT、repo_info）
  └─ 本地边界 B4：临时工作区（源码、patch、blob、Git 配置）
```

B1/B2 是不可信外部响应边界；B3 要求项目隔离和加密；B4 包含高敏感源码和凭证派生数据，必须限制路径与生命周期。

## 4. 数据流

1. 版本扫描：调用方 → SCA 提交 repoUrl → SCA 读取 repo_info/PAT → GitHub metadata/branch/clone → 本地扫描 → 结果入库。
2. PR 扫描：调用方 → SCA 提交 PR URL → GitHub detail/files/commits/compare/contents → 本地增量工作区 → 扫描入库 → 调用方查询结果。
3. 本地兜底：GitHub API 不完整 → SCA fetch base/head 和历史 → 本地 diff/blob → 清理临时工作区。
4. 结果源码：结果页 → SCA → GitHub contents/raw（固定 owner/repo/ref）→ 最小化返回。
5. 日志：SCA 仅记录 scanId、projectId、platform、host、endpoint 模板、状态、耗时和完整性，不记录 PAT、源码、PR body 或 patch。

## 5. STRIDE 评估

| ID    | 类别 | 威胁场景                                                            | 影响                     | 缓解措施                                                             |
| ----- | ---- | ------------------------------------------------------------------- | ------------------------ | -------------------------------------------------------------------- |
| TM-01 | S    | 攻击者登记相似 GitHub 域名或伪造 fork 元数据，诱导 SCA 使用错误服务 | PAT/源码泄露、错误扫描   | SEC-01/03：精确 host、URI 解析、标准化 clone URL，不信任响应外部 URL |
| TM-02 | S    | 无效、过期或跨项目 PAT 被用于访问仓库                               | 越权读取私仓             | SEC-02：项目隔离、最小权限、401 失败关闭、轮换吊销                   |
| TM-03 | T    | 篡改 owner/repo/PR 路径或文件路径，访问非预期资源                   | SSRF、路径穿越、错误数据 | SEC-01/07：path segment 编码、PR 数字校验、工作区 normalize          |
| TM-04 | T    | API 分页截断、files 缺失或 commits 上限被当成空 diff/force-push     | 漏扫、错误合规结论       | SEC-06：完整性状态、上限检测、本地 Git 兜底、失败关闭                |
| TM-05 | T    | 恶意/异常文件状态、重命名或超大致使下载和 diff 不一致               | 漏文件、重复扫描         | SEC-06/07：统一状态、previousFilename、patchAvailable、blob 校验     |
| TM-06 | R    | 外部调用或凭证使用缺少项目级审计，无法追踪触发与失败                | 无法追责和取证           | SEC-09：关联 scanId/projectId 的结构化日志和审计                     |
| TM-07 | I    | PAT 出现在 URL、命令行、日志、MQ、异常、.git/config 或跨域 redirect | 私仓和账号泄露           | SEC-03/04：Bearer、GIT_CONFIG 环境注入、脱敏、redirect 不转发凭证    |
| TM-08 | I    | 私仓 patch、PR body、作者额外信息被日志或结果过度保存               | 数据泄露、隐私风险       | SEC-04/08：最小字段、禁止正文日志、既有权限和保留策略                |
| TM-09 | D    | 大 PR、多页、超大文件、本地历史 fetch 耗尽线程/磁盘/内存            | 扫描堆积、服务不可用     | SEC-05/06/07：分页/字节/磁盘/时间预算，按需读 blob，清理             |
| TM-10 | D    | 匿名额度耗尽或 403/429 后无限重试/睡眠                              | MQ 阻塞、GitHub 封禁     | SEC-05：有界退避、遵守 reset/retry-after、超预算失败                 |
| TM-11 | E    | 通过 projectId/repo_info 不匹配借用其他项目 PAT 或仓库              | 横向越权                 | SEC-02：同时校验 project、repo、platform，账号查询为空安全           |
| TM-12 | E    | 结果详情或平台路由把 GitHub 落入 Gitee/默认分支，绕过预期校验       | 错误数据访问、防护绕过   | SEC-01/11：注册表显式路由，未知平台默认拒绝                          |

## 6. 关键安全决策

- 只允许 GitHub 官方域名，不开放任意域名/API 地址给用户输入；生产配置同样进行 host 校验。
- 凭证采用细粒度、选定仓库、只读 Contents 和 Pull requests 权限的 PAT；全局与项目级均加密并可轮换。
- 所有外部响应都不可信：状态、字段、分页、文件大小和完整性必须校验，缺省不是空结果。
- 本地 Git 兜底是新的高资源边界，必须有独立预算和清理，不得复用 head-only 浅快照假装完整。
- 匿名降级和外部服务故障只能导致明确失败或有限公仓访问，不能放宽私有仓认证和结果完整性。

## 7. 残余风险

- GitHub 服务可用性、API 策略和共享出口限流不受 SCA 控制，需要通过 PAT、监控和重试策略降低影响。
- 项目级 PAT 依赖 framework 和配置页正确实施项目隔离；联动未验收前不得宣称该能力可用。
- 超大 PR 即使本地兜底也可能超过合理资源预算，本期选择明确失败而非无限消耗资源。
- GitHub 对不存在、私有和无权限资源可能都返回 404，错误只能给出准确的可能性集合。

## 8. 验证与闭环

威胁 TM-01–TM-12 映射到 `tasks.md` Task 2–12 和安全设计 SEC-01–SEC-11。编码后必须通过安全单测、受控外发集成测试、日志扫描、资源压测和 `gitcode-security-check`，不得仅凭设计评审关闭威胁。
