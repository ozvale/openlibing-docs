# 非冗余异常健康度基线（Issue #573 扩展分析）

> 分析日期：2026-12-08 ｜ 关联 Issue：#573 ｜ 业务 PR：#727（原 #725 已关闭并重建为 !727；正文历史批次提及的 #725 均指该旧 PR）
> 数据窗口：近 30 天（APM 异常 rank，91 个序列）+ 24 小时（AOM 仪表盘导出，2026-12-07 16:56 → 2026-12-08 16:56）
> 背景：需求评审扩展议题「清理冗余之外，非冗余的异常是否正常」。结论：**top 4 序列占 30 天异常总量 82%，根因全部可定位**（框架日志噪音缺陷 / 调用方残留 / 配置漂移 / 凭证失效），不存在「未知原因」的大头；程序缺陷候选集中在长尾（合计不足 1%）。本报告同时作为 PR #725 合入后的异常量对比基线。
> 修正记录：2026-12-09——#1 高频调用点归因修正（原误记 `PipelineEventProducer.java:248`，实为 `PipelineServiceImpl.sendMQMessageByStatus:6146`，该处无守卫、另两处调用均有守卫），并记录处置决定（只做 cicd 仓内守卫修复，跨仓不做）。

## 1. 数据来源与口径

| 来源                                                  | 窗口                                           | 覆盖范围                                                                                                                         |
| ----------------------------------------------------- | ---------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| AOM 仪表盘导出（本机，未随库归档）                    | 2026-12-07 16:56 → 2026-12-08 16:56，5min 粒度 | 服务流量 / 非200 / 三方接口错误（按 URL，9293 个序列）/ 日志异常总数 / httpclient 异常 / 慢SQL，共 9 图（rank 明细图不在导出内） |
| APM 异常导出（`apm-exception-rank-30d-20261208.csv`） | 近 30 天                                       | 91 个序列：类名 / 异常类型 / 日志类型 / 总次数 / 消息——即仪表盘「服务日志报错详情」rank 的数据面                                 |

口径校准（基线对比必须对齐，否则结论失真）：

- exception_count 的 className 归属是**打日志的 logger 所在类**，不是异常抛出点：#2 的 IAE 实际抛自 `WebHookEvent.checkParam`，计数挂在 WebHookEventServiceImpl（终点 catch）名下。
- NONE 类型（error 日志未传异常对象）合计 503,973 次，占 54.8%——AOM 上全部丢失堆栈，从监控侧印证了 Issue #573 描述中「79 处 log.error 未传异常对象」问题的量级。
- 24h 仪表盘「日志异常总数」9,697 次 ≠ 30 天日均 30,632 次：卡片聚合与 rank 导出的统计口径不一致，对比时用同一图表、同一窗口。

## 2. 总量与形态（正常性第一层证据）

- 30 天 918,947 次 / 91 个序列 / 日均约 30,632 次；集中度极高：top 4 序列占 82%。
- 24h 形态随业务流量波动（凌晨 173–291 次/时，工作时段 421–828 次/时），无孤立尖峰——属**稳态背景失败**，非事故、非夜间批量任务失败；峰值 100.4 次/5min。
- 24h 非200 总数为 0：异常全部在 service 层 / 全局处理器内部消化，转 200 + DataResult 错误码，用户侧无失败响应（异常处理链路本身工作正常）。
- 24h 出站三方错误 4,578 次，其中 `/api/v5/user/invite`（1,098 次）与 `/api/v5/repos/openlibing/openlibing-cicd-test/hooks`（938 次）分别与 30 天 rank 的 #4、#3 同源——出站监控与异常 rank 互相印证。

## 3. Top 序列分类判定

