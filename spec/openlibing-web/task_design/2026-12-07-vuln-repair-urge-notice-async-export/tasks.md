# Tasks: 漏洞修补作业 — 催办与邮件通知恢复、详情口径调整

> 代码改动已在分支 `cve_vuln` 工作区完成（本地未提交）；勾选项为已实现，未勾选项为待验证或待契约确认。

## 1. 催办漏洞处理（已对齐 `2026-12-08-repair-job-urge-api.md`）

- [x] `api.ts`：契约对齐——`RepairWorkflowStage` 增 `reminded` / `lastRemindedAt` / `nextRemindAvailableAt`；`TransferCandidate` 增明文 `email` / `emailBound` / `isCurrentOwner` / `emailSource`；新增 `UrgeChannel` / `UrgeRecipient` / `RepairRemindBody` / `RepairRemindResult`；`remindRepairJob` 改 `channels` + `recipients` 入参、返回 `RepairRemindResult`；`RepairMailDelivery` 增 `recipientUserId` / `emailSource`；`RepairHistoryEntry` 增 `actorName` 与 `RepairRemindHistoryAfter`
- [x] `detail/config.ts`：`StageCard` 新增 `remindable` / `reminded`，`mapWorkflowToStageCards` 映射接口 4.1 `reminderAvailable` / `reminded`
- [x] `StageTimeline.vue`：改按 `stage.remindable` / `stage.reminded` 渲染「去催办」入口与「已催办」标记（移除 `canUrge` 与会话内判定）；`ProcessStage.vue`：移除 `urgedStages` prop，保留 `urge` 透传
- [x] `detail/index.vue`：移除本地 `urgedStages`，催办成功后 `onUrgeSent` 改为 `loadWorkflow()` 重载同步冷却态；同步 UrgeDialog 相关注释
- [x] `UrgeDialog.vue`：值为 `userId`、明文邮箱标签、下拉仅列可指派候选、默认选中当前负责人；提交 `channels` / `recipients`（含临时邮箱）；按响应计数提示
- [x] `HistoryDialog.vue`：解析 `afterJson.action === 'REMIND'` 渲染催办动态文案，其余记录沿用「更新了作业数据」
- [x] 权限与错误码对齐（契约 §2.1 / §2.3）：入口纯服务端 `reminderAvailable` 驱动；发送附 `enabledAuth:false`，403/409/400 错误码分支（关闭弹窗 + 刷新流程概览）；催办说明必填校验 + `NO_AVAILABLE_RECIPIENT_EMAIL` 前置拦截
- [ ] 自测：`reminderAvailable=true` 展示入口；发送成功后走服务端 `reminded` 展示「已催办」、冷却期内不再展示入口；发送失败弹窗保持打开

## 2. 视图邮件通知（已接入服务端接口）

- [x] `api.ts`：新增视图通知 7 个接口函数（`getViewMailNotification` / `saveViewMailNotification` / `cancelViewMailNotification` / `getViewMailPlatformEmail` / `syncViewMailPlatformEmail` / `sendViewMailCode` / `verifyViewMailCode`）与契约类型；`RepairSavedView` 增 `mailNotification` 字段
- [x] `config.ts`：`ViewNotice` 对齐契约并新增 `recipientEmail`；新增 `mapMailSummaryToNotice`（摘要→UI）、`mapMailConfigToNotice`（详情→UI）、`NOTICE_LABEL`、`DEFAULT_NOTIFY_DAYS` / `DEFAULT_NOTIFY_TIME`；移除 `GITCODE_EMAIL` 占位
- [x] `EmailNoticeDialog.vue`：接入接口 3.2 回显 / 3.3 保存 / 3.4 取消 / 3.5 平台邮箱 / 3.6 同步 / 3.7 发码 / 3.8 校验；验证码流程（`codeLength` / `cooldownSeconds` / `verifiedEmails` 免重验 / 平台邮箱未绑定降级）；`quota` 保存前预检
- [x] `operations/index.vue`：挂载 `EmailNoticeDialog`；`mapSavedView` 读 `mailNotification` → `mapMailSummaryToNotice` 回显徽标；保存/取消成功后重载视图列表；侧栏菜单「取消邮件通知」调接口 3.4
- [x] `ViewSidebar.vue`：去掉本地 `notices` prop，直接读 `view.notice`；`canManageNotice`（仅本人个人视图）控制菜单项显隐；tooltip 用 `recipientEmail`
- [ ] 自测：仅本人个人视图有入口；未绑定平台邮箱降级；验证码流程（错误 / 过期 / 冷却 / 免重验）；配额上限提示；两处取消入口的二次确认与徽标清除
- [x] 深链：邮件「查看视图」链接（`?projectId={projectId}&viewId={viewId}`）逐层定位——`cveHome` 强制新版、`vulnerabilityOverview` 切「漏洞修补」页签、`vulnRepair` 切「漏洞修补作业」子页签、`operations` 按 `viewId` 选中视图（含一次性消费与无效视图回退）
- [ ] 自测：合法 `viewId` 落到作业列表且高亮对应视图；无效 / 非本人视图回退默认视图并提示

## 3. 导出（异步化已回退）

