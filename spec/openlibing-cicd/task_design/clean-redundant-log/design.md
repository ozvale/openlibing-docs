# clean-redundant-log 设计文档（冗余清理：异常日志 + 冗余接口）

> 关联 Issue：https://gitcode.com/openlibing/openlibing-cicd/issues/573
> 分析依据：本地静态分析报告（基线 master 0d14df3，141 端点矩阵 + 501 处日志点位）+ 逐链路人工追查

## 1. 方案设计

**目标**：清理 openlibing-cicd 的两类冗余——异常日志（同一异常在传播链路上被重复记录）与 HTTP 接口（无消费方的死端点），使日志链路单条化、接口面与实际消费方对齐。两者共用一套判定哲学：删除前证明信息/功能无损，证据不足则保留。

**判定标准**：

- 冗余日志的充要条件：某条日志被删除后排障信息零损失——即异常链路终点（GlobalExceptionHandler、MQ 消费者顶层 catch、上层吞异常 catch）已有或将有同堆栈日志。
- 冗余接口的判定：五步法（消费方枚举 → 代码级零引用核查 → CCE 运行时证据终审（窗口 ≥3 个月）→ 功能去留确认 → 终审与独立回退），详见第 6 章。

**总体方案**：

- 日志侧：全局处理器双打合并（首帧行号可由完整堆栈推导，删第二条）；中间层 catch→log→rethrow 且终点已有同堆栈日志的删除；cause 缺失的先补 cause 再删；守卫日志信息并入异常消息后删。
- 接口侧：删除零引用死链（job/status）；保留清单逐项证据闭环（CCE 搜证 + 功能决策）；recordPipelineInfo 旧路径经 CCE 3 个月窗口流量证据回退后，由调用方（APIG 迁移负责人）终审确认删除。

**鉴权拦截器的设计联动**：AuthInterceptor 兜底包装的 PermissionException 需携带原始 cause，且终点 handlePermissionException 对带 cause 的权限异常打单条 error（完整 cause 链），拦截器原日志方可删除且信息无损。为此 PermissionException 新增 cause 构造器（additive），handlePermissionException 新增 cause 分支。

**不改动**（判定保留）：MQ 死信/重试告警 4 处（PipelineEventConsumer:352/369/378、WebHookEventConsumer:187——异常走 MQ 重试/死信不进全局处理器，是唯一记录）；PipelineStatusThirdPartyApiClient.sendMqRequest:522（异常被消化转 ApiResponse(500)，此日志是原始堆栈唯一记录）；79 处 log.error 未传异常对象（其中部分为刻意脱敏设计，非冗余，如需处理须先逐条甄别）；接口保留清单 11 项（证据与决策见 proposal 接口清理决策）。

## 2. 实现逻辑设计

逐文件改动清单（行号基于 master 0d14df3）。

**日志清理（17 处日志删除 + 2 处合并）**：

