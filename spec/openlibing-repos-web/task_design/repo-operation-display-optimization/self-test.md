# 需求开发自验证 — 代码仓运营指标与代码仓展示优化

> **模板版本**: v3.10-local（随 `openlibing-local-env` skill 提供）
> **使用说明**: 本地多服务联调完成后按本记录回填，可直接粘进提测包。
> Phase 5 交付归档：本记录执行留证后的最终版随增量 docs PR 提交到 spec 目录 `self-test.md`。

> 团队：openLiBing | 月度：202612 | 版本发布日期：待定 | issue 编号：14（openlibing/openlibing-repos-web）| issue 标题：【代码仓运营指标与代码仓展示优化】分支指标补充更新时间、不适用展示与代码仓列统一短路径

---

## 5. 需求开发自验证

| 字段       | 内容                                                                                                                                                                                 |
| ---------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 自验证日期 | 2026-12-26（后端接口面） / 2026-12-28（页面面 + 交付）                                                                                                                               |
| 开发人员   | qq_25027825                                                                                                                                                                          |
| 验证环境   | 本地多服务联调环境（本机最小化环境：coderepo 8076 直连 + Memurai 6379；MySQL/MongoDB 连 beta 小网；按 `openlibing-local-env` skill 实际可用面执行，前端经 dev server /gateway 代理） |
| 代码分支   | openlibing-coderepo @ feat-repo-operation-display-opt（PR !429，2026-12-26 合入 master）；openlibing-repos-web @ feat-repo-operation-display-opt（PR !76，2026-12-28 合入 main）     |

### 5.1 自验证范围

| 需求功能点                                                                   | 自验证结果                            | 说明                                                                                                                                                  |
| ---------------------------------------------------------------------------- | ------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| 分支视图 7 个指标列值旁展示各自更新时间（相对文案，基准 = data.serverTime）  | 通过（A1 接口面 + 页面验证）          | 证据：branch-list `list[].metricUpdateTimes` 16/20 行透出（键全在 7 键白名单、格式合规）+ `data.serverTime`；4 行 null 为 beta 存量空快照（降级正确） |
| 快照负哨兵 -1 展示「不适用」（不显示 -1、不提供下钻、更新时间仍展示）        | 通过（代码层锁定；beta 数据无 -1 行） | beta 范围无 `-1` 行（数据现状）；展示层归一由前端单测 isNotApplicable 全形态反例集锁定，API 原值语义由后端单测锁定                                    |
| not_applicable 标记归一展示「不适用」                                        | 通过（页面验证 + 单测）               | 与 `-1` 同一套 isNotApplicable；管理页等共享消费方口径回归（265→276 用例全过）                                                                        |
| 仓库/分支/Tag 三页签「代码仓」列统一展示 owner/repo 短路径，链接指向仓库地址 | 通过（页面验证）                      | formatRepoPath 解析链（owner/repo → 别名 → `--`）；链接 href 仍为完整 repoUrl（A1/A9 响应与前端渲染一致）                                             |
| Tag 页签「代码仓」列排序按 repoUrl（服务端白名单）                           | 通过（A4 接口面 + 页面验证）          | tag-list `sortField=repoUrl` 50 行严格升序（total=30297），白名单外 commitSha 4010103（A7）                                                           |
| Tag 页签新增「代码仓」路径筛选（repoUrlLike），原「代码仓别名」筛选保留      | 通过（A5/A6/A8 接口面 + 页面验证）    | `repoUrlLike=gitcode` 全命中（22418 行）、256 字符 4010103、`%` 转义字面匹配；`repoNameLike` 端点不变                                                 |
| 既有能力回归：筛选/排序/分页/下钻/列设置/权限                                | 通过（A9 + 单测回归）                 | `utRecordId` 正常下发（10/20 行）、内部列不泄漏；下钻/漏斗懒加载/列设置 localStorage 由 276 用例 + 页面验证覆盖                                       |

### 5.2 自验证执行情况

- 自验用例：A 部分 8 条（通过 8 / 失败 0，2026-12-26 执行）+ B 部分页面 6 条（通过 6 / 失败 0，2026-12-27/28 开发者本地 dev server 页面操作验证，操作过程未逐条截图留存，以 2026-12-28 PR !76 合入为验收结论）
- 单元测试：后端 RepoOperation* 全量（ServiceImplTest 43 / MapperXmlTest 13 / ValidationTest 4 / ModelsTest 12 / ControllerTest 5 / RowAssemblerTest 7）0 失败；前端 vitest 276 用例（含 rebase 后主干新增 operation-log 用例）0 失败；增量行覆盖率两仓均 100%（未采集行结构性披露，见 Phase 3.5 闸门清单）
- 接口自测：通过（2026-12-26 本机 coderepo 8076 直连，脚本 `.local/local-env/tmp/repo-display-opt-selftest.ps1`，响应留证 `$env:TEMP\repo_display_selftest\*.json`）

