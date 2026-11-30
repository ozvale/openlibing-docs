# 实现任务清单：漏洞修补-漏洞修补作业

> 接口契约已于 2026-11-27 提供（`apps/web-openlibing/api.md`，20 接口），列表/视图/详情流程阶段已接入真实接口、mock 已移除；剩余待接入项按下方任务清单执行。

## 任务分解

### 0. 需求与契约对齐（阻塞项）

- [x] 与后端确认 API 契约清单：2026-11-27 已提供（`apps/web-openlibing/api.md`，20 接口，映射见 design.md「API 契约」节）
- [ ] 与设计师确认开放问题 6 项（design.md「开放问题」），重点是角标计数口径与场景 2 阶段卡文案
- [ ] 确认公开视图权限标识 ~~待确认~~（2026-11-30 已确认并落地：hasPermission = ownerId === 当前用户，见 design.md「2026-11-30 变更」节 14；邮件通知邮箱来源确认随功能 2026-11-23 暂缓：GitCode 认证邮箱接口）

### 1. API 契约层（接口确认后）

- [x] `views/cve/vulnRepair/api.ts`：20 接口类型化调用层（2026-11-27 落地，落点由 `api/Vulnerability/` 调整为视图级，见 design.md「API 契约」节；导出 blob；验证码/通知/催办/站内提醒/投递状态随契约一并落地）。验证：eslint 通过；vue-tsc 无本次改动引入的新增报错
- [x] 列表/视图 UI 接入真实接口（2026-11-27）：服务端分页查询 + 视图 CRUD/置顶/排序 + options 加载 + 导出 CSV 下载 + 查看源CVE（issue_url）；mock 数据（MOCK_VIEWS/MOCK_ROWS）已删除。验证：eslint 通过；vue-tsc 无本次改动引入的新增报错
- [ ] （待对齐）筛选条件全量透传字段：软件包/影响版本/负责人/创建人及 notContains/isEmpty 操作符的后端字段名与语义（前端暂以 `RepairJobQuery.filters` 原样透传，用户与后端对齐后修正字段名）
- [ ] （待对齐）漏洞级别 levels 值域：前端按 Critical/High/Medium/Low/Unknown 与页面中文互转，以联调实测为准
- [ ] （待对齐）筛选值候选（软件包/版本/人员搜索下拉候选值）：后端暂未提供候选接口，仍为设计稿 mock（config.ts）
- [ ] `api/Vulnerability/url.ts` / `api.ts` 原方案废弃，不再执行

### 2. 工作台骨架与视图侧栏

- [ ] `operations/index.vue`：左右两栏（侧栏 280px + 内容区），挂载到 vulnRepair/index.vue 的 vulnFix 面板
- [ ] `vulnRepair/index.vue`：页签级扩展筛选行（漏洞级别多选，2026-11-28 起仅 SLO 看板/预警看板页签展示，vulnFix 页签隐藏；例外条例单选已按 2026-11-23 需求移除；VulnTabBar 回归纯页签栏组件）+ projectId watch 切换项目自动退出详情
- [ ] `ViewSidebar.vue`：三组视图（系统/个人/公开）+ 分组头（sort/plus 图标 + tooltip）+ 选中态（蓝字加粗；8px 橙点为未保存脏标记，仅筛选修改未保存时显示）
- [ ] 视图行 More 菜单：重命名/复制视图/删除（红字），权限规则（2026-11-30 对齐接口契约：重命名/删除仅所有者可操作，他人公开视图禁用 + tooltip「公开视图仅创建人可操作」；复制仅需可见性——他人公开视图可复制，仅系统视图不可复制且系统视图不渲染该菜单；邮件通知菜单项随功能 2026-11-23 暂不上）
- [ ] 视图操作：行内重命名、复制（_副本 + 进入视图 + alert）、删除（ConfirmDialog 450 宽）、排序态（拖动占位 + 插入线 + 完成提示条；「完成」仅退出排序模式无提示语，点击排序组外任意区域等效退出；分组内视图不足 2 个时排序入口禁用置灰 + tooltip「至少需要 2 个视图才能调整排序」，2026-11-30 补充）、置顶/取消置顶（均限排序态内执行；已置顶行点击实心图钉弹出「取消置顶」单项菜单）
- [ ] `NewViewDialog.vue`：新建个人视图（名称 20 字内）

