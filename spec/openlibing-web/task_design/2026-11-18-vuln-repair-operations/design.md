# Design: 漏洞修补-漏洞修补作业 页签（漏洞修复工作台）

## 方案概述

在既有骨架 `src/views/cve/vulnRepair/index.vue`（二级卡片页签壳）基础上，为「漏洞修补作业」面板搭建**视图工作台**：左侧视图侧栏 + 右侧列表区（工具栏/表格/分页），配套筛选面板、视图管理弹窗组、CVE 详情页（邮件通知弹窗 2026-11-23 本轮暂不上）。

**接口未提供的约束下**，方案分层推进：前端先以设计稿推导的数据模型与交互状态机完成 UI 与本地状态流转，API 层按 `api/Vulnerability/` 既有模式预留契约常量与 RequestFunc（待后端确认后为唯一联调调整点）。

参照先例：0-day 漏洞模块（`Vulnerability0Day`）、公开漏洞模块（`PublicVulnerability`）。

## 组件结构

```text
src/views/cve/vulnRepair/
├── index.vue                        # 二级卡片页签壳（填充 vulnFix 面板）+ 页签级扩展筛选行（漏洞级别多选，2026-11-28 起仅 SLO 看板/预警看板页签展示，vulnFix 页签隐藏 v-if）+ 详情视图切换（detailRow 状态；projectId watch 切换项目自动清空 detailRow 退出详情，2026-11-28）
└── operations/                      # 漏洞修补作业（新目录）
    ├── index.vue                    # 工作台主容器：左视图侧栏 + 右内容区（goDetail → emit('detail', row)）
    ├── ViewSidebar.vue              # 视图侧栏（三组视图 + 分组操作 + 行 More 菜单）
    ├── components/
    │   ├── FilterPanel.vue          # 筛选面板（条件行 + 字段/操作符/值联动）
    │   ├── FilterValueSelect.vue   # 多字段搜索值选择面板（搜索+计数+全选）
    │   ├── FilterTags.vue           # 已应用筛选标签组 + 溢出浮层
    │   ├── NewViewDialog.vue       # 新建/另存为新视图弹窗（双模式：新建=个人视图名称；另存为=标题「另存为新视图」+ 预填「当前视图名_new」+ 个人/公开类型单选）
    │   ├── EmailNoticeDialog.vue    # 【保留未引用】邮件通知设置弹窗（邮箱+推送机制，2026-11-23 本轮暂不上，恢复时在 operations/index.vue 引入）
    │   ├── EmailVerifyCode.vue      # 自定义邮箱验证码（6 状态流）
    │   └── DeleteViewConfirm.vue    # 删除视图确认弹窗
    └── config.ts                    # 列配置、字段枚举、标签色值映射（VulnRow 等）
src/views/cve/vulnRepair/detail/               # CVE 详情页（页签内容区视图替换，非独立路由）
    ├── index.vue                    # 详情容器：面包屑返回 + 标题栏 + 字段行 + 内容 Tab（流程阶段/基本信息）+ 弹窗编排；标题栏「转交」入口 2026-11-28 注释屏蔽（TransferDialog 及转交逻辑保留，恢复时取消注释）；流程阶段 2026-11-27 接入 /workflow 接口
    ├── config.ts                    # 详情域类型、mock 数据、流程阶段状态色板（STAGE_STATUS_TAG）；2026-11-27 清除 MOCK_STAGES/PERSON_OPTIONS mock，workflow→StageCard 映射（mapWorkflowToStageCards）
    └── components/
        ├── SectionTitle.vue         # 区块标题（3x22 蓝竖条 + 16px 加粗 + 问号提示 + 右槽）
        ├── StageTimeline.vue        # CVE 修复流程 5 阶段横向卡片 + 连接线 + 标题栏右槽「查看openEuler SA安全公告」（SA 归属本模块，2026-11-23）；「去催办」入口与「已催办」标记及 urge emit 已随催办功能 2026-11-27 暂不上移除（样式保留，恢复步骤见模板注释）
        ├── ProcessStage.vue         # 流程阶段 Tab：修复流程时间线（阶段详情已抽为 StageDetail.vue 保留本地未引用，2026-11-23）
        ├── BaseInfo.vue             # 基本信息 Tab：字段/概要（软件包信息已抽为 PackageInfo.vue 保留本地未引用，2026-11-23）
        ├── StageDetail.vue          # 【保留未引用】阶段详情模块：受影响分支表格 + 批量操作（本轮需求暂不上，恢复时在 ProcessStage.vue 引入；SA 公告入口已移至 StageTimeline 标题栏右槽）
        ├── PackageInfo.vue          # 【保留未引用】软件包信息模块：受影响软件包表格 + 批量删除（本轮需求暂不上，恢复时在 BaseInfo.vue 引入）
        ├── UrgeDialog.vue           # 【保留未引用】催办漏洞处理弹窗（600px，2026-11-27 本期暂不上，引用链已全部移除，恢复时按 detail/index.vue 与 StageTimeline.vue 注释恢复）
        ├── BatchBar.vue             # 批量操作条（N 项已选中 + 批量编辑属性/批量删除/取消）
        ├── BranchDialog.vue         # 添加/编辑受影响分支弹窗（480px）
        ├── PackageDialog.vue        # 添加受影响软件包弹窗（480px）
        ├── BatchEditDialog.vue      # 批量编辑属性弹窗（760px 双面板穿梭）
        ├── TransferDialog.vue       # 【入口屏蔽】转交负责人弹窗（600px，作用范围单选卡片；逻辑保留，入口 2026-11-28 注释屏蔽）
        └── HistoryDialog.vue        # 历史操作动态弹窗（600px 时间线；已接入 getRepairJobHistory，弹窗内 v-loading + 空态，2026-11-28）
```

