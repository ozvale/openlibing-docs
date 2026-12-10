# 非冗余异常处置待办（Issue #573 扩展分析 · 讨论稿）

> 生成日期：2026-12-09 ｜ 依据：[exception-health-baseline.md](exception-health-baseline.md)（30 天 APM 基线，2026-12-08）
> 用途：逐条讨论处置决定。每条含代码事实、建议修复、待定问题；**「决定」列由讨论回填**。每轮讨论结论修正后提交一次 commit（区分各轮修正），随 docs PR 合入。
> 效果跟踪：各条修复的效果记录（基线次数 / 修改方案 / 清理日期 / 改后复测）见同目录 [exception-remediation-effect.xlsx](exception-remediation-effect.xlsx)。
> PR 编号说明：本文历史批次记录中的 PR #725 指重建前的旧业务 PR（已关闭并重建为 #727）；当前交付业务 PR 为 #727，docs 侧为 #1547。

状态流转：`待讨论 → 已决策 → 处置中 → 关闭`

## 总览

| ID  | 项                                          | 30 天次数 | 分类                  | 仓/责任方                            | 状态   |
| --- | ------------------------------------------- | --------- | --------------------- | ------------------------------------ | ------ |
| A1  | SecurityUtil.encrypt 空输入噪音             | 292,964   | 代码已确认可修        | cicd 仓内（根因在 common，跨仓不修） | 处置中 |
| A2  | prepareCommentTableEndInfo NPE              | 3,388     | 代码已确认可修        | cicd 仓内                            | 处置中 |
| A3  | noteId is null 日志移位降级                 | 36,868    | 代码已确认可修        | cicd 仓内                            | 处置中 |
| A4  | 小缺陷三处直修（CCE/NFE/分页）              | 28 + 12   | 代码已确认可修        | cicd 仓内                            | 处置中 |
| B1  | 残留 webhook 投递                           | 231,936   | 平台侧操作            | GitCode 平台（需确认）               | 待讨论 |
| B2  | kunpeng-ci-bot 403                          | 110,318   | 凭证/运维             | 运维                                 | 待讨论 |
| B3  | 流水线 219...514c webhook 校验失败          | 114,052   | 配置/数据             | 需确认归属                           | 处置中 |
| B4  | 同坐标 autoTrigger 分歧                     | 16,111    | 数据清理              | 黄蓝协同（cuishiying）               | 待讨论 |
| B5  | 镜像仓不存在                                | 13,124    | 代码修复（反向清理）  | cicd 仓内                            | 处置中 |
| B6  | repoUrl 未入库                              | 6,199     | 日志降级已修+数据挂账 | cicd 仓内+运维                       | 处置中 |
| C1  | Note Hook 解析失败三连（同源）              | 65,962    | 代码已修复            | cicd 仓内                            | 处置中 |
| C2  | HwCloudClient 空响应体（已定案，转 A 修复） | 2,079     | 已定案修复 5078e03f   | cicd / 华为云边界                    | 处置中 |
| C3  | verifyRepoPipelineWebhook 外部调用频率      | —         | 已定案关闭            | cicd 仓内                            | 已关闭 |
| C4  | JsonUtils/HcClient 双打                     | 4,613 ×2  | 已定案修复 25b87f49   | cicd 仓内（华为工单可选）            | 处置中 |
| C5  | 日志分级口径（error→warn 影响 AOM 计数）    | —         | 移出本 issue          | 团队（规范对齐）                     | 已移出 |
| C6  | PR 运行 token 为空 → PR 状态静默跳过        | —         | 已定案修复 7a2b66a7   | cicd 仓内                            | 处置中 |
| C7  | PrLabel NPUIR-DT 标签删除失败               | 1,140     | 已定案修复 25b87f49   | cicd 仓内                            | 处置中 |

## A. 代码层面已确认，可直接修复

### A1 SecurityUtil.encrypt 空输入噪音（292,964 次，31.9%）

- 代码事实（2026-12-09 修正归因）：`SecurityUtil.encrypt`（openlibing-common `SecurityUtil.java:76-84`）捕获 CryptoException 后打无上下文 error 并吞掉返回 null；`AESUtil.encrypt`（`AESUtil.java:119-121`）对 null 输入必抛；同文件 `decrypt` 对空输入是 warn+skip——语义不对称。**高频调用方为 `PipelineServiceImpl.sendMQMessageByStatus`（6146 行，流水线状态更新消息，无守卫）**；cicd 另两处调用均有守卫（6081 行 isNotBlank 包裹；sendPrOpEvent 上游 5931 行 checkPrParam）。消费端 PrOpEventConsumer:74 对空 token isNotBlank 跳过解密——null 为设计内输入。
- 建议修复：(a) common 的 encrypt 补 blank 预检（对齐 decrypt，治本全局）；(b) 6146 行补 isNotBlank 守卫（对齐同文件 6081 行写法，逐字节等价、零行为变化）。
- 待定问题：(a)+(b) 是否都做（原「框架仓修改流程/owner」随「跨仓不修」决策关闭，见下方决定）。
- 决定：**只做 (b)**（2026-12-09）——cicd 仓内 `sendMQMessageByStatus:6146` 补 isNotBlank 守卫；跨仓 common 修改不做，专注本仓。附带结论：消费端对空 token 的跳过为设计内行为，不改变；(a)+(b) 对「PR 运行 token 为空 → PR 状态静默跳过」均无影响，转 C6 跟踪。

### A2 prepareCommentTableEndInfo NPE（3,388 次）