### 3. 筛选系统

- [ ] `FilterPanel.vue`：条件行（序号徽标 + 连接词 当/且 + 字段/操作符/值 + 删除）；「+ 添加」为条件行下方独立一行（左对齐），底栏仅确定/重置（右对齐）；字段-操作符联动（负责人「为空」禁用值框）
- [ ] `FilterPanel.vue` 内外级别联动~~已移除~~（2026-11-28）：原 `levelOptions` prop 收敛逻辑随外层筛选行在 vulnFix 页签隐藏一并移除，FilterPanel 直接使用全量 `levelOptions`
- [ ] `FilterValueSelect.vue`：多字段搜索面板（模糊搜索 + 已选计数 + 清空已选；底部行「全选」居左与「确定/重置」居右两端分布）；漏洞级别/任务状态彩色标签复选
- [ ] `FilterTags.vue`：筛选标签回显（虚线边框、字段名全显 + 值最多展示 2 个超出收纳为 +N、单删、单行不换行）+ 超 3 组折叠「+N 项」浮层；点击标签回开筛选面板修改
- [ ] 工具栏状态流转：角标计数（灰 0 / 蓝 N）、还原筛选、保存视图按钮显隐（四种状态见 design.md）
- [ ] 过滤搜索框（漏洞编号/Issue ID）接入列表查询

### 4. 保存视图

- [ ] 「保存视图」下拉（更新当前视图：系统视图禁用「系统默认视图只读，不可覆盖」+ 他人公开视图禁用「公开视图仅创建人可更新」（2026-11-30 对齐 §9 所有者更新契约）/ 另存为新视图）
- [ ] `NewViewDialog.vue`（saveAs 模式）：标题「另存为新视图」、名称预填「当前视图名_new」（20 字）+ 类型卡片单选（个人/公开）+ 保存/取消
- [ ] 存为新视图后状态切换（新视图置顶选中、按钮区仅剩导出）

### 5. 邮件通知（**2026-11-23 本轮暂不上**，组件保留本地）

- [ ] `EmailNoticeDialog.vue`（已实现，保留本地未引用）：接收邮箱单选（GitCode 认证/自定义；同步账号邮箱成功后按钮切换「已同步最新邮箱」+ 对勾，无 toast）+ 推送机制（定时：天数+时间；增量：两复选）+ 推送内容说明 + Footer 三按钮。恢复时在 operations/index.vue 引入并在 ViewSidebar 监听 notice/noticeCancel 事件
- [ ] `EmailVerifyCode.vue`（已实现，保留本地）：验证码 6 状态流（初始/格式错误/倒计时/核验中/错误清空重输/通过）；「更换邮箱」为通过态操作（点击恢复可编辑并全选原邮箱）
- [ ] 已开启态（随功能 2026-11-23 暂不上）：视图名「定时/增量」标签 + tooltip；取消二次确认（红底确定取消）

### 6. 列表与分页

- [ ] `config.ts`：9 列配置 + 级别/状态枚举色值映射（遵循 UI 规范色板；级别枚举 2026-11-23 更新为 致命/高危/中危/低危/无，色值按设计稿 1327:20865）
- [ ] 表格渲染：漏洞编号蓝链接跳详情、级别标签排序、操作列（2026-11-24 按需求仅保留「查看源CVE」外链占位，行级转交/去催办 More 入口已移除，详情页内仍保留）
- [ ] 分页：共 N 条 + 条数选择（默认 10）+ 跳页
- [ ] 导出（blob 下载）+ 接口异常统一走 HTTP 拦截器提示

### 7. CVE 详情页（2026-11-19 已实现，UI 与本地交互完成、mock 数据占位）

> 实际实现与最初任务分解的差异：详情为**页签内容区视图替换**（非独立路由页）；目录落点 `vulnRepair/detail/`（非 `operations/detail/`）；阶段详情表格按正式设计稿 #717:8227 为「受影响分支」平铺表（非按发版分支分组）。差异原因与待确认项见 design.md「详情页实现补充待确认」。

