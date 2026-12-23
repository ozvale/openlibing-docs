# openlibing-cicd 漏洞扫描定性分析报告（2026-12-22）

## 0. 背景

- 扫描来源：漏洞导出_20261222_0916.zip（17 条，扫描时间 2026-12-21）
- 代码基准：openlibing-cicd master@2026-12-21（本地分支相对 master 仅 6 个灰度发布提交，与涉事文件无交集，报告行号可直接对应）
- 跨仓核实：openlibing-gateway、openlibing-framework、openlibing-common、openlibing-codecheck、openlibing-cicd-web、openlibing-web（均已逐条核对代码）
- 定性方法：逐条报告全文阅读 + 代码逐跳核对 + 调用方反查（Feign 调用链、前端引用、网关白名单机制）
- 历史比对：2026-12-22 第四轮，用户提供 cicd 仓全量历史漏洞导出（漏洞导出_20261222_0951.zip，91 条 / 7 批次），真问题清单逐条与历史「非问题/场景无风险」结论比对，命中 4 项（详见第 9 节）
- 等级口径：Excel 导出等级普遍低于报告内部定级（如 001/002 报告内为「严重」、Excel 为中危），下表两者均注明，排优先级建议参考报告内等级

## 1. 汇总

| 分类                       | 数量 | 编号（报告内编号）                                                                                                                                                                                         |
| -------------------------- | ---- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 黄蓝协同归属（本侧不处理） | 4    | 003（H-0003）、009（H-0030）、012（M-0012）、014（M-0016）                                                                                                                                                 |
| 非问题                     | 7    | 015（M-0018）、005（H-0010，同 0827-011）、011（M-0011，同 1201-004）、007（H-0014，同 0827-029，降级可选加固）、004（H-0009，同 1201-004 口径）、010（M-0005，风险接受）、001（C-0002，运行时配置已防护） |
| 真问题·本侧修复            | 6    | 002（C-0007）、006（H-0013）、008（H-0017）、013（M-0015）、016（M-0031）、017（M-0033）                                                                                                                   |

> 2026-12-22 用户决策：003/009/012/014 归属黄蓝协同，剔除本侧处理范围。
> 2026-12-22 历史比对改判：005、011 复用历史非问题结论移入第 3 节；007 复用 0827-029 场景无风险并叠加 #241 取舍背景，降级可选加固；002 同族历史结论先后不一，按最新族口径（1201-003 是问题已修复）维持真问题。详见第 9 节。
> 2026-12-22 用户补充：004 两接口均经 APIG 调用（external/record 亦为 APIG 路由，用户平台确认），同 1201-004 口径改判非问题，见第 3 节与第 5.3 节。
> 2026-12-22 用户确认闭环：001 的 Nacos 共享配置 internal.auth.path-prefix 已含 /internal/prStartPipeline（本地镜像 2026-12-18 刷新、用户确认为两环境现值，先于 12-21 扫描即在位），InternalAuthFilter 强制 X-Internal-Token，改判非问题（运行时已防护），见第 3 节；002/006 攻击面同步收缩为持 token 内部调用方，维持真问题（归属校验/幂等为防御纵深与健壮性修复）。

## 2. 黄蓝协同归属清单（剔除）

