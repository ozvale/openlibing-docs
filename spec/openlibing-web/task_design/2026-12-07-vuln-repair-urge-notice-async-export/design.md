# Design: 漏洞修补作业 — 催办与邮件通知恢复、详情口径调整

## 方案概述

本次改动全部位于 `src/views/cve/vulnRepair/`，不新增路由、不新增后端接口：

| 能力         | 方案                                                                                      |
| ------------ | ----------------------------------------------------------------------------------------- |
| 催办         | 恢复 `UrgeDialog` 引用链：`StageTimeline` → `ProcessStage` → `detail/index.vue` 事件透传  |
| 邮件通知     | 恢复 `EmailNoticeDialog` 引用，并按 `email-notification-api-spec.md` 接入视图通知全部接口 |
| 导出         | 异步化已回退（2026-12-14）：恢复首期同步 blob 下载                                        |
| 详情状态标签 | 取值字段改为 `issue_customize_state`，样式增加未收录文案兜底                              |
| SA 公告入口  | 判定来源改为当前项目名                                                                    |

## 催办

### 事件链

```text
StageTimeline.vue            阶段卡：stage.remindable → 「去催办」emit('urge', stageName)
                                      stage.reminded  → 「已催办」标记
  └─ ProcessStage.vue        透传 urge 事件
       └─ detail/index.vue   onUrge：记录 urgeStage、打开弹窗
                            onUrgeSent：loadWorkflow() 重载流程概览，同步 reminded / 冷却态
            UrgeDialog.vue   发送成功 → emit('sent', stageName)
```

### 入口出现时机（接口 4.1）

`StageCard` 新增 `remindable` / `reminded` 两个字段，由流程概览（接口 4.1）REPAIR 阶段的
`reminderAvailable` / `reminded` 直接映射（`detail/config.ts` `mapWorkflowToStageCards`）：

- `reminded=true` → 展示置灰「已催办」标记
- `reminderAvailable=true` → 展示蓝色「去催办」入口
- 两者皆 `false` → 不渲染控件

`reminderAvailable` 由后端综合「REPAIR 进行中 + 有催办权限 + 有候选人 + 不在 24h 冷却期」判定，
前端不再按阶段名 / 状态自行推断，也不再维护会话内已催办状态。

### 状态与数据

| 状态          | 位置               | 说明                                               |
| ------------- | ------------------ | -------------------------------------------------- |
| `urgeVisible` | `detail/index.vue` | 弹窗可见性                                         |
| `urgeStage`   | `detail/index.vue` | 当前催办阶段名，传入弹窗头部标签与默认催办说明文案 |

- 已催办 / 冷却态由接口 4.1 驱动（无本地 `urgedStages`）：催办成功后 `onUrgeSent` 调用 `loadWorkflow()` 重载
- 催办对象候选：复用详情页已预取的 `candidates`（接口 4.2）；弹窗内仅展示 `assignable && userId` 候选，值取 `userId`
- 发送：`remindRepairJob({ projectId, jobId, requestId: crypto.randomUUID(), channels, recipients, message })`
  - `channels` 固定传 `['MAIL']`（通知方式仅保留「邮件通知」复选且必勾，站内信提醒选项已下线；后端 `STATION` 枚举保留但前端不再提交）
  - `recipients` 为 `{ userId, temporaryEmail? }`：未绑定成员勾选邮件时附临时邮箱（留空传 `null` 表示跳过其邮件，该成员不会收到任何通知）