- [x] 承载与入口：`operations/index.vue` goDetail emit `detail` → `vulnRepair/index.vue` `detailRow` 状态切换 `CveDetail`；面包屑「漏洞修补作业 > CVE-xxx 详情」+ 返回箭头；切换二级页签退出详情（设计稿：顶部筛选行与二级页签保留）
- [x] `detail/config.ts`：详情域类型（StageCard/BranchRow/PackageRow/HistoryRecord）、mock 数据、流程阶段状态色板 `STAGE_STATUS_TAG`（绿/蓝/橙/红/灰，未收录回退灰）
- [x] `detail/index.vue`：标题栏（编号 24px + 级别/状态标签 + 查看操作历史/转交文字按钮）+ 字段行（关联工单绿链/抓取时间/负责人/创建人）+ 内容 Tab（13px 小字，选中蓝指示条）
- [x] `StageTimeline.vue`：CVE 修复流程 5 阶段横向卡片（gap 16 + 卡间连接线贯穿 icon 行）+ 当前阶段蓝描边 + 4 场景状态机色板渲染（~~mock 为主稿场景~~ 2026-11-27 已接入 /workflow 接口渲染）；「去催办」入口与「已催办」标记已随催办功能 2026-11-27 暂不上移除（样式保留）
- [x] `ProcessStage.vue`：阶段详情 · CVE修复受影响分支表格 8 列 + SA 公告链接占位 + 添加/编辑/删除；「添加受影响分支」主按钮位于区块标题栏正下方左对齐（上下各 12px，2026-11-20 对齐）
  - 2026-11-23 本轮需求暂不上：阶段详情区块抽为独立组件 `StageDetail.vue` 保留本地未引用，ProcessStage.vue 仅保留修复流程时间线（恢复时直接引入即可）
- [x] `BaseInfo.vue`：基本信息 5 字段（灰底描边卡片内堆叠 label+值结构、icon #86909C，CVSS 18px 绿）+ 概要 + 软件包信息表 9 列 + 添加/删除（2026-11-20 设计稿对齐）
  - 2026-11-23 本轮需求暂不上：软件包信息区块抽为独立组件 `PackageInfo.vue` 保留本地未引用，BaseInfo.vue 保留基本信息 + 概要；detail/index.vue 失效的 resetSelection ref/watch 已同步清理
- [x] `BatchBar.vue` + `BatchEditDialog.vue`：批量操作条两变体（分支含批量编辑属性 / 软件包仅批量删除）；批量编辑属性 760 双面板穿梭（4 字段勾选 + 逐字段赋值）
- [x] `BranchDialog.vue`（480 添加/编辑双模式）/ `PackageDialog.vue`（480 七表单项）/ `TransferDialog.vue`（600 作用范围单选卡片 + 通知选项 + 右置按钮）/ `HistoryDialog.vue`（600 时间线富文本）
  - 2026-11-20 设计稿对齐：BranchDialog 5 表单项全部必填、执行Tag 与多架构发布同行并排（116px）、外框 1px #C7C7C7 描边、Footer 左对齐；PackageDialog 6 项必填（spec名称除外）、测试repo类型改内联圆形复选框（16×16、选项间距 16px）、Footer 左对齐，未填保存即时标红
- [x] 删除确认统一公共 ConfirmDialog danger（450 宽，红底「确定删除」）
- [x] 接口接入（部分，2026-11-27/28）：详情流程阶段（`GET {BASE}/{id}/workflow`，五阶段映射渲染，负责人经候选人解析姓名，转交后刷新）、操作历史（getRepairJobHistory，弹窗内 v-loading + 空态）、转交（transferRepairJob 逻辑保留但入口 2026-11-28 注释屏蔽）；分支/软件包 CRUD、批量编辑、SA 公告/PR/工单外链仍待后续接入
- [ ] 场景状态机联调收尾：分支/软件包/批量编辑接口接入；点击阶段卡切换「阶段详情（阶段名）」交互待确认是否保留

### 11. 2026-11-28 本轮调整（已完成，commit 9270eb517 / 7217f6e2e / ff602e27d / 476f6ed6c）