| #   | 文件                                                                       | 现状                                                                                                                                                       | 改动                                                                                                                                   | 依据（链路终点）                                                                                                                                                                                                                    |
| --- | -------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | GlobalExceptionHandler.java `globalException` L155-164                     | L155 完整堆栈 + L156-164 首帧行号第二条                                                                                                                    | 删 L156-164 第二条                                                                                                                     | 本方法即终点                                                                                                                                                                                                                        |
| 2   | GlobalExceptionHandler.java `handlePermissionException` L120-128           | L120 warn（消息+errorCode）+ L122-128 warn（首帧位置）双条                                                                                                 | 合并为一条 warn：消息 + errorCode + 首帧 class:line，均保留                                                                            | 本方法即终点（异常转为响应返回）                                                                                                                                                                                                    |
| 3   | SecOptionScanServiceImpl.java `serializeOverviewData` L636-643             | catch JSONException → log.error → `new IllegalArgumentException(msg)` 无 cause                                                                             | 改为 `new IllegalArgumentException(msg, e)`；删 log.error                                                                              | 链路终点 BuildArtifactController → GlobalExceptionHandler（Throwable 路，传 `e` 打印 cause 链）；IllegalArgumentException(msg, e) 为 JDK 标准构造器                                                                                 |
| 4   | SSLCipherSuiteUtil.java `getSecureRandom` L162-173                         | 内层 catch NoSuchAlgorithmException `ex` → log.error（打的是外层已捕获的 `e`，`ex` 从未记录）→ `new SecurityException(msg)` 无 cause                       | 改为 `new SecurityException(msg, ex)`；删 log.error                                                                                    | 链路终点为 Controller/MQ 顶层（Throwable 路打印 cause 链）；顺带修正打错变量的缺陷（内层 ex 此前无论如何都丢）                                                                                                                      |
| 5   | PipelineServiceImpl.java `getPipelineRunDetailWithTimeoutForMq` L3826-3852 | catch ConnectionException / RequestTimeoutException → log.error → throw ThirdPartyApiTimeoutException(含 cause)                                            | 删两处 log.error，超时异常消息并入 pipelineId 与 cost 后保留 throw（评审修复 8cededcb）                                                | 5 条调用路径终点均有日志：HwApigController:71 / PipelineDetailController:89 → GlobalExceptionHandler；PipelineStartEventHandler:679（吞+全栈）；processSinglePipeline:1257（吞+全栈）；PipelineStatusUpdateConsumer:82（warn 全栈） |
| 6   | WorkflowCoverageServiceImpl.java `queryOnePage` L543-554                   | catch FeignException\|JSONException → log.error → throw RepositoryFetchException(含 cause，消息含 projectId/page)                                          | 删 log.error，保留 throw                                                                                                               | 唯一上抛终点 collectForCommunity:263 catch 吞掉并再打全栈日志（263-269），信息不重复                                                                                                                                                |
| 7   | ImageServiceImpl.java `deleteImage` L1116-1119                             | catch Exception → log.error → throw PipelineProcessException(含 cause)                                                                                     | 删 log.error，回滚异常消息并入 imageIds 后保留 throw（评审修复 8cededcb）                                                              | ImageController:143 → GlobalExceptionHandler                                                                                                                                                                                        |
| 8   | PipelineStatusThirdPartyApiClient.java（7 处）                             | getPrLabels L133 / addPrLabel L283、L288 / deletePrLabel L359、L367 / pushCommitStatus L400 / getExecLogs L466，各 catch → log.error → throw（均含 cause） | 删 7 处 log.error，保留 throw；L288/L367 为方法内 429 分支已 warn 后的自噬双打；getExecLogs 超时异常消息并入 cost（评审修复 8cededcb） | PrOpEventConsumer:86-110 顶层（warn/error 全栈，超时转 30s 延迟队列）；getExecLogs 两条 Controller 链（PipelineControllerV2:413、427）→ GlobalExceptionHandler                                                                      |
| 9   | AuthInterceptor.java preHandle L200-208                                    | catch Exception → log.error（全栈）→ throw PermissionException(500, INTERNAL_SERVER_ERROR) 无 cause                                                        | 删 log.error，改 throw PermissionException(..., e)；联动 PermissionException 新增 cause 构造器                                         | 终点 handlePermissionException 新增 cause 分支：带 cause 的权限异常打单条 error（完整 cause 链），删除后信息无损；原日志与处理器 warn 构成双打                                                                                      |
| 10  | PermissionException.java                                                   | 仅 (code, message) 与 (code, errorCode, message) 两个构造器                                                                                                | 新增 (code, errorCode, message, cause) 构造器（additive）                                                                              | 供 #9 包装 cause；既有调用方不受影响                                                                                                                                                                                                |
| 11  | RepoServiceImpl.java createRepoWebhook L159 / deleteRepoWebhook L202       | 守卫 if → log.error（statusCode、responseBody、sign 账号描述等本地参数）→ throw 消息为空/不含参数                                                          | 本地参数写入异常消息后删守卫日志                                                                                                       | 终点 updatePipelineRepoWebhooks:2269 catch（吞 + 全栈 error）单条日志信息无损                                                                                                                                                       |
| 12  | PipelineServiceImpl.java validateProjectPermission L5272                   | 守卫 if → log.error（count、ids）→ throw 消息仅含 projectId                                                                                                | count/ids 写入异常消息后删守卫日志                                                                                                     | 终点 updateWhitelistStatus:5247 catch（吞 + 全栈 error），前端返回固定文案不受影响                                                                                                                                                  |

**接口清理（五步法判定，方法见第 6 章）**：

