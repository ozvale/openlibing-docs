# 实现任务清单

> **状态（2026-12-29 刷新）**：任务 1~7 已实现并合入 openlibing-web master（PR !1041 2026-12-24 + !1052 2026-12-26，及后续增强 commit `1c3a2d1a0`/`67c3552f8`/`1a3bf063f`）；任务 8（2026-12-28 分支表格卡）、任务 9（2026-12-29 无效漏洞止于步骤 1）为本地已实现**未提交**增量，待用户自测后提交 commit 并走业务 PR。实现期多处口径变更已就地标注：支持版本 `supportVersionList` 多选（任务 3）、分析分支常显必填（任务 6）、监管反馈富文本（任务 6）、无效漏洞流程前移终止（任务 9）。

## 任务分解

### 1. API 契约层（先行，联调唯一调整点）

- [x] `api/Vulnerability/url.ts`：新增 8 个接口 URL 常量（版本下拉候选、软件包关联责任人、漏洞自检、查询评审详情、导出评审清单、上传会议纪要、下载会议纪要、保存 NVD 状态），路径见 design.md API 契约节（以后端接口文档为准）
- [x] `api/Vulnerability/api.ts`：新增对应请求函数（导出/下载类配置 `responseType: 'blob'`，`blob.type === 'application/json'` 时解析 JSON 错误提示）

### 2. 待提交列表自检功能

- [x] `config.ts`：`toBeSubmittedColumns` 操作列新增"自检"按钮（fnName `handleSelfCheck`、auth `vuln_draftBox:submit`），操作列宽 150 → 200
- [x] 新增 `selfCheckDialog.vue`：el-dialog（dialog-common）+ 两列表格（自检项含问号 tooltip / 是否齐全勾选框）+ 确定/拒绝/取消三按钮
- [x] `toBeSubmitted.vue`：functionsMap 新增 `handleSelfCheck`，引入自检弹窗组件并传入当前行数据
- [x] 确定事件：未勾选项 `confirmDialog.warning` 二次确认 → 调用 `POST /selfCheck/draftBox`（`checkResult='1'`，`checkItems` 传编码数组，接口内置通知邮件）→ 调用 `GET /submit/draftBox` 提交 → 成功提示取自检接口 message「漏洞自检已确定并发送邮件」（2026-12-24 需求方确认；提交接口 message 为英文旧文案不展示）+ `search()` 刷新 + 关闭弹窗
- [x] 拒绝事件：调用 `POST /selfCheck/draftBox`（`checkResult='2'`，内置通知邮件）→ 提示"已退回" + 刷新 + 关闭弹窗
- [x] 取消事件：仅关闭弹窗
- [x] 自测：tooltip 内容、勾选交互、三事件行为、按钮权限

### 3. openEuler支持版本多选与自由输入（软件包版本保持输入框）

> 2026-12-24 需求方纠正：此前误将下拉接到「软件包版本」（`version`），正确口径为 `version` 保持输入框。
> **2026-12-26 二次变更（已实现）**：单选 `openEulerVersion` 方案作废，改为独立字段 `supportVersionList`（数组，推荐）/ `supportVersion`（逗号串）**多选**；校验为非必填、单条 ≤255、合并总长 ≤1024、禁换行/空字符。

- [x] `addVuln.vue`：openEuler支持版本改造为**多选**可搜索且允许创建条目的下拉框（`el-select multiple filterable allow-create default-first-option`，绑定 `supportVersionList`）；软件包版本（`version`）保持输入框
- [x] `modifyVulnInfor.vue`：同步改造为同款多选下拉（原 P2 待确认项，随多选口径变更一并落地）
- [x] 新增 `src/hooks/useSupportVersion.ts` 共享逻辑：候选加载（`useSupportVersionOptions`，随项目信息自动查询 `GET /query/version/options`）、校验（单条 ≤255/总长 ≤1024/禁换行）、回显归一化（优先 `supportVersionList` 数组、兼容逗号分隔 `supportVersion` 串）、payload 映射（推荐传数组，空数组可清空）；双弹窗复用
- [x] `getParams()` 透传 `supportVersionList`；编辑回显
- [x] 自测：下拉候选与过滤、多选与自由输入校验、新增提交参数检查、修改回显、软件包版本输入框回归