- [x] 修补作业列表体验优化：内容列超长省略 + tooltip、Issue ID 跳转源 Issue、影响版本逗号分隔、漏洞级别 None 映射补全、任务状态筛选项改接口动态拉取
- [x] 表格自适应 max-height（ResizeObserver + window resize + 工具栏状态 watch）：大量数据仅表体内部滚动，表头/分页常驻可见，页面不再被拉长
- [x] 视图侧栏加载态 + 列表/视图懒加载门控（仅首次激活拉取）；清除负责人/创建人/流程阶段 mock（PERSON_OPTIONS/MOCK_STAGES）
- [x] 切换项目自动退出漏洞修补详情视图（vulnRepair/index.vue watch projectId 清空 detailRow）
- [x] 外层「漏洞级别」筛选调整：漏洞修补作业页签隐藏外层筛选行（`v-if="activeSubTab !== 'vulnFix'"`），Operations 移除 levelFilter prop / restrictedLevelOptions / buildQuery 外层 levels 叠加，筛选完全以内层为准
- [x] 催办功能本期暂不上（2026-11-27）：UrgeDialog 引用链全部移除、组件保留本地，恢复步骤见 detail/index.vue 与 StageTimeline.vue 模板注释
- [x] 转交功能本期暂不上（2026-11-28）：详情页头部「转交」入口注释屏蔽，TransferDialog 及转交逻辑保留
- [x] 转交弹窗与操作历史交互优化：候选全量 atomgitId + 不可转交置灰提示、当前负责人 form.owner 同源校验、接收人 filter-method 模糊搜索（姓名 + atomgitId）、操作历史弹窗内 v-loading + 空态（拉取中不渲染空态）
- [x] 验证：eslint 通过；vue-tsc 无本次改动引入的新增报错

### 12. 2026-11-30 本轮调整（视图权限对齐接口契约 + 旧格式解析修复，已完成，本地未提交）

- [x] 复制入口放开（契约 §11「有权查看即可复制」）：ViewSidebar「复制视图」禁用条件由 canEdit（所有者）放宽为仅系统视图（系统视图不渲染该菜单，实际恒可用）
- [x] 更新当前视图入口对齐契约 §9（仅所有者可更新）：新增 canUpdateCurrentView computed，保存视图下拉对系统视图与他人公开视图均禁用；tooltip 区分「系统默认视图只读，不可覆盖」/「公开视图仅创建人可更新」
- [x] 重命名/删除菜单项禁用态补 tooltip「公开视图仅创建人可操作」（el-tooltip 内包 span 方案）；.dropdown-item-tip-trigger 样式在 ViewSidebar 全局样式块独立定义（teleport 跨组件 scoped 不生效）
- [x] appendPersonCondition 空人员条件守卫：IN/NOT_IN + 空数组按契约「不限制」跳过，旧格式 filterJson（整包查询体残留 owners:[] + IN）不再解析出「负责人：」「创建人：」空值标签
- [x] 排查确认无需改动项：另存/新建（任何人可用）、置顶/拖拽排序（§12 每人独立偏好）、选中/临时筛选（所有可见者）、onDeleteView 前置守卫（菜单已禁用 + 后端 403 兜底）
- [x] 排序入口空态禁用（2026-11-30 补充，设计方案未覆盖的边界）：分组内视图不足 2 个时排序图标置灰（#C9C9C9、not-allowed）+ tooltip「至少需要 2 个视图才能调整排序」，startSort 兜底拦截；ViewSidebar.vue + 本文件第 2 节排序态描述同步更新
- [x] 视图用词统一「公开」（2026-11-30 用户确认）：新建入口 tooltip「新建公开视图」、NewViewDialog 标题/类型卡片、创建/另存成功 toast 共 5 处由「公共」改「公开」，与分组头及权限提示文案对齐；分组头「公开视图（公共可见）」描述保留
- [x] 验证：eslint 通过

### 8. 验证

- [ ] eslint 通过；关键交互自测（工具栏四态、视图操作全链路、验证码状态流、详情页场景渲染）
- [ ] Playwright e2e：视图切换/筛选生效回显/保存视图流程（按 playwright-e2e skill 规范）

### 9. 2026-11-23 本轮调整（已完成，本地未提交）