- 代码事实（2026-12-09 beta 库实证后修正定性）：`prepareCommentTableEndInfo`（现 6958/6970 行）对 `configJson.getPipelineRepoWebhooks()` / `getEventTriggers()` 返回 null 直接 `.stream()`。**纯代码缺陷**：beta 库 32 条流水线中 16 条 config_json 缺这两键（两键恒同时缺、无空数组形态），全部是未在本系统配置过 PR 能力的同步流水线（Nightly-CI / Version 类，`sources` 键全有、本地配置段整块缺）——**「未配置」是合法数据形态，非脏数据**。触发链路：华为云状态上报入口（recordPipelineInfo → reflashCommentPipelineInfo）的守卫只查 prId 与 configJson 非空、不查 webhook 段，未配置流水线经此入口直抵 NPE；webhook 入口有 checkParam 拦截（即 top2/B1 的 IAE 表现）。
- 建议修复：局部空值防护——null 视为「未配置」，走既有「无匹配 webhook」空表尾路径。
- 待定问题：无。
- 决定：**局部空值防护，不留新日志**（2026-12-09）——未配置是正常形态，补日志反而是新噪音；消息内容零变化。原拟挂的 D1「configJson 写入源头排查」撤销：DB 已确认无 bug 写入、无数据治理需求。附带记录：source_pipeline_id 存在跨项目重复（beta 2 组），`selectList().getFirst()` 取行不确定，防护后无害化。

### A3 noteId is null 日志降级（36,868 次）

- 代码事实（2026-12-09 讨论定案）：`reflashCommentPipelineInfo` 的该日志（现 6403 行）放在 `sameTableMode` 判定**之前**、无条件打——但 else 分支（新增评论+删旧评论）是设计内正常路径，对新增评论模式流水线 sameTableNoteId 为 null 无关紧要；固定评论模式缺锚点时 else 分支也能正确降级。relation 锚点唯一写入点是 `PipelineStartEventHandler:226-232`（PR 打开链路）。
- 数据事实：36,868 次全部来自一对 (pipelineId, prId)——Ascend/AscendNPU-IR 仓的 `pipeline_npuir-smoke`（projectId 300057，24h 80+ 次运行、约每 18 分钟一次）prId 5951；锚点缺失与同流水线 172 次 `run pipeline error` 启动链路失败相互印证。同流水线一族另有 PrLabel 删除失败 1,140 次（见 C7）与 addComment 失败 4 次。
- 建议修复：日志移入 `sameTableMode` 分支（仅固定评论模式缺锚点时告警），error→warn 保留 pipelineId/prId 字段；新增评论模式零日志；行为不动。
- 待定问题：无。
- 决定：**日志移位 + 降级**（2026-12-09）——36,868 次为纯日志噪音（功能在 else 分支正常兜住、用户无感），锚点缺失根因随 C1 修复痊愈。

### A4 小缺陷直修（28 + 12 次 + 1 处静默数据错误）

- 代码事实（2026-12-09 定位闭环，用户补充生产堆栈）：
  - **A4a bisect ClassCast（28 次，全部为同一任务 d925b858 的重复失败）**：堆栈实锤 `insertBisectProgress:1042` 增强 for 的 checkcast。机制三层叠加——`getPullRequestList:1093-1095` 不看 HTTP 状态码直接 `parseArray`；fastjson2 对数组内的字符串元素（错误响应形态）宽容解析、不抛直接塞入 List；泛型擦除骗过编译器，遍历时才炸。既有 catch（1096）只接 JSONException，从未生效。
  - **A4b-1 forks NFE（12 次）**：`PrServiceImpl:1411` `Integer.parseInt(response.header("total_page"))` 无守卫，200 响应缺头即 NFE → catch 吞掉返回空列表（连第一页数据都丢，且带 60 分钟 Redis 缓存）。
  - **A4b-2 分页复制粘贴 bug（静默，监控不可见）**：`PrServiceImpl:1427` 分页循环解析的是第一页的 `response.body()` 而非当前页 `httpResponse.body()`——fork 多的仓（>100）第 2+ 页 owner 全部丢失、第一页重复添加；fork ≤100 的仓碰巧正确。
- 建议修复：A4a 解析后全元素 instanceof 校验，不合法走 985 行既有失败分支（DataResult.build + SafeHttpLogUtil 脱敏响应体）；A4b-1 total_page 判空守卫、缺省按 1 页；A4b-2 `response` → `httpResponse`。
- 分类说明：三处均为**行为修复**（非纯日志）——A4a 崩溃→受控失败（任务结局 FAILED 不变，失败质量改善：可读消息、零部分写入、XXL 重刷收敛）；A4b-1 异常吞掉→守卫默认（缺头时从空列表变拿到第一页）；A4b-2 静默数据错误→正确数据。成功路径零变化（校验对合法数据恒过，无误杀空间——PR 数据必为对象，字符串元素必为错误响应）。
- 待定问题：无。
- 决定：**三处直修，合并一个 commit 进 cicd 仓**（2026-12-09），各配用例锁行为：A4a 造含字符串元素的 body 断言走失败分支；A4b-1 缺头断言默认 1 页；A4b-2 两页数据断言第二页 owner 被解析。PR 描述明写行为变化点（尤其 A4b-2）。可与 A2/A3 组合同批。

## B. 代码行为正确，修复动作在平台/数据/凭证侧

### B1 残留 webhook 投递（231,936 次，25.2%）

- 事实（2026-12-09 生产库核实）：GitCode 侧残留 webhook 持续向流水线 `6a4233a970fd485bb5de48b7b7652017` 投 Merge Request Hook；**生产 pipeline_info 无该流水线记录（SQL 实证）**，`checkParam` 拒绝行为正确。**pipeline_run_info 历史运行 6 条全部在 gitcode.com/Ascend/pytorch（project 4，PR 37403/39392），最后一次运行 2026-06-26 16:00**——流水线 6 月底后行被物理删除（非白名单关闭：白名单关闭=deleted 置 1 不删行，且已核实无逻辑删除配置——Nacos 三数据集 + 实体注解均无），**webhook 目标仓定位为 Ascend/pytorch**。rank 按消息（含 pipelineId）分组——231,936 为**单一流水线序列**，A 入口的报错 ≈ 单一残留 webhook 的独角戏。例行拒绝的 error+全栈日志级别归 C5。
- 建议动作：由 Ascend/pytorch 仓管理员删除回调 URL 含 `6a4233a970fd485bb5de48b7b7652017` 的 webhook（个人 PAT 查询 hooks 返回 403，非仓管理员）；或持有该仓 repo token 走系统删除路径。
- 待定问题：谁有权限删、删除前是否需通知挂载方。
- 决定：