## 核心交互状态机

### 1. 工具栏按钮区状态流转

| 状态                     | 筛选角标         | 还原筛选 | 保存视图      | 导出 |
| ------------------------ | ---------------- | -------- | ------------- | ---- |
| 默认视图（无筛选）       | 灰色 0           | -        | -             | 显示 |
| 自定义筛选中（面板展开） | 蓝色（计数不变） | -        | -             | 显示 |
| 自定义筛选后（条件生效） | 蓝色 N           | 显示     | 显示          | 显示 |
| 进入已保存视图           | 视图条件数       | -        | -（按钮消失） | 显示 |

「还原筛选」仅清空筛选回到默认态，不改变当前选中视图的系统/个人归属。

### 2. 视图与筛选的关系

- 视图 = 筛选条件集合的持久化（名称 + 类型 + 条件列表 + 排序位次 + 置顶标记；邮件通知配置 2026-11-23 已移除，见「3. 邮件通知状态」标注）
- 切换视图 → 加载该视图的筛选条件并应用（角标/标签同步回显）
- 在系统视图上筛选 → 可「另存为新视图」；「更新当前视图」禁用
- 在个人/公开视图上筛选 → 可「更新当前视图」（覆盖原条件）

### 3. 邮件通知状态（**2026-11-23 本轮暂不上**，以下为原设计状态机，供后续恢复参考）

```text
未开启 --设置并保存--> 已开启（视图名旁「定时」/「增量」标签）
已开启 --More 菜单--> 可再次设置 / 取消邮件通知（二次确认）
GitCode 认证邮箱：点「同步账号邮箱」拉取最新邮箱，成功后按钮切换「已同步最新邮箱」+ 对勾（无 toast）
自定义邮箱路径（6 状态流）：初始 → 发送验证码 → 倒计时 → 核验中 → {错误(可清空重输) | 通过}；「更换邮箱」为通过态操作（点击恢复可编辑并全选原邮箱）
```

> 2026-11-23 落地口径：ViewSidebar 移除「定时/增量」标签+tooltip 与「邮件通知/取消邮件通知」菜单项及 notice/noticeCancel 事件；operations/index.vue 移除 EmailNoticeDialog 引用与通知逻辑段；config.ts 移除 NOTICE_LABEL、VulnView.notice 字段与 mock 示例（ViewNotice 接口、GITCODE_EMAIL、getCancelNoticeDialog 保留供 EmailNoticeDialog 使用，组件以本地 NoticeView 扩展类型自持回显数据）。

### 4. 详情页场景状态机（5 阶段卡渲染规则）

| 阶段卡  | 场景1 受影响-修复-公告 | 场景2 触发挂起  | 场景3 不受影响 | 场景4 拒绝CVE |
| ------- | ---------------------- | --------------- | -------------- | ------------- |
| CVE感知 | 绿·已完成              | 绿·已完成       | 绿·已完成      | 绿·已完成     |
| CVE分析 | 绿·受影响              | 绿·受影响       | 绿·不受影响    | 红·拒绝CVE    |
| 挂起    | 灰·已跳过              | 橙·挂起中       | 灰·已跳过      | 灰·已终止     |
| CVE修复 | 蓝·进行中              | 灰·待挂起后开始 | 灰·已跳过      | 灰·已终止     |
| CVE公告 | 绿·已完成              | 绿·已完成       | 蓝·进行中      | 灰·已终止     |

点击阶段卡 → 下方表格标题切换为「阶段详情（阶段名）」；选中卡高亮 + 「去催办」链接（进行中阶段）。

### 5. 详情页承载与交互（2026-11-19 实现补充，按设计稿 #717:8227 及关联交互稿）

**承载形式**：非独立路由页。点击列表「漏洞编号」链接 → `operations/index.vue` emit `detail` 事件 → `vulnRepair/index.vue` 记录 `detailRow` 并以 `CveDetail` 组件**替换页签内容区**（`panel-title` 与列表面板隐藏）；顶部筛选行与二级卡片页签保留。面包屑返回箭头或切换二级页签退出详情（`detailRow = null`）。**切换项目自动退出详情**（2026-11-28）：`vulnRepair/index.vue` watch projectId 清空 detailRow 回到列表，复用 Operations 既有 projectId watch 刷新逻辑。

**标题栏**：CVE 编号（24px Medium）+ 级别实底标签 + 状态浅底标签 + 右侧「查看操作历史」「转交」文字按钮；字段行：关联工单（绿色加粗链接 `#I{n} (前往Atomgit查看)`）、抓取时间、负责人、创建人。

**内容 Tab**：13px 小字页签（流程阶段 / 基本信息），选中加粗深色 + 底部 2px 蓝色指示条。

**流程阶段 Tab**：