- [x] 移除例外条例筛选：`vulnRepair/index.vue` 删除例外条例模板/状态/样式与 `Check` 图标引用，扩展筛选行仅保留漏洞级别多选
- [x] 阶段详情/软件包信息暂缓：抽为 `StageDetail.vue` / `PackageInfo.vue` 保留本地、取消引用；ProcessStage/BaseInfo/detail index 同步精简（见任务 7 标注）
- [x] 漏洞级别枚举改为 致命/高危/中危/低危/无：`LEVEL_OPTIONS` 色值按设计稿标签组件 1327:20865 确认（无=#86909C），`LEVEL_RANK`/mock 数据/mock 视图条件同步更新
- [x] 内外漏洞级别筛选联动：外层 `:level-filter` → operations `restrictedLevelOptions` → FilterPanel `:level-options` 选项收敛；`filteredRows` 前置过滤列表数据（外层未选 = 全量）
- [x] 验证：eslint 通过；vue-tsc 无本次改动引入的新增报错
- [x] 「查看openEuler SA安全公告」归属 CVE 修复流程模块（2026-11-23 需求恢复）：挂载 StageTimeline.vue 标题栏右槽（样式沿用原 SA 链接按钮规格 EL-7ff3d98c），StageDetail.vue 同步移除该入口避免恢复引入时重复
- [x] 移除邮件通知内容与展示（2026-11-23 本轮暂不上）：ViewSidebar.vue 移除视图名「定时/增量」标签+tooltip、「邮件通知/取消邮件通知」菜单项、notice/noticeCancel 事件与相关样式；operations/index.vue 移除 EmailNoticeDialog 引用与通知逻辑段；config.ts 移除 NOTICE_LABEL、VulnView.notice 字段与 mock 示例；EmailNoticeDialog.vue / EmailVerifyCode.vue 组件保留本地未引用（EmailNoticeDialog 以本地 NoticeView 扩展类型自持回显数据），恢复时按任务 5 标注重新接入

### 10. 催办漏洞处理（2026-11-24 已实现；**2026-11-27 本期暂不上**，UrgeDialog 保留本地未引用，恢复时按下列已达成项直接恢复引用链）

- [x] `detail/components/UrgeDialog.vue`（新建，600 宽，内容 **el-form** label-position top + rules 校验）：弹窗头「催办漏洞处理」+ 当前漏洞/当前阶段蓝标签；催办对象 **el-select 多选**（#label 插槽自定义标签：已绑定 #D9E9FB / 未绑定 #FFF1D6+#FFCE85 描边橙字标签；下拉项自绘左侧复选 + 「未绑定邮箱」橙标签，popper-class urge-person-popper 隐藏 EP 默认右侧对勾）；通知方式复选（站内信提醒/邮件通知，默认全勾，选中 #0062D1）；催办说明 textarea 预填默认文案 + 1000 字计数；Footer 按钮居中、间距 8（同公共 ConfirmDialog 弹窗规范，design.md UrgeDialog 节为最终口径）；el-form rules 必填校验（对象必选）+ 临时邮箱格式校验 + 成功 toast
- [x] 临时补充接收邮箱面板：未绑定成员被选中且勾选邮件通知时出现（#FAFAFA 底）；逐成员邮箱输入（占位「请输入工作邮箱（需包含@域名）」+「留空将跳过该成员邮件发送（仍会发送站内信）」）；格式双态校验（错误 #F5485F / 有效 #41CF79，正则与 EmailNoticeDialog EMAIL_REG 口径一致）
- [x] `detail/config.ts`：新增 `UrgePersonOption` / `URGE_PERSON_OPTIONS`（mock，未绑定邮箱成员 email 留空）
- [x] `StageTimeline.vue`：「去催办」改为 emit `urge(stageName)`（原 ElMessage 占位移除）；新增 `urgedStages` prop 渲染阶段卡「已催办」灰标记（#E9EEF5 底 + #A8ABB2 灰勾文案，设计稿 1327:22109）；「去催办」入口与「已催办」互斥（催办后不再展示去催办链接）；蓝色信息图标属于「去催办」入口（775:2265），催办后随入口一起消失
- [x] `ProcessStage.vue`：urgedStages 透传 + urge 事件转发
- [x] `detail/index.vue`：承载 UrgeDialog（urgeVisible/urgeStage/urgedStages 状态），发送成功维护已催办阶段集合
- [ ] 接口接入：催办对象候选查询（含邮箱绑定状态）、催办发送 API（落点 `views/cve/vulnRepair/api.ts`，复用 remindRepairJob；UrgeDialog onConfirm 与 config mock 处 TODO 占位）