- 响应 `mailQueuedCount` / `mailSkippedCount` 用于成功提示；失败时弹窗保持打开，错误由统一 HTTP 拦截器处理
- 历史操作动态（`HistoryDialog.vue`）：解析 `afterJson.action === 'REMIND'` 展示「{actorName} 对「{阶段名}」阶段发起催办，催办对象：{名单}」
- 权限与错误码对齐（契约 §2.1 / §2.3）：
  - 入口不依赖前端角色判断，完全由接口 4.1 `reminderAvailable` 驱动（普通成员 `reminded` / `reminderAvailable` 均为 false，不展示入口）
  - 发送接口调用附 `enabledAuth: false`：403 `URGE_PERMISSION_DENIED` 不触发全局权限页跳转，由弹窗按契约 Toast「仅漏洞管理员或管理员可发起催办」
  - 409 `REMINDER_COOLDOWN` / 400 `STAGE_NOT_REMINDABLE` / 403 `URGE_PERMISSION_DENIED`：关闭弹窗并 emit `refresh` → 父组件 `loadWorkflow()`，卡片按服务端状态置为「已催办」或入口消失
  - 400 `NO_AVAILABLE_RECIPIENT_EMAIL` 前置拦截提示；其余 400 系列由统一 HTTP 拦截器展示后端 message
  - 催办说明前端必填校验（去首尾空白后 1~1000，清空禁止提交）

## 邮件通知

### 接口接入现状（对齐 `email-notification-api-spec.md`）

前端已接入视图邮件通知全部接口（3.1 扩展 + 3.2~3.8 新增），契约类型定义在 `api.ts`：

| 序  | 接口                                                           | 前端调用（`api.ts` 函数号）         | 调用位置                                                                       |
| --- | -------------------------------------------------------------- | ----------------------------------- | ------------------------------------------------------------------------------ |
| 3.1 | `GET /perception/repair-jobs/views`（扩展 `mailNotification`） | `listRepairJobViews`（8，列表复用） | `operations/index.vue` `mapSavedView`                                          |
| 3.2 | `GET /views/{viewId}/mail-notification`                        | `getViewMailNotification`（27）     | `EmailNoticeDialog` `initDialog`                                               |
| 3.3 | `POST /views/{viewId}/mail-notification`（保存）               | `saveViewMailNotification`（28）    | `EmailNoticeDialog` `onSave`                                                   |
| 3.4 | `POST /views/{viewId}/mail-notification/cancel`（取消）        | `cancelViewMailNotification`（29）  | `EmailNoticeDialog` `onCancelNotice` / `operations/index.vue` `onNoticeCancel` |
| 3.5 | `GET /view-mail/platform-email`（平台绑定邮箱）                | `getViewMailPlatformEmail`（30）    | `EmailNoticeDialog` `initDialog`                                               |
| 3.6 | `POST /view-mail/platform-email/sync`（同步账号邮箱）          | `syncViewMailPlatformEmail`（31）   | `EmailNoticeDialog` `onSyncEmail`                                              |
| 3.7 | `POST /view-mail/code`（发验证码）                             | `sendViewMailCode`（32）            | `EmailNoticeDialog` `onSendCode`                                               |
| 3.8 | `POST /view-mail/verify`（核验验证码）                         | `verifyViewMailCode`（33）          | `EmailNoticeDialog` `onVerifyCode`                                             |

- 契约类型：`ViewMailNotificationSummary` / `ViewMailNotificationConfig` / `ViewMailNotificationDetail` / `ViewMailNotificationSaveBody` / `PlatformEmailInfo` / `ViewMailCodeResult` / `ViewMailVerifyResult`；`RepairSavedView` 增 `mailNotification` 字段
- 摘要随视图列表一次返回，不单独请求；配置详情、平台邮箱在弹窗打开时并行查询

### 状态与数据流

