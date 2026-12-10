# openlibing-cicd 冗余清理候选清单（本地静态分析）

分析基线（均取远端主仓最新 master，2026-12-03 fetch）：

| 仓                              | 用途                    | 基线 commit |
| ------------------------------- | ----------------------- | ----------- |
| openlibing/openlibing-cicd      | 分析对象（端点 + 日志） | 0d14df3     |
| openlibing/openlibing-cicd-web  | 前端引用证据            | 604b4c6     |
| openlibing/openlibing-web       | 主门户前端引用证据      | de92415f    |
| openlibing/openlibing-codecheck | 跨仓 Feign 调用证据     | aa13274     |

方法：提取 cicd 全部 141 个 HTTP 端点 → 与前端两仓 URL 常量、codecheck Feign、framework 权限种子交叉比对 → 结合 docs 仓 spec/test 文档与代码 Javadoc 定性机机面。日志侧按 5 条判定规则全量扫描。明细见同目录 `endpoint-matrix.csv`、`log-sites.csv`。

局限（结论均受此约束）：纯静态分析，APIG 控制台、access log、xxl-job admin 三处证据未取，相关项在取得运行时证据前均为候选；同目录 `endpoint-matrix.csv` 的 verdict 列为 2026-12-03 静态阶段快照，最终去留以本报告乙-3/乙-4 决策为准。关联 Issue：https://gitcode.com/openlibing/openlibing-cicd/issues/573。

## 分工说明

| 板块 | 归属             | 范围界定                                                                                                                                                                                                                                           |
| ---- | ---------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 甲   | **黄蓝协同开发** | PR 管理功能域（PrController / PrCommentController / PrLabelController / PrDashboardController / PrMachineInterfaceController）+ cross-region 全通道（CrossRegionController、各 webhook 中的 cross-region 端点）。依据：PR 管理目前只服务于黄蓝协同 |
| 乙   | cicd 侧自行处理  | 流水线、构建、镜像、全局异常处理、邮件、插件/tep 上报通道                                                                                                                                                                                          |

归属模糊项：`/internal/prStartPipeline`（PR 语义但消费方是 codecheck 安全修复链路）默认归乙，如需调整请明确。

---

# 甲、黄蓝协同 / PR 管理域（分派：黄蓝协同开发）

## 甲-1 本地冗余候选（2 个，需 access log 终审）

| #   | 端点                                          | 位置                  | 证据                                                                                                                                                                     | 置信度 |
| --- | --------------------------------------------- | --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------ |
| 1   | GET `/project/{projectId}/pr/get-pr-pipeline` | PrController.java:857 | 前端两仓零引用；docs「gateway-project-auth-migration」明确：未登记 menu_url_info，对所有角色（含项目 admin）恒 403，「不恢复可用性」——已是事实死端点                     | 高     |
| 2   | GET `/project/{projectId}/pr/issues/all`      | PrController.java:290 | Javadoc「获取Gitee仓库issues」；前端两仓只调 gitcode 变体 `/pr/gitcode/issues/all`。注意：同为 Gitee 实现的 `/labels/all` 前端在调，Gitee 链路并未整体废弃，需按功能确认 | 中     |

## 甲-2 机机面 / 外部通道待核对（15 个）

本地代码搜索只能排除仓内调用方，**注册与流量证据在仓库外**，删除前必须外部核对：