| 编号          | 等级                  | 问题                                       | 移交时附带的技术要点（供黄蓝侧参考）                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| ------------- | --------------------- | ------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 003（H-0003） | 报告高危 / Excel 中危 | /pr/machine-interface/* 3 端点应用层零认证 | save、cross-region/update、cross-region/info 均无鉴权（PrMachineInterfaceController.java:46/57/77）；本仓验签工具 MachineInterfaceAuthUtil 存在但未接入该 Controller；cross-region/update 以 userId=null 采信请求体 account/name，直接驱动黄蓝链路（MQS 下发 + START 标签 + 解密平台托管令牌，CrossRegionServiceImpl.java:1007-1085）。前端两仓零调用（cicd-web 的 machine-interface 封装为死代码），真实调用方不明，疑似废弃入口——两个修法：直接下线（410）或接入验签。注意：不适用「/cross-region/* 计划废弃」豁免（前缀不同） |
| 009（H-0030） | 报告高危 / Excel 中危 | /apig/v1 3 端点无调用方鉴权与项目归属校验  | recordPipelineInfo、pipLineDetailInfo、code-cooperate-url（HwApigController.java:66/84/117）零应用层鉴权；updatePrLinkUrl（CrossRegionServiceImpl.java:765-833）按请求体 org/repo/prId 坐标直接写 yellow_url，无归属校验。APIG 云端路由鉴权配置是唯一防线（仓外不可见，需平台侧核实）；本仓 /apig/webhook 有 HMAC 验签形成同仓对照，支持「遗漏」而非统一设计。无论 APIG 核实结果如何，建议应用层补验签兜底                                                                                                                       |
| 012（M-0012） | 报告低危 / Excel 低危 | 邮件发送接口无调用方鉴权                   | 本侧核实结论为非问题：网关强制 JWT+CSRF+菜单 default-deny（不在任何静态白名单）；主题固定常量、服务端模板全字段转义、收件人 ≤50 白名单、接口限流 3600s/60 次 fail-closed + 按收件人 Redis 限流，「任意内容轰炸」不成立。按 2026-12-22 用户决策归属黄蓝协同                                                                                                                                                                                                                                                                       |
| 014（M-0016） | 报告低危 / Excel 低危 | 邮件发送链路未启用 TLS/STARTTLS            | EmailHelper.java:75-77 Session 仅设 host+auth、未设任何 TLS 属性（代码无 TLS 开关），:85-88 明文 AUTH；默认 25 端口。内网部署时严重度低。按 2026-12-22 用户决策归属黄蓝协同                                                                                                                                                                                                                                                                                                                                                      |

## 3. 非问题详述

| 编号          | 等级                  | 问题                                                     | 非问题理由                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    | 决策依据                                          |
| ------------- | --------------------- | -------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------- |
| 001（C-0002） | 报告严重 / Excel 中危 | /internal/prStartPipeline 缺少机机身份校验               | 运行时已防护：Nacos 共享配置 internal.auth.path-prefix 现值已精确含 /internal/prStartPipeline（application dataId，2026-12-18 本地镜像、用户确认为 beta/prod 两环境现值，先于 12-21 扫描即在位），common InternalAuthFilter 按段边界匹配命中该路径并强制 X-Internal-Token（token 未配置 fail-closed :175、缺失/错误 401 :186/:195、恒定时间比较）；合法调用方 codecheck Feign 经 common 全局 InternalAuthRequestInterceptor 自动注入同配置 token（发/校验同源闭环）；仓内 prStartPipeline 唯一入口即该接口。代码层无注解为内部接口鉴权统一由过滤器按配置前缀承担的设计形态，静态扫描看不到 Nacos 运行时配置故误报                                                             | 2026-12-22 运行时核实 + 用户确认（Nacos 现值）    |
| 015（M-0018） | 报告中危 / Excel 低危 | Swagger UI / OpenAPI 文档端点默认启用且无应用层鉴权      | 业务设计固有形态：门户管理中心「swagger接口」页以 iframe 嵌入 cicd swagger 页（openlibing-web src/views/authorityManagement/SwaggerInterface.vue:29），路由权限 swagger_pages（manageRouter.ts:106-111）；访问必经网关 JWT + 菜单 default-deny（无匹配菜单 403）。「未授权暴露」不成立。可选加固（非必须）：如需更细粒度，将 api-docs 路径纳入菜单权限表                                                                                                                                                                                                                                                                                                                      | 2026-12-22 跨仓核实（gateway + 前端两仓）         |
| 005（H-0010） | 报告高危 / Excel 中危 | 公开仓流水线 operate 端点跳过项目成员校验                | 同 argus-20260827-011 非问题判定（2026-08-27）复用：公开仓豁免为代码设计（「为开源仓代码开发者提供使用场景」），当时受影响 31 接口即含 /run、/stop、/retry、/sync 等 operate 类，历史结论明确覆盖本条场景；当前代码较当时更收紧（匿名→需登录、权限组未绑定才豁免）。残余观察点（不改变定性）：checkGitUrlPublicFromHwCloud sources==null 视为公开的 fail-open 分支属公开判定健壮性缺陷，可另立低危单                                                                                                                                                                                                                                                                          | 2026-12-22 历史比对复用（原判定 2026-08-27）      |
| 007（H-0014） | 报告中危 / Excel 中危 | RabbitMQ 证书验证禁用写死                                | 同 argus-20260827-029 场景无风险（2026-08-27）复用+降级：非 prod 明文传输自 0827 起未变（VPC 内网边界信任，复用原结论）；prod useTlsWithNoVerification 为 835a6e5e（2026-10-28，Refs #241）为修复 amqp-client CVE 且保住内网自签证书连接的有意取舍，残余风险为 VPC 内 MITM（身份认证缺失，机密性保留），与历史口径一致。可选加固（非必修）：内部 CA 导入 truststore 恢复主机名校验，需运维配合                                                                                                                                                                                                                                                                                | 2026-12-22 历史比对降级（原判定 2026-08-27）      |
| 011（M-0011） | 报告低危 / Excel 低危 | 安全编译选项扫描上报接口 /sec-option/report 缺失机机鉴权 | 同 20261201013059-004 非问题判定（2026-12-01，同文件同位置 BuildArtifactController.java:55）复用：该接口由 CI 插件经 https://apig.openlibing.com 调用，APIG 已配置 App/IAM（AK/SK 或 OIDC）认证，代码层无鉴权是设计前提（issue 528 同结论；20261022173712-002 亦同口径：APIG OIDC IAM 授权、仅指定仓库/组织可用）。第 4 节原「DB 白名单三态」存疑由此闭环                                                                                                                                                                                                                                                                                                                     | 2026-12-22 历史比对复用（原判定 2026-12-01）      |
| 004（H-0009） | 报告高危 / Excel 高危 | 测试用例上报与外部运行记录接口无鉴权                     | 同 20261201013059-004 口径（2026-12-01）复用：两接口均经 APIG 调用——test-case/report 由 openlibing-tep-executor 调用（apic.cn-southwest-2.huaweicloudapis.com 路由，X-Apig-Appcode header，AppCode 经流水线环境变量 LIBING_APPCODE 注入，tep-executor design.md:312/369），external/record 亦为 APIG 路由（2026-12-22 用户平台确认）。机机经 APIG 回调、认证在 APIG 侧、代码层无鉴权是设计前提，与 011 同模式。残余核实（不改变定性，闭环动作）：APIG 控制台确认两条路由的 AppCode/App 认证已启用；若未启用，闭环动作是在 APIG 侧补配置（非本仓代码整改）。原攻击链（伪造上报、重置他人状态、deleteAll 删权威记录）均以「绕过 APIG 认证伪造请求」为前提，认证前提成立则不成立 | 2026-12-22 用户平台确认 + 20261201013059-004 口径 |
| 010（M-0005） | 报告中危 / Excel 低危 | webhook 通道重放防护不完整                               | 风险接受（2026-12-22 用户决策，选项 A）：Gitee 通道时效（±300s）+去重（24h）+恒定时间比较三道闸咬合已闭环；GitCode 通道残余缺口为 24h 去重 TTL 过后可延迟重放（WebhookReplayGuard.java:31 javadoc 自述已知限制）与 Redis 故障期 fail-open（#325 整改评审过的有意取舍）。危害评估：GitCode 签名绑死 body，重放仅能原样重发旧事件（改一字签名失效），效果等同权限内手动重跑旧 commit（吃构建配额+重复通知），低危；去重 TTL 24h 对标 Stripe 幂等键业界实践，仓内同类最长。拉长 TTL / body 哈希持久化去重（根治）的成本与该低危危害不匹配，用户选维持 24h 现状                                                                                                                   | 2026-12-22 用户决策（风险接受）                   |

## 4. 存疑·待运行时核实

（无）原 011（M-0011）存疑项已由历史结论闭环（APIG App/IAM 认证为设计前提，见第 3 节与第 9 节）；原 004 暴露等级核实亦已由用户平台确认（两接口均经 APIG）改判非问题闭环。

## 5. 真问题·本侧修复详述（6 条）

### 5.1 001（C-0002，报告严重 / Excel 中危）/internal/prStartPipeline 缺少机机身份校验

→ 2026-12-22 运行时核实改判：非问题（已防护），移入第 3 节。Nacos 共享配置 internal.auth.path-prefix 现值已精确含 /internal/prStartPipeline（2026-12-18 本地镜像、用户确认为 beta/prod 现值，先于 12-21 扫描即在位），InternalAuthFilter 命中即强制 X-Internal-Token（fail-closed），codecheck Feign 经 common 全局拦截器自动携带 token，发/校验同源闭环。原定性「默认前缀 /internal-server 不匹配」只看了代码默认值、未看实际运行时配置；扫描为静态分析，不可见 Nacos 配置。原详述（调用链、攻击面分析）保留于扫描报告 openlibingcicd-20261221191403-001.md 供追溯。

### 5.2 002（C-0007，报告严重 / Excel 中危）同入口跨项目越权

- 位置：PipelineServiceImpl.java:7634（webhookStopPipeline）、:7453（getPipelineWebHook）
- 证据：webhookStopPipeline 按 pipelineId+prId+status=RUNNING 全局查询后直接停止（WHERE 无 projectId、无归属条件，PipelineRunInfoMapper.xml:88-118）；stopPipeline:1181-1218 无权限校验并把调用方传入 userId 写入运行关系表；getPipelineWebHook 未调用同类接口已使用的 isPipelineBound。对照：submitTestCaseExportTask:7671、resetObsProduct:7495 均已做 isPipelineBound + requireProjectMemberOrThrow，证明是遗漏而非设计取舍
- 修复（2026-12-22 用户定稿，三方法全补·族口径一致）：①抽通用归属校验——validatePipelineRunOwnership 从绑死 CancelPipelineQueueReqDTO 重构为 (projectId, pipelineId, pipelineRunId) 三参方法，cancelPipelineQueue 与新调用方共用，零语义变化；②stopPipeline 入口加归属校验，失败返回业务失败「流水线运行记录不属于当前项目」（前端 toast 自动弹，零前端改动）；③webhookStopPipeline 签名加 projectId（两个 MQ 调用方 event 均含），查询从全局收窄为项目内——正常流量不受影响（事件本就只操作自己项目流水线）；④getPipelineWebHook 加 isPipelineBound 校验（#437 同款，:7674 现成对照）。事实性防御说明（不改定性）：跨项目 stop 被华为云项目作用域拒绝（0827-024 原始非问题理由）；webhookStopPipeline/getPipelineWebHook 无外部入口（全仓 grep 证实），攻击面为持 token 内部服务误用。PR1
- 历史对照：同族 argus-20260827-024（/run 入口 IDOR）2026-08-27 曾判非问题（该利用止步于华为云项目作用域：doRunPipeline 按 projectId 解析云端项目，pipeline API 项目作用域内拒绝跨项目 pipelineId）；同族 20261201013059-003（cancelPipelineQueue 全局查询无归属）2026-12-01 判是问题并已修复（PipelineServiceImpl.java:7281-7285 validatePipelineRunOwnership）。本条三方法未被该修复覆盖，按最新族口径维持真问题，修复复用 validatePipelineRunOwnership 模式

### 5.3 004（H-0009，报告高危 / Excel 高危）测试用例上报与外部运行记录接口无鉴权

→ 2026-12-22 改判：非问题（同 20261201013059-004 口径），移入第 3 节。改判依据：两接口均经 APIG 调用（test-case/report 为 tep-executor 经 APIG + X-Apig-Appcode，docs spec 双证；external/record 亦为 APIG 路由，用户 2026-12-22 平台确认），认证在 APIG 侧、代码层无鉴权是设计前提，与 011 同模式。残余闭环动作：APIG 控制台确认两路由认证已启用（若未启用，补配置属 APIG 侧操作，非本仓代码）。原详述（接口位置、deleteAll WHERE 不限 log_id 等攻击链分析）保留于扫描报告 openlibingcicd-20261221191403-004.md 供追溯。

### 5.4 005（H-0010，报告高危 / Excel 中危）公开仓流水线 operate 端点跳过项目成员校验

→ 2026-12-22 历史比对改判：同 argus-20260827-011 非问题判定（2026-08-27）直接复用，移入第 3 节非问题详述。原分析（7 端点定位、放行逻辑、framework 权限组跨仓核实）保留于扫描报告 openlibingcicd-20261221191403-005.md 供追溯。

### 5.5 006（H-0013，报告高危 / Excel 高危）PR 触发流水线幂等缺失

- 位置：PipelineStartEventHandler.java:588-603（checkIfQueued → webhookStopPipeline → runPipeline）
- 证据：全程无锁无幂等键；checkIfQueued:344-361 为非原子 check-then-act，查询失败返回 false（放行）；PrStartPipelineVo 无 requestId 字段。001 闭环后攻击面收缩为持 token 内部调用方（codecheck）与 MQ/xxl-job 重投场景——幂等缺失对内部重试与重复事件仍真实（MQ at-least-once 属常态），属健壮性+防御纵深，维持真问题。Excel 低危合理
- 修复：startPipeline 入口按 (projectId, pipelineId, prId) 加 Redis SETNX 原子幂等键；与 001/002 同链路合并整改

### 5.6 007（H-0014，报告中危 / Excel 中危）RabbitMQ 证书验证禁用写死

→ 2026-12-22 历史比对改判：同 argus-20260827-029 场景无风险（2026-08-27）+ 835a6e5e（2026-10-28，Refs #241）有意取舍，降级为场景无风险·可选加固，移入第 3 节。

### 5.7 008（H-0017，报告高危 / Excel 中危）请求体上限过滤器覆盖缺失

- 位置：WebConfig.java:57-58（注册）、RequestBodyFilter.java:125-129（fail-open 重放）
- 证据：RequestBodyFilter 仅注册 /project/* 与 /apig/_；@WebFilter("/_") 注解因全仓无 @ServletComponentScan 惰性失效；9 个前缀（/build-artifact、/build/v1、/cross-region、/image/v1、/internal、/logging、/pr/machine-interface、/repo、/webhookEvent）约 30 端点无请求体上限；通用 catch 重放 filterChain.doFilter 属 fail-open + 潜在重复执行。跨仓核实：网关层零兜底（无任何请求体大小限制、流式透传；限流组件配置驱动 fail-open 且非用户维度）→ 应用层纵深缺失网关侧无补偿。/cross-region 4 端点属已决策的计划废弃豁免（WebConfig.java:46-48 注释），不重复计入
- 修复：filter 注册改 "/*" 并删除惰性注解、修掉 fail-open 重放分支；机机 webhook 端点把 Content-Length 预检前移到验签之前；/cross-region 随入口下线一并收口
- 整改属性：须用户评审（>16MB 合法请求将由放行变 413，新增输入拒绝）

### 5.8 010（M-0005，报告中危 / Excel 低危）webhook 通道重放防护不完整

→ 2026-12-22 用户决策改判：非问题（风险接受），移入第 3 节。Gitee 通道时效+去重已闭环；GitCode 通道 24h TTL 后延迟重放的危害等同权限内手动重跑旧 commit（低危），24h 去重对标 Stripe 幂等键业界实践，拉长 TTL / 持久化去重的成本收益不匹配，用户选维持 24h 现状（选项 A）。原分析保留于扫描报告 openlibingcicd-20261221191403-010.md 供追溯。

### 5.9 013（M-0015，报告中危 / Excel 低危）/run 手动触发无幂等

- 位置：PipelineServiceImpl.java:485-545（doRunPipeline）
- 证据：触发前仅项目绑定查询与请求体组装，直接调远端；全文件同类防护（Redisson 锁）不在 /run 链路；PipelineRunRelationMapper.xml:90-95 普通 INSERT 无唯一约束。影响限于自己有权限触发的流水线与租户构建配额，属低危业务健壮性问题
- 修复（2026-12-22 用户定稿）：doRunPipeline 入口加 pipelineId 级 Redis SETNX 互斥（cicd:idem:pipeline-run:{pipelineId}），拿不到锁返回「流水线正在启动，请稍候」业务失败（前端 ApiClient 拦截器自动弹 toast，零前端改动）；拿到锁正常触发，启动成功立即 DEL、异常路径 finally DEL，TTL 30-60s 仅作宕机自愈兜底（锁只保护触发瞬间的并发重发，不挡先后多次触发的正常业务，不锁 userId 以免误伤多流水线并发）；超时未确认残余窗口不防（业界通用取舍，防了误伤重试）。二分定位内部调用（runPipelineByPrMergeCommitId）经同一入口自动获得保护。PR6

### 5.10 016（M-0031，报告中危 / Excel 低危）失败终态消息消费无幂等

- 位置：PipelineStatusUpdateConsumer.java:140-146（触发点）、:109-123（catch 不重抛）
- 证据：DB 终态时无条件 triggerPipelineEvent，无「该 run 已通知过」标记；下游三个 Sink 均无去重：createIssue 前无存在性查询（PipelineEventTriggerServiceImpl.java:186-232）、发信无已发送标记（EmailLimiter 是限流非去重）、非固定评论模式无条件 addComment（PipelineServiceImpl.java:6104-6122）；XXL-JOB resendFailedMessage 对终态 run 照发（PipelineStatusUpdateProducerImpl.java:89-103）；晚到的 RUNNING 轮询消息消费时 DB 已 FAILED 仍会触发。重复投递在 MQ 机制下属常态，触发条件真实
- 修复（2026-12-22 用户定稿，执行前占位·at-most-once）：三个 sink 消费侧各加 pipelineRunId 级 Redis SETNX（TTL 7 天）——PipelineFailEmailConsumer.doHandle 入口（cicd:idem:fail-email:{runId}）、autoCreateIssue 消费者入口、终态 PR 评论 sink 入口；占位设在副作用执行前（用户选防重复优先：重复的代价=轰炸/污染仓库 > 丢失的代价=低价值通知可人工补）。只在消费侧做而非触发点：一箭双雕，同时挡「状态消息重复消费导致重复 send」与「fail_email/建单消息自身重复投递」两类重复。PR6

### 5.11 017（M-0033，报告中危 / Excel 低危）导出资源上限仅单请求维度

- 位置：ExportLimitProperties.java:42-51、PipelineServiceImpl.java:7708-7725
- 证据：仅 maxFileBytes/maxLogLines/maxTestCaseRows/maxCellBudgetBytes 四个单请求字段，无聚合维度；每请求无条件 createExportTask 新建记录 + 独立异步任务；共享线程池（核心 5/最大 10/队列 100）打满后 CallerRunsPolicy 压回 Tomcat 请求线程；XxlJobHandler.java:197-227 每轮最多 500 条重投。攻击者为已认证项目成员（#437 整改后授权已收口），影响为资源可用性，Excel 低危合理
- 修复（2026-12-22 用户定稿）：闸门一，7 个导出入口在 createExportTask 前 Redis INCR cicd:export:inflight:{userId}，超限（默认 5，挂 ExportLimitProperties 新字段 max-inflight-per-user，复用 Nacos 热更+非法值回退机制）返回业务失败（HTTP 200 + 业务码，msg 即前端 toast 文案，ApiClient.ts:184 拦截器自动弹提示，零前端改动），doAsyncExport finally DECR，key 30 分钟 TTL 兜底防实例重启计数悬挂，DECR 后 <0 归零；闸门二，新建记录前先查同 identifier 的 INITIALIZED 在途记录，命中直接返回该 taskId（前端按 taskId 轮询天然兼容；framework obs_file 五个消费方逐一核实无「每次新建」历史依赖，导出历史列表仅展示去重）。可选叠加全局总闸门 max-inflight-total（30~50）护实例级压力，待定。不动共享线程池策略。PR8
- 整改属性：须用户评审（轻，超配额拒绝属新增资源限制）

## 6. 整改 PR 分组与优先级建议

| PR       | 覆盖编号 | 内容                                                                                                                                                                                                                                                                                   | 优先级     | 整改属性                                                |
| -------- | -------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------- | ------------------------------------------------------- |
| PR1      | 002+006  | 002 三方法全补：webhookStopPipeline 归属校验、stopPipeline 入口归属校验、getPipelineWebHook 加 isPipelineBound 校验；validatePipelineRunOwnership 重构为 (projectId, pipelineId, pipelineRunId) 三参方法供 cancelPipelineQueue 与新调用方共用；006 startPipeline 幂等键（Redis SETNX） | 中         | 等价加固（001 的令牌闸门已在位，本 PR 为防御纵深+幂等） |
| （取消） | 004      | 历史比对+用户平台确认改判非问题：两接口均经 APIG（同 1201-004 口径），闭环动作仅剩 APIG 控制台确认路由认证，无本仓代码整改                                                                                                                                                             | —          | —                                                       |
| PR4      | 008      | RequestBodyFilter 注册 /* + 修 fail-open 重放                                                                                                                                                                                                                                          | 中         | 须评审（>16MB 请求 413）                                |
| （取消） | 007      | 历史比对降级可选加固：truststore 导入随运维内部 CA 排期，非本批必修                                                                                                                                                                                                                    | 低（可选） | 等价加固（需运维配合导入 CA）                           |
| PR6      | 013+016  | 幂等类：/run 触发幂等 + 终态消息消费幂等                                                                                                                                                                                                                                               | 低         | 等价加固                                                |
| （取消） | 010      | 用户决策维持 24h 去重现状（选项 A，对标 Stripe 幂等键实践），风险接受不整改                                                                                                                                                                                                            | —          | —                                                       |
| PR8      | 017      | 导出在途配额                                                                                                                                                                                                                                                                           | 低         | 须评审（轻）                                            |
| （取消） | 011      | 历史比对闭环：同 1201-004 非问题（APIG App/IAM 认证为设计前提），移入第 3 节                                                                                                                                                                                                           | —          | —                                                       |

> 每个整改 PR 按硬规则 5 同步合入 fix-security-remediation 统一测试分支；须评审项先出《业务逻辑影响评估》并中断等待用户批准。

## 7. 运行时待核实项（影响定级，建议随整改一并闭环）

| 项                                                                                                                                                                                                   | 影响的编号                                              | 核实方式                                                                                                                               |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| APIG 控制台确认 test-case/report 与 external/record 两路由的 AppCode/App 认证开关（两接口均经 APIG：tep-executor 发 X-Apig-Appcode 已由 docs spec 证实，external/record 为用户 2026-12-22 平台确认） | 004 残余闭环（不改定性）；（已移交的 009/003 暴露等级） | APIG 控制台；若未启用则 APIG 侧补配置（非本仓代码）                                                                                    |
| （已闭环）                                                                                                                                                                                           | 001                                                     | 2026-12-22 运行时核实+用户确认：Nacos internal.auth.path-prefix 现值已含 /internal/prStartPipeline（先于扫描在位），非问题，无本仓整改 | —   | —   |
| Nacos gateway 路由表（/pr/machine-interface 是否被通配转发到外网面）                                                                                                                                 | 003 暴露等级（已移交黄蓝）                              | 查 Nacos dataId gateway                                                                                                                |
| APIG 对 /apig/v1 的路由鉴权配置                                                                                                                                                                      | 009（已移交黄蓝）                                       | 平台/APIG 侧核实                                                                                                                       |

## 8. 跨仓衍生发现（本批漏洞之外，建议另立 issue）

| 发现                                                                                                                                                                                               | 证据                                                                                                                                                                                | 建议                                                                                                                                                                                 |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| codecheck 仓 /internal、/internal/suppression、/internal/codescan/v1 同样不在 InternalAuthFilter 配置前缀内、零鉴权（与 001 同根因；001 的 cicd 路径已入列表闭环，codecheck 三个路径未入，仍开放） | openlibing-codecheck InternalController.java:32、SuppressionScanController.java:25、StaticAlarmInternalController.java:28；Nacos 共享列表现值仅含 /internal/prStartPipeline（cicd） | 同模式闭环：共享 application dataId 的 internal.auth.path-prefix 追加 codecheck 三个内部路径（common 全局拦截器已带 token，codecheck 侧零代码改动），建议另立 codecheck 仓低危单跟进 |
| framework 仓 /export/internal-server/** 段级不匹配默认前缀 /internal-server，同类裸露面                                                                                                            | openlibing-framework ExportController.java:85/98/110                                                                                                                                | 同一 Nacos 配置中追加该前缀或迁路径                                                                                                                                                  |
| openlibing-docs 威胁建模报告仍描述网关 WebhookAuthFilter 过滤链，与当前代码不符（网关侧验签已于 2026-11-14 删除，gateway 62a56df）                                                                 | openlibing-docs architecture_desgin/openlibing-cicd/openlibing-cicd-威胁建模报告.md                                                                                                 | 文档更新（定性/整改时勿再引用该报告的网关过滤链描述）                                                                                                                                |

## 9. 历史知识库比对（含 2026-12-22 全量历史比对）

定性前已比对 `issue_docs/security-non-issue-catalog.md` 与 `issue_docs/security-remediation-playbook.md`，均无 cicd 相关历史条目，17 条初始全部重新定性。2026-12-22 第四轮，用户提供 cicd 仓全量历史漏洞导出（漏洞导出_20261222_0951.zip，91 条 / 7 批次：2026-08-27 argus 32 条、09-29 18 条、10-22 8 条、11-02 6 条、11-24 4 条、12-01 6 条、12-21 本批 17 条），逐条与本轮定性比对历史「非问题/场景无风险」结论，命中 4 项：

| 本轮编号 | 历史条目                                                                                                               | 历史结论（当时口径）                                                                                                                                                                                                 | 本轮处理                                                                                                                                                                                                             |
| -------- | ---------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 005      | argus-20260827-011（AuthInterceptor 公开仓豁免，31 接口含 /run /stop /retry /sync）                                    | 非问题（2026-08-27）：公开仓匿名场景豁免为代码设计，为开源仓代码开发者提供使用场景                                                                                                                                   | 直接复用 → 非问题（第 3 节）                                                                                                                                                                                         |
| 007      | argus-20260827-029（RabbitConnectionFactoryConfig 条件性 SSL，非 prod 明文）                                           | 场景无风险（2026-08-27）：非生产环境明文，VPC 内网                                                                                                                                                                   | 非 prod 复用；prod useTlsWithNoVerification 为 835a6e5e（2026-10-28，Refs #241：修 amqp-client 4 个 CVE、保内网自签证书连接）有意取舍 → 降级可选加固（第 3 节）                                                      |
| 011      | 20261201013059-004（BuildArtifactController.java:55 同文件同位置）+ 20261022173712-002（SecOptionScanServiceImpl:573） | 非问题（2026-12-01）：CI 插件经 https://apig.openlibing.com 调用，APIG 配置 App/IAM（AK/SK 或 OIDC）认证，代码层无鉴权是设计前提（issue 528 同结论）；1022-002 场景无风险（APIG OIDC IAM 授权，仅指定仓库/组织可用） | 直接复用 → 非问题（第 3 节），第 4 节存疑闭环                                                                                                                                                                        |
| 002      | argus-20260827-024（PipelineServiceImpl /run 入口 IDOR）                                                               | 非问题（2026-08-27，平台未记录理由；技术上利用止步于华为云项目作用域）                                                                                                                                               | 族内最新口径 20261201013059-003（cancelPipelineQueue 同族）2026-12-01 判是问题并修复（validatePipelineRunOwnership），本条 webhookStopPipeline/stopPipeline/getPipelineWebHook 未被覆盖 → 维持真问题（5.2 历史对照） |

未命中：001/004/006/008/010/013/016/017 无任何历史「非问题/场景无风险」同类记录；其族内前身（0827-025 RequestBodyFilter 无上限、0827-010/1124-002 webhook 防重放、1022-004 bisect 越权、1201-003 cancelQueue 归属）均为「是问题已修复」，本轮条目属修复残留或未覆盖面，与历史结论无冲突。

非问题归档：015/005/011/007/004 五条结论待用户确认后按 Phase 3 回写 `issue_docs/security-non-issue-catalog.md`，供后续新扫描去重（沉淀三类可复用判定：公开仓 operate 豁免设计、APIG 机机接口设计前提、MQ 内网边界信任；004 与 011 同归「APIG 机机接口设计前提」类）。

## 10. PR 管理模块归属核实（2026-12-22 第五轮）

背景：PR 管理模块即将下线，需确认本侧真问题中哪些归属该模块（归属即随下线免修）。

### 10.1 模块边界（前端核实）

PRManage 前端页面（openlibing-web `apps/web-openlibing/src/views/PRManage/`：list、prDetail、gitcodePrDetail、prCommentEditor、accessLabelDrawer 等，路由 /apps/prManage，menu.ts:460-466）调用的 cicd 后端接口集中映射到 4 个 Controller：

| Controller                    | 路径                                 | 功能                                         |
| ----------------------------- | ------------------------------------ | -------------------------------------------- |
| PrController.java:61          | /project/{projectId}/pr/**           | PR 列表/详情/更新/合并/测试/标签             |
| PrCommentController.java:45   | /project/{projectId}/pr/comments/**  | PR 评论 CRUD + 图片上传                      |
| PrDashboardController.java:28 | /project/{projectId}/pr              | PR 看板（detail、analyse、duration-summary） |
| PrLabelController.java:34     | /project/{projectId}/pr/accessLabels | PR 准入标签                                  |

**2026-12-22 用户决策：下线范围 = 仅 PRManage 页面 + 上述 CRUD 接口**；PR 事件触发流水线链路（webhook 入口 → WebHookEventConsumer → PrUpdateEventHandler/PipelineStartEventHandler → /internal/prStartPipeline）与「自动触发门禁流水线」（autoTrigger 独立开关）均保留。

### 10.2 逐条归属判定

6 条真问题涉事代码（PipelineServiceImpl、PipelineStartEventHandler、WebConfig/RequestBodyFilter、PipelineStatusUpdateConsumer、ExportLimitProperties）**无一位于上述 4 个 PR Controller，也无一位于随本口径下线的范围**：

- 006：PipelineStartEventHandler 属 PR 事件触发链路（保留范围内，非下线对象）
- 002：webhookStopPipeline 调用方 PrUpdateEventHandler/PipelineStartEventHandler 均属保留链路；stopPipeline/getPipelineWebHook 属流水线模块
- 008/013/016/017：流水线模块 / 全局设施

**结论：本口径下 6 条真问题（002、006、008、013、016、017）全部保留在整改清单，无一因 PR 管理模块下线而免修。**

### 10.3 下线附带建议（非安全问题）

1. 下线时建议连同删除 4 个 Controller 及 Pr*Service 死代码（仅下前端页面会留下无调用方的裸接口面，其中 PrCommentController:179/220 的 addComment 链路与 016 的下游 sink 同源）
2. 016 整改时 PR 评论 sink（PipelineServiceImpl:6106）勿因页面下线而遗漏——机机回评链路不依赖前端页面，需另行确认 PR 接管功能本身是否保留（若保留，回评链路仍在）

## 11. 平台粘贴版结论（逐条，2026-12-22 最终）

> 供漏洞平台逐条走状态直接粘贴。状态口径：非问题 = 驳回/误报处理；是问题 = 确认并挂整改；黄蓝协同 = 转交平台侧黄蓝处理。

| 编号（报告内编号） | 漏洞标题                                   | 平台结论（一句话）                                                                                                                                                                                                                                                                                                                                                                                                       | 依据                                                |
| ------------------ | ------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------------- |
| 001（C-0002）      | /internal/prStartPipeline 缺少机机身份校验 | 非问题：Nacos 共享配置 internal.auth.path-prefix 现值已精确含 /internal/prStartPipeline（2026-12-18 镜像、用户确认 beta/prod 两环境现值，先于 12-21 扫描即在位），common InternalAuthFilter 强制 X-Internal-Token（fail-closed，恒定时间比较），合法调用方 codecheck Feign 经全局拦截器自动携带 token（发/校验同源闭环）；代码层无注解为内部接口鉴权统一由过滤器按配置前缀承担的设计形态，静态扫描不可见运行时配置故误报 | 2026-12-22 运行时核实 + 用户确认                    |
| 002（C-0007）      | 同入口跨项目越权                           | 是问题：同族 20261201013059-003（cancelPipelineQueue）已于 2026-12-01 判问题并修复（validatePipelineRunOwnership），本条 webhookStopPipeline/stopPipeline/getPipelineWebHook 三方法未被该修复覆盖，按同模式整改（历史 0827-024 非问题结论已被族内最新口径推翻）                                                                                                                                                          | 20261201013059-003 / argus-20260827-024             |
| 003（H-0003）      | /pr/machine-interface/* 3 端点零认证       | 转交黄蓝协同处理，本仓不整改（cross-region/update 直驱黄蓝链路，建议黄蓝侧核实后下线或补验签）                                                                                                                                                                                                                                                                                                                           | 2026-12-22 用户决策                                 |
| 004（H-0009）      | 测试用例上报与外部运行记录接口无鉴权       | 非问题：两接口均经 APIG 调用（test-case/report 为 tep-executor 经 APIG + X-Apig-Appcode；external/record 为 APIG 路由，用户平台确认），APIG 侧认证为设计前提，同 20261201013059-004 非问题判定（2026-12-01）口径；闭环动作：APIG 控制台确认两路由认证已启用                                                                                                                                                              | 20261201013059-004 口径 + 2026-12-22 用户平台确认   |
| 005（H-0010）      | 公开仓流水线 operate 端点跳过成员校验      | 非问题：公开仓豁免为既定设计（为开源仓代码开发者提供使用场景），同 argus-20260827-011 非问题判定（2026-08-27，当时受影响 31 接口明确含 /run /stop /retry /sync 等 operate 类），当前代码较当时更收紧                                                                                                                                                                                                                     | argus-20260827-011                                  |
| 006（H-0013）      | PR 触发流水线幂等缺失                      | 是问题：触发链路无锁无幂等键属实（001 闭环后攻击面为持 token 内部调用方与 MQ/xxl-job 重投，at-least-once 重复属常态场景），纳入 PR1 与 002 一并整改（Redis SETNX 幂等键）                                                                                                                                                                                                                                                | 本轮核实                                            |
| 007（H-0014）      | RabbitMQ 证书验证禁用写死                  | 非问题（场景无风险）：同 argus-20260827-029 场景无风险判定（2026-08-27，VPC 内网边界信任），prod 无校验为 835a6e5e（2026-10-28，Refs #241 修 amqp-client CVE）有意取舍，可选加固（truststore 导入）随运维内部 CA 排期，非本批必修                                                                                                                                                                                        | argus-20260827-029 / #241                           |
| 008（H-0017）      | 请求体上限过滤器覆盖缺失                   | 是问题：9 前缀约 30 端点无请求体上限 + fail-open 重放属实（网关层无兜底），纳入 PR4 整改（filter 注册 /* + 修 fail-open 重放）                                                                                                                                                                                                                                                                                           | 本轮核实                                            |
| 009（H-0030）      | /apig/v1 3 端点无调用方鉴权                | 转交黄蓝协同处理，本仓不整改（APIG 云端路由鉴权配置为唯一防线需平台侧核实，建议黄蓝侧补应用层验签兜底）                                                                                                                                                                                                                                                                                                                  | 2026-12-22 用户决策                                 |
| 010（M-0005）      | webhook 通道重放防护不完整                 | 非问题（风险接受）：Gitee 通道时效（±300s）+去重+恒定时间比较已闭环；GitCode 通道残余为 24h 去重 TTL 过后可延迟重放（代码自述已知限制，重放仅能原样重发旧事件，危害等同权限内手动重跑旧 commit，低危），24h 去重对标 Stripe 幂等键业界实践，用户决策维持现状不整改                                                                                                                                                       | #325 / #326 / #483 + 2026-12-22 用户决策            |
| 011（M-0011）      | /sec-option/report 缺失机机鉴权            | 非问题：同 20261201013059-004 非问题判定（2026-12-01，同文件同位置，CI 插件经 apig.openlibing.com 调用且 APIG 已配置 App/IAM 认证，代码层无鉴权是设计前提，issue 528 同结论；另 20261022173712-002 同口径）                                                                                                                                                                                                              | 20261201013059-004 / 20261022173712-002 / issue 528 |
| 012（M-0012）      | 邮件发送接口无调用方鉴权                   | 转交黄蓝协同处理，本仓不整改（本侧核实为网关强制 JWT+CSRF+菜单 default-deny + 限流，「任意内容轰炸」不成立，倾向非问题，按用户决策移交）                                                                                                                                                                                                                                                                                 | 2026-12-22 用户决策                                 |
| 013（M-0015）      | /run 手动触发无幂等                        | 是问题：触发无幂等键属实，影响限于自有权限流水线与构建配额（低危业务健壮性），纳入 PR6 整改（入口 pipelineId 级 Redis SETNX 幂等互斥）                                                                                                                                                                                                                                                                                   | 本轮核实                                            |
| 014（M-0016）      | 邮件发送链路未启用 TLS                     | 转交黄蓝协同处理，本仓不整改（内网部署严重度低，SMTP TLS 属部署链路配置）                                                                                                                                                                                                                                                                                                                                                | 2026-12-22 用户决策                                 |
| 015（M-0018）      | Swagger UI 端点默认启用无鉴权              | 非问题：门户管理中心 iframe 嵌入该页为设计固有形态，访问必经网关 JWT + 菜单 default-deny，「未授权暴露」不成立                                                                                                                                                                                                                                                                                                           | 本轮跨仓核实（gateway + 前端两仓）                  |
| 016（M-0031）      | 失败终态消息消费无幂等                     | 是问题：终态消息重复触发通知/评论/建单属实（MQ 重复投递常态场景），纳入 PR6 整改（幂等占位 + 下游去重）                                                                                                                                                                                                                                                                                                                  | 本轮核实                                            |
| 017（M-0033）      | 导出资源上限仅单请求维度                   | 是问题：导出无聚合配额、可占满共享线程池属实（已认证成员的可用性风险，低危），纳入 PR8 整改（在途配额）                                                                                                                                                                                                                                                                                                                  | 本轮核实                                            |

## 12. 整改执行结果（2026-12-23）

> 第 6 节 PR1/PR4/PR6/PR8 为方案分组代号；实际执行按用户要求改为
> **issue 严格 1:1**（6 个 GitCode issue → 6 个独立 PR），修复方向与
> 第 5 节定稿方案逐条核对无偏离，仅拆分粒度更细。各 PR 基于整改基线
> master@b1d64c59 独立分支、互不依赖、可独立合入，均为三轮独立检视
> 收敛后提交，打 ai-assisted 标签并核验 issue 关联。

| 实际 PR | issue | 对应编号 | 主题 | 状态 |
|---|---|---|---|---|
| !751 | 592 | 002 | 三方法归属校验（webhookStopPipeline/stopPipeline/getPipelineWebHook，复用 validatePipelineRunOwnership 模式） | open，等合入 |
| !752 | 593 | 006 | PR 触发执行期互斥（PipelineStartEventHandler，Redis SETNX） | open，等合入 |
| !753 | 594 | 013 | /run 手动触发幂等（doRunPipeline，cicd:idem:pipeline-run SETNX） | open，等合入 |
| !754 | 595 | 016 | 失败终态消息消费幂等（三 sink 消费侧 SETNX，TTL 7 天） | open，等合入 |
| !755 | 596 | 017 | 导出在途配额（ExportInflightGuard，per-user=5 + 30min TTL + 降级放行，5 处导出入口接入） | open，等合入 |
| !756 | 597 | 008 | RequestBodyFilter 覆盖扩 /* + 删 fail-open 重放 + 阈值 @RefreshScope 热更 | open，等合入 |

非问题回写与本报告归档：openlibing-docs PR !1622（安全整改收尾，含
security-non-issue-catalog.md 三类模式级判定回写）。

每个整改 PR 均通过门禁四件套：全量单测通过（!755 为 2518 用例、
!756 为 2484 用例，其余为基线全量）、spotless 格式化、增量行覆盖率
≥80%（!755 与 !756 实测 100%）、pre-commit（含 SpotBugs/PMD/
CheckStyle/Gitleaks）全过；检视采用三轮独立子代理评审，收敛判据为
末轮零新增阻断/重要问题。

残余闭环项（不随 PR，见第 7 节）：APIG 控制台确认 004 两路由认证
开关；007 可选加固（内部 CA truststore）随运维排期。