```text
operations/index.vue
  noticeView: VulnView | null               当前设置的视图（notice 随视图列表回显）
  noticeVisible: boolean                    弹窗可见性
  ├─ onOpenNotice(view)     → noticeView = view，打开 EmailNoticeDialog
  ├─ onNoticeCancel(view)   → ConfirmDialog 二次确认后调接口 3.4，成功后重载视图刷新徽标（侧栏菜单入口）
  └─ onNoticeChanged()      → 弹窗保存/取消成功后重载视图列表（刷新通知徽标）

ViewSidebar.vue
  view.notice → noticeOf(view)              直接读视图回显的通知摘要（不再使用本地 notices prop）
  emit('notice' | 'noticeCancel', view)

EmailNoticeDialog.vue
  打开 → initDialog：并行调 3.2（配置）+ 3.5（平台邮箱）回显
  保存 → onSave：校验后调 3.3，成功 emit('saved')
  取消通知 → onCancelNotice：二次确认后调 3.4，成功 emit('removed')

邮件通知映射（config.ts）
  mapMailSummaryToNotice(摘要)   接口 3.1 摘要 → UI ViewNotice（列表徽标）
  mapMailConfigToNotice(配置)    接口 3.2 详情 → UI ViewNotice（取消确认文案拼装）
  NOTICE_LABEL(timed→定时 / incremental→增量)  标签文案
```

### 侧栏展示规则

| 元素               | 规则                                                                                                               |
| ------------------ | ------------------------------------------------------------------------------------------------------------------ |
| 「邮件通知」菜单项 | 仅本人个人视图渲染（`canManageNotice`）；后缀「去设置」（未开启，灰 `#86909C`）/「已开启」（已开启，蓝 `#006BE6`） |
| 「取消邮件通知」   | 仅已开启时渲染，橙色 `#FFA034`，hover 浅橙底 `#FFFAF0`                                                             |
| 视图名标签         | 已开启（`view.notice.enabled`）时展示邮件图标 + 「定时/增量」，蓝字 `#006BE6`、底 `#F1F7FE`、圆角 4                |
| 标签 tooltip       | 深色底 `#2A2A2A`；定时「每隔{days}天于{time}发送至 {email}」，增量「数据变更时发送至 {email}」                     |

- 标签文案由 `NOTICE_LABEL`（`config.ts`）提供；tooltip 邮箱统一取接口 3.1 摘要 `recipientEmail`（不再区分平台/自定义来源）
- 回显来源：`operations/index.vue` `mapSavedView` 读 `item.mailNotification` → `mapMailSummaryToNotice` 写入 `view.notice`；摘要为 `null`（公开视图 / 未开启）时不展示徽标

### 权限

- 通知相关菜单项与弹窗操作为视图级接口，范围控制为「仅本人拥有的个人视图」：`canManageNotice(view) = view.type === 'private' && view.hasPermission !== false`；系统视图 / 公开视图 / 他人视图均无入口（对齐接口 2.1，规避 `403 VIEW_ACCESS_DENIED`）
- 弹窗内操作同源：`onOpenNotice` / `onNoticeCancel` 再做一次「个人视图 + 拥有权」守卫

### 弹窗交互（对齐接口契约）

- **打开回显**：`initDialog` 并行调 3.2 + 3.5；`config` 有值时 `applyConfig` 回填表单，`configured` 控制底部「取消邮件通知」可用性，`verifiedEmails` 与 `quota` 存入本地；查询失败已由全局拦截提示，保持默认表单
- **接收邮箱**：二选一卡片；`channel=gitcode` 展示平台邮箱信息条（`PlatformEmailInfo.bound/verified`），未绑定时禁用该卡片并自动切至自定义邮箱（接口 4.5 降级）；「同步账号邮箱」调 3.6，成功后按钮变「已同步最新邮箱」
- **自定义邮箱验证码流程**（`init → counting → verifying → error → passed`）：
  - 发送（3.7）：返回 `codeLength`（默认 6）与 `cooldownSeconds`（默认 60）驱动倒计时；`CODE_COOLDOWN` 按 `retryAfterSeconds` 续倒计时
  - 输满 `codeLength` 位自动核验（3.8）；`INVALID_CODE` → error「验证码错误」+「清空重输」；`CODE_EXPIRED`（过期或错误满 5 次）→ 回初始态允许重发
  - 输入命中 `verifiedEmails`（跨视图已验证列表）免重验，直接进入通过态
