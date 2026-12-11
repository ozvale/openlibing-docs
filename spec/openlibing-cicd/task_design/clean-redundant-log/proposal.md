# clean-redundant-log（冗余清理：异常日志 + 冗余接口）

## 需求背景

openlibing-cicd 仓经全量静态分析（基线 master `0d14df3`，2026-12-03）与逐链路人工追查，确认存在两类冗余：

- **冗余异常日志**：`log.error` 501 处中，GlobalExceptionHandler 对每个进入 Controller 链路的异常连打 2 条，另有 11 处 catch→log→rethrow 的日志被链路终点的同堆栈日志重复覆盖，3 处 rethrow 丢失 cause 导致原始堆栈仅存在于中间层日志。
- **冗余接口调用**：141 个 HTTP 端点与前端两仓 URL 常量、codecheck Feign、framework 权限种子交叉比对后，存在本地零引用死端点与零流量候选，需按运行时证据逐个判定。

关联 Issue：https://gitcode.com/openlibing/openlibing-cicd/issues/573（清理冗余接口调用、异常日志）。

## 功能描述

本 PR（#727，分支 clean-redundant-log-573）交付两批改动，经证据回退、调用方终审与评审意见修复，PR 截至 2026-12-10 21:24 快照 head a9ac393b，共 21 个 commit（以下为 5 个里程碑 commit）：

**第一批 · 异常日志清理（5f4693c3）**：17 处日志删除 + 2 处全局处理器合并，10 个主文件 + 6 个测试文件：

1. GlobalExceptionHandler 两处双打合并为单条（不丢堆栈与首帧定位信息）
2. SecOptionScanServiceImpl / SSLCipherSuiteUtil / AuthInterceptor 三处 rethrow 补 cause 后删中间层日志（AuthInterceptor 联动 PermissionException 新增 cause 构造器 + handlePermissionException 新增 cause 分支）
3. 11 处已确认链路终点有同堆栈日志的 catch→log→rethrow 中间层日志删除
4. 3 处守卫日志（RepoServiceImpl ×2、DUPLICATE HwProjectInfo）本地参数并入异常消息后删除

**第二批 · 冗余接口删除（16392f9c）**：删除 `POST /build/v1/job/status` 零引用死链与 `POST /project/recordPipelineInfo` 旧路径端点（后者经下述闭环）。

**证据闭环（39ca2caf → e9bd08b5）**：recordPipelineInfo 旧路径删除因 CCE 3 个月窗口发现 3 条真实调用一度回退；APIG 迁移负责人 YangPan 终审确认该流量来源的流水线将禁用、后续不再调用后，恢复删除。

**评审意见修复（8cededcb）**：4 处被删日志的独有排障字段（getPipelineRunDetail 的 pipelineId/cost ×2、getExecLogs 的 cost、deleteImage 的 imageIds）并入异常消息，由链路终点统一输出，并新增用例锁定字段不丢失。

不做：79 处丢堆栈 log.error 的顺带修复（定性修正：其中部分为刻意脱敏设计，移出范围）、MQ 死信/重试告警 4 处与 sendMqRequest:522（判定保留）。

## 接口清理决策与证据闭环（2026-12-03 用户终审，2026-12-07 CCE 搜证闭环）

本需求接口侧的完整决策记录。完整明细见同目录分析产物 `analysis/cicd-redundancy-report.md` + `analysis/endpoint-matrix.csv`（141 端点矩阵）+ `analysis/log-sites.csv`（日志点位清单）；判定方法见 design.md 第 6 章（五步法）。

**已删除（用户/调用方终审确认；本 PR 已实施）**：

| 端点                                         | 位置                                                        | 删除范围                                                                                                                                                  | 终审依据                                                                                                                                                                         |
| -------------------------------------------- | ----------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `POST /build/v1/job/status`                  | BuildController:74 → BuildService:47 → BuildServiceImpl:253 | 已删除：死代码链整体（含 BuildTaskStatusVO）+ 9 个测试方法；私有校验方法归 searchJobDetail 保留                                                           | 前端两仓零引用、功能由 /job/detail 覆盖，用户 2026-12-03 终审                                                                                                                    |
| `POST /project/recordPipelineInfo`（旧路径） | PipelineDetailController:85-90                              | 已删除：仅 Controller 端点 + 回归用例作废；service 方法保留（HwApigController / PipelineStatusUpdateConsumer / PipelineStartEventHandler / 内部重试仍调） | CCE 3 个月窗口曾发现 3 条真实调用（2026-09-27 prId=924 等）→ 一度回退暂缓；APIG 迁移负责人 YangPan 终审确认：该流量来源的流水线即将禁用、后续不再调用旧路径，2026-12-07 恢复删除 |

**已决策保留（勿删）——CCE 搜证已闭环（2026-12-07 用户在 CCE 日志逐项核实，recordPipelineInfo 教训后全量复核）**：