### B2 kunpeng-ci-bot 403（110,318 次，12.0%）

- 事实（2026-12-09 定位闭环）：XXL 任务 `acceptProjectInvitationHandler`（自动接受 gitcode 项目邀请，约每 23 秒执行）按 projectId 查 `project_common_account_info` 项目公共账号，用其 token 调 `GET /user/invite`（`XxlJobHandler.java:738-768/904-916`）持续 403。**bot = kunpeng-ci-bot（300073 的项目公共账号，生产配置）**；GitCode 上该账号**存在**（id 6a4648ca...）——403 为 **token 失效/权限范围问题**（非账号删除）。beta 库 300073 的 gitcode 公共账号为空（环境差异）；项目名称需生产 hw_project_info 核实（beta 无行）。对应 24h 出站 `/api/v5/user/invite` 1,098 次错误。
- 建议动作：更新生产 `project_common_account_info` 中 300073 的 gitcode_token（运维）；或确认该邀请自动接受任务的必要性并评估降频（拉取邀请列表无需 20 秒级频率）。
- 待定问题：该同步任务的业务用途、bot 归属。
- 决定：

### B3 流水线 219...514c webhook 校验失败（114,052 次，12.4%）

- 事实（2026-12-09 定位闭环）：流水线详情被高频拉取（约每 22 秒）触发 webhook 校验 → 目标仓不可访问抛 ISE。**生产 pipeline_info 有行：name=dialing-test、project 3、deleted=0（活着；beta 库为 deleted=1，两环境状态不同）**。其 config_json 的 sources git_url = **gitcode.com/openlibing/openlibing-cicd-test.git，该组织仓已从 GitCode 消失**（API 404；站内搜索仅存 liudongfang/、sky140/ 的个人副本，更新停在 2026-01/2026-07）——`getRepoWebhookList` 收到 404 抛「代码仓不存在」ISE，即本序列与 24h 出站 cicd-test/hooks 938 次错误的来源。
- 决定：**已处置**（2026-12-09）——用户确认 dialing-test 为本团队测试流水线并已修改源目标仓配置；预期 `verify repo webhook failed` 序列与出站 cicd-test/hooks 错误双双归零（待复测）。
- 待定问题：流水线归属、详情被谁高频拉取（监控轮询？）。
- 决定：

### B4 同坐标 autoTrigger 分歧（16,111 次，黄蓝协同 cuishiying）

- 事实：`https://gitcode.com/Ascend/RAGSDK.git` 同坐标解析出 2 行且 autoTrigger 分歧，#541 拒绝逻辑按设计触发；另有 cross-region 端点异常 2 项疑似同根因（22 + 10 次）。
- 建议动作：DB 判断哪行正确后清理/合并。
- 待定问题：两行各自录入来源。
- 决定：

### B5 镜像仓不存在（13,124 次）

- 事实（2026-12-09 定位闭环 + 生产表画像）：XXL 任务 `syncImageTagsHandler`（cron `0 30 5,14 * * ?`，**每日 2 趟**）全量遍历 image 表（**生产 1,214 行**：1,198 同步来源 + 16 手工管理）逐条调 `getImageTags` 拉 SWR 版本列表——**死记录 ≈ 437 次/天 ÷ 2 趟/天 ≈ 219 条**（SWR 侧已删的镜像仓，占 18%），每趟固定炸 219 次。日志不带 org/image（710 行只打 e.getMessage()）、SWR 报错不走 HTTP 状态维度（出站 101 条 tags 调用全 0），故消息无法定位。冻结时间不可区分死活（SWR 无新上传的休眠仓同样冻结；559 条冻结在 03-10/03-12 ≈ 死 219 + 休眠 340）。**与 B1/B3 同构：平台侧删除、系统侧引用未清理。**
- 根因（用户核实）：`syncImageReposHandler`（cron `0 0 5,14 * * ?`）只做 SWR 列表 → **insertOrUpdate 单向同步，无反向清理**——SWR 消失的仓本地记录成为孤儿。
- 建议动作：① 补反向清理（`syncImageReposHandler` 加 diff 分支：SWR 缺失的同步来源记录 → `manage_status` 标记归档，**不动 16 条手工记录**——可能为「本地建未推 SWR」合法态；先 dry-run 出清单人工确认）；② 一次性清掉 ~219 条死记录（B5 序列即刻归零）；③ 可选小修：710 行日志补 org/image 上下文。与 B1「删流水线反注册 webhook」合并为「平台删除联动清理」立项（三次同构问题的治本）。
- 决定（2026-12-09，commit `1c909d3a`，PR #725）：**标记归档（软删）而非物理删除**。理由：① 判定依据是「本轮 SWR 列表不含」的推断而非删除事件，标记可逆（改回 manage_status 即恢复）；② image 行被 image_detail（image_id 关联）与操作日志引用，物理删行孤儿化下游；③ manage_status 是既有状态字段（NORMAL/PATH_CONFLICT/JOB_MISSING 在用），顺既有语义；④ 与 B1/B3 同口径——平台侧删除、系统侧留痕挂账。实施内容：
  - `syncImageReposHandler` 末尾对 SWR 缺失的同步来源行归档（`manage_status=DELETED`）；手工行（last_update_user 非定时任务同步）与本轮拉取失败的项目豁免；jobParam=`dry-run` 只打清单不落库
  - `syncImageTagsHandler` 跳过归档行（报错源头消除）
  - 镜像列表过滤归档行（`manage_status IS NULL OR <> 'DELETED'`，兼容生产 1,212/1,214 行 NULL 存量——`<>` 对 NULL 不成立会被误排除）
  - SWR 重建同名镜像时归档行随 upsert 恢复 NORMAL（防永久隐藏）
  - `ImageManageStatusEnums` 补 DELETED 枚举值；710 行日志补 org/image 上下文
  - 测试：XxlJobHandlerTest 39/39、ImageServiceImplTest 50/50（含归档/dry-run/跳过/复活/列表过滤 5 个新用例）
  - 首跑建议：部署后先以 `dry-run` 参数手动触发一轮核对清单，再放开正常调度
  - 挂账（后续项，不属本 issue）：① 手工行若 SWR 侧已删，页面仍展示且点开报错——建议前端区分展示「该镜像在 SWR 侧已不存在」（16/1,214 行，量级小）；② 与 B1 合并「平台删除联动清理」立项待用户拍板

