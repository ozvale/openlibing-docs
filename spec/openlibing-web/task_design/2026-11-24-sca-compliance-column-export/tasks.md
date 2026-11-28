# tasks：SCA 风险数据看板列配置与导出筛选条件透传改造

- 仓：openlibing-web（`apps/web-openlibing`）
- 关联：proposal.md / design.md
- 状态：前端本地开发完成（2026-11-24，未提交）；后端接口未就绪，联调项见「后端联调待办」

## 后端联调记录（2026-11-24，对齐 openlibing-sca fork qq_39751731 分支 ms_export）

后端相关提交：95d6add0（列表 openSource/purpose 筛选+字段）、2262ddb2（导出待处理 pendingRiskOnly）、
bced3218（导出 repository/branch）、b32f3ca6（项目合规导出 repository/branch）。

契约确认与前端已对齐项：

- [x] 列表 `/open/scan/repos`：后端 `openSource`/`purpose` 已改为 **List\<String\> 多值匹配**（bc96409，**保留单数字段名**，维度内 OR 忽略大小写、维度间 AND，筛选后同步更新 total）→ 前端 filterDropdown 多选模式，单数参数名 + 逗号分隔传值（Spring 自动转 List，与 scanResult 一致）
- [x] 权限适配（2026-11-25）：导出按钮（开源片段 + 项目合规两个 tab）可见性由仅 `community_export` 权限点放宽为「权限点 **或** 当前项目成员（`userOwnedRoles` 存在 `type === 'project'` 角色）」，`canExportVisible` computed 统一控制；需与后端确认导出接口鉴权同步放开项目成员，否则会触发接口侧无权限提示
- [x] 待处理口径：导出待处理参数名为 **`pendingRiskOnly`**（Boolean，默认 false；口径 = 待处理告警数>0）→ 前端占位 `unConfirmed: true` 已替换
- [x] `userId`：`/open/scan/repos`、`/open/scan/export/community/count`、`/license/export/community` 均要求 userId 必填 → 前端列表与三个导出均已补传 `app.user?.userId`（旧后端忽略多余参数，兼容）
  - ⚠️ 安全口径待确认（2026-11-28 检视意见）：数据范围必须由网关注入身份或 token 决定，`userId` 仅作展示/兼容参数；若后端以请求参数 `userId` 过滤数据，存在改包越权（IDOR）风险，联调必查项——后端须校验请求 userId 与会话身份一致或忽略该参数（与 vuln-repair spec「网关注入用户 ID、前端不传 userId」约定对齐）
- [x] 返回字段：`ScanInfoVO` 新增 `openSource`（存 code：lead/participate）与 `purpose`（存文本）→ 前端单元格渲染 `openSourceTextMap` 映射与筛选 value 定义均与后端存储值一致，无需调整
- [x] 项目合规导出新增可选 `repository`/`branch` → 前端 buildExportBaseParams 已透传

后端缺口（前端已按契约传参、传参无害，待后端补齐后自动生效）：

- [x] 导出链路 `/open/scan/export/community/count` 已新增 `openSource`/`purpose` 多选透传（73d13b1），前端传参即生效；**`scanResult` 导出 controller 仍未接收**（列表已生效），剩余缺口
- [ ] ~~后端将 `openSource`/`purpose` 单值等值匹配改造为 List 多值匹配~~ 已完成（bc96409 + 73d13b1）
- [ ] 项目合规导出 `/license/export/community` 不支持 `repoResult`（任务状态）筛选与排序（`LicenseServiceImpl.exportCommunity` 硬编码 repoResultList=null）——需求要求完全支持筛选，需后端补齐
- [ ] 「导出待处理」tooltip 文案与 pendingRiskOnly 口径（待处理告警数>0）已对齐，联调时回归确认导出结果

## 需求 1：开源片段引用合规列配置改造

- [x] 在开源片段引用合规 tab 标题区引入列配置（2026-11-24 二轮修订：新建页面专用组件 `CommunityColumnSetting.vue`，不改动公共 TableColumnSetting，样式遵循设计稿 figma node 83-1357）
- [x] 列定义迁移为模块常量 `OPENSOURCE_TABLE_COLUMNS`（含 composable 所需 prop 别名），存量列默认全部展示，渲染逻辑与内容定义不变
- [x] 列配置项扩展至 15 项并分组展示：基础列 8 项 + 「待处理告警数」分组 4 子列（总数/License引用风险/Copyright风险/License&Copyright风险）+「已处理告警数」分组 3 子列（总数/人工分析数量/自动分析数量）
- [x] 待处理/已处理告警数嵌套子列改为按列配置显隐（`isColumnVisible(prop)` 控制 v-if），分组父表头在任一子列可见时展示
- [x] 新增「开源类型」（id: `openSource`，默认隐藏）列定义与单元格渲染（枚举映射中文，空值 `--`）
- [x] 新增「用途」（id: `purpose`，默认隐藏）列定义与单元格渲染（文本直显，空值 `--`）
- [x] 两列筛选项与录入仓库弹窗选项严格对齐：开源类型 = 主导开源/参与开源（lead/participate）；用途 = 9 项 purposeList，不新增不遗漏
- [x] 两列表头接入 `filterDropdown` 独立筛选，`tableFilters` 收集并在 `initQueryData()` 透传列表查询（openSources/purposes）
- [x] 列配置勾选/取消勾选显隐生效；`onColumnSettingConfirm` 隐藏带筛选列时清除对应筛选并重查
- [x] 列配置状态 localStorage 持久化（composable 内建，key：`mytable_column_sca-community-opensource_{userId}`）
- [ ] （评审结论）openSource/purpose 选项常量抽取共享并让 Repos 页引用（当前 communityList 内字面量对齐）

## 需求 2：开源片段引用合规导出改造

- [x] 单一导出按钮改造为 `el-dropdown` 下拉（保留 text 按钮风格），选项：导出当前列表 / 导出待处理，各带 tooltip 说明
- [x] 抽取 `buildExportBaseParams` / `buildCommunityExportParams` 统一组装筛选条件：community/platform/repository/branch + scanResult/openSources/purposes 表头筛选 + 排序 + projectId
- [x] 「导出当前列表」接入全部筛选条件透传
- [x] 「导出待处理」接入全部筛选条件透传并追加待处理口径参数（占位 `unConfirmed: true`，联调确认）
- [x] loading（exportLoading）、导出记录提示（exportActiveParams）、错误提示行为保持既有模式
- [x] 权限控制 `canHandle('community_export')` 包裹下拉整体，行为与原按钮一致

## 需求 3：项目合规导出改造

- [x] `exportLicenseExcel`（导出当前列表）参数升级为 `buildLicenseExportParams()`（页面级筛选 + repoResult 表头筛选 + 排序）
- [x] `exportUnconfirmedExcel`（导出未确认）参数同步升级
- [x] 与需求 2 共用 `buildExportBaseParams`
- [x] `buildLicenseExportParams` 补传 `projectId`（2026-11-28，`app.projectInfo?.projectId`，随导出记录按项目过滤/queryByExport 入参对齐，commit 476f6ed6c）
- [ ] 导出文件格式、字段范围不变（回归确认，待自测）

## 验证与交付

- [x] `pnpm exec eslint` 通过（communityList.vue）
- [x] `vue-tsc` 无本文件类型错误（其余为仓内既有基线噪音）
- [ ] 按 proposal 验收清单 1-9 逐条手工走查（待用户自测）
- [ ] 回归：任务状态筛选、扫描时间排序、分页、告警数/代码仓跳转、无筛选时导出分支与改造前一致
- [ ] 本地交付 commit（用户确认后）