### 4. 漏洞评审步骤

- [x] `vulnDetail/index.vue`：tabList 插入"漏洞评审"（analyzed 与 escalation 之间）、statusList 新增 `reviewStatus: '0'`、authConfig 新增 `review: ''`、注册渲染 vulnReview 组件
- [x] 新增 `vulnReview.vue`：
  - part 1"漏洞评审"：导出漏洞清单按钮（confirmDialog 二次确认 → `POST /export/review/list` blob 下载 → `exportFile`，文件名取 Content-Disposition；单条传 `id`、多选传 `ids`、默认项目评审态全量）
  - part 2"评审会议纪要与邮件通知"：el-upload 上传纪要（`POST /upload/review/minutes` multipart，.doc/.docx/.pdf ≤50MB，覆盖更新）；已上传纪要条（数据取 `GET /query/review/info` 的 `hasMinutes/minutesName/minutesTime/minutesUploader`；下载 `GET /download/review/minutes`）；邮件通知按钮（契约缺口：接口未提供；置灰 + tooltip「当前暂不支持发送邮件通知」，2026-12-24 用户确认本期不做）
  - button-list：上一步（→ analyzed）、下一步（`getNextProcessStatus` statusId='review' → escalation；未上传纪要时后端拒绝，前端透出提示）
- [x] `vulnAnalysis.vue`：goToNext 由 `'escalation'` 改为 `'review'`
- [x] `vulnEscalation.vue`：goToPre 由 `'analyzed'` 改为 `'review'`
- [x] `config.ts`：`stateZh` 按 0~7 重排（`2=漏洞评审`，`3~7` 顺延）；`createdColumns` 状态筛选 options 同步重排
- [x] 自测：步骤流转、导出、上传/列表/下载、邮件通知、历史漏洞兼容（无 reviewStatus 置灰）

### 5. NVD 上报迁移

- [x] `vulnEscalation.vue`：编辑器与底部按钮之间新增"NVD上报" part（生成按钮跳转 vulnogram、isNvd radio、保存按钮调用 `POST /update/escalation/nvd`；回显取自 `/query/escalation/info` 的 `isNvd`）
- [x] `vulnDisclosures.vue`：移除"NVD上报" part 与 `isNvd` 相关字段/保存逻辑
- [x] 自测：isNvd 保存与回显、生成跳转、披露步骤其余功能回归（OSV/OpenWall/公开披露）

### 6. 漏洞详情页交互与样式重构（设计稿驱动，UI 重写、逻辑保留）

- [x] 开发前确认设计稿疑似问题（见 design.md 4.11）：无效卡标题、CVSS 3.6 文本、占位文案对齐字段
- [x] `vulnDetail/index.vue`：六步步骤条重构（已完成勾选/进行中蓝色圆+下划线/未开始三态 + 每步副标题）；页头卡 CVSS 等级标签两态、展开明细/收起详情
- [x] `vulnAnalysis.vue`（步骤1）：有效性判定双选卡（选中态样式 + 无效红色态）；无效分支 Alert + 非漏洞原因说明 textarea（0/7000，后端校验 ≤4000）；CVSS v3.0/v3.1 切换 + 8 项指标按钮组 + 实时评分定级面板（无数据/有数据、向量复制、进度条）；**分支区块常显必填**（2026-12-26 设计变更，替代原"受影响才展示"联动：有效漏洞 ≥1 分支；不受影响时逐条 `isAffect='0'` 携带原因；回显兼容 `vuLnAnalyzedBranchModelList` 大小写不规则字段，`67c3552f8` 修复）；漏洞修复计划时间 date-picker；漏洞分析正文 4 节导航 + 富文本编辑器
- [x] `vulnReview.vue`（步骤2）：漏洞评审清单卡（XLSX 徽标 + 待导出标签（导出成功刷新为已导出，仅当前次状态） + 导出按钮）；纪要上传区/已上传条（预览/替换/删除→实际为单文件覆盖更新条模型）；邮件通知底栏（置灰）；NVD 卡；无效漏洞 Alert + 隐藏 NVD 卡
- [x] `vulnEscalation.vue`（步骤3）：NVD 卡；分析报告/监管反馈 Tabs（**监管反馈为 WangEditor 富文本 `feedbackContent` + 同步反馈数据按钮**，2026-12-24 交互细化变更，替代原 textarea）；未上报标签 + 最近同步时间 + 下载报告 + 上报漏洞按钮；无效漏洞"上报漏洞"/"保存并结束流程"
- [x] 新增上报确认弹窗：确认上报漏洞分析报告（漏洞名称/CVSS 评分/CVSS 矢量/计划修复时间 + 确认上报/取消）
- [x] `vulnSynergy.vue`（步骤4）：禁运策略卡（协调禁运日期 date-picker + 是否允许 OpenWall 披露单选）；CVE 编号分配卡（上游主体切换按钮组 + 是否上游分配单选 + CVE 编号输入）
- [x] `vulnRepair.vue`（步骤5）：受影响分支与修复PR关联表格（序号/受影响分支下拉/修复PR链接/删除）+ 添加受影响分支PR 虚线按钮
- [x] `vulnDisclosures.vue`（步骤6）：OSV 私有披露卡（待生成/已生成标签 + DOC 卡 + 生成并下载 + 邮件通知）；公开披露卡（待创建Issue/已创建标签 + 一键创建 Issue/已创建链接行）
- [x] 底部 sticky 操作栏：草稿自动保存提示 + 各步骤差异化按钮组（含保存并结束流程、保存并完成披露）
- [x] 自测：对照设计稿 16 个画布逐状态核对交互与视觉还原