| #   | 序列（类名 / 异常类型 / 消息）                                                                                         | 30 天次数 | 占比  | 判定                             | 根因定位（代码证据）                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     | 处置建议                                                                                                                                                                  |
| --- | ---------------------------------------------------------------------------------------------------------------------- | --------- | ----- | -------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | SecurityUtil / NONE / `encrypt error`                                                                                  | 292,964   | 31.9% | 日志噪音缺陷（框架仓）           | `SecurityUtil.encrypt` 捕获 CryptoException 后打无上下文 error 并吞掉返回 null（openlibing-common `SecurityUtil.java:76-84`）；`AESUtil.encrypt` 对 null 输入必抛 CryptoException（`AESUtil.java:119-121`）；高频调用方为 `PipelineServiceImpl.sendMQMessageByStatus`（6146 行，流水线状态更新消息，无守卫）——无 repo token 的流水线每次状态转移（INIT/QUEUED/RUNNING）都产生一条；cicd 另两处调用均有守卫（6081 行 isNotBlank 包裹、sendPrOpEvent 上游 checkPrParam），消费端对空 token isNotBlank 跳过——null 为设计内输入；与 `decrypt` 对空输入 warn+跳过的语义不对称 | **已决策（2026-12-09）**：只做 cicd 仓内修复——`sendMQMessageByStatus:6146` 补 isNotBlank 守卫（对齐同文件 6081 行写法，消息逐字节等价、零行为变化）；跨仓 common 修改不做 |
| 2   | WebHookEventServiceImpl / IllegalArgumentException / `WebHookEvent error; pipelineId:6a4233a970fd485bb5de48b7b7652017` | 231,936   | 25.2% | 预期业务失败（调用方残留）       | GitCode 侧残留 webhook 持续向流水线 `6a4233a970fd485bb5de48b7b7652017` 投 Merge Request Hook；该流水线在 pipeline_info 无记录（或 configJson 为空）→ `prepareWebHookEvent` 查库 if 不成立 → projectId / pipelineRepoWebhooks / eventTriggers 整组缺失 → `checkParam` 抛 IAE（`WebHookEvent.java:98-120`），终点 catch 记录（`WebHookEventServiceImpl.java:60-67`）——拒绝行为正确，日志被污染                                                                                                                                                                             | 删除 GitCode 侧该残留 webhook（目标流水线已定位，一刀消掉 25%）                                                                                                           |
| 3   | PipelineServiceImpl / IllegalStateException / `verify repo webhook failed pipelineId:2195194520ba40b293dd6f404cbd149c` | 114,052   | 12.4% | 配置/数据漂移                    | 流水线 `2195194520ba40b293dd6f404cbd149c` 的详情被高频拉取（约每 22 秒一次）→ `verifyRepoPipelineWebhook`（`PipelineServiceImpl.java:1379-1408`）→ `getRepoWebhookList` 调 GitCode hooks API 抛 ISE（`RepoServiceImpl.java:107-142`：代码仓不存在/无权限）→ 对应 24h 出站 cicd-test/hooks 938 次错误                                                                                                                                                                                                                                                                     | 核对该流水线的 repo webhook 配置：目标仓已不可访问则修正配置或下线该流水线                                                                                                |
| 4   | XxlJobHandler / NONE / `Failed to get gitcode invitations...code:403`                                                  | 110,318   | 12.0% | 凭证/权限失效                    | XXL 定时任务用 `kunpeng-ci-bot` 拉取 project:300073 的邀请列表，`GET /user/invite`（`XxlJobHandler.java:904-916`）持续返回 403——对应 24h 出站 `/api/v5/user/invite` 1,098 次错误                                                                                                                                                                                                                                                                                                                                                                                         | 修复 kunpeng-ci-bot 凭证/授权，或下线该同步任务                                                                                                                           |
| 5   | PipelineServiceImpl / NONE / `same table noteId is null`                                                               | 36,868    | 4.0%  | 数据条件被记为 error（分级问题） | `pipelineRunRelation` 查不到 relation 行或 sameTableNoteId 为空（`PipelineServiceImpl.java:6394-6403`），固定评论定位失败；流水线 `d4ac9f68...` prId:5951                                                                                                                                                                                                                                                                                                                                                                                                                | 甄别「首条评论尚未建立」与「数据缺失」两类场景，分别降级或补数据                                                                                                          |
| 6   | PipelineRetryEventHandler / NONE / `parseNoteEvent error`                                                              | 22,094    | 2.4%  | 待定位                           | note 事件体解析失败                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | 抽样事件体定位格式问题                                                                                                                                                    |
| 7   | PipelineStartEventHandler / IllegalStateException / `pr note start pipeline error!`                                    | 21,934    | 2.4%  | 待定位                           | 与 #8 次数完全相同（21,934），疑似同一事件流的成对失败                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | 两序列一起定位                                                                                                                                                            |
| 8   | PipelineStopEventHandler / IllegalStateException / `获取信息异常：`                                                    | 21,934    | 2.4%  | 待定位                           | 同上                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     | 同上                                                                                                                                                                      |
| 9   | CrossRegionServiceImpl / NONE / 同坐标冲突                                                                             | 16,111    | 1.8%  | 数据分歧（黄蓝协同）             | #541 整改新增的告警点真实触发：RAGSDK.git 同坐标解析出 2 行且 autoTrigger 分歧，拒绝静默取首行                                                                                                                                                                                                                                                                                                                                                                                                                                                                           | 划入黄蓝协同板块（第 4 节）                                                                                                                                               |
| 10  | ImageServiceImpl / NONE / `Repository does not exists`                                                                 | 13,124    | 1.4%  | 配置残留                         | 持续查询不存在的镜像仓                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | 清理对应镜像仓配置                                                                                                                                                        |