| 通道                                  | 端点数 | 端点清单                                                                                                                                                                                                                                                  | 核对途径                                                                                                                                |
| ------------------------------------- | ------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| cross-region（黄蓝协同）              | 4      | `/cross-region/getProjectId`（注：前端两仓也在调，双用途）、`/cross-region/pr-sync/trigger`、`/cross-region/pipeline-status`、`/cross-region/pipelineInfo`                                                                                                | 对端黄蓝协同团队 + APIG；WebConfig 注释已标「本迭代计划废弃」                                                                           |
| APIG-webhook（cross-region 部分）     | 5      | `/apig/webhook/gitee/pipeline/cross-region[/pr/comment/jump-openlibing[/detail]]`、`/apig/webhook/gitcode/pipeline/cross-region/pr/comment/jump-openlibing/detail`                                                                                        | APIG 控制台 + webhook 源系统                                                                                                            |
| APIG-v1（cross-region 部分）          | 1      | `/apig/v1/cross-region/pr/code-cooperate-url`（更新黄区 MR 链接）                                                                                                                                                                                         | APIG 控制台                                                                                                                             |
| **黄区查询口（2026-12-03 从乙移入）** | 2      | `GET /project/pipLineDetailInfo`（旧路径）+ `GET /apig/v1/project/pipLineDetailInfo`（APIG 镜像）——「供黄区查询的机机接口」（Javadoc 自证），按华为云项目ID查流水线运行构建详情；用户观察新旧两条近一月均零流量，ISSUE-206 时 APIG 镜像即「已配、无流量」 | **黄蓝协同/黄区侧确认**是否仍需要该能力；确认不需要 → 两条端点 + `getPipLineDetail` service 链 + `PiplineResultVo` 完整死代码链一并删除 |
| PR 机机接口                           | 3      | `/pr/machine-interface/save`、`/pr/machine-interface/cross-region/update`、`/pr/machine-interface/cross-region/info`                                                                                                                                      | 跨仓搜索零命中，需 APIG / access log                                                                                                    |

## 甲-3 冗余异常日志（PR 域，共 4 处点位）

| 类别                                | 点位                                                   | 说明                                                                                                    |
| ----------------------------------- | ------------------------------------------------------ | ------------------------------------------------------------------------------------------------------- |
| 规则 1（catch→log→throw，疑似冗余） | PrServiceImpl.java:2287                                | rethrow 已包装 cause；若调用链终点是 Controller，全局处理器一条日志即可含全链堆栈。需确认无中间层吞异常 |
| 规则 4（丢堆栈，顺带修）            | PrServiceImpl.java 3 处（明细见 log-sites.csv rule=4） | log.error 未传异常对象，属信息不足而非冗余                                                              |

## 甲-4 外部核对动作（黄蓝侧执行）

| #   | 事项                                | 覆盖对象                                                                                            | 产出                                |
| --- | ----------------------------------- | --------------------------------------------------------------------------------------------------- | ----------------------------------- |
| 1   | 黄蓝协同对端确认                    | cross-region 全部 4 端点 + `/pr/machine-interface/cross-region/*`（注释已标计划废弃，对齐下线节奏） | 下线计划                            |
| 2   | APIG 控制台                         | 甲-2 全部 15 端点的注册状态 + 近 3 个月调用量（窗口 ≥3 个月，避免月频调用方漏检）                   | 在用 / 零流量候选分级               |
| 3   | access log                          | 甲-1 两个冗余候选 + APIG 零流量候选                                                                 | 终审删/留                           |
| 4   | 功能确认                            | Gitee issues 查询是否还需要（`/pr/issues/all`）                                                     | 功能去留                            |
| 5   | **黄区能力确认（2026-12-03 新增）** | `pipLineDetailInfo`（黄区按运行 ID 查流水线构建详情，新旧两条端点近一月均零流量）——黄区是否仍需要   | 去留结论；不需要 → 完整死代码链删除 |

---

# 乙、剩余部分（cicd 侧处理：流水线 / 构建 / 镜像 / 全局 / 外部上报通道）

## 乙-1 可直接实施（代码层面已确认，无需外部证据）