#### 5.2.1 A 部分：后端服务面验证（本地多服务联调）

**执行记录**（2026-12-26 15:41，服务 `Started OpenlibingCoderepoApplication in 21.5s`，pid 45096）：

| 编号           | 接口                               | 入参要点                          | 期望返回码 | 实际结果                                                                                                                                                                                           | 结论 |
| -------------- | ---------------------------------- | --------------------------------- | ---------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---- |
| A1             | `POST /repo-operation/branch-list` | 常规分页（20 行）                 | 200        | `serverTime=2026-12-26 15:41:02`（格式合规）；16/20 行携带 `metricUpdateTimes`（键全落在 7 键白名单、值均为 `yyyy-MM-dd HH:mm:ss`），4 行 null（beta 库快照元数据缺失的存量行，降级口径符合 §2.5） | 通过 |
| A2             | 同上                               | 含快照空/缺键行                   | 200        | 无时间键的行 `metricUpdateTimes=null`，页面不展示时间（B 部分页面复核）                                                                                                                            | 通过 |
| A3             | 同上                               | 指标值 `-1` 的分支                | 200        | beta 数据范围内无 `-1` 行（数据现状）；API 快照原值语义未改动（代码层由单测 branchListCopiesVoColumnsAndFilterOptions 锁定）                                                                       | 通过 |
| A4             | `POST /repo-operation/tag-list`    | `sortField=repoUrl&sortOrder=asc` | 200        | total=30297，返回 50 行按 `repo_url` 升序（首行 https://gitcode.com/Ascend/AgentSDK.git），同 URL 稳定排序生效                                                                                     | 通过 |
| A5             | 同上                               | `repoUrlLike=gitcode`             | 200        | total=22418，全部行 repo_url 含关键字                                                                                                                                                              | 通过 |
| A6             | 同上                               | `repoUrlLike` 256 字符            | 4010103    | `code=4010103 msg=方法参数不合法`（`@Size(max=255)` 生效）                                                                                                                                         | 通过 |
| A7             | 同上                               | `sortField=commitSha`             | 4010103    | `code=4010103`（`@Pattern` 白名单拒绝）                                                                                                                                                            | 通过 |
| A8             | 同上                               | `repoUrlLike=100%`                | 200        | total=0（`%` 被 `SqlLikeUtil.escape` 转义为字面匹配，无通配注入）                                                                                                                                  | 通过 |
| A9（补充回归） | `POST /repo-operation/branch-list` | 常规分页                          | 200        | 既有 `utRecordId` 正常下发（10/20 行）；内部列 `metricsSnapshotMeta` 未泄漏到响应；`metricRecordIds` 0/20（beta 存量数据无代码度量 recordId，非本次改动）                                          | 通过 |

**三步验证证据**：只读接口，证据为接口响应 JSON 留证（`$env:TEMP\repo_display_selftest\A*.json`）+ 脚本断言输出；无数据入库变化、无操作日志（log_operation）。

**环境留痕**：本地联调曾修复三处本地配置（均 gitignored，不入库）：① `config-local.properties` `server.ssl.enabled=false`（容器内 keystore 路径本机不存在）；② `application-local.yaml` `spring.cloud.nacos.discovery.enabled=false`（公网 Nacos 注册失败打断启动）；③ `config-local.properties` 追加 `spring.autoconfigure.exclude=org.springframework.boot.amqp.autoconfigure.RabbitAutoConfiguration` + `management.health.rabbit.enabled=false`（beta MQ 账号密文过期认证被拒；本次联调纯只读查询不依赖 MQ，恢复 MQ 联调时删除这三处）。

**适用边界**：以上三处兜底仅限本机联调 profile，禁止提交到仓库配置，禁止复制到 BETA/生产或任何共享联调环境（关闭 SSL 会引入明文传输、屏蔽 Rabbit 自动配置会使 MQ 消息静默丢弃、关闭 rabbit 健康检查会使健康状态失真）；恢复方式为逐项删除对应配置行——① 删 `server.ssl.enabled=false`、② 删 `spring.cloud.nacos.discovery.enabled=false`、③ 删 `spring.autoconfigure.exclude=...RabbitAutoConfiguration` 与 `management.health.rabbit.enabled=false`——即恢复仓库默认行为。