| #   | 文件                                                                                     | 改动                                               | 依据（五步法）                                                                                                                                                                                                                                 |
| --- | ---------------------------------------------------------------------------------------- | -------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 13  | BuildController / BuildService / BuildServiceImpl / BuildTaskStatusVO（含 9 个测试方法） | 删除 `POST /build/v1/job/status` 整条死链          | ①②③通过：前端两仓零引用（141 端点矩阵）、仓内多模式检索无调用方、用户终审；共享的 SearchJobDetailDto 与 resolveJobProjectId 归 detail 侧保留                                                                                                   |
| 14  | PipelineDetailController（含回归用例）                                                   | 删除 `POST /project/recordPipelineInfo` 旧路径端点 | ③复审闭环：CCE 3 个月窗口曾发现 3 条真实调用（含 prId 924 完整参数），一度回退暂缓；调用方（APIG 迁移负责人 YangPan）终审确认该流量来源的流水线将禁用、后续不再调用，恢复删除；service 方法保留（HwApigController / MQ 消费链 / 内部重试仍调） |

## 3. 类设计

- PermissionException 新增带 cause 构造器（additive，不改既有构造器）。
- BuildService 接口删除 `searchJobStatus` 方法签名；BuildTaskStatusVO 类整体删除（删除后无任何引用）。
- 不新增类、不改动其余任何方法签名。

## 4. 数据模型设计

不涉及。无表、字段、索引、Liquibase 变更。

## 5. 性能设计

- 日志侧：每个进入全局处理器的 500 类异常从 2 条降为 1 条（全量级约减半）；PR 标签同步、第三方超时等 MQ 路径异常从最多 3 条（429 自噬场景）降为 1-2 条。无性能风险：删除的是纯输出语句，新增的仅为异常对象引用传递。
- 接口侧：删除死链无运行时影响，减少约 300 行死代码与一个无效华为云 SDK 调用入口的维护面。

## 6. API 接口设计

实际接口变更：删除 `POST /build/v1/job/status` 零引用死链（BuildController 端点 + BuildService 接口方法 + BuildServiceImpl 实现 + BuildTaskStatusVO + 9 个测试用例；共享私有方法 resolveJobProjectId 归 searchJobDetail 保留）；删除 `POST /project/recordPipelineInfo` 旧路径端点（CCE 流量经调用方终审闭环后确认删除，service 方法保留）。保留接口 11 项的证据与决策见 proposal 接口清理决策。

**接口下线判定方法（五步，全部通过才可删）**：

| 步骤               | 内容                                                                                                                                                                                                                                                                                | 本需求实例                                                                            |
| ------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| ① 消费方枚举       | 前端两仓 URL 常量 / 跨仓 Feign（codecheck）/ framework 权限种子（menu_url_info 等）/ 机机通道（APIG 控制台、webhook、xxl-job admin）交叉比对，圈出本地零引用候选                                                                                                                    | 141 端点矩阵（endpoint-matrix.csv）                                                   |
| ② 代码级零引用核查 | 方法名 + URL 路径多模式检索（含 resources 与测试目录，serena 或多模式 grep 兜底）；划清死链边界（接口/实现/专属 VO/专属测试），被共享的方法与 DTO 保留                                                                                                                              | SearchJobDetailDto 与 detail 侧共享，保留                                             |
| ③ 运行时证据终审   | CCE 日志按端点入口日志关键字搜索；**观察窗口 ≥ 3 个月**——月频调用方在短窗口下漏检；两个必查陷阱：**有流量但极少且全部报错**＝调用方残留失败而非在用，应查调用方；**近月零流量但更早窗口仍有少量流量**＝需区分正常低频与切换残留（核对流量参数特征并问调用方），不能按近月零流量判死 | recordPipelineInfo 旧路径「近一月零流量」被 3 个月窗口内 3 条真实调用推翻，删除即回退 |
| ④ 功能去留确认     | 零流量 ≠ 可删：功能在用但近期无触发 / 等统一下线窗口 / 结构必留，均保留并记录决策依据                                                                                                                                                                                               | sec-option/report、test-case/report 零流量但功能在用，保留                            |
| ⑤ 终审与独立回退   | 删除范围用户终审；每端点独立成删除单元，发现存活流量可单端点精确回退（git checkout 父 commit 恢复该端点文件），不牵连其余删除项                                                                                                                                                     | job/status 与 recordPipelineInfo 各自独立，后者单独回退、前者保留                     |