- **推送机制**：定时（`intervalDays` 1~90 + `sendTime` `HH:mm`）/ 增量（`triggerOnNew` / `triggerOnStateChange` 至少一项）
- **保存（3.3）**：自定义来源须先通过验证码；增量须至少勾一项触发条件；定时须填天数与时间；未配置且 `quota.activeViewCount >= quota.maxViewCount` 时预检拦截（规避 `409 MAX_VIEW_NOTIFICATION_LIMIT`）；`recipientEmail` 仅在 `emailSource=CUSTOM` 时提交，平台来源以后端实时绑定邮箱为准
- **取消通知（3.4）**：弹窗底部与侧栏菜单两处入口均二次确认后调用（`configured=false` 时底部按钮禁用）；成功后 emit 事件由父组件重载视图列表清除徽标

### 剩余待确认项

- `configured=false` 时接口不返回默认表单值，默认值（`DEFAULT_NOTIFY_DAYS=3` / `DEFAULT_NOTIFY_TIME=18:40`）由前端初始化，需与后端对齐口径
- 接口 4.2 `status` 返回 `DISABLED_NO_PERMISSION` / `DISABLED_DELIVERY_FAILED` 时，弹窗当前仅按 `configured=false` 处理，未区分停用原因展示
- `quota` 仅用于保存前预检与提示，未在弹窗内常驻展示当前配额

### 邮件通知「查看视图」直达链接（深链约定）

邮件正文中的「查看视图」链接用于从邮件直接回到该视图对应的「漏洞修补作业」列表。约定如下：

- **链接模板**：`https://<host>/apps/cve?projectId={projectId}&viewId={viewId}`，由后端在邮件正文中拼接
  - 路由路径为 `/apps/cve`（漏洞管理整个菜单共用此单路由 + 内部页签），非接口文档第 6 项暂定的 `/apps/vulnerability/repair-jobs`；该条即第 6 项的确认结论
  - `viewId` 为目标个人视图 ID（收件人自己拥有的视图）
- **落点链路**：由 query 参数逐层定位到 页面 / 一级页签 / 二级页签 / 视图：

```text
query.viewId
  └─ cveHome.vue                 强制 version='new'（旧版无作业工作台，深链落点仅存在于新版）
       └─ vulnerabilityOverview.vue   activeTab='vulnRepairView'（showRepairTab 时）
            └─ vulnRepair/index.vue    activeSubTab='vulnFix'（深链未消费时；否则维持默认 sloRate）
                 └─ operations/index.vue  视图列表就绪后按 viewId 选中视图（复用 onSelectView）
```

- **一次性消费**：`vulnRepair` / `operations` 各持有 `deepLinkConsumed` 标志，仅在初次激活定位一次；用户手动切走再切回按常规默认（SLO 看板 / 默认视图），不被反复拉回
- **消费后清理 URL**：`operations` 定位完成后（含命中与回退两条路径）即用 `router.replace` 从 query 移除 `viewId`（保留 `projectId`，其为应用常规上下文），使地址栏与当前 UI 对齐，避免切任意模块时残留 `viewId`；仅「未消费」路径（如社区未接入 `showRepairTab=false`，`operations` 未挂载）会保留
- **权限与降级**（与接口 2.1 / 4.1 一致）：仅当 `viewId` 命中「本人个人视图」（`type==='private' && hasPermission!==false`）时选中；视图不存在 / 非本人个人视图 / 已删除 → 回退默认视图并轻提示；社区未接入（`showRepairTab=false`）→ 停留概览页并提示
- **同实例导航**：三层均监听 `$route.query.viewId`，已停留在 `/apps/cve` 时再次点击邮件链接同样生效

| 文件                              | 变更                                                                                                             |
| --------------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `cveHome.vue`                     | `created()` 与 `$route.query.viewId` 监听：带 `viewId` 强制新版                                                  |
| `vulnerabilityOverview.vue`       | `created()` + `applyDeepLinkView()` 与 query 监听：切到「漏洞修补」页签                                          |
| `vulnRepair/index.vue`            | `useRoute` + `deepLinkViewId`；`watch(props.active)` 加 `immediate` 与深链分支（规避「激活即重置 sloRate」冲突） |
| `vulnRepair/operations/index.vue` | 新增 `initialViewId` prop 与 `applyDeepLinkView()`：按 `viewId` 选中视图                                         |