- 「CVE 修复流程」区块标题带问号 tooltip（分析路径注释原文）；5 张阶段卡**横向排列**（row / gap 16，layout_80f56528），卡片间水平连接线贯穿反馈 icon 行（线被卡片白底遮挡、仅 gap 处露出）
- 卡片结构：反馈 icon（24 圆底白字，颜色随状态色板）+ 阶段名 16px 加粗 + 状态标签（22px 高浅底色板）+ 两个「label：value」字段行 + 卡内分隔线
- 当前阶段（进行中）：蓝描边 #006BE6 + 阴影 + 「去催办」绿色链接（Comment 图标，接口占位 ElMessage.info）
- 区块标题栏右槽「查看openEuler SA安全公告」文字按钮（2026-11-23 需求恢复：SA 归属 CVE 修复流程模块，白底描边按钮 EL-7ff3d98c，与「查看操作历史/转交」同款；接口占位 ElMessage.info）
- 「阶段详情 · CVE修复」区块：「添加受影响分支」主按钮位于区块标题栏正下方左对齐（上下各 12px，2026-11-20 设计稿对齐）
- 受影响分支表格 8 列：复选框 / 版本号 / 执行Tag（是/否） / 多架构发布（是/否） / 版本类型 / CVE分析修复状态（蓝标签）/ 关联PR（蓝色加粗链接 `!418 (审核中)`）/ 操作（编辑 + 删除图标）
- 勾选行出现批量操作条：N（18px 蓝）+ 项已选中 + 分隔线 + 「批量编辑属性」（Edit 图标）+「批量删除」（Delete 图标）+ 右侧 close 取消
- 4 种场景状态机见上表；当前 mock 数据为主稿场景（受影响 → 跳过挂起 → 修复进行中 → 公告未开始），场景切换渲染待接口数据接入

**基本信息 Tab**：

- 基本信息字段（2026-11-20 设计稿对齐：灰底描边卡片内堆叠 label+值结构，icon 16px #86909C）：漏洞级别（实底标签）/ CVSS V3 评分（18px 绿加粗）/ CVSS v3 Vector / 感知来源 / NVD 发布时间
- 概要正文区块
- 软件包信息表格 9 列：复选框 / 版本号 / 仓库名称 / 源码包名称 / 软件包名称 / spec名称 / 测试repo类型 / 影响版本（#E9EEF5 底标签）/ 操作（删除）；批量操作条（仅批量删除变体）

**详情弹窗组**（均自定义 header 20px 500 + 底部分隔线，body 16px 24px，复用 NewViewDialog 壳规范）：

| 弹窗                             | 宽度 | 内容                                                                                                                                                                                                                                                                                                                                                                                                              |
| -------------------------------- | ---- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 转交负责人 TransferDialog        | 600  | header 含「当前漏洞：CVE-xxx」蓝标签；接收作用范围单选卡片（仅转交当前阶段负责人-不影响历史分析责任人 / 转交该漏洞全局负责人-同步接管后续CVE公告等未完成阶段，选中浅蓝底蓝框 + 右侧 radio）；当前负责人只读；转交接收人（必选，人员下拉）；转交原因/备注 textarea；通知选项 2 复选（默认勾选：同步变更关联Atomgit工单负责人指派 / 发送openLiBing站内信及邮件提醒）；Footer 右置「取消 + 确定转交」                |
| 历史操作动态 HistoryDialog       | 600  | 左侧竖线 + 蓝点时间线；时间灰字在上、富文本内容在下（人名/关键实体加粗）；Footer 居中「确定 + 关闭」                                                                                                                                                                                                                                                                                                              |
| 添加/编辑受影响分支 BranchDialog | 480  | 5 表单项全部必填（红星 #F5485F）：版本号（发版分支）下拉（filterable）/ 是否打执行Tag 单选 / 是否多架构发布单选 / 版本类型下拉（在研版本/在维版本）/ CVE分析修复状态下拉；执行Tag 与多架构发布同行并排（横向间距 116px）；表单项间 16px、label 与控件 4px（radio 行 8px）；外框 1px #C7C7C7 描边；点保存校验未填项标红；Footer 左对齐「保存 + 取消」；编辑态标题「编辑受影响分支」并回填（2026-11-20 设计稿对齐） |
| 添加受影响软件包 PackageDialog   | 480  | 7 表单项：版本号* / 仓库名称* / 源码包名称* / 软件包名称* / spec名称（非必填）/ 测试repo类型*（内联圆形复选框：16×16 圆框、选中蓝圈+8px 蓝点、选项间距 16px）/ 影响版本*，共 6 项必填；表单项间 16px、label 与控件 4px（测试repo类型 8px）；点保存校验未填项标红；Footer 左对齐「保存 + 取消」（2026-11-20 设计稿对齐）                                                                                           |
| 批量编辑属性 BatchEditDialog     | 760  | 双面板穿梭：左「可选字段」复选列表（4 字段：CVE分析/修复状态、是否打执行Tag、是否多架构发布、版本类型）+ 全选/取消全选切换；右「已选字段」可移除标签 + 逐字段编辑控件（状态下拉 / 是否单选）；Footer 居中「保存 + 关闭」                                                                                                                                                                                          |
| 删除受影响分支/软件包确认        | 450  | 公共 ConfirmDialog danger：message「确定要删除受影响分支「{版本号}」吗？」/ 批量「确定要批量删除已选的 N 个…」；description「移除后，这些分支（软件包）将不再参与当前 CVE 的修复状态统计与 SA 安全公告发布。」；红底「确定删除」                                                                                                                                                                                  |