证据强度分级（高 → 低）：**代码级引用存在**（Feign/前端 URL 常量，必留）→ **CCE 实测有流量**（窗口 ≥3 个月，必留）→ **CCE 零流量 + 用户功能决策**（保留并记录依据）→ **CCE 零流量 + 无功能决策**（删除候选，仍需终审）。

**例外通道**：若窗口内仍有真实调用、但调用方终审确认该流量来源即将禁用，可在登记独立回滚单元与部署后复查项后删除（recordPipelineInfo 旧路径即此例外：3 条真实调用 + 调用方承诺下线后恢复删除）。例外必须逐端点显式记录、经用户终审，**不得据此降低后续批次的零流量证据门槛**。

## 7. 安全设计

- 鉴权：无鉴权逻辑变更；删除的 job/status 为带 `@CheckPermission` 的用户态端点，鉴权面随死链一并收敛。
- 敏感信息：终点日志保留原有脱敏措施（SafeRequestUtils.maskUrlToken 等）不变；中间层日志删除反而减少含 URL/参数的日志重复输出面。
- 硬编码：不涉及，无新增硬编码。
- 审计日志：不涉及，`log_operation` 操作审计链路（OperationLog 切面）不受影响；删除的均为应用运行日志。

## 设计自检核对表

| 检查项                   | 结论   | 依据或原因                                                                                                                                                                                                                                                                                                                                                    |
| ------------------------ | ------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 筛选/分页/列表契约       | 不适用 | 无查询类接口改动（删除的 job/status 为零引用端点）                                                                                                                                                                                                                                                                                                            |
| 新增接口复用三问         | 不适用 | 零新增接口                                                                                                                                                                                                                                                                                                                                                    |
| 批量操作与事务边界       | 不适用 | 无数据变更逻辑                                                                                                                                                                                                                                                                                                                                                |
| 身份校验注入与对象级授权 | 不适用 | 鉴权链路不动（AuthInterceptor 仅改异常包装方式）                                                                                                                                                                                                                                                                                                              |
| 长整型 ID / 主键设计     | 不适用 | 数据模型章「不涉及」                                                                                                                                                                                                                                                                                                                                          |
| 索引命中与迁移           | 不适用 | 无表结构变更                                                                                                                                                                                                                                                                                                                                                  |
| 新字段默认值与存量数据   | 不适用 | 无新字段                                                                                                                                                                                                                                                                                                                                                      |
| 枚举发布顺序兼容         | 不适用 | 无枚举变更                                                                                                                                                                                                                                                                                                                                                    |
| 对外契约向后兼容         | 符合   | 删除的 job/status 为前端两仓零引用端点、recordPipelineInfo 旧路径经调用方终审确认无后续调用，均无活跃消费方受影响；PermissionException 新增构造器为 additive                                                                                                                                                                                                  |
| 外部回调验签/幂等        | 不适用 | 不触及 webhook 入口                                                                                                                                                                                                                                                                                                                                           |
| 机机接口验签白名单       | 不适用 | 机机接口清单其余不动（recordPipelineInfo 旧路径删除，APIG 新路径在用）                                                                                                                                                                                                                                                                                        |
| 内部 Feign 路径鉴权前缀  | 不适用 | 无 Feign/Controller 路径变更                                                                                                                                                                                                                                                                                                                                  |
| 带状态字段自愈路径       | 不适用 | 无状态字段                                                                                                                                                                                                                                                                                                                                                    |
| 文件/批量容量上限        | 不适用 | 无输入面变化                                                                                                                                                                                                                                                                                                                                                  |
| 行为变化测试匹配         | 符合   | 新增单测：GlobalExceptionHandler 单条日志断言（ListAppender）×2、AuthInterceptor cause 断言、SSLCipherSuiteUtil 兜底分支、DUPLICATE 终点日志断言；删除端点连带删除 9 个失效测试用例；2 处 rethrow cause 包装（SecOptionScan / SSLCipherSuite）触发路径依赖第三方库极端异常，单测不可稳定构造，采用与 AuthInterceptor 同构的 JDK 标准构造器，正确性由 JDK 保证 |