## 导出（异步化已回退）

本轮曾将导出改为异步任务（`Promise<ApiRes<string>>` + `useExportTaskSubmit` 注册导出中心），2026-12-14 按用户要求回退，恢复首期同步 blob 下载：

| 项       | 当前实现（= 首期实现）                                       |
| -------- | ------------------------------------------------------------ |
| 接口返回 | `responseType: 'blob'`，CSV 文件流（`Promise<Blob>`）        |
| 前端处理 | `URL.createObjectURL` + `<a>` 触发本地下载 `repair-jobs.csv` |
| loading  | 本地 `exporting` ref                                         |
| 用户反馈 | 「导出成功」                                                 |

导出请求参数不变（`buildQuery(false)`，忽略分页范围）。非 200 响应与接口异常由统一 HTTP 拦截器提示。

## 接口变更对齐（2026-12-10，`repair-job-api-changelog.md`）

后端按 CVE 需求扩展查询/详情/流程契约（对比 origin/master（de74fdc8）→ master（3ee95d17）），前端按变更文档逐项对齐：

| 契约增量                                                                                | 前端接入                                                                                                                    |
| --------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| 查询/导出新增 personOwners（IN/NOT_IN/EMPTY）                                           | 负责人筛选候选切换 options.personOwners；提交值与旧 owners 按值归属分流                                                     |
| 查询/导出新增 affectedSoftware / affectedVersions（IN/NOT_IN）                          | 上线「影响的软件包」「影响版本」筛选，候选走新接口 GET /options/affected 分页搜索                                           |
| options 增 personOwners（多人负责人字符串一项）                                         | 负责人候选 label 展示、完整 value 提交；与旧 owners 合并构建显示名映射                                                      |
| 列表行增 person                                                                         | 「负责人」列改绑 person（多人原样展示，可空）                                                                               |
| 详情增 perception_source / cvss_v3_vector / summary                                     | BaseInfo 接线三字段（概要 pre-line 保留换行，空值显示 --）；页头负责人读 person                                             |
| workflow 增 branches[]；阶段增 ownerDisplayName                                         | branches 类型接收、UI 暂不展示；阶段负责人优先 ownerDisplayName；感知完成时间兜底 issue_created_time                        |
| 阶段 status 补 REJECTED / TERMINATED / WAITING_FOR_RESUME；currentStage 增 ANNOUNCEMENT | 状态文案映射补齐（拒绝 CVE / 已终止 / 等待解除挂起后开始）；色板「拒绝 CVE」红、「已终止」浅灰；ANNOUNCEMENT 可高亮公告卡片 |
| 催办请求体 / candidates / history / deliveries                                          | 2026-12-08 已对齐，无改动                                                                                                   |

### 负责人筛选值归属分流（新旧口径兼容）

- 新契约负责人维度为 `personOwners`（完整负责人字符串作为一项），旧 `owners` 按应用用户 ID 匹配，两者同时提交均生效
- `buildQuery` / `serializeFilterJson` 对 owner 条件分流：
  - 条件值命中 `jobOptions.personOwners[].value` 集合 → 提交 `personOwners` + `personOwnerOperator`
  - 未命中（旧保存视图遗留 userId）→ 沿用 `owners` + `ownerOperator`，旧视图回显/重存不受影响
  - 「为空」→ `personOwnerOperator='EMPTY'`（匹配负责人缺失/null/仅空白，语义对齐 person 维度）
- 回显 `parseFilterJson`：`personOwners` 优先解析为负责人条件，缺失时回退 `owners`（正常视图两者不会同时存在）
- 显示名映射 `ownerLabelEntries` = personOwners + owners 合并（两值空间不冲突），旧条件 chip 显示名不回退