### B6 repoUrl 未入库（6,199 次）

- 事实：AuthInterceptor 查 repo info 失败（`https://gitcode.com/AvadaKedavr...`），拒绝或放行语义待确认。
- 证据与定性（2026-12-10 定案）：被拦仓唯一：`gitcode.com/AvadaKedavrua/pytest-infra.git`（projectId=300037）；引用它的流水线 23 条全部在 300037（MindStudio 系，`PR-pipeline_msmodeling`、`Nightly-CI-Component-*` 等，真实活跃）；repo_info 中 `AvadaKedavr%` **零行**（两条 SQL 均空）→ 从未走平台导入登记。场景：MindStudio 测试团队在华为云侧直接配置流水线绑定该仓，未走平台导入，之后每天约 206 次匿名访问（外链/爬虫）被 fail-closed 拒绝。
- 行为定性：**匿名 fail-closed 正确不改**（未登记即未知可见性，拒绝是最稳妥姿态，用户认同）；登录分支对该仓 fail-open（`checkGitUrlPublicFromHwCloud` 对查不到的仓 continue，视作 public 放行任意登录用户的查看类请求）——作为已知设计记录，内部用户+仅查看类，泄露面可接受，不改。
- 决定（2026-12-10）：
  1. 日志已修（commit `58c80e8f`，PR #725 第十批）：error→warn + 文案修正（原文案 `repoName:` 打的实际是 gitUrl）；
  2. 数据侧挂运维/负责人：若这批流水线页面需要匿名可看，走平台导入登记 pytest-infra（repo_info 由 coderepo 侧同步写入，**勿 SQL 直插**）；若不需要，现状即正确。登记后若仓为 public，401 与 warn 一起消失；若 private，401 语义变为更准确的「需登录」。
- 备注：部分匿名访问同时贡献 C2 的空响应体报错（鉴权判可见性需拉流水线详情），C2 修复后两族一起归零。

## C. 需一步证据或讨论

### C1 Note Hook 解析失败三连（22,094 + 21,934 + 21,934 次，同源）

- 事实：三个 handler（Retry/Start/Stop）包的是同一个 `NoteEvent.prepareNoteEvent` 的 ISE（`NoteEvent.java:85`，带 cause）；66k/30 天 ≈ 2,200/天。堆栈已在现有 error 日志里。
- 建议动作：应用日志 grep `parseNoteEvent error` 拿 cause 链（哪个字段/哪类事件体结构不符）→ 定位后自动降级为 A 类直修；连带缓解 A3 症状。
- 待定问题：能否拿到生产/灰度日志导出。
- 决定：**已取证定案并修复**（2026-12-10，commit `88f86d79`，PR #725 第十一批）。根因经用户导出的 LTS 日志坐实为**两个失败源叠加**，与最初两个假说均不同：
  - **模式 A（JSONException，主要流量）**：`GitCodeNoteEvent` 中 `@JSONField(name="resolved_at")` 字段误声明为 `Integer`（且变量名是复制粘贴残留的 `project_id`，git 考古确认系功能奠基 commit 5e7a866a5 的笔误、全工程零引用、非刻意妥协）——报文实际为日期字符串，带该字段的报文（评审评论被解决后的更新事件，如 qinchenghan 在 boostkit/vllm MR #39 的 DiffNote update）**必炸**。fastjson2 的 JSONException 自带完整报文，故可从错误消息直接读出真实场景。
  - **模式 B（NPE，fast-throw 裸栈）**：`handleGitCodeFlow` 对无 `merge_request` 段的报文（issue/commit 评论）无守卫，取值链解引用 NPE；同点重复触发使 JIT fast-throw 生效，生产样本多为无帧裸 NPE（用户导出的日志证实）。
  - 量级换算：66k/30 天 ÷ 3 handler ≈ 733 失败事件/天；用户确认「所有主要功能正常」（PR 评论命令触发可用、issue 区低频且非目标场景），这些失败全部无功能后果、纯噪音。
  - 修复三件套：① DTO 字段改 `String resolvedAt`；② `handleGitCodeFlow` 顶部对 `mergeRequest == null` 早退（由各 handler 既有 noteType 过滤接住）；③ **PipelineStopEventHandler 补 noteType 过滤**（核实发现其原本无过滤、97-101 行直接解引用，只做 ①② 会在 Stop 侧换成新 NPE，被迫补齐）。Gitee 流 `getPull_request()` 同族隐患（当前零流量）记录未修。
  - 测试：NoteEventRoundTripTest +2（resolved_at 日期串解析、无 merge_request 早退）、PipelineStopEventHandlerTest +1（issue 评论事件被过滤跳过）——13/13 绿。
  - 效果预期：error 三连应直接归零（ParseException 与 NPE 两家族同断）；A3 症状（prepareCommentTableEndInfo 锚点）按待办记录随本修复痊愈，待部署后 APM 复测共同验证。