## 数据模型（依据设计稿推导，待接口确认）

```text
View { id, name, type: system|private|public, conditions: Condition[], order, pinned }
// notice: {...}（邮件通知配置）2026-11-23 已移出 View；EmailNoticeDialog 以本地 NoticeView = VulnView & { notice?: ViewNotice } 承接
// ViewNotice { enabled, channel: gitcode|custom, email, mechanism: timed{days,time} | incremental{newHit,statusChange} } 保留于 config.ts

Condition { field: level|taskStatus|package|version|owner|creator,
            operator: contains|notContains|isEmpty, values: string[] }

VulnRow { cveId, issueId, level, taskStatus, packages, versions, owner, creator }

// 详情域（detail/config.ts，2026-11-19 实现补充，mock 待接口替换）
StageCard { name(感知|分析|挂起|修复|公告), status(色板键), field1{label,value}, field2{label,value}, current? }
BranchRow { id, version, execTag: bool, multiArch: bool, versionType(在研|在维), fixStatus, pr{text,status} }
PackageRow { id, version, repoName, srcPkgName, pkgName, specName, repoType(epol|standard), affectVersion }
HistoryRecord { time, segments: {text, bold?}[] }
DetailBaseInfo { cvssScore, cvssVector, senseSource, nvdPublishTime, summary }

CveDetail（页头字段直接取自 VulnRow：cveId/level/taskStatus/issueId/owner/creator + MOCK_BASE_INFO 抓取时间占位）
  = { stages: StageCard[], branches: BranchRow[], packages: PackageRow[], history: HistoryRecord[], baseInfo: DetailBaseInfo }
```

## API 契约（2026-11-27 后端已提供）

后端接口文档：`apps/web-openlibing/api.md`（《漏洞修补作业接口文档》，分支 `release_20261130`，代码基线 `63368a0e`），共 20 个接口，业务响应统一 `{code, message, result}` 信封，网关注入用户 ID（前端不传 `userId`）。

**落点调整**：由原计划 `api/Vulnerability/`（url.ts + api.ts）改为视图级 API 层 `src/views/cve/vulnRepair/api.ts`——对齐同模块兄弟范式 `vulnOverview/api.ts`（接口域专属 vulnRepair，类型与转换层内聚）。

**网关前缀**：api.md 路径为后端视角（`/openlibing-vulnerability-view/perception/repair-jobs/...`），按项目双段网关契约（与公开漏洞/概览模块一致）：

```
BASE = /gateway/openlibing-vulnerability/openlibing-vulnerability-view/perception/repair-jobs
```

**接口映射（20 个）**：

| 函数                       | 方法/路径                                               | 参数位置                                       |
| -------------------------- | ------------------------------------------------------- | ---------------------------------------------- |
| getRepairJobOptions        | GET `{BASE}/options`                                    | query: projectId                               |
| queryRepairJobs            | POST `{BASE}/query`                                     | body                                           |
| getRepairJobDetail         | GET `{BASE}/{id}`                                       | path + query                                   |
| getRepairJobCandidates     | GET `{BASE}/{id}/candidates`                            | path + query                                   |
| exportRepairJobs           | POST `{BASE}/export`                                    | body，responseType blob（CSV 流）              |
| listRepairJobViews         | GET `{BASE}/views`                                      | query                                          |
| saveRepairJobView          | POST `{BASE}/views`                                     | body（不传 id 创建）                           |
| deleteRepairJobView        | POST `{BASE}/views/{id}`                                | path + query（2026-11-30 由 DELETE 改为 POST） |
| copyRepairJobView          | POST `{BASE}/views/{id}/copy`                           | path + query（name，axios params 自动编码）    |
| setRepairJobViewPreference | POST `{BASE}/views/{id}/preference`                     | path + query（pinned/position）                |
| batchUpdateRepairJobs      | POST `{BASE}/batch`                                     | body（jobs ≤100，version 乐观锁）              |
| transferRepairJob          | POST `{BASE}/transfer`                                  | body                                           |
| getRepairJobHistory        | GET `{BASE}/{id}/history`                               | path + query（page/size）                      |
| sendNotifyCode             | POST `{BASE}/notifications/code`                        | body                                           |
| verifyNotifyEmail          | POST `{BASE}/notifications/verify`                      | body                                           |
| getNotifySettings          | GET `{BASE}/notifications/settings`                     | query                                          |
| saveNotifySettings         | POST `{BASE}/notifications/settings`                    | query(projectId) + body                        |
| remindRepairJob            | POST `{BASE}/notifications/remind`                      | body（requestId 幂等）                         |
| listNotifyInbox            | GET `{BASE}/notifications/inbox`                        | query（page/size）                             |
| getReminderDeliveries      | GET `{BASE}/notifications/reminders/{event}/deliveries` | path + query                                   |

**设计约束**：类型按 api.md 原样建模（`cve_num`/`issue_id` 蛇形与 `taskStatus`/`ownerUserId` 驼峰混用不归一化，UI 接入时映射）；枚举用联合类型收窄（taskStatus 6 值 / systemView 4 值 / responsibilityMappingStatus 3 值 / visibility 2 值 / 投递状态 3 值）；响应信封复用 `ApiRes<T>`（`../vulnOverview/types`）；导出走 blob + `disabledLoading`（沿用 `exportEditions` 模式）。原「软件包/人员模糊搜索筛选选项」契约未在 api.md 中（前端暂以 mock 承接）。

