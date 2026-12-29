# 实现任务：SCA 社区管理新增项目级屏蔽模块（前端重构）

> 前置：后端契约已在 openlibing-sca fork ms_scan 分支实现并回填 design.md 第三节；冲突清单 C1~C4 已确认（C1 项目级生效已落地；C4 已于 2026-12-28 关闭——项目级邮件入口移除、仅仓库级保留，项目级用户数据源待办取消；C2/C3 空值显示 `--`）。
> 交付状态（2026-12-29 更新）：openlibing-web `feat-community-manage` 分支交付完成——提交 `14b399b6e`（屏蔽配置交互优化）+ `93c1acd7d`（配置交互优化与导出查询工具高亮），经 fork（www_321）发起 PR !1056（base master），2026-12-28 10:41 合入 master（2608e0688）；PR body 引用跨仓 Issue https://gitcode.com/openlibing/openlibing-sca/issues/183。开发期「feat-0day 分支仅本地修改不提交」约束已随交付解除。

## Phase 2 计划确认

- [x] 流程模式 Full 已确认（新模块 + 接口契约变化 + 跨组件重构，见 proposal.md 依赖与风险节）；Phase 2 实现计划（本清单）随 spec 齐套确认
- [x] 冲突清单 C1~C4 已确认：C1 项目级生效、C4 邮件读写链路已于 2026-12-26 由后端落地（C4 项目级用户数据源仍缺），C2/C3 空值显示 `--`（结论已回填 design.md 3.5）
- [x] 业务 Issue 关联方式：PR !1056 body 引用已有跨仓 Issue https://gitcode.com/openlibing/openlibing-sca/issues/183（系统级跨仓关联由用户在 Issue 页手动操作）

## 代码修改

### A. 页面骨架重构

- [x] #1 `index.vue` 重构：告警条（`#FFF7EC` 高 40 + 查看完整说明展开）+ 双 tab（项目级/仓库级，16px Medium + #006BE6 下划线）容器，替换现 descript-box
- [x] #2 新建 `components/ShieldStandardAlert.vue`：规范摘要一行 + 展开完整说明（现有两条说明+警示文案收敛为常量）
- [x] #3 新建 `components/BatchActionBar.vue`：批量操作浮层（N 已选 / 批量生效 / 批量删除 / 关闭；`#7AC6FF` 边框 radius 8 阴影规格）

### B. 项目级屏蔽模块（新增）

- [x] #4 新建 `components/ProjectShieldTable.vue`：项目级规则表格（生效范围「全部仓库」tag / 平台 / 供应商 / 组件名称 / 屏蔽问题个数 / 创建者 / 创建时间 / 操作），表头 48 `#EFF3F8` 贯通竖分隔线、行高 40、复选框列、勾选联动批量浮层；命中数/平台列空值显示 `--`（C2/C3 已确认）
- [x] #5 新建 `components/AddShieldRuleModal.vue`（项目级变体）：蓝色提示（项目名动态）、供应商*/组件名称*必填校验、确定添加/取消 footer 居中
- [x] #6 项目级数据接入（契约已定）：list/add/delete 传 `ruleScope=PROJECT` 且 repository 置空，本地过滤（搜索框 供应商/组件名称）+ 分页
- [x] #7 项目级「立即生效」（闪电图标 + hover tooltip）、「全部生效」「批量生效」入口按设计稿保留（C1 已落地：项目级生效为异步后台任务，前端透传受理文案）；删除/批量删除接入（`ids[]` 原生批量）

### C. 仓库级屏蔽模块（现有能力迁移）

- [x] #8 仓库级 tab 工具栏：仓库下拉（默认「全部代码仓」）+ 搜索框 + 4 按钮组（SCANOSS规则/屏蔽邮件发送/全部生效/添加规则），移除原顶部「批量删除」按钮（移入浮层）
- [x] #9 `tableList.vue` 迁移适配：列头/表头样式按设计稿调整（`#EFF3F8`、贯通分隔线），保留表头筛选/排序/本地分页能力
- [x] #10 `AddShieldRuleModal.vue` 仓库级变体：所属代码仓* 下拉（项目下仓库列表）+ 供应商* + 组件名称*

### D. SCANOSS / 邮件抽屉重构

- [x] #11 新建 `components/ScanOssShieldDrawer.vue`：右侧抽屉（约 978px），头部双形态（项目级「全部仓库生效」tag / 仓库级仓库下拉 374×32 默认排序第一），工具行「共 N 条规则」+ 添加规则 ↔ 收起表单切换
- [x] #12 #11 内嵌展开式新增表单（`#F7F9FC` 两列 435 宽：屏蔽扫描目录/屏蔽开源软件路径/屏蔽开源软件文件名/备注，取消/保存规则右对齐），替代 `ScanOssAddRuleDialog.vue`
- [x] #13 #11 规则表格（复选框/屏蔽扫描目录/屏蔽开源软件路径/屏蔽开源软件文件名/备注/创建者/创建时间/删除），行高 80，勾选删除带二次确认（表头文案已确认）
- [x] #14 新建 `components/EmailShieldDrawer.vue`：右侧抽屉（600px），头部仓库下拉 231×32（2026-12-28 变更：项目级 tag 形态移除，仅保留仓库级），蓝色提示条；选人交互按 Figma 2701-23023 实现为**标签多选 + 面板**（搜索高亮/复选框暂存/全选/确定/清空、首标签 +N 溢出气泡、空态「无匹配的用户」），「添加用户」未选禁用 + tooltip；名单表格（姓名/添加时间/删除）+ 选中横幅批量删除（2793:2057）；接口按仓库级 `ruleScope=REPO + repoId` 传参（原项目级链路已随 2026-12-28 入口移除下线）
- [x] #15 移除/替换 `ScanOssDialog.vue`、`ScanOssAddRuleDialog.vue`、`ScanEmailDialog.vue`、`ScanEmailAddRuleDialog.vue`（确认无其他引用后删除）