- [x] `api.ts`：曾改 `exportRepairJobs` 为 `Promise<ApiRes<string>>`（异步任务），2026-12-14 回退为 `Promise<Blob>`（`responseType: 'blob'`，CSV 文件流）
- [x] `operations/index.vue`：曾改用 `useExportTaskSubmit`（任务注册导出中心），2026-12-14 回退为本地 blob 下载逻辑（与首期实现一致）
- [ ] 自测：点击「导出」按当前筛选同步下载 `repair-jobs.csv`（成功有提示）；导出内容与筛选一致

## 4. 详情页口径

- [x] `detail/index.vue`：`displayStatus` 改取 `issue_customize_state`；新增 `statusTagStyle` 未收录文案灰色兜底；移除 `TASK_STATE_TEXT` 引用
- [x] `detail/index.vue`：`isOpeneuler` 改为按当前项目名判定
- [ ] 自测：状态标签原文展示与兜底样式；`openEuler` 与非 `openEuler` 项目下 SA 入口显隐
- [ ] 确认 `issue_customize_state` 为空时的标签展示（当前为空标签）

## 5. 验证与交付

- [ ] ESLint：改动文件无新增 error
- [ ] 类型检查：无本次改动引入的错误（已知基线错误：`packages/stores` 的 `tabbar.ts` / `user.ts`、缺失 `.d.ts` 的 `Empty.vue` / `myTable.vue` 等，均与本次改动无关）
- [ ] 提交前剔除与本次无关的改动：`sca/personalScandTaskInfor/analysisTable.vue`、`vite.config.mts`、`api3.md` 及 `*.copy.*` 文件
- [ ] 提交 commit（关联业务 Issue）

## 6. 接口变更对齐（2026-12-10，`repair-job-api-changelog.md`）

> 按后端接口变更文档（CVE 需求）对齐查询/详情/流程契约；代码已实现于本地（未提交）。

- [x] `api.ts`：`RepairJobQuery` 增 `personOwners` / `personOwnerOperator`（IN/NOT_IN/EMPTY）与 `affectedSoftware` / `affectedSoftwareOperator`、`affectedVersions` / `affectedVersionOperator`（IN/NOT_IN）；新增 `RepairListOperator` 类型
- [x] `api.ts`：`RepairJob` 增 `person` / `perception_source` / `cvss_v3_vector` / `summary`；`RepairJobOptions` 增 `personOwners` 候选；`RepairWorkflowStage` 增 `ownerDisplayName`；`RepairJobWorkflow` 增 `branches`（`RepairWorkflowBranch`：version + AFFECTED / AFFECTED_IN_PROGRESS / UNAFFECTED）
- [x] `api.ts`：新增 `GET {BASE}/options/affected`（`getRepairJobAffectedOptions`：projectId + field=software/version + keyword 分页搜索，pageSize 20）
- [x] `operations/config.ts`：`FilterFieldKey` / `FILTER_FIELDS` 上线「影响的软件包」「影响版本」（valueKind=`remote`，操作符 IN/NOT_IN）
- [x] `FilterValueSelect.vue`：新增远程搜索分页模式（`remote` + `loadPage` props；keyword 防抖 300ms 重置第 1 页、滚动到底加载下一页、requestId 丢弃过期响应、全选=当前已加载项）
- [x] `FilterPanel.vue`：software/version 接入远程候选（`loadSoftwarePage` / `loadVersionPage` props）；负责人标签映射支持 personOwners + 旧 owners 合并（`ownerLabels` prop）
- [x] `operations/index.vue`：`buildQuery` 负责人按值归属分流（personOwners 候选值 → personOwners，旧视图遗留 userId → owners，EMPTY → personOwnerOperator）；software/version 条件映射 affectedSoftware/affectedVersions + 操作符；`mapJobToRow` 负责人列改绑 `person`；`ownerLabelEntries` 合并映射；`parseFilterJson` / `serializeFilterJson` 支持新字段（负责人回显 personOwners 优先、缺失回退 owners）
- [x] `detail/index.vue`：页头负责人改读 `result.person`（缺失回退候选人解析）；BaseInfo 接入 `cvss_v3_vector` / `perception_source` / `summary`（概要保留换行）
- [x] `detail/config.ts`：`mapWorkflowToStageCards` 阶段负责人优先 `ownerDisplayName`；感知完成时间兜底 `issue_created_time`
- [x] `api.ts` + `detail/config.ts`：阶段状态枚举对齐 changelog「流程状态枚举」——`WorkflowStageStatus` 补 `REJECTED` / `TERMINATED` / `WAITING_FOR_RESUME`；`WorkflowCurrentStage` 补 `ANNOUNCEMENT`；`WORKFLOW_STATUS_TEXT` 补文案（REJECTED=拒绝 CVE、TERMINATED=已终止、WAITING_FOR_RESUME=等待解除挂起后开始；UNKNOWN 文档含义「暂无足够信息判断状态」，标签从短展示为「未知」）
- [x] 自检：ESLint 改动文件 0 问题；类型检查无本次改动引入错误（vulnRepair 相关报错均为存量基线）
- [ ] 自测：负责人筛选（含「为空」）、软件包/影响版本多选（含远程搜索翻页、跨页已选保留）、NOT_IN/EMPTY 语义、旧保存视图回显与重新保存
- [ ] 自测：列表负责人列与详情页头 person 展示；详情概要换行、向量串/感知来源空值显示 --
- [ ] 自测：导出携带新筛选条件与列表一致（导出复用 buildQuery）