## 样式规格（设计稿关键值）

| 元素             | 规格                                                                                                                                                         |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 视图侧栏         | 宽 280px，右边框 #DCDFE6；分组头 32px 高 #F3F4F6、操作图标 16×16；选中视图 #006BE6 加粗；8px 橙点 #FFB85C 为未保存脏标记；已置顶实心图钉 10×10               |
| 筛选面板         | 宽 618、圆角 2、阴影；条件行高 28、行距 12；「+ 添加」为条件行下方独立一行（icon 16×16 + 13px 蓝字）；底栏仅确定 60×28 主按钮/重置，右对齐                   |
| 值选择面板       | 底部行「全选」居左与「确定/重置」居右两端分布                                                                                                                |
| 筛选标签         | 高 22、底 #F1F7FE、虚线边框 #BED8F9、圆角 3；标签文字「字段名(黑)：值(灰)」                                                                                  |
| 筛选按钮角标     | 16×16 圆形 #006BE6 白字 12px；未生效灰色                                                                                                                     |
| 漏洞级别标签     | 实心白字 14px/500、padding 0 8px、高 22、圆角 4（设计稿标签组件 1327:20865）：致命 #F5485F / 高危 #FFA034 / 中危 #FCD232 / 低危 #41CF79 / 无 #86909C         |
| 弹窗             | 600 宽圆角 10 遮罩 30%（另存为/历史操作；邮件通知弹窗随功能 2026-11-23 暂缓）；删除确认 450 宽                                                               |
| 表格             | 表头 48px 高 bg #EFF3F8 文字 14 Medium #575D6C；列间 1px #E4E7ED                                                                                             |
| 二次确认         | 统一使用公共 ConfirmDialog 组件（禁用 ElMessageBox）                                                                                                         |
| 滚动容器         | 统一 6px 细滚动条（thumb #DCDFE6 圆角 3，透明轨道）                                                                                                          |
| 详情面包屑       | 返回箭头 16px #575D6C hover 蓝；一级 #86909C / 当前级 #575D6C，14px                                                                                          |
| 详情标题栏       | 编号 24px Medium #191919；级别实底标签 24px 高；状态浅底标签；文字按钮 icon+14px #575D6C hover 蓝                                                            |
| 详情字段行       | label #86909C / 值 #4E5969，字段间距 24；关联工单绿色 #41CF79 加粗链接                                                                                       |
| 详情内容 Tab     | 13px 小字，选中 600 加粗 #191919 + 底部 2px #006BE6 指示条，底边框 #E4E7ED                                                                                   |
| 区块标题         | 左侧 3×22 #006BE6 竖条（圆角 1.5）+ 16px/600 #191919，高 48 + 底边框 #E4E7ED（SectionTitle）                                                                 |
| 阶段卡           | flex 等宽、gap 16；边框 1px #E4E7ED 圆角 8、padding 12 16；反馈 icon 24 圆底白字；当前阶段蓝描边 + 阴影 rgba(0,107,230,.15)；卡间连接线 #DCDFE6 贯穿 icon 行 |
| 流程状态色板     | 绿 #41CF79/#F0FFF4、蓝 #006BE6/#E6F6FF、橙 #FFA034/#FFFAF0、红 #F5485F/#FFEDED、灰 #575D6C/#F3F4F6；未收录状态回退灰                                         |
| 批量操作条       | 高 40 bg #F5F7FA 圆角 4；计数 18px/600 蓝 + 「项已选中」14px；分隔线 1×14 #DCDFE6；操作 14px #575D6C hover 蓝 + icon 14                                      |
| 详情弹窗         | 480/600/760 三档，圆角 10；header 20px 500 + 底分隔线 #DCDFE6；表单 label 12px + 必填红星 #F5485F；Footer 按钮 min-width 80、高 32                           |
| 转交作用范围卡片 | 选中 #F1F7FE 底 + #006BE6 边框；radio 16 圆 + 8 蓝点；标题 14/500、描述 12 #86909C                                                                           |
| 影响版本标签     | 14px/600 #575D6C 底 #E9EEF5，高 24 圆角 4                                                                                                                    |
| CVSS 评分        | 18px/600 #41CF79 绿色                                                                                                                                        |

## 2026-11-23 变更（本轮调整）

1. **移除例外条例筛选**：页签级扩展筛选行仅保留「漏洞级别」多选；`vulnRepair/index.vue` 中例外条例模板/状态/样式与 `Check` 图标引用已删除
2. **阶段详情 / 软件包信息模块暂缓**（本轮需求暂不上）：原内嵌区块抽为独立组件文件 `detail/components/StageDetail.vue`、`PackageInfo.vue` 保留本地，ProcessStage.vue / BaseInfo.vue 取消引用（ProcessStage 仅保留修复流程时间线，BaseInfo 保留基本信息 + 概要）；detail/index.vue 同步清理失效的 resetSelection ref/watch
3. **漏洞级别枚举更新**：`LEVEL_OPTIONS` 由 致命/高/一般/提示/低/未定级 改为 **致命/高危/中危/低危/无**，色值按设计稿标签组件（1327:20865）确认（致命 #F5485F / 高危 #FFA034 / 中危 #FCD232 / 低危 #41CF79 / 无 #86909C）；`LEVEL_RANK`、mock 行 `ROW_LEVELS`、mock 视图 level 条件同步更新
4. **内外漏洞级别筛选联动**：外层选中值经 `:level-filter` prop 传入 operations/index.vue → FilterPanel（`:level-options`）。外层未选 = 全量；勾选后列表仅展示对应级别漏洞（filteredRows 前置过滤），且内层筛选面板「漏洞级别」值选项收敛为对应几项