### 软件包/影响版本远程候选（FilterValueSelect remote 模式）

- 候选量级不可枚举（契约分页 + hasMore），本地过滤多选组件扩展 `remote` 模式：
  - `loadPage(keyword, pageNo)` prop 由父组件注入（`getRepairJobAffectedOptions`，pageSize 20）
  - 打开面板 / 切换条件行字段 → 重置第 1 页（空关键词）；keyword 变化防抖 300ms 重置第 1 页（契约：搜索词变化时从第一页请求）
  - 列表滚动距底 < 24px 且 hasMore → 追加下一页；requestId 丢弃过期响应（搜索与翻页竞争）
  - 全选语义 = 当前已加载项；已选值跨页保留（不在当前加载列表中时不渲染勾选框，确认仍随 temp 提交）
- `serializeFilterJson` / `parseFilterJson` 同步支持 `affectedSoftware` / `affectedVersions` + 操作符（UI 字段 software / version，条件值即契约提交值，label 不参与提交）

### workflow branches（仅接数据）

- `RepairJobWorkflow.branches: RepairWorkflowBranch[]`（version + status：AFFECTED / AFFECTED_IN_PROGRESS / UNAFFECTED，无分支为空数组）
- 按决策仅补契约类型与数据接收，UI 展示待设计稿确认后再接（`BranchDialog` / `MOCK_BRANCHES` 仍为本地未引用）

### 流程阶段 status 枚举刷新

- `WorkflowStageStatus` 补 `REJECTED`（分析阶段拒绝 CVE）/ `TERMINATED`（分析结论拒绝时挂起/修复/公告返回）/ `WAITING_FOR_RESUME`（当前阶段为挂起时修复卡片返回）；`SKIPPED` 注释修正为「分析结论不受影响时挂起/修复返回」
- `WorkflowCurrentStage` 增 `ANNOUNCEMENT`（修复完成待公告时进入公告阶段）；`null` 语义不变（公告已发布 / 分析结论拒绝 / 流程证据不足），公告卡片可高亮当前态
- `WORKFLOW_STATUS_TEXT` 文案对齐 changelog 展示含义：`REJECTED=拒绝 CVE`、`TERMINATED=已终止`、`WAITING_FOR_RESUME=等待解除挂起后开始`；`UNKNOWN` 文档含义「暂无足够信息判断状态」，标签文案从短展示为「未知」
- 色板 `STAGE_STATUS_TAG`：`拒绝 CVE` 红（与设计稿旧键 `拒绝CVE` 并存）、`已终止` 浅灰已有、`等待解除挂起后开始` 走灰色兜底（`?? GRAY`）

## 详情页口径调整

### 状态标签

```ts
const displayStatus = computed(() => job.value?.issue_customize_state ?? "");
const statusTagStyle = computed(() => {
  const tag = STATUS_TAG[displayStatus.value];
  return tag
    ? { color: tag.color, background: tag.bg }
    : { color: "#575D6C", background: "#F3F4F6" };
});
```

- 取值由「`taskStatus` 状态码 → `TASK_STATE_TEXT` 中文」改为 `issue_customize_state` 原文
- `STATUS_TAG` 以固定中文文案为键，自定义状态文案未命中时回退中性灰
- `detail/index.vue` 不再引用 `TASK_STATE_TEXT`（列表页筛选用途不变）

### SA 公告入口

```ts
const isOpeneuler = computed(
  () => app.projectInfo?.projectName === "openEuler",
);
```

判定来源由「`affected_repository` / `issue_url` 包含 `src-openeuler`」改为当前项目名，与 0-day 漏洞详情、发布模块一致。

## 影响范围