| 端点                                                              | 保留原因                                                       | 证据                     | CCE 复核结论（2026-12-07）                                                                      |
| ----------------------------------------------------------------- | -------------------------------------------------------------- | ------------------------ | ----------------------------------------------------------------------------------------------- |
| `/internal/prStartPipeline`                                       | openlibing-codecheck Feign 在调                                | 代码级（跨仓代码可查证） | **无需 CCE 复核（跨仓代码级证据：codecheck Feign 在调），必须保留**                             |
| `/health-check`                                                   | 网关/探活                                                      | 结构性（永久保留）       | **无需 CCE 复核（结构性探活入口），永久保留**                                                   |
| `/apig/webhook/gitcode/pipeline/event/{pipelineId}`               | 华为云流水线 webhook 主入口                                    | CCE 实测                 | **有流量**                                                                                      |
| `/apig/webhook/gitee/pipeline/event/{pipelineId}`                 | CCE 实测零流量，但与 gitcode 入口同属华为云流水线 webhook 体系 | 用户决策                 | **零流量，本次不动**：等彻底切换 gitcode 代码化后与 gitcode 入口统一下线                        |
| `/apig/v1/project/recordPipelineInfo`                             | APIG 迁移后主路径（监控等调用方）                              | CCE 实测                 | **有流量**                                                                                      |
| `/project/pipeline/external/record`（PipelineControllerV2:654）   | 直连 /project 机机口，前端两仓零引用（2026-12-07 代码核实）    | CCE 实测                 | **有流量**（月频约 2 次/月，低频但真实）                                                        |
| `/project/email/send`（EmailSendController）                      | 前端两仓零引用（2026-12-07 代码核实），机机/后端触发           | CCE 实测                 | **有流量**                                                                                      |
| `/build-artifact/sec-option/report`（BuildArtifactController:55） | 安全编译选项功能在用，用户仍需使用现有功能                     | 用户决策                 | **零流量但保留**：插件近期未触发上报，功能未下线                                                |
| `/project/pipeline/test-case/report`（PipelineControllerV2:737）  | tep-executor 上报功能在用，用户仍需使用现有功能                | 用户决策                 | **近一月 APIG 零流量但保留**：功能未下线                                                        |
| `POST /webhookEvent/hooks/{gitee,gitcode}/{pipelineId}` ×2        | 直连 webhook 入口，与 APIG 等价入口同功能                      | 用户决策                 | **保留**：所有华为云流水线相关 webhook（含 gitee APIG 入口）等彻底切换 gitcode 代码化后统一下线 |
| xxl-job 13 个 handler（XxlJobHandler.java）                       | 定时任务均在使用                                               | 用户确认                 | **都在使用**，保留                                                                              |

**待外部证据（删除前必须核对，均阻塞中；黄蓝协同板块已指派对应开发 cuishiying，2026-12-07 用户确认，不阻塞本侧进度）**：

| 板块                                         | 数量 | 内容                                                                                                                                                                  | 核对途径                                                                    |
| -------------------------------------------- | ---- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------- |
| PR 域候选（归黄蓝协同，指派 cuishiying）     | 2    | `get-pr-pipeline`（文档背书恒 403 死端点）、`pr/issues/all`（Gitee 遗留变体，前端只调 gitcode 变体）                                                                  | access log 终审 + Gitee issues 功能去留确认                                 |
| 机机/外部通道（归黄蓝协同，指派 cuishiying） | 15   | cross-region ×4、APIG-webhook ×5、APIG-v1 ×1、pipLineDetailInfo ×2（黄区查询口，近一月零流量——注意月频调用方需 3 个月窗口复核，见 design.md 第 6 章教训）、PR 机机 ×3 | APIG 控制台注册状态与近 3 个月调用量（窗口 ≥3 个月）、对端黄蓝协同/黄区确认 |

## 验收标准

- [x] GlobalExceptionHandler 对单个异常仅输出 1 条日志，且保留完整堆栈与既有的 class/line 定位信息
- [x] AuthInterceptor / SecOptionScanServiceImpl / SSLCipherSuiteUtil rethrow 后异常链含原始 cause（终点日志可打印完整 cause 链）
- [x] 被删除的 17 处日志，其链路终点（GlobalExceptionHandler、MQ 消费者顶层、上层吞异常 catch）均已有同堆栈或同信息日志；3 处守卫日志信息已并入异常消息
- [x] MQ 死信/重试告警 4 处与 sendMqRequest:522 日志保持不变
- [x] 全量单元测试通过（最终 2201/2201）；增量行覆盖率 ≥80%（实测 12/12 可测行全覆盖；另有 2 处 rethrow cause 包装行（SecOptionScanServiceImpl / SSLCipherSuiteUtil）未覆盖，触发路径依赖第三方库极端异常、单测不可稳定构造，正确性由 JDK 标准构造器保证，见 design.md 自检表）
- [x] 不新增任何接口、DTO、表结构
- [x] 删除的 job/status（前端两仓零引用）无活跃消费方受影响
- [x] recordPipelineInfo 旧路径删除为**例外放行**：CCE 3 个月窗口内仍有真实调用（含 2026-09-27 prId=924），不满足「零流量」硬标准，依据为调用方（APIG 迁移负责人 YangPan）终审确认该流量来源流水线将禁用；已登记回滚方式（按端点独立 revert e9bd08b5）与复查时间点（部署后 1-2 天确认监控侧流量全部走 `/apig/v1` 新路径）
- [x] 被删日志的排障信息无损：3 处守卫日志信息并入异常消息；评审修复将 4 处超时/回滚异常的独有字段（pipelineId、cost、imageIds）一并并入消息并有用例锁定

## 影响范围

openlibing-cicd 单仓。日志侧：GlobalExceptionHandler、AuthInterceptor、SecOptionScanServiceImpl、SSLCipherSuiteUtil、PipelineServiceImpl、WorkflowCoverageServiceImpl、ImageServiceImpl、RepoServiceImpl、PipelineStatusThirdPartyApiClient、PermissionException（新增构造器）。接口侧：BuildController、BuildService、BuildServiceImpl（均删除 searchJobStatus 链）、BuildTaskStatusVO（删除）、PipelineDetailController（删除 recordPipelineInfo 旧路径端点；service 方法保留）。