| #   | 事项                                                            | 位置                                | 说明                                                                                                                                                                                                                                                                                                         | 状态   |
| --- | --------------------------------------------------------------- | ----------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------ |
| 1   | 删除 `POST /build/v1/job/status`                                | BuildController.java:74-79          | **用户 2026-12-03 确认移除**。死代码链已核实（主代码无其他调用方）：BuildController 端点方法 → BuildService.java:47 接口方法 → BuildServiceImpl.java:253 实现，连带 BuildControllerTest / BuildServiceImplTest 约 10 个测试方法一并删除（注意确认实现内私有校验方法是否与 searchJobDetail 共享，共享则保留） | 可实施 |
| 2   | GlobalExceptionHandler `globalException` 双打合并               | GlobalExceptionHandler.java:155-164 | L155 完整堆栈 + L156-164 首帧行号重复条，删第二条。影响所有 500 类请求，全量级降噪                                                                                                                                                                                                                           | 可实施 |
| 3   | GlobalExceptionHandler `handlePermissionException` 双 warn 合并 | GlobalExceptionHandler.java:120-128 | 同模式双 warn，合并为一条                                                                                                                                                                                                                                                                                    | 可实施 |
| 4   | 删除 11 处已确认冗余的 catch→log→rethrow 日志                   | 见下表                              | 链路终点已全部核实有带完整堆栈的终点日志（2026-12-03 追链完成，无需外部证据）                                                                                                                                                                                                                                | 可实施 |

**乙-1 第 4 项明细（11 处直接删）**：

| 点位                                                 | 链路终点证据                                                                                                                                                                                                                             |
| ---------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| PipelineServiceImpl:3836、3846                       | 5 条调用路径全部有终点日志：HwApigController:71 / PipelineDetailController:89 → GlobalExceptionHandler；PipelineStartEventHandler:679 catch 吞+全栈；processSinglePipeline:1257 catch 吞+全栈；PipelineStatusUpdateConsumer:82 warn 全栈 |
| WorkflowCoverageServiceImpl:546                      | collectForCommunity:263 catch 吞掉并再打全栈日志（RepositoryFetchException 消息含 projectId/page，信息不丢）                                                                                                                             |
| ImageServiceImpl:1117                                | ImageController:143 → GlobalExceptionHandler（PipelineProcessException 已包 cause，全链堆栈保留）                                                                                                                                        |
| PipelineStatusThirdPartyApiClient:133、283、359、400 | PrOpEventConsumer:89 终点 warn 全栈（超时转 30s 延迟队列）；400 另一路径 PipelineServiceImpl:7693 外层 catch-all:7695 也记日志                                                                                                           |
| PipelineStatusThirdPartyApiClient:466                | PipelineControllerV2:413、427 两条纯 Controller 链 → GlobalExceptionHandler                                                                                                                                                              |
| PipelineStatusThirdPartyApiClient:288、367           | 429 自噬：方法内 429 分支已 warn（269/345）→ 自己 catch 再 error（288/367）→ 消费者顶层第三次（89）——同一异常最多打 3 次，删中间层日志                                                                                                   |

**补 cause 后删（2 处）**：

| 点位                         | 链路终点                                                                | 说明                                                                                                                                                                           |
| ---------------------------- | ----------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| SecOptionScanServiceImpl:640 | BuildArtifactController（插件机机口）→ GlobalExceptionHandler           | rethrow 的 `IllegalArgumentException` 未包 cause，补 cause 后删日志                                                                                                            |
| SSLCipherSuiteUtil:170       | HwCloudClient/HwBuildClient → 各 service → Controller/Consumer 终点日志 | `SecurityException` 无 cause；且当前日志打的是外层 `e`（已捕获的 NativePRNGBlocking 失败），内层 `ex`（getInstanceStrong 失败）完全丢失——顺带修正为补 cause（内层 ex）后删日志 |

> **AuthInterceptor:201 修正（2026-12-04 实现阶段复核）**：原判定「补 cause 后删」有误——rethrow 的 PermissionException 被 `@ExceptionHandler(PermissionException.class)` 专路接住，该 handler 只打消息+errorCode+首帧、不打 cause 链，此条 error 日志是原始堆栈唯一记录。判定**保留**（与 sendMqRequest:522 同类），已从清理范围移除。**2026-12-07 第二轮：补 cause 分支后恢复删除**——`handlePermissionException` 新增 cause 分支（带 cause 的权限异常打单条 error 含完整堆栈），AuthInterceptor 补 cause 后删原日志，删除无损。