| 文件                                                     | 变更                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| -------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `vulnRepair/api.ts`                                      | `exportRepairJobs` 维持 blob 流下载（曾短暂改异步任务契约，2026-12-14 回退）；新增视图通知 7 个接口函数与契约类型，`RepairSavedView` 增 `mailNotification`；催办契约对齐 `2026-12-08-repair-job-urge-api.md`（`RepairWorkflowStage` 增 `reminded` / `lastRemindedAt` / `nextRemindAvailableAt`；`TransferCandidate` 增 `email`（明文）/ `emailBound` / `isCurrentOwner` / `emailSource`；新增 `UrgeChannel` / `UrgeRecipient` / `RepairRemindBody` / `RepairRemindResult`，`remindRepairJob` 改 `channels` + `recipients` 入参并返回 `RepairRemindResult`；`RepairMailDelivery` 增 `recipientUserId` / `emailSource`；`RepairHistoryEntry` 增 `actorName` 与 `RepairRemindHistoryAfter`） |
| `vulnRepair/detail/index.vue`                            | 恢复 UrgeDialog 挂载；催办成功改为 `loadWorkflow()` 重载流程概览同步冷却态（移除本地 `urgedStages`）；状态标签取值与兜底样式；SA 入口判定                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `vulnRepair/detail/config.ts`                            | `StageCard` 新增 `remindable` / `reminded`，`mapWorkflowToStageCards` 映射接口 4.1 `reminderAvailable` / `reminded`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `vulnRepair/detail/components/ProcessStage.vue`          | 透传 `urge` 事件（移除 `urgedStages` prop）                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `vulnRepair/detail/components/StageTimeline.vue`         | 按 `stage.remindable` / `stage.reminded` 渲染「去催办」入口与「已催办」标记，emit `urge`（移除 `canUrge` 与会话内已催办判定）                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `vulnRepair/detail/components/UrgeDialog.vue`            | 新增文件并重构：值为 `userId`、明文邮箱标签、`channels` / `recipients` 提交、响应计数提示、默认选中当前负责人                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `vulnRepair/detail/components/HistoryDialog.vue`         | 解析 `afterJson.action === 'REMIND'`，渲染催办动态文案；其余记录沿用「更新了作业数据」                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `vulnRepair/operations/index.vue`                        | 挂载 EmailNoticeDialog；`mapSavedView` 读 `mailNotification` 回显徽标；保存/取消成功后重载视图列表；侧栏取消入口调接口 3.4（导出逻辑曾改异步，已回退维持首期实现）                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `vulnRepair/operations/ViewSidebar.vue`                  | 去掉本地 `notices` prop，直接读 `view.notice`；新增 `canManageNotice` 控制菜单项显隐；`notice`/`noticeCancel` 事件、菜单项、标签与 tooltip                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `vulnRepair/operations/config.ts`                        | `ViewNotice` 对齐契约并新增 `recipientEmail`；新增 `mapMailSummaryToNotice` / `mapMailConfigToNotice` 映射函数、`NOTICE_LABEL`、`DEFAULT_NOTIFY_DAYS/TIME`；移除 `GITCODE_EMAIL` 占位                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `vulnRepair/operations/components/EmailNoticeDialog.vue` | 重写弹窗：接入接口 3.2 回显 / 3.3 保存 / 3.4 取消 / 3.5 平台邮箱 / 3.6 同步 / 3.7 发码 / 3.8 校验                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |

## 风险与待确认

| 项                           | 说明                                                                                                                            |
| ---------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| 通知配置停用原因未展示       | 接口 4.2 `status` 为 `DISABLED_NO_PERMISSION` / `DISABLED_DELIVERY_FAILED` 时，弹窗仅按 `configured=false` 处理，未区分停用原因 |
| 默认表单值口径               | 接口 4.2 未配置态不返回默认值，当前由前端初始化（3 天 / 18:40），需与后端对齐                                                   |
| 催办候选复用接口 4.2         | 转交弹窗与催办弹窗共用同一 `candidates` 接口；新增 `emailBound` / `isCurrentOwner` / `emailSource` 字段转交弹窗暂未使用         |
| `issue_customize_state` 为空 | 状态标签渲染为空标签，是否需要兜底文案待确认                                                                                    |