### C2 HwCloudClient MismatchedInput（2,079 次）

- 事实：华为云响应反序列化不匹配。
- 证据与定性（2026-12-10 定案）：LTS 样本显示实际异常为 `MismatchedInputException: No content to map due to end-of-input`——**空响应体**而非类型冲突。三个流量入口命中：用户详情页浏览（`getPipelineDetail`）、匿名鉴权缓存刷新（`AuthInterceptor` auth-cache-refresh-pool）、同步判可见性。日志中出现的 pipelineId 在 `pipeline_info` 表无行（生产 SQL 查空）→ 定性为**已删流水线的陈旧外链访问**：华为云对不存在资源返回空体，本地无守卫直接 readValue 空流炸 error。与 B1/B5 同构（平台删除、系统侧残留引用），且部分流量与 B6 匿名访问同源（一次访问同时贡献 B6 与 C2 两条 error）。
- 决定（2026-12-10，转 A 类修复，commit 5078e03f）：
  1. `HwCloudClient` 两个 HTTP 变体统一加空响应体守卫：空体按请求失败返回、日志降 warn 并携带 url 与状态码；
  2. 失败日志补充请求 url 与状态码上下文（此前 `"http request failed"` 无任何线索，本次定案即受限于日志缺上下文）；
  3. 行为不变：`checkGitUrlPublicFromHwCloud` 对拉取失败仍返回 false（匿名拒绝），仅消除 error 堆栈。
  - 测试：HwCloudClientTest 11/11（新增空体/空实体/正常体 5 用例，mock 传输层锁定守卫行为）。
- 验收：部署后 APM 该序列归零；陈旧外链残留（pipelineId 无行）收进「平台删除联动清理」立项依据（B1 删仓 webhook + B5 删镜像 + C2 删流水线外链三族同构）。

### C3 verifyRepoPipelineWebhook 外部调用频率（B3 伴生设计问题）

- 事实：流水线详情每次拉取都实时调 GitCode hooks API 校验（`PipelineServiceImpl.java:1507`），B3 场景即每 22 秒一次外部调用。
- 建议动作：校验结果缓存/降频/仅配置页触发——属行为变更。
- 待定问题：校验的实时性要求。
- 决定：**关闭，不改**（2026-12-10）——本项非异常序列（校验成功不产生错误日志）：其报错部分即 B3 本体、已随 B3 处置（用户修改 dialing-test 源仓配置，待复测归零）；剩余部分为出站调用量成本，无功能后果，不属本 issue 日志治理目标；缓存/降频属行为变更且校验实时性要求未论证。备注：若日后详情高频拉取成为常态，再评估校验缓存。

### C4 JsonUtils/HcClient 双打（4,613 ×2 次）

- 事实：同一解析失败两处日志，与 PR #725 清理的中间层双打同构；但 JsonUtils 源码不在本地工作区（框架仓）、HcClient 是华为 SDK 内部类。
- 证据与定性（2026-12-10 定案）：**双打机制**——`JsonUtils.toObjectIgnoreUnknown`（SDK 内 :297）catch 后打 `[Method toObject] Internal Error occurs:` 再抛 SdkException → `HcClient.extractResponse`（:535）catch 再打 `can not parse json result to response object`（带完整 cause 链 + 我们调用方 4 帧栈，信息更全）。4,613=4,613 是**同一次失败被两个 logger 各计一次**，非两个独立问题。两者均位于 huaweicloud-sdk-core（二进制依赖，不可改源码）。**根因在华为云服务端**：流水线 output 的 `OutputRespOutputResult["value"]` 返回数字而 SDK 模型声明 String——服务端违反自家 SDK 契约，我侧不可修。原「框架仓」归因纠正：JsonUtils 是华为 SDK 类而非框架仓类，无跨仓协调对象。
- 决定（2026-12-10，commit `25b87f49`，PR #725 第十四批）：**logback 按 logger 精确静默**——`<logger name="com.huaweicloud.sdk.core.utils.JsonUtils" level="OFF"/>`。保留 HcClient 单条（cause 链与调用方帧更全，零信息损失）；HcClient 与 HuaweiCloud-SDK-Access 等其余 SDK logger 不受影响。可选挂账：向华为云提工单反馈服务端违反 SDK 契约（非必须——解析失败已被上层兜住，仅日志噪音）。
- 验收：部署后 AOM 中 JsonUtils 序列归零、HcClient 序列保留（条数 ≈ 原双打之一的量）。

### C5 日志分级口径（横切）

- 事实：A3 等 error→warn 调整会改变 AOM 异常计数（基线对比时需说明）；NONE 类型占 54.8% 的根因之一就是大量 error 未带异常对象；B1 的 23 万次例行拒绝（error+全栈）即属此类。
- 建议动作：团队对齐 error 级别的使用标准（脏输入/数据条件 vs 真异常），可作为 79 处未传异常对象甄别的姊妹项。
- 待定问题：标准制定归属（规范/编码规范资产）。
- 决定：**移出本 issue，转团队规范后续项**（2026-12-10）——交付物是团队约定（error 使用标准）而非 cicd 仓代码，挂在本 issue 下无可验收物；涉及的具体实例本轮已个案处置完（79 处脱敏 error 第一批确认安全设计不动、A3/B6/C2 的降级随各自修复落地、B1 23 万次随 webhook 删除挂账归零）；复测口径问题由效果表机制兜住（方案列明写「日志降级」，回填时可区分根因消除与级别降级）。

### C6 PR 运行但 token 为空 → PR 状态静默跳过（A1 讨论中衍生，2026-12-09 新增）