长尾补充：AuthInterceptor `Failed to find repo info` 6,199 次（repoUrl 未入库，`https://gitcode.com/AvadaKedavr...`）；PrLabelServiceImpl `Delete label(NPUIR-DT-*) failed` 1,140 次；PrServiceImpl `get sig user failed（code=500, msg=JsonNull）` 1,061 次（跨服务调用返回异常）。

## 4. 黄蓝协同专项（指派 cuishiying）

以下序列归属 crossRegionService / cross-region 域，划入黄蓝协同处理：

| 序列                                                                                                                      | 30 天次数 | 说明                                                                                                            |
| ------------------------------------------------------------------------------------------------------------------------- | --------- | --------------------------------------------------------------------------------------------------------------- |
| CrossRegionServiceImpl `Repo coordinate resolved to 2 rows with conflicting autoTrigger; reject silent first-row pick...` | 16,111    | #541 安全整改新增的告警点真实触发：`https://gitcode.com/Ascend/RAGSDK.git` 同坐标解析出 2 行且 autoTrigger 分歧 |
| GlobalExceptionHandler `uri:/project/300089/pr/cross-region/info`（TooManyResultsException）                              | 22        | 疑似同一坐标多行数据的同根因表现                                                                                |
| GlobalExceptionHandler `uri:/apig/v1/cross-region/pr/code-cooperate-url`（NumberFormatException）                         | 10        | cross-region 端点入参/数据解析失败                                                                              |

依赖链说明：#3（verify repo webhook）链路依赖 `crossRegionService.getRepoAccessToken` 解析 token（黄蓝协同层），但 #3 的根因是目标代码仓不存在/无权限，处置仍归 cicd 侧。

## 5. 程序缺陷候选（合计约 6,700 次/30 天，不足 1%）

| 序列                                                            | 30 天次数 | 嫌疑                   |
| --------------------------------------------------------------- | --------- | ---------------------- |
| PipelineServiceImpl NPE `prepareCommentTableEndInfo`            | 3,388     | 空指针，典型缺陷形态   |
| PipelineStartEventHandler NPE `pr update start pipeline error!` | 1,242     | 空指针                 |
| HwCloudClient MismatchedInput（响应反序列化）                   | 2,079     | 华为云响应 schema 嫌疑 |
| PipelineEventConsumer ClassCastException `flush bisect task`    | 28        | 类型转换边界           |
| PrServiceImpl NumberFormatException `get forks`                 | 12        | 数值解析边界           |

另有环境抖动类（华为云超时/连接异常，HwCloudClient / BuildServiceImpl 等，合计约 2–4 千次/30 天）；JsonUtils / HcClient 解析失败各 4,613 次见第 6 节。

## 6. 与 PR #725（冗余清理）的关系校准

- **量效应**：受 PR #725 影响的序列——PipelineStatusThirdPartyApiClient 系列（约 800 次）、GlobalExceptionHandler 双打合并（现 2,461 次，合并后约减半）、PipelineServiceImpl 中间层若干——合计去重效应约 1–2 千次/30 天，**不足总量 0.2%**。
- **结论**：PR #725 的价值在日志可读性与排障定位（同一问题 2–3 条 → 1 条、检索维度收敛到终点单条），不在异常量；异常量的下降须另行处置 top 4 根因（第 3 节处置建议）。
- **合入后基线对比要点**：①中间层 className 计数消失，计数向终点类集中；②GlobalExceptionHandler 与 WebHookEventServiceImpl 终点 catch 等「终点日志」计数不降（PR 保留了这些日志）；③对比须用同一图表同一窗口（第 1 节口径校准）。
- **监控直接观测到的存量双打实例**：JsonUtils `[Method toObject] Internal Error occurs` 与 HcClient `can not parse json result to response object` 两序列同为 4,613 次——同一解析失败被两处日志各记一次，与 PR #725 清理的「中间层双打」同构，可作为下一批冗余清理候选（涉及 common / HcClient 调用链，需跨仓协调）。

## 7. 处置建议优先级（全部未执行，供决策）

1. 删除 GitCode 侧残留 webhook（#2，25%，目标流水线已定位）
2. 修复 kunpeng-ci-bot 凭证或调整 project 300073 邀请同步任务（#4，12%）
3. 处置流水线 `219...514c` 的 webhook 校验失败（#3，12%）
4. `SecurityUtil.encrypt` 空输入噪音（#1，32%）——**已决策（2026-12-09）**：只做 cicd 仓内修复（`sendMQMessageByStatus:6146` 补 isNotBlank 守卫，消息逐字节等价）；跨仓 common 修改不做
5. 黄蓝协同板块：同坐标数据分歧等 3 项（第 4 节，指派 cuishiying）
6. 程序缺陷候选立项（第 5 节，合计不足 1%）
7. JsonUtils / HcClient 双打纳入下一批冗余清理候选（第 6 节）

处置 top 4 根因后，30 天 error 日志量预计消除约 82%（日均约 25,000 次）。