## 2026-11-27 变更（API 契约层）

5. **后端契约已提供**：api.md 20 接口契约落地为 `src/views/cve/vulnRepair/api.ts`（类型化调用层），落点由 `api/Vulnerability/` 调整为视图级（见「API 契约」节）；接口文档见 `apps/web-openlibing/api.md`
6. **列表/视图 UI 接入真实接口**（operations/index.vue）：
   - 列表为服务端分页查询（`queryRepairJobs`），视图侧栏 = 本地系统视图（systemView 枚举表达）+ 服务端保存视图（listRepairJobViews），视图 CRUD/置顶/排序全部走 API，成功后重载视图列表
   - 保存视图 filterJson 由前端序列化为 `{ filters: FilterCondition[] }`，选中视图未脏且无关键字时经 `viewId` 让服务端应用已保存筛选；脏/关键字态改显式条件下发
   - 行映射：cve_level→中文级别（Critical/High/Medium/Low/Unknown 互转）、taskStatus 经 options.taskStates 转文案、负责人由 ownerUserId 在 responsibleCandidates 中解析、创建人 user_login、影响版本 versions.join('/')、查看源CVE 跳 issue_url
   - 导出 `exportRepairJobs`（blob）→ `repair-jobs.csv` 本地下载
   - projectId 取 `useAppStore().projectInfo?.projectId`（store 为 string|number，统一转数字）；userId 取 `app.user?.userId`（store user 宽松类型已收窄）
   - **待对齐项**（用户 2026-11-27 决策「筛选项全走服务端，与后端再对齐」）：软件包/版本/负责人/创建人及 notContains/isEmpty 操作符暂以 `RepairJobQuery.filters` 原样透传，字段名以后端对齐结果为准；漏洞级别 levels 按中文↔Critical/High/Medium/Low/Unknown 互转，以联调实测为准；筛选值候选（软件包/版本/人员搜索下拉）后端暂无候选接口，仍为设计稿 mock
   - mock 数据 MOCK_VIEWS/MOCK_ROWS 已删除；系统视图改为 config.ts 的 SYSTEM_VIEWS 常量

## 2026-11-28 变更（联调优化 + 本期暂不上功能屏蔽）

7. **详情流程阶段接入接口**（2026-11-27，commit 9270eb517）：`GET {BASE}/{id}/workflow`（流程概览接口，追加于 api.md 20 接口之外）→ `getRepairJobWorkflow`；`mapWorkflowToStageCards` 映射五阶段卡片，负责人经 responsibleCandidates 解析为姓名，转交成功后同步刷新；MOCK_STAGES/PERSON_OPTIONS mock 已清除。场景状态机（design.md「4. 详情页场景状态机」）保留为渲染规则参考，实际以接口返回状态渲染
8. **修补作业列表体验优化**（2026-11-27/28）：内容列超长省略 + tooltip、Issue ID 跳转源 Issue、影响版本逗号分隔、漏洞级别 None 映射补全、任务状态筛选项改接口动态拉取（options.taskStates）；表格自适应 `tableMaxHeight`（ResizeObserver + window resize + 工具栏状态 watch 三时机测量可用空间，少量数据保持自然高度、大量数据仅表体内部滚动，表头/分页常驻可见）；视图侧栏增加加载态；列表/视图懒加载门控（仅首次激活拉取）
9. **切换项目自动退出详情**：`vulnRepair/index.vue` 引入 useAppStore，watch projectId 清空 detailRow 退出详情视图，复用 Operations 既有刷新逻辑（列表组件已有 projectId watch 重置筛选并刷新，缺口仅在详情视图不自动退出）
10. **外层「漏洞级别」筛选调整**（用户 2026-11-28 决策）：漏洞修补作业页签下隐藏外层扩展筛选行（`v-if="activeSubTab !== 'vulnFix'"`），仅 SLO 看板/预警看板使用；Operations 移除 `levelFilter` prop 与 `restrictedLevelOptions` 收敛逻辑，列表筛选完全以内层筛选/视图为准，buildQuery 不再叠加外层 levels
11. **催办功能本期暂不上**（2026-11-27）：UrgeDialog 引用链全部移除（detail/index.vue 引入/状态/onUrge/onUrgeSent、ProcessStage 透传、StageTimeline 去催办入口 + 已催办标记 + urge emit），组件文件保留本地；恢复步骤写在 detail/index.vue（UrgeDialog 占位处）与 StageTimeline.vue 模板注释中，三处文件需一起恢复
12. **转交功能本期暂不上**（2026-11-28）：详情页头部「转交」入口注释屏蔽；TransferDialog 组件与 candidates/jobVersion/onTransferred 转交逻辑全部保留，恢复时取消注释即可
13. **转交弹窗与操作历史交互优化**（commit 7217f6e2e + PR !949 review ff602e27d）：转交候选全量展示 atomgitId、不可转交项置灰并提示无项目权限；当前负责人展示与校验同源（统一 form.owner，随 props.owner 异步到达同步更新），缺失标红拦截提交；接收人下拉 filter-method 按姓名 + atomgitId 模糊搜索；操作历史弹窗改弹窗内 v-loading（API 层屏蔽全局 loading）+ 空态展示，拉取中不渲染空态避免 loading 遮罩下闪「暂无操作记录」