- 事实：消费端对空 token 的 PR 写操作（标签/固定评论/commit status）按设计跳过（`checkPrParam` info 级日志 + `pushGitCodeCommitStatus` javadoc 明示仅 token 非空才调 GitCode API）。若存在「PR 触发但 token 为空」的运行，其 PR 状态更新会被静默跳过——A1 的 (a)/(b) 修复均不改变此行为。
- 建议动作：应用日志 grep `PR param is empty` / `not PR pipeline` 确认是否存在此类运行；存在则评估是补 token 解析（生产端 resolve）还是确认跳过可接受。
- 待定问题：日志获取渠道。
- 决定：**拆分修复闭环**（2026-12-10，commit `7a2b66a7`，PR #725 第十三批）。原 `checkPrParam` 对 5 字段任一为空统一打一条 info，两种形态混在一起且日志只带 pipelineRunId（不带 prId）——离线 grep 无法区分，原定「一步日志证据」走不通。拆分后代码自带探测能力：
  - `prId == null`（定时/手动触发的运行，A1 量级约 9,700 条/天）→ 保持 info（跳过是正常路径）
  - `prId != null` 但 token 等参数缺失（PR 运行缺参）→ 升级 warn 并携带 prId
  - 旁证：若空 token 消息含大量 PR 运行，PR 状态更新早应大面积缺失，与「所有主要功能正常」口径矛盾——预期 warn 无触发；PipelineServiceImplTest 261/261（新增 2 用例锁定两种形态的级别与消息）；纯日志变更，boolean 返回值与调用点行为不变。
  - 验收：部署后观察新 warn 序列——无触发即证伪本假说、C6 干净闭环；有触发即捕获真实案例（带 prId 线索），转实际修复。

### C7 PrLabel NPUIR-DT 标签删除失败（1,140 次，A3 讨论中归位，2026-12-09 新增）

- 事实：`PrLabelServiceImpl` `Delete label(NPUIR-DT-RUNNING;NPUIR-DT-SUCC;NPUIR-DT-FAIL) failed`——原定性「真实功能故障（PR 状态标签未删除，用户可见）」，NONE 类型未带异常对象，失败原因需一步证据。
- 证据与定性（2026-12-10 定案，三轮假说均被用户证据推翻后闭环）：
  - **假说一「分号复合标签配置」不成立**：AOM/Apm 会把日志消息里的**逗号统一归一化为分号**——代码格式串写逗号、真实 LTS 日志是逗号、APM 里才变分号。真实参数就是逗号串（`String.join(",")`）；framework 库 `log_operation` 表 54 条流水线配置修改记录（11-04~12-01）实证 prLabels 从来是正常数组，配置从未有问题。
  - **假说二「配置旧账已自愈」不成立**：验证所用 CSV 仅覆盖 24h（12-09 14:24 ~ 12-10 14:01），非一周窗口，不能得出自愈结论。
  - **假说三「1,140 次 = NPUIR PR 5961 专属」不成立**：AOM 的 exception_count 按 **logger 类名聚合**——1,140 = `PrLabelServiceImpl` 这个 logger 30 天内全部标签删除失败，非单一 PR 专属（5961 相关失败集中爆发在 PR 创建后 ~1 天内）。
  - **真实失败分布（24h LTS 实测 56 失败 / 475 成功）**：429×34（61%，限流瞬态自愈）、404×16（29%，全部为 MindCluster-AscendDeployer 已删仓）、403×6（11%，token 权限不足）。429 自愈铁证：12-08 16:57:02.183 NPUIR 5961 删除失败 + 同秒内层 `error_code: 429 TOO_MANY_REQUESTS` + 同秒另一条流水线对同一 PR 删除成功 + 19:02:33 同调用成功。
  - **两条调用路径**：webhook-push 路径（`PrUpdateEventHandler:119` 逗号 join 全量状态标签删除）与状态流转路径（`PipelineServiceImpl:7181-7195` 差集 diff，removeAll/retainAll）。「先删全部状态标签再加新的」是 webhook 路径设计行为（用户确认），非配置错误。
  - **修正定性**：61% 限流自愈 + 29% 已删仓 + 11% token 权限——非「用户可见功能故障」级别的大面积失败，原定性降格。
- 决定（2026-12-10，commit `25b87f49`，PR #725 第十四批）：**按 GitCode 响应状态分流**——`deletePrLabel` 返回值 Boolean → `PrLabelDeleteResult` 枚举（SUCCESS/ABSENT/RATE_LIMITED/FAILED），内层按响应定级、外层按真实结局打日志：
  - 200 ok → SUCCESS（info，原文不变）
  - 404 / body 含 `Labels not found` → ABSENT（warn，带脱敏响应体——可定位 MindCluster 残留仓）
  - 429 → RATE_LIMITED（warn——限流瞬态自愈，webhook 路径下一轮推送自然收敛）
  - 其余（403 等）→ FAILED（error，带 status + 脱敏 msg）
  - 外层 `PrLabelServiceImpl` 按「全部 SUCCESS」才打 success info，ABSENT/RATE_LIMITED warn、FAILED error——消除原先「内层失败、外层误报 success」的不精确
  - 测试：PipelineServiceImplTest + PrLabelServiceImplTest 281/281（新增 429/404/403/文案匹配/外层 ABSENT/RATE_LIMITED 共 7 用例）
- 验收：部署后 APM 按 logger 聚合的 error 序列应显著缩量（仅剩 403 族与未知真异常）；404 族与 B5/C2 的已删仓残留同构，收进「平台删除联动清理」立项依据。
- **方法论沉淀（本条排查产出，后续分析 APM 数据必读）**：① AOM exception_count 按 logger 类名聚合，单条消息里的 pipelineId/prId 只是样本而非全集归属；② AOM 消息内分隔符不可信（逗号被归一化为分号），分隔符推断必须回到 LTS 原始日志核对。

## 讨论记录