### 7. 后续增强（2026-12-26，PR !1052 后合入）

- [x] `1c3a2d1a0` feat(vuln): 0-day支持版本多选与分析分支常显必填校验（addVuln/modifyVulnInfor/vulnAnalysis/vulnRepair）
- [x] `67c3552f8` fix(vuln): 修复分析分支回显字段名不匹配与输入丢失
- [x] `1a3bf063f` refactor(vuln): 抽取支持版本共享逻辑消除双表单重复（新增 useSupportVersion.ts）

### 8. 二次设计对齐（2026-12-28，node 2580:15694，本地已实现未提交）

- [x] `vulnAnalysis.vue`：CVSS 面板移出全部分支字段（原「分支是否受影响」单选 + tag 输入框删除）
- [x] 新增「分支影响评估」表格卡：序号/分支名称纯输入框/影响状态分段控件（红绿选中态、芯片 nowrap 防换行）/不受影响原因（不受影响时启用）/操作删除 + 空态 + 虚线「+ 添加分支PR评估」按钮；行数据 `{branchName, isAffect, noAffectReason}` ↔ `vulnAnalyzedBranchModelList` 保存/回显/逐行校验
- [x] 修复计划时间三态联动提示框（无分支/有受影响分支/均不受影响，黄警示与蓝提示两态配色）
- [x] 定级面板与指标卡底边 grid 等高对齐（flex→grid 两列）；纵向节奏像素实测对齐（向量框→分割线 12→32px 修正）
- [ ] 用户自测确认（含 ESLint 已通过；待用户验收后提交 commit 并走业务 PR）

### 9. 无效漏洞流程止于步骤 1（2026-12-29，设计稿 node 2580:19563 复核对齐，本地已实现未提交）

- [x] `vulnAnalysis.vue`：Alert 文案按设计稿修正为「步骤 2～6（评审、上报、协同、修复、披露）已自动置灰跳过」（原记录/实现为步骤 4～6）；非漏洞原因说明 maxlength 7000 → 1000（对齐设计稿计数 0/1000；后端校验 ≤4000 不变）
- [x] `vulnAnalysis.vue`：无效态底部主按钮「下一步」→「结束分析」；点击仅保存（`POST /analysis/update` `isActive="0"`+`nonReason`，后端直接置 `state="7"` 已结束，见 VulnAnalysisServiceImpl#L207），不调用 `/process/next/check`、不进入评审；成功仅提示一条「已结束分析！」（保存链路 silent 参数抑制「已保存！」重复提示，双 toast 修复）
- [x] `vulnAnalysis.vue`：有效性卡片点击经 `validityChange` 事件向父级实时同步——选中「无效漏洞」立即置灰步骤 2～6，切回「有效漏洞」恢复
- [x] `vulnDetail/index.vue`：新增无效漏洞判定（加载态取分析详情接口 `isActive`，编辑态 validityChange 覆盖）；`stepStates` 强制步骤 2～6 为 `is-skip` 置灰态（圆圈 bg #E4E7ED/描边 #DCDFE6、序号与副标题 #A8ABB2、标题 #86909C）+ `tabChange` 拦截点击；无效时强制停留 analyzed（历史已流转数据同样回置）
- [ ] 用户自测确认（ESLint 已通过；待用户验收后提交 commit 并走业务 PR）