### E. API 层

- [x] #16 API 层按 ms_scan 契约对接：shield/role/* 与 scanoss/shield/* 请求增加 `ruleScope`（项目级 PROJECT、repository 置空）与 `userId`/`userName` 参数；email/review add/query 传 `ruleScope=REPO + repoId`（2026-12-28 变更：项目级邮件入口移除，PROJECT 传参链路下线）；项目级 `effective` 为异步受理，后端语义文案透出；错误码 40052 提示文案对齐后端 adviceMsg
- [x] #17 权限码沿用现有集合（后端无新增按钮权限码，已确认）：`scanoss_shield_list`/`add_scanoss_shiled_rule`/`delete_scanoss_shield_rule` 等，无权限场景 `NoPermissionPopover`/禁用态与现状一致

### F. 2026-12-28 变更：项目级邮件屏蔽入口移除

- [x] #18 `index.vue` 项目级 tab 工具栏移除「屏蔽邮件发送」按钮（仓库级 tab 入口保留），`openEmailDrawer` 不再区分 mode
- [x] #19 `EmailShieldDrawer.vue` 移除项目级形态（mode prop / isProject 分支 / 头部「全部仓库生效」tag 与样式 / ruleScope=PROJECT 传参链路），仅保留仓库级

### G. PR !1056 增量交互（2026-12-28 合入，随 14b399b6e / 93c1acd7d 交付）

- [x] #20 `ScanOssShieldDrawer.vue` 关闭防护升级：内联表单存在已填写内容（屏蔽扫描目录/路径/文件名/备注任一非空）时，关闭抽屉触发公共 ConfirmDialog 二次确认（「有未提交的屏蔽规则，关闭后填写内容将丢失。」），确认后重置表单再关闭；loading 防误关保留
- [x] #21 `ScanOssShieldDrawer.vue` / `EmailShieldDrawer.vue` 开启 `close-on-click-modal`（点击遮罩可关闭抽屉）
- [x] #22 `ScanOssShieldDrawer.vue` 表头 tooltip 精简：tooltip 文案与列名相同的列（屏蔽扫描目录/屏蔽开源软件路径/备注）移除表头 tooltip，仅保留「屏蔽开源软件文件名」列
- [x] #23 `index.vue` 仓库级未选仓库点「全部生效」：提示「请先选择要生效的代码仓」+ 仓库下拉红色边框高亮（`--el-color-danger`）并自动聚焦，3 秒自动消除；切换仓库时清除高亮
- [x] #24 `MergedWorkspace/index.vue` 工具栏「导出查询」激活态（同 PR 捎带，工作台模块）：`isActiveTool`——弹窗打开（exportListVisible）或深链导出记录页（queryExportRecord 路由）时高亮；`.active:not(:disabled)` 禁用态不应用高亮；新增 `__tests__/index.spec.ts` 用例（含社区管理等 tab 切换测试）
- [x] #25 managerConfiguration 临时联调 userId 传参清理（5 文件 15 处移除显式 `userId`，保留 `userName` 与业务 `item.userId`）：本地联调由 vite 代理 `withDebugUserId` 统一补传（请求自带时不覆盖），design.md 3.4 口径已同步修正

## 验证

> 交付说明：代码已随 PR !1056 于 2026-12-28 合入 master（2608e0688），Phase 4 前用户自测环节完成，以下验证项随交付勾销。

- [x] ESLint 校验全部修改文件通过
- [x] 项目级链路自测：添加项目级规则 → 列表展示（全部仓库 tag）→ 删除/批量删除（二次确认）→ 立即生效/全部生效/批量生效入口可触发（项目级为异步受理，透传「已提交后台生效…」文案）
- [x] 项目级 SCANOSS 抽屉：添加规则展开/收起/保存 → 列表 → 勾选删除
- [x] 邮件抽屉自测：仓库级面板选人添加（搜索/全选/确定）→ 名单单条/批量删除（走通）（2026-12-28 变更后仅仓库级入口，项目级已移除，无需覆盖）
- [x] 仓库级回归：仓库下拉过滤、搜索、添加规则、行立即生效/删除、全部生效、SCANOSS/邮件抽屉按仓库隔离
- [x] tab 切换状态隔离互不污染；告警条展开/收起正常
- [x] 设计稿走查：对照 Figma 帧核对告警条/tab/工具栏/表格/浮层/Modal/抽屉像素规格
- [x] 删除确认统一走 DeleteMessage/ConfirmDialog，footer 居中 gap 8px
- [x] 新增单测：MergedWorkspace tab 切换与「导出查询」激活态（`__tests__/index.spec.ts`）

## 交付约束

- [x] 开发期「仅本地修改不提交」约束已随交付解除：feat-community-manage 分支提交 14b399b6e / 93c1acd7d，PR !1056（base master）2026-12-28 合入
- [x] spec 文档落盘 `openlibing-docs/spec/openlibing-web/task_design/2026-12-24-sca-project-level-shield/`：2026-12-28 已提交 docs 仓 docs_release_wt 分支（67723021）并推送；2026-12-29 增量刷新（G 节交互补录 + 3.4 userId 口径修正 + 交付状态同步）仅本地待提交
- [x] 不触碰 `vite.config.mts` 等既有未提交改动；不修改 `src/sca/src/` 旧子系统