- 2026-12-10 **收口：本地预检视三轮收敛，原 PR 关闭重建**：发布前本地预检视（gitcode-pr-review 本地预检模式，多轮并发子代理，台账见 analysis/local-pre-review-ledger.md）：R1 13 条（2 阻塞/0 重要/11 建议）→ 修复 6（含 SWR 分页拉全量阻塞项、Gitee pull_request 守卫）+ 驳回 1（recordPipelineInfo 死代码为误报，e9bd08b5 终审 + 三调用方实证）+ 定性不修 6，commit `6a55fde5`；R2 1 条 → `e03b1083`（deletePrLabel 异常路径用例）；R3 末轮纯复检零新增，收敛成立。原业务 PR #725 / docs PR #1522 已关闭（关闭前解除与 issue #573 的平台关联），以 `clean-redundant-log-573` / `spec-openlibing-cicd-clean-redundant-log` 重建 PR 重新触发全量检视（业务 PR https://gitcode.com/openlibing/openlibing-cicd/merge_requests/727 / docs PR #1547）。最终全量单测 2201/2201。外部挂账（不随 PR 关闭）：B1 webhook 删除（需仓管理员）、B2 300073 token 更换（运维）、B6 pytest-infra 登记决定、C4 华为工单（可选）、「平台删除联动清理」立项待拍板、部署后 APM 复测（C7 error 序列仅剩 403 族、C4 JsonUtils 归零、C6 warn 无触发即证伪）。

- 2026-12-10 **C7 定案（三轮反转）+ C4 定案，第十四批落地**（commit `25b87f49`，PR #725）：C7 排查经三轮假说反转——①「分号复合标签配置」被 log_operation 54 条配置修改记录推翻（真实参数是逗号串，分号是 AOM 消息伪影）；②「旧账已自愈」被窗口口径推翻（验证 CSV 仅 24h 非一周）；③「1,140 次属 PR 5961 专属」被 AOM 聚合机制推翻（按 logger 聚合）。最终以 5961 专项 CSV + 全字段 24h CSV 交叉定案：429×34 限流自愈 / 404×16 已删仓（MindCluster-AscendDeployer）/ 403×6 token 权限。修复方案经用户逐轮打磨：error 一刀切 warn 会吞真异常 → 四状态枚举分流（429 warn、404 warn 带响应体、403 error、外层按真实结局消除误报 success）。404 分支 info→warn 采纳用户建议（响应体可定位残留仓）。C4 一并定案：双打 = 同失败两 logger 各计一次，JsonUtils 是华为 SDK 类（原「框架仓」归因纠正，无跨仓对象），根因为华为云服务端返回数字而 SDK 模型声明 String；logback 精确静默 JsonUtils、保留信息更全的 HcClient 单条。测试 281/281；另发现并偿还前三批 spotless javadoc 格式债（独立 style commit）。

- 2026-12-10 **C1 取证定案并修复**（commit `88f86d79`，PR #725 第十一批）：用户两轮 LTS 导出完成取证（先导出 Start handler error 日志证实 ISE 包装链与同毫秒三连、fast-throw 裸 NPE；再按提示检索到带 JSONException 原文的样本——fastjson2 JSONException 会嵌入报文全文，不受 fast-throw 影响，是本案破局关键）。根因纠偏：最初假说一（issue 评论）/假二（PR 瘦身报文）均不成立，真实根因为 resolved_at 字段 Integer 笔误（每个带该键的 DiffNote update 必炸）+ 无 merge_request 守卫缺失两源叠加；报文里 merge_request 完整存在与「PR 评论功能正常」的用户证词兼容。修复过程中发现 PipelineStopEventHandler 缺 noteType 过滤（Start/Retry 有、Stop 无），若只修前两处会在 Stop 侧 97-101 行产生新 NPE，遂补齐第三处。用户对「是否需要更多样本」的讨论结论：失败空间收敛为解析期类型不匹配（JSONException 家族，未来新形态自带完整报文可自证）与取值期空解引用（NPE 家族，守卫整链覆盖）两类，两家族各有修法，不依赖具体形态占比，更多样本仅用于验收口径。Gitee 流同族隐患（getPull_request 无守卫）因零流量未修，记录在案。

- 2026-12-09 **B5 已实施**（commit `1c909d3a`，PR #725 第九批）：软删标记方案落地。用户三连问定案设计边界：①「为什么不直接删」——判定是推断非事件、image 行有下游引用、manage_status 为既有状态字段、与 B1/B3 同口径留痕；②「数据不都来自 SWR 吗」——image 表是管理台账非缓存：1,198/1,214 行为同步来源，16 行手工登记（绑定构建任务，SWR 不知道其存在语义），故反向清理对手工行豁免；③「那边删了这边展示吗」——改动前列表无任何过滤照常展示且状态仍是 NORMAL（最差形态）；实施后归档行从列表隐藏、tags 同步跳过。讨论中发现并补掉三个缺口：列表过滤须 `IS NULL OR <> 'DELETED'`（生产 1,212/1,214 行 manage_status 为 NULL，纯 `<>` 会误排空值行）、SWR 重建同名镜像须随 upsert 恢复 NORMAL（防永久隐藏）、常量落位 `ImageManageStatusEnums.DELETED`。挂账两项：手工行页面区分展示「SWR 侧已不存在」（前端需求，16 行量级小）；与 B1 合并「平台删除联动清理」立项待拍板。首跑建议 dry-run 核对清单。平台删除按钮为物理删（image+image_detail 同删），不属本问题。

- 2026-12-09 **B5 量化定案**（用户提供 XXL cron + image 表导出）：`syncImageTagsHandler` 每日 2 趟（05:30/14:30）→ **死记录 ≈ 437/2 ≈ 219 条**（占 image 表 1,214 行的 18%）；`syncImageReposHandler` 只 upsert 无反向清理（用户核实记忆中的 job 即此，缺清理分支）。修复升级为：反向清理 job（dry-run 先行、只清同步来源、标记归档）+ 一次性清理 219 条；与 B1 反注册合并为「平台删除联动清理」议题。