## 2026-11-30 变更（视图操作权限对齐接口契约 + 旧格式 filterJson 解析修复）

14. **视图操作权限与接口契约全面对齐**（api.md §9/§10/§11 权限口径）：前端唯一判定 `hasPermission = ownerId === currentUserId`（个人视图恒 true，公开视图仅创建人 true）
    - **复制入口放开**：契约 §11「把有权查看的视图复制为当前用户的个人视图」——权限基线是可见性而非所有权，ViewSidebar More 菜单「复制视图」禁用条件由 `canEdit`（所有者）放宽为仅系统视图（系统视图不渲染该菜单，实际恒可用）；`onCopyView` handler 原本只拦系统视图，不变
    - **更新当前视图入口收紧 + 提示**：契约 §9「更新时由所有者提供 id 和最新 version」——新增 `canUpdateCurrentView` computed（非系统视图且 `hasPermission !== false`），保存视图下拉对系统视图与他人公开视图均禁用；tooltip 按场景显示「系统默认视图只读，不可覆盖」/「公开视图仅创建人可更新」（el-tooltip 内包 span 方案规避 EP disabled 项 tooltip 不显示）
    - **重命名/删除禁用提示**：More 菜单「重命名」「删除」（他人公开视图禁用态）补 tooltip「公开视图仅创建人可操作」；`.dropdown-item-tip-trigger` 样式在 ViewSidebar 全局样式块独立定义（下拉 teleport 到 body，index.vue 的 scoped 样式跨组件不生效）
    - 其余操作核对结果：另存/新建（任何人可用）、置顶/拖拽排序（§12 preference 为每人独立展示偏好，无权限限制）、选中/临时筛选（所有可见者）均与契约一致，未改动
15. **appendPersonCondition 空人员条件守卫**：`IN / NOT_IN` 传空数组时契约语义为「不限制」（api.md §4），不生成 UI 条件。修复背景：旧版前端曾把整包查询体序列化进 filterJson（含 `systemView/viewId/keyword/pageNo` 等残留字段），其中 `owners:[] + ownerOperator:"IN"` 会被解析成空值条件，工具栏出现「负责人：」「创建人：」空标签（展示噪音，查询语义不受影响）；守卫后旧视图不再产生空标签，用户「更新当前视图」重存后 filterJson 即被重写为紧凑格式。`serializeFilterJson` 仅写 `levels/taskStates/owners/creators(+operator)/filters`（filters 为旧软件包/版本条件兜底，仅历史视图残留）
16. **视图用词统一「公开」**（用户确认 2026-11-30）：模块内用户可见文案不再混用「公开/公共」，统一为「公开」——ViewSidebar 新建入口 tooltip、NewViewDialog 弹窗标题与类型卡片、创建/另存成功 toast 共 5 处由「公共」改为「公开」，与侧栏分组头「公开视图（公共可见）」及权限提示文案（「公开视图仅创建人可操作/可更新」）对齐；分组头括号内「公共可见」为可见性补充描述保留

## 开放问题（需与后端/设计师确认）

### 已确认（2026-11-18 用户确认）

1. 筛选角标计数口径：**按条件字段组数计**（设计稿"4" = 3 组可见标签 + 折叠 1 组）
2. 「去催办」= **发送邮件**；「转交」= **修改 CVE 修复负责人**
3. 视图排序/置顶作用域：**组内**

### 待确认

1. 场景 2 第 4 张阶段卡标题疑似组件复用未改文案（按位置应为「CVE修复」），需设计师确认
2. 关联工单外链跳转目标（Gitee Issue）的数据来源
3. 「发布补丁」操作的交互细节与接口
4. ~~公开视图「有权限可操作」的权限标识待定~~（已确认 2026-11-30：`hasPermission = ownerId === currentUserId`；更新/重命名/删除仅所有者，复制仅需可见性，置顶/排序为每人独立偏好，见「2026-11-30 变更」节）
5. ~~全部 API 契约（后端暂未提供）~~（已解除：2026-11-27 后端已提供 20 接口契约，见「API 契约」节）

### 详情页实现补充待确认（2026-11-19，来自设计稿 #717:8227 解析）

6. 阶段详情表格设计稿 mock 疑似列错位（原始列「软件包/影响版本/修复版本/发布分支操作」在正式稿中呈现为「版本号/执行Tag/多架构发布/版本类型/修复状态/关联PR」，以正式稿为准实现，需与设计师确认两版关系）
7. 受影响分支「单条删除」确认文案与「批量删除」文案差异（当前统一为红底 ConfirmDialog「确定删除」）
8. 「添加受影响软件包」的软件包名称管理 / repo 源管理（设计稿 #1171:18502 / #1171:18503）入口未在详情页中出现，是否为独立维护入口待确认
9. 「查看openEuler SA安全公告」「关联PR」「去催办」「关联工单」四个外链跳转目标与接口
10. 详情页数据契约（阶段卡状态/受影响分支/软件包/历史操作动态）与列表行的关联关系；点击阶段卡切换「阶段详情（阶段名）」表格标题的交互是否保留（当前实现表格固定为「阶段详情 · CVE修复」）