## 乙-2 代码层面待实施（无需外部证据，非阻塞）

| 类别                       | 数量 | 说明                                                                                                                                                                                                                   |
| -------------------------- | ---- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 规则 4（丢堆栈，顺带修复） | 79   | Top：PipelineServiceImpl(17)、PipelineEventConsumer(9)、EmailHelper(7)、ImageServiceImpl(7)、BuildServiceImpl(6)（全量见 log-sites.csv rule=4）。log.error 补传异常对象即可，非冗余范畴                                |
| 更正                       | 1    | PipelineStatusThirdPartyApiClient:522（sendMqRequest IOException）经人工复核为**规则 2 保留**：异常被消化转 ApiResponse(500)，上层只拿状态码另起新异常，此日志是原始堆栈唯一记录。脚本误报，log-sites.csv 该行按此更正 |

## 乙-3 决策状态总览（2026-12-03 两轮确认后；黄区相关项 pipLineDetailInfo 已移入甲-2）

**① 已决策保留（勿删）**

| 项                                                                    | 依据                                                                                                                                                    |
| --------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `/apig/webhook/{gitee,gitcode}/pipeline/event/{pipelineId}`           | 用户 APIG 控制台确认在用                                                                                                                                |
| `/apig/v1/project/recordPipelineInfo`                                 | 用户确认在用（**调用方=监控，非黄区**）                                                                                                                 |
| `/project/pipeline/external/record`                                   | 用户确认在用                                                                                                                                            |
| `/project/email/send`                                                 | 用户确认在用                                                                                                                                            |
| `POST /webhookEvent/hooks/{gitee,gitcode}/{pipelineId}`（直连入口×2） | **用户决策：本次保留**，待后续不走华为云 webhook 时与 gitcode 入口统一下线（备查：Issue #206 曾判定 gitee 4 个 webhook 已无用户使用，可作未来下线依据） |
| xxl-job 13 个 handler（common/job/XxlJobHandler.java）                | **用户决策：本次暂不删除**，admin 调度核对一并暂缓                                                                                                      |

**② 已决策删除（用户 2026-12-03 终审确认下线）**

| 项                                                                           | 依据                                                                                                                                            | 删除范围                                                                                                                                       |
| ---------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| `POST /project/recordPipelineInfo`（旧路径，PipelineDetailController:85-90） | APIG 新路径在用（用户核实）+ 旧路径近一月零流量（用户观察）。调用方为监控（Javadoc「监控记录流水线信息」×2、Issue #206 无黄区标注），归 cicd 侧 | 仅删 Controller 端点方法；service 方法 `pipelineService.recordPipelineInfo` 保留（HwApigController:71 仍调）；ISSUE-206 旧路径回归用例同步作废 |

> webhook 注册链路备查（未来统一下线时用）：流水线编辑开启 webhook → `updatePipelineRepoWebhooks`（PipelineServiceImpl:2242）→ `autoSetRepoWebHook`（RepoServiceImpl:217）→ 调代码仓 `/repos/{org}/{repo}/hooks` API 注册，回调 URL 模板来自 Nacos 配置 `openlibing.{gitcode,gitee}.webhook.pipeline.url`（仓内不可见）；存量仓库 webhook URL 注册时固化，Nacos 改配置不影响已注册的老流水线。`/webhookEvent/hooks/*` 与 `/apig/webhook/*/pipeline/event/*` 为同一功能的两条等价入口（WebHookEventController Javadoc + Issue #206 映射表双证）。

## 乙-4 已确认在用 / 保留（无清理动作）