- 2026-12-09 **B3 已处置 + B5 定位闭环**：B3——用户确认 dialing-test 为本团队测试流水线并已修改源目标仓（预期 verify ISE 与出站错误归零，待复测）。B5——XXL 任务 `syncImageTagsHandler` 全量遍历 image 表逐条拉 SWR tags，死记录（SWR 侧已删的镜像仓）每轮必炸「Repository does not exists」且日志不带 org/image 无法定位；出站指标 101 条 SWR tags 调用全 0（报错不走 HTTP 状态维度）。定位 SQL：`SELECT id, project_id, org_name, image_name, region, manage_status, last_update_user, last_update_time FROM image ORDER BY last_update_time;`（死记录特征：`syncImagesHandler` 从 SWR 仓库列表 upsert，死仓不再被 touch，`last_update_time` 停在删除前且 `last_update_user` 非「定时任务同步」）。**与 B1/B3 同构模式第三次出现：平台侧删除、系统侧引用未清理。**

- 2026-12-09 **B2/B3 定位闭环**（代码 + beta 库 + GitCode API 三源核实）：B2——XXL 任务 `acceptProjectInvitationHandler`（自动接受项目邀请）每 23 秒用 300073 公共账号 kunpeng-ci-bot 拉 `/user/invite`，账号在 GitCode 存活、403 为 token 失效（修 token 或评估任务必要性与频率）。B3——dialing-test（活着）配置指向 **openlibing/openlibing-cicd-test，该组织仓已从 GitCode 删除**（404，仅存个人副本）→ 每 22 秒详情轮询触发 webhook 校验即炸「代码仓不存在」ISE；修法 = 改配置或清 webhook 段。B1 保持挂账（目标仓 Ascend/pytorch 已钉死，删除需仓管理员）。

- 2026-12-09 **B1/B3 生产核实**（用户执行 SQL，扩展分析闭环）：B1——生产 pipeline_info 无 6a4233a9 行（机制确认：查无此人级，与白名单清理无关——白名单关闭=deleted 置 1 不删行且无逻辑删除配置）；pipeline_run_info 历史 6 条运行全在 **gitcode.com/Ascend/pytorch**（project 4），最后运行 2026-06-26——webhook 目标仓钉死为 Ascend/pytorch，个人 PAT 查 hooks 403，删除需仓管理员。B3——生产有行：**dialing-test、project 3、deleted=0（活着）**，beta 与 prod 删除位不同。附带核实：白名单关闭的专属症状是 rank 里 1,661 次/30 天的「当前流水线未开启白名单」序列（事件进门后在启动环节被拒），非 B1 的 IAE。

- 2026-12-09 **A 类四项全部落地**：A1（da310fee）+ A2/A3/A4（ff6847ed，含 7 个新用例，三类 347/347 通过）；随附注释精简 commit 2bc22cf7（按用户检视意见：代码注释只留最小化意图说明，决策过程与 issue 引用不落注释）。PR #725 共 8 commit（描述已同步），待流水线全量复验。A4a 讨论中以探针实证修正机制归因：非数组 body 令 fastjson2 抛 ClassCastException（原 catch 只接 JSONException）、[null] 被宽容入列——修复同时覆盖两形态。
- 2026-12-09 **A4 已决策**：三处直修合并一个 commit——A4a bisect CCE（用户补充生产堆栈定位：fastjson2 宽容解析 + 泛型擦除，`insertBisectProgress:1042` checkcast 爆点；修法 = 解析后类型校验走既有失败分支）；A4b-1 forks total_page 判空守卫；A4b-2 分页 body 变量纠正（静默数据错误，fork >100 的仓漏第 2+ 页 owner）。三处均为行为修复但只作用于本来就在错的路径（成功路径零变化、无误杀空间），与 A3（纯日志）明确区分；PR 描述需明写行为变化点。
- 2026-12-09 **A3 已决策**：日志移位（移入 `sameTableMode` 分支，仅固定评论模式缺锚点时告警）+ 降级 warn，行为不动。数据事实：36,868 次全部来自 Ascend/AscendNPU-IR 的 `pipeline_npuir-smoke`（projectId 300057，24h 80+ 次运行）prId 5951——纯日志噪音，用户无感（else 分支正常兜住）；锚点缺失根因随 C1。同流水线一族的真实功能故障单独立项：新增 C7（NPUIR-DT 标签删除失败 1,140 次，prId 5961）。
- 2026-12-09 **A1 已决策**：只做 (b)（cicd 仓内 `sendMQMessageByStatus:6146` 补 isNotBlank 守卫）；跨仓 common 修改不做，专注本仓。讨论中修正高频调用点归因（原记 PipelineEventProducer:248，实为 sendMQMessageByStatus:6146，另两处调用均有守卫），已同步基线报告与 Issue #573 评论。衍生观察转 C6（PR 运行 token 为空 → PR 状态静默跳过）。
- 2026-12-09 **A2 已决策**：局部空值防护、不留新日志（null=未配置走空表尾路径，消息内容零变化）。beta 库实证（只读账号）修正定性：config_json 缺键为「未配置」合法形态（16/32，两键恒同缺，Nightly-CI/Version 类未配置 PR 能力的同步流水线），**纯代码缺陷、非脏数据**，原拟挂的 D1 撤销。触发链路为华为云状态上报入口无未配置检查（webhook 入口有 checkParam 拦截）。B1 补事实：231,936 为单一流水线序列（beta 无该流水线记录），A 入口代码行为正确、根因在平台残留，例行拒绝日志级别归 C5。附带记录：source_pipeline_id 跨项目重复（beta 2 组）风险在案。