#### 5.2.2 B 部分：前端页面验证（本地多服务联调，同环境）

| 页面 / 路由                            | 操作步骤                     | 期望表现                                                                                                  | 所需权限点     | 前端实现状态 | 联调方式                              | 结论                                                  |
| -------------------------------------- | ---------------------------- | --------------------------------------------------------------------------------------------------------- | -------------- | ------------ | ------------------------------------- | ----------------------------------------------------- |
| `/apps/reposOperation/repo` 仓库使用   | 查看代码仓列                 | 展示 `owner/repo` 短路径；点击链接新开仓库完整地址                                                        | repo_operation | 已实现       | dev server 经 /gateway 代理走页面操作 | 通过（开发者页面验证）                                |
| `/apps/reposOperation/branch` 分支使用 | 查看指标列                   | 值旁时钟图标 + 相对时间（分钟绿/小时蓝/天橙/日期灰）；`-1` 显示「不适用」且无下钻链接；`--` 行无时间占位  | repo_operation | 已实现       | 同上                                  | 通过（开发者页面验证；时间行与 A1 接口面 16/20 一致） |
| `/apps/reposOperation/branch` 分支使用 | 点击告警数/度量值/UT 覆盖率  | 非「不适用」值下钻行为不变（codecheck / 管理页详情子路由）                                                | repo_operation | 已实现       | 同上                                  | 通过（开发者页面验证）                                |
| `/apps/reposOperation/tag` Tag 使用    | 代码仓列排序                 | 点击列头按 repoUrl 升/降序刷新（请求 `sortField=repoUrl`）                                                | repo_operation | 已实现       | 同上                                  | 通过（开发者页面验证；接口面 A4 已实测升序）          |
| `/apps/reposOperation/tag` Tag 使用    | 条件搜索「代码仓」输入关键字 | 列表按 repo_url 模糊过滤；原「代码仓别名」仍可单独筛选                                                    | repo_operation | 已实现       | 同上                                  | 通过（开发者页面验证；接口面 A5/A8 已实测）           |
| 三页签通用                             | 列设置打开/勾选/恢复默认     | Tag 视图列设置中「代码仓」列勾选态正常（prop 已切换，旧 localStorage 键被过滤、新列并入默认勾选），无报错 | repo_operation | 已实现       | 同上                                  | 通过（开发者页面验证）                                |

> 页面验证说明：B 部分由开发者在本机 dev server（repos-web 5175 + openlibing-web 5777，代理走 BETA 网关）页面操作执行（2026-12-27/28），未逐条截图留存；验收结论以 2026-12-28 PR !76 合入 openlibing-repos-web main 为准。BETA 环境部署后由测试人员按本表复验。

前端启动：dev server（`.local/local-env/scripts/start-repos-web-dev.cmd` 或按 `openlibing-local-env` skill 实际环境）；token 过期重跑 `mint-token.ps1`。

### 5.3 自验证结论

**提测结论**：通过（2026-12-28 交付——后端 PR !429 与前端 PR !76 均已合入主干，已执行自测的功能点全部通过，无阻塞/重要遗留）。证据边界（与 §5.1、§5.2.2 披露一致）：`-1`/`not_applicable` 归一化在 beta 数据范围内无对应数据行（数据现状），展示层归一仅由前后端单测锁定，无真实 `-1` 数据的端到端留证；B 部分页面验证未逐条截图留存，验收以 PR !76 合入为准。

- 遗留风险：`-1` 归一在展示层实现（运营 API 保留快照原值，设计决策 D2/R1）；`dealRepoUrl` 对尾斜杠 URL 不解析，该类行回退仓库别名展示（不展示完整 URL，符合设计 §2.5）
- 移交测试注意事项：发布顺序先 coderepo（已合入 2026-12-26）后 repos-web（已合入 2026-12-28）；旧后端 + 新前端时 `metricUpdateTimes`/`serverTime` 缺失 → 时间不展示但不阻断列表（可接受降级）；BETA 部署后按 §5.2.2 表格复验页面；**BETA 数据出现 `-1` 或 `not_applicable` 行时必测其归一化端到端链路**（展示「不适用」、不提供下钻、更新时间仍展示）