| 项                                                                                     | 依据                                                                                                                                        |
| -------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| `/internal/prStartPipeline`                                                            | openlibing-codecheck Feign 在调（代码确认）                                                                                                 |
| `/build-artifact/sec-option/report`                                                    | security-compilation-options-action 插件经 APIG 调用（docs spec/test 证实，机机在用）                                                       |
| `/project/pipeline/test-case/report`                                                   | openlibing-tep-executor 经 APIG 调用（docs spec 证实）                                                                                      |
| `/apig/webhook/{gitee,gitcode}/pipeline/event/{pipelineId}`                            | **用户 2026-12-03 APIG 控制台确认在用**                                                                                                     |
| `/apig/v1/project/recordPipelineInfo`                                                  | **用户 2026-12-03 确认在用**（APIG 迁移后主路径）                                                                                           |
| `/project/pipeline/external/record`                                                    | **用户 2026-12-03 确认在用**                                                                                                                |
| `/project/email/send`                                                                  | **用户 2026-12-03 确认在用**                                                                                                                |
| `/webhookEvent/hooks/{gitcode,gitee}/{pipelineId}`（功能层面）                         | 流水线编辑开启 webhook 自动注册到代码仓（updatePipelineRepoWebhooks → autoSetRepoWebHook），APIG 等价入口有流量；直连入口去留见乙-3 第 2 项 |
| `/health-check`                                                                        | 网关/探活用，永久保留                                                                                                                       |
| 规则 1 的 MQ-listener 3 处（PipelineEventConsumer:369、378；WebHookEventConsumer:187） | 死信告警日志，异常走 MQ 重试/死信不进全局处理器，代码注释自证「直接抛出让消息进入死信队列」                                                 |
| 规则 2 的 315 处 catch→log→自行处理                                                    | 必要日志，保留                                                                                                                              |
| 出站 6 客户端全部方法                                                                  | 有仓内调用方，0 死方法                                                                                                                      |

> 注：AuthInterceptor:201 不在本「保留」表范围。该点位 2026-12-04 曾判定保留，2026-12-07 第二轮在 `handlePermissionException` 新增 cause 分支后恢复删除（补 cause 后删原日志，删除无损），终态为已删除，详见乙-1 补记与实施顺序 P0 行。

---

# 实施顺序建议（2026-12-03 更新）

| 优先级 | 板块 | 事项                                                                                                                                                                                                                                                                                                                      | 状态                                   |
| ------ | ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------- |
| P0     | 乙   | 乙-1 全部 + recordPipelineInfo 旧路径端点删除（用户已终审）：build/v1/job/status 删除、GlobalExceptionHandler 2 处合并、AuthInterceptor（补 cause + handlePermissionException 新增 cause 分支后删原日志）/SecOptionScan/SSLCipherSuiteUtil 3 处补 cause、11 处已确认冗余日志删除、PipelineDetailController 旧路径端点删除 | 代码层面全部确认，范围已锁定           |
| P1     | 乙   | 乙-2 规则 4 的 79 处丢堆栈修复                                                                                                                                                                                                                                                                                            | 代码层面工作，非阻塞，可单独立项或顺带 |
| P2     | 甲   | `get-pr-pipeline` 死端点删除（文档背书 403）                                                                                                                                                                                                                                                                              | 可开工（黄蓝侧）                       |
| P2     | 甲   | 甲-1 剩余候选经 access log 终审；PrServiceImpl:2287 链路确认                                                                                                                                                                                                                                                              | 待黄蓝侧执行                           |
| P3     | 乙   | webhookEvent 直连入口与 xxl-job 本次保留（用户决策），未来统一下线时另立需求                                                                                                                                                                                                                                              | 本轮不动                               |
| P3     | 甲   | cross-region 随对端下线；APIG 零流量端点清理；pipLineDetailInfo 黄区确认后删完整死代码链                                                                                                                                                                                                                                  | 阻塞于黄蓝协同/黄区侧                  |

删除类改动全部过用户确认后再实施；届时按改动规模走 Standard/Full 流程（建 Issue、覆盖率、pre-commit 等门禁照常）。