### 10. 质量保证

- [x] `pnpm lint` 通过（随合入 PR 门禁执行；2026-12-28 文档刷新未复跑）
- [x] `pnpm check:type` 通过（随合入 PR 门禁执行；2026-12-28 文档刷新未复跑）
- [x] 全流程回归自测（新增漏洞 → 自检提交 → 分析 → 评审 → 上报 → 披露）

## 实现优先级

### P0（需求主体，必须完成）— 已全部完成

- 任务 1 ~ 6 全部
- lint / 类型检查

### P1（重要）— 已完成

- 全流程回归自测
- 历史数据兼容验证

### P2（可选/待确认）— 已随实现落地或确认关闭

- ~~`modifyVulnInfor.vue` 是否同步改造为下拉~~：已落地（2026-12-26 多选口径变更时一并改造）
- 自检按钮独立权限标识拆分（`vuln_draftBox:selfcheck`）：未拆分，沿用 `vuln_draftBox:submit`
- 已上传会议纪要的删除功能：契约未含，UI 不提供删除操作（按 2026-12-24 确认关闭）

## 依赖与待确认项（交付时状态归档）

| 项                          | 说明                                                                                                                                                                                                     | 责任方                |
| --------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------- |
| 后端接口                    | **已完成并合入 master**：`openlibing-vulnerability` / `feat-0day-vuln-process-enhance`（原 Commit `f04f6514`，分支已合并删除），8 新增 + 10 变更；2026-12-26 契约刷新为 `supportVersionList` 多选        | 后端（已完成）        |
| 评审环节邮件通知接口        | 接口文档未提供；前端按钮置灰 + tooltip（2026-12-24 用户确认本期不做）                                                                                                                                    | 后端/需求方（已关闭） |
| 会议纪要删除接口            | 接口文档未提供（仅覆盖更新），UI 不提供删除操作                                                                                                                                                          | 后端/需求方（已关闭） |
| openEulerVersion vs version | **已解决（2026-12-24 确认 + 2026-12-26 二次变更落地）**：`version` 保持输入框；支持版本为独立字段 `supportVersionList` 多选（数据来源 `GET /query/version/options`，保留自由输入，单条 ≤255/总长 ≤1024） | 需求方（已确认）      |
| 自检确定后是否自动提交      | 前端按接口文档编排"自检 → `/submit/draftBox` 提交"，随交付落地                                                                                                                                           | 需求方（已落地）      |
| 自检按钮图标                | 已从现有 iconfont 库选定                                                                                                                                                                                 | 前端（已完成）        |
| 评审步骤权限标识            | 暂不鉴权（空串），标识下发后一行配置                                                                                                                                                                     | 需求方/权限系统       |
| 设计稿疑似问题确认          | 已按 2026-12-24 逐项确认结果实现（无效卡标题、CVSS 文本、占位文案对齐字段；纪要 .doc/.docx/.pdf ≤50MB）                                                                                                  | 需求方（已关闭）      |
| 重构新增接口                | 上报确认弹窗数据取自现有详情接口；分支/PR 登记、禁运策略、CVE 分配、OSV 生成等保存点均复用既有接口落地                                                                                                   | 后端（已覆盖）        |

## 验证方式

- 本地 `pnpm dev:ob` 启动（端口 5777），对接 beta 环境网关自测
- `pnpm lint` + `pnpm check:type`
- 联调阶段：按后端接口文档核对 api 层定义与实际网关路径并回归
- **交付记录**：openlibing-web master（PR !1041 + !1052 及后续增强 commit，2026-12-26 合入完成）；接口契约文档 `apps/web-openlibing/0day_vuln_frontend_api_doc(1).md`