## 催办漏洞处理弹窗（2026-11-24 新增，设计稿「去催办操作」1327-22448；**2026-11-27 本期暂不上**，UrgeDialog 保留本地未引用，以下规格供恢复时参考）

组件落点 `detail/components/UrgeDialog.vue`（600 宽，内容 el-form label-position top + rules 校验必填项，壳层样式同 TransferDialog：padding 0、圆角 10、header 20/24 + 底分隔线、body 16/24、footer 20/24）。**注意不用 `align-center`**：勾选未绑定成员后临时面板插入使弹窗高度变化，垂直居中重排会导致 select 位移而 popper 浮层不重算（EP popper 不监听布局变化），下拉与输入框分离；去掉后弹窗高度向下扩展，浮层自然贴合。

| 区块         | 关键值                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| ------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 弹窗头       | 标题 20px Medium #191919；「当前漏洞/当前阶段」标签 12px Medium #006BE6 / #E6F6FF 底、高 20、圆角 4（间距 12）                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| 催办对象     | el-select 多选（popper-class urge-person-popper）：容器高 32（padding 4 12）、#DCDFE6 描边圆角 4、聚焦/hover #006BE6；已选标签高 22 圆角 2 文字 12px（#label 插槽回显）：已绑定 #D9E9FB 底 #575D6C 字、未绑定 #FFF1D6 底 #FFCE85 描边 #FFA034 字 + 「（未绑定邮箱）」后缀（`:has(.person-tag.is-unbound)` 差异化）；下拉行高 32（padding 4 16、隐藏 EP 默认右侧对勾）自绘左侧复选 16×16 圆角 2（未选白底 #DBDBDB 描边 / 选中 #006BE6 白勾）；选项文字 14px #191919；未绑定项右侧橙标签「未绑定邮箱」（12px Medium #FFA034 / #FFF1D6 底、圆角 4、padding 0 8）                                                     |
| 表单 label   | el-form-item label 插槽自绘（`.form-label`）：文字 12px #191919、必填红星 14px #F5485F、间距 6（催办对象/通知方式带红星，催办说明无）；同时抑制 EP 自带 `::before` 星号避免重复                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| 校验错误反馈 | el-form-item `#error` 插槽自绘（`.form-error`）：红圆白叉 icon 16 + 2px 间距 + 文案 12px #F5485F（与临时邮箱错误反馈同规格，设计稿状态1）；select 错误描边 #F5485F。**注意**：EP 2.13 的 `#error` 插槽内容不经过自带 `.el-form-item__error`（absolute）容器，需在 `.form-error` 上自行 absolute（top 100% 于 content）定位，且 is-error 时 form-item margin-bottom 需加大（30px）避免与下个字段重叠                                                                                                                                                                                                               |
| 通知方式     | 两复选（站内信提醒/邮件通知，默认全勾），复选框 16×16 圆角 2、行距 6，勾选态 = #0062D1 底 + 设计稿 Union 白勾（10×7 data URI 替换 EP 默认勾，颜色 !important 强制）+ label 14px #191919                                                                                                                                                                                                                                                                                                                                                                                                                           |
| 临时邮箱面板 | #FAFAFA 底 #DCDFE6 描边圆角 4、padding 16、行距 8、下方与「催办说明」间距 16；warning-outline 图标 16（**#006BE6 圆环轮廓 + 同色叹号**，设计稿组件 613:996 原样 SVG，非橙色实心）+ 标题 12px #191919；成员行：名 12px #000000 宽度自适应不换行（顶部与输入框首行对齐）+ 邮箱输入高 32（placeholder「请输入工作邮箱（需包含@域名）」#86909C）+ 提示 12px #86909C「留空将跳过该成员邮件发送（仍会发送站内信）」（输入与提示 gap 4）；校验态：错误 #F5485F 描边 + 红字「请输入格式正确的邮箱地址（需包含@域名）」、有效 #41CF79 描边 + 绿字「格式有效」（反馈 icon 16 + 2px 间距，与 TransferDialog 错误态规格一致） |
| Footer 按钮  | **居中、间距 8**（公共 ConfirmDialog 弹窗规范优先于设计稿 space-between 字段的左对齐误读）；规格同公共 ConfirmDialog 规范：min-width 80×高 32、padding 0 12、14px/500；主按钮 #006BE6（hover #4E99EF / active #0062D1 / 禁用 #99C4F5）、次按钮白底 #E5E7EB 描边 #575D6C 字（hover #F1F7FE 底 #BED8F9 描边 #026CE6 字）                                                                                                                                                                                                                                                                                            |
| 催办说明     | textarea 高 72、13px、预填默认文案（漏洞编号 + 阶段名动态填充）；字数统计 12px #575D6C 右对齐置于输入框下方（N/1000）                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| 已催办标记   | 阶段卡标题旁（remind-link 之后、状态标签之前）：#E9EEF5 底、圆角 2、padding 0 4、灰勾 icon 16（#A8ABB2）+ 文案 14px Medium #A8ABB2（设计稿 1327:22109）                                                                                                                                                                                                                                                                                                                                                                                                                                                           |

状态流（设计稿三 frame）：默认 → 选中未绑定邮箱成员（面板出现）→ 临时邮箱校验错误（状态1）/ 有效（状态2）→ 发送成功（阶段卡「已催办」标记 + 成功 toast）。
