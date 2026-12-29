# Design: 0-Day 漏洞自检、openEuler 支持版本、漏洞评审步骤与详情页交互样式重构

## 方案概述

本需求涉及 0-Day 漏洞模块多个子功能，全部为 `openlibing-web` 前端改动。**后端接口已就绪**：`openlibing-vulnerability` / `feat-0day-vuln-process-enhance` 已合入 master 并删除分支（原 Commit `f04f6514`），接口说明文档以本仓 `apps/web-openlibing/0day_vuln_frontend_api_doc(1).md`（2026-12-24 18:36 新版）为准（关联需求 [openlibing-vulnerability#120](https://gitcode.com/openlibing/openlibing-vulnerability/issues/120)）。本设计接口契约已按该文档同步更新，前端按契约实现并集中在 `api` 层定义；文档未覆盖的少量需求点（如评审环节邮件通知、会议纪要删除）单独标注为契约缺口。

> **2026-12-28 实现刷新标注**：本设计已实现并合入 openlibing-web master（PR !1041 + !1052 及后续 3 个增强 commit）。实现期发生三处设计变更，文中已就地标注：①支持版本由 `openEulerVersion` 单选改为 `supportVersionList` **多选**（见 §2）；②漏洞分析**分支常显且必填**（见 §4 步骤1）；③监管反馈由 textarea 改为**富文本**（见 §4 步骤3）。

> Controller 统一路由前缀 `/openlibing-vulnerability-view`，前端请求保留网关既有服务前缀（如 `/api/openlibing-vulnerability/openlibing-vulnerability-view/...`）；统一 JSON 响应结构 `{ code, message, result }`，文件导出/下载成功时直接返回二进制文件流。

自检弹窗交互遵循项目既有 ConfirmDialog / dialog-common 规范；漏洞评审步骤复用 vulnDetail 各步骤组件（part 灰底区块）既有风格，保持 UI 一致。

第 4 部分为**设计稿驱动的详情页交互与样式重构**：以 Figma 设计稿为唯一交互/视觉依据，对 vulnDetail 六步流程做整体 UI 重写；不改变第 1~3 部分已确认的业务逻辑与接口契约，重构中新增的接口需求单独标注。

## 详细设计

### 1. 待提交列表自检功能

#### 交互流程

```
待提交列表 操作列 [修改][自检][删除]
        │ 点击自检
        ▼
自检弹窗（漏洞自检）
├── 漏洞名称（cveName，上下文展示）
├── 表格两列：
│   ├── 自检项：项名称 + 问号图标（el-tooltip 展示该项要求）
│   └── 是否齐全：勾选框（勾选=齐全）
└── 底部按钮：[确定(提交)] [拒绝(退回)] [取消(关闭)]
```

#### 自检项配置（前端静态常量）

```ts
const selfCheckItems = [
  { label: "基本信息", tip: "影响模块、触发条件、成功利用后对系统的影响" },
  {
    label: "技术细节",
    tip: "系统配置、定位方法、Exploit 描述、POC、问题重现方法和步骤",
  },
  { label: "修复方案建议", tip: "可能的修复方案建议" },
  { label: "POC", tip: "漏洞利用脚本" },
];
```

#### 组件设计：selfCheckDialog.vue（新增）

- `el-dialog`：title `漏洞自检`，width `600px`，class `dialog-common`，`append-to-body`、`close-on-click-modal=false`、`destroy-on-close`（与新增/修改漏洞弹窗行为一致）
- 弹窗内容顶部展示当前漏洞名称（cveName）
- `el-table`（两列，border）：
  - **自检项**（约 200px）：`label` 文本 + `el-tooltip`（`effect=dark`，content 为 tip 要求内容）包裹的问号图标
  - **是否齐全**：`el-checkbox`，默认全部未勾选
- footer 三按钮：确定（primary）、拒绝（plain）、取消（plain）

#### 按钮事件语义（已与需求方确认）

| 按钮     | 行为                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| -------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **确定** | ① 若存在未勾选"齐全"的自检项，先 `confirmDialog.warning` 二次确认（"存在 N 项自检项未勾选齐全，是否仍要提交？"），取消则停留在弹窗；② 调用 `POST /selfCheck/draftBox`（`checkResult="1"`，勾选项传编码数组；接口内置向处理责任人发送《0-day漏洞自检通知》邮件）；③ 调用现有提交接口 `GET /submit/draftBox`（自检接口不移动漏洞状态，正式提交需单独调用）；④ 成功提示取**自检接口** message「漏洞自检已确定并发送邮件」（2026-12-24 需求方确认：语义更直观；提交接口 message 为英文旧文案 "Submission Successful !" 不展示，兜底"已提交！"）+ 刷新列表 + 关闭弹窗 |
| **拒绝** | 调用 `POST /selfCheck/draftBox`（`checkResult="2"`，同样内置发送自检通知邮件）→ 提示"已退回" + 刷新列表 + 关闭弹窗；漏洞保留在待提交列表                                                                                                                                                                                                                                                                                                                                                                                                                         |
| **取消** | 直接关闭弹窗，不发送任何请求                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |

> 自检项勾选值需转编码字典：基本信息=`BASIC_INFO`、技术细节=`TECH_DETAIL`、修复方案建议=`FIX_SUGGESTION`、POC=`POC`；`remark` 可选，非空时展示在通知邮件正文。
> 责任人无有效邮箱时接口返回 `code: 500`（"未找到漏洞处理负责人的有效邮箱，无法发送自检邮件！"），前端透出错误提示。
> `/query/draftBox` 列表返回新增 `handlerEmail`（脱敏）、`selfCheckStatus`（`"0"` 待自检 / `"1"` 已确定 / `"2"` 已拒绝）、`selfCheckItems`（逗号分隔编码）、`selfCheckTime`、`selfChecker`，可在待提交列表展示自检状态。

#### 操作列配置（config.ts）

- `toBeSubmittedColumns` 操作列 icons 新增"自检"：`fnName: 'handleSelfCheck'`，`auth: 'vuln_draftBox:submit'`（确定动作即提交，与提交权限一致；如后续需独立权限可拆分）
- 按钮顺序：修改 → 自检 → 删除；操作列宽度 `150` → `200`
- 图标：选用项目 iconfont 中清单/对勾类图标，实现时从现有 iconfont 库确认具体编码

#### 涉及文件

| 文件                                                                | 变更                                                          |
| ------------------------------------------------------------------- | ------------------------------------------------------------- |
| `src/views/Vulnerability0Day/vulnerabilityView/selfCheckDialog.vue` | 新增：自检弹窗组件                                            |
| `src/views/Vulnerability0Day/vulnerabilityView/config.ts`           | 修改：操作列新增自检按钮配置                                  |
| `src/views/Vulnerability0Day/vulnerabilityView/toBeSubmitted.vue`   | 修改：functionsMap 新增 handleSelfCheck、引入弹窗、实现三事件 |
| `src/api/Vulnerability/url.ts`、`api.ts`                            | 修改：新增自检接口 `POST /selfCheck/draftBox`                 |

### 2. openEuler支持版本下拉选择与自由输入（软件包版本保持输入框）

> **2026-12-24 需求方纠正**：此前误将 `/query/version/options` 下拉接到「软件包版本」（`version`），正确口径为 `version` 保持输入框、「openEuler支持版本」承载下拉（已在 addVuln.vue 修正）。
>
> **2026-12-26 需求方二次变更（已实现）**：单选 `openEulerVersion` 方案作废，改为**独立新增 `supportVersionList` / `supportVersion` 字段（多选）**，并同步下发新版接口文档（`0day_vuln_frontend_api_doc(1).md`）。以下表单设计按已实现口径记录。

#### 表单设计（已按 2026-12-26 多选口径更新）

- `addVuln.vue` / `modifyVulnInfor.vue` "openEuler支持版本"为**可搜索、可多选且允许创建条目的下拉框**：`el-select multiple filterable allow-create default-first-option :reserve-keyword="false" collapse-tags`，绑定 `supportVersionList`（数组）
  - 下拉候选：`GET /query/version/options`（`userId`/`projectId`/`productId` 必填，`keyword` 模糊过滤，返回字典序去重的社区在维分支/版本数组，如 `openEuler-24.03-LTS`），随项目信息变化自动加载
  - 备选汇总接口：`POST /view/pull/down` 的 `queryType` 支持 `"version"` 或 `"supportVersion"`（`screeningData` 传过滤词，分页按既有下拉组件方式传参）
  - 自由输入：非必填；非空时**单条 ≤255 字符、合并总长 ≤1024 字符**、禁止换行/空字符，超限后端返回 `code: 400`；传空数组 `[]` 可在编辑时清空
- `addVuln.vue` / `modifyVulnInfor.vue` "软件包版本"（`version`）保持 `el-input` 输入框（与改造前原始形态一致）
- 字段随新增/修改/漏洞分析详情全链路接口（`/add/draftBox`、`/update/draftBox`、`/query/submit/details`、`/update/basic/info`、`/analysis/update`、`/query/analysis/info`）读写，编辑时回显；后端兼容 `supportVersionList`（数组，推荐）与 `supportVersion`（逗号分隔串）两种入参
- 共享逻辑抽取为 `src/hooks/useSupportVersion.ts`：`useSupportVersionOptions`（候选加载）、`validateSupportVersion`（校验）、`normalizeSupportVersionInput`（回显归一化，优先 `supportVersionList` 数组、兼容逗号分隔 `supportVersion` 串）、`toSupportVersionPayload`（payload 映射），双弹窗复用

#### 涉及文件

| 文件                                                                | 变更                                                                           |
| ------------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| `src/views/Vulnerability0Day/vulnerabilityView/addVuln.vue`         | 修改：openEuler支持版本改多选可搜索可创建下拉 + 候选查询；软件包版本保持输入框 |
| `src/views/Vulnerability0Day/vulnerabilityView/modifyVulnInfor.vue` | 修改：同步改造为同款多选下拉（原 P2 待确认项已落地）                           |
| `src/hooks/useSupportVersion.ts`                                    | 新增：支持版本共享逻辑（候选/校验/回显/payload）                               |
| `src/api/Vulnerability/url.ts`、`api.ts`                            | 修改：新增 `GET /query/version/options`                                        |

#### 已确认项

- **openEulerVersion vs version**（原待确认，2026-12-24 已确认）：软件包版本 `version` 保持输入框；openEuler支持版本承载下拉。此前误接 `version` 已修正。
- **单选 → 多选**（2026-12-26 已确认并实现）：字段改为 `supportVersionList` 多选，非必填，单条 ≤255、总长 ≤1024。
- `modifyVulnInfor.vue`（修改漏洞信息弹窗）同步改造为下拉：**已实现**（原默认不加，后随多选口径变更一并落地）。

### 3. 漏洞详情新增漏洞评审步骤

#### 流程变更

```
现有：漏洞分析 → 漏洞上报 → 漏洞协同 → 漏洞修复 → 漏洞披露
改后：漏洞分析 → 漏洞评审(新增) → 漏洞上报 → 漏洞协同 → 漏洞修复 → 漏洞披露
```

#### vulnDetail/index.vue 改动

- `tabList` 新增 `{ label: '漏洞评审', statusProp: 'reviewStatus', prop: 'review' }`，插在 analyzed 与 escalation 之间
- `statusList` 新增 `reviewStatus: '0'`（接口未返回该字段时默认置灰，兼容历史漏洞数据）
- `authConfig` 新增 `review: ''`（暂不鉴权；权限标识下发后配置 `vuln_review:query_update`，与 `vuln_analysis:query_update` 风格一致）
- 注册并渲染新组件：`<vulnReview v-if="activeTab === 'review'" @goToTab="goToTab" />`

#### 新组件 vulnReview.vue（新增）

布局参照 `vulnDisclosures.vue` 的 part 灰底区块风格：

```
漏洞评审（part 1：标题"漏洞评审"）
├── detail-item：导出漏洞清单列表 → [导出] 按钮
│     二次确认 → POST /export/review/list（blob）→ exportFile，
│     文件名取 Content-Disposition（`0day漏洞评审清单.xlsx`，13 列）
│     blob.type === 'application/json' 时按 JSON 解析错误提示（403 无权限等）
评审会议纪要（part 2：标题"评审会议纪要"）
├── detail-item：上传会议纪要 → el-upload（multipart 上传 POST /upload/review/minutes，
│     .doc/.docx/.pdf，≤50MB，重复上传覆盖更新）
├── 已上传纪要条（GET /query/review/info 返回 hasMinutes/minutesName/minutesTime/minutesUploader）：
│     文件名 / 上传时间 / 上传人 / 操作（下载 GET /download/review/minutes）
└── detail-item：邮件通知 → [发送] 按钮（契约缺口：接口文档未提供评审邮件接口，见待确认项）
button-list
├── [上一步] → emit('goToTab', 'analyzed')
└── [下一步] → getNextProcessStatus(statusId: 'review') → emit('goToTab', 'escalation')
      （后端强制校验已上传会议纪要，未上传返回 "请先上传评审会议纪要后再进入下一步！"）
```

- 上传参照 `addVuln.vue` 的 POC 附件上传实现（FormData + 手动 http-request；`file` 为 Multipart Part，`userId`/`id`/`productId`/`projectId` 走 Query 或 Form 均可）
- 下载参照 `vulnEscalation.vue` 的报告下载实现（`exportFile`，文件名优先取 Content-Disposition）
- 二次确认统一使用项目封装的 `confirmDialog`（warning 预设）
- 纪要为**单文件覆盖更新**模型：接口仅返回最近一次纪要元数据（`hasMinutes`/`minutesName`/`minutesUploader`/`minutesTime`），无历史列表与删除接口；UI 以"已上传文件条 + 替换"替代原"列表 + 删除"设计

#### 相邻步骤调整

| 文件                                       | 变更                                            |
| ------------------------------------------ | ----------------------------------------------- |
| `vulnDetail/components/vulnAnalysis.vue`   | goToNext 由 emit `'escalation'` 改为 `'review'` |
| `vulnDetail/components/vulnEscalation.vue` | goToPre 由 emit `'analyzed'` 改为 `'review'`    |

#### 状态映射

- 漏洞主状态 `state`（String）由 0~~6 扩展为 **0~~7 重排顺延**（后端已定，存量数据经 Liquibase 自动迁移 `2..6 → 3..7`）：

| state | 含义                 | 说明                                                  |
| ----- | -------------------- | ----------------------------------------------------- |
| `"0"` | 待提交               | 草稿态                                                |
| `"1"` | 漏洞分析             | 提交后初始状态                                        |
| `"2"` | **漏洞评审（新增）** | 分析"下一步"进入                                      |
| `"3"` | 漏洞上报             | 评审上传纪要并"下一步"进入                            |
| `"4"` | 漏洞协同             | 原 3 顺延                                             |
| `"5"` | 漏洞修复             | 原 4 顺延                                             |
| `"6"` | 漏洞披露             | 原 5 顺延                                             |
| `"7"` | 已结束               | 原 6 顺延；无效漏洞（`isActive="0"`）结案直接置 `"7"` |

- `vulnerabilityView/config.ts`：`stateZh` 按 0~7 重排映射；`createdColumns` 状态筛选 options（`stateList`）同步重排；列表状态标签同步
- 处置状态接口返回新增 `reviewStatus`（`"0"`/`"1"`，位于 `analyzedStatus` 与 `escalationStatus` 之间），驱动评审步骤点亮/置灰
- `/query/submit/details`、`/analysis/update` 等接口的 `state` 枚举同步按 0~7 处理

#### NVD 上报迁移（vulnDisclosures → vulnEscalation）

**vulnDisclosures.vue（漏洞披露）**：

- 移除"NVD上报" part（生成 NVD 上报 json 文件按钮 + 是否已发布到 NVD radio）
- `save()` 移除 `isNvd` 字段提交；`detailInfo` 移除 `isNvd`
- 其余功能（OSV / OpenWall / 公开披露）不变

**vulnEscalation.vue（漏洞上报）**：

- 在编辑器区块与底部按钮之间新增"NVD上报" part（复用 vulnDisclosures 的 part/detail 样式）：
  - **生成NVD上报json文件**：`[生成]` 按钮 → `goToNotice('https://vulnogram.github.io/')` 跳转（纯前端行为，无接口）
  - **是否已发布到NVD**：radio 是/否（`isNvd`）
  - `[保存]` 按钮：保存 `isNvd`

**isNvd 保存方案（已按接口文档确定）**：

- 独立保存：`POST /update/escalation/nvd?userId={userId}`，data `{ id, projectId, productId, isNvd: "0"|"1" }`（传其他值返回 `code: 400`）；适用于"是否已发布到NVD"单选独立保存
- 回显：`GET /query/escalation/info`（及 `/query/escalation/child/info`）`result` 新增 `isNvd`（`"0"`/`"1"`，默认 `"0"`，`type="0"`/`"1"` 均返回）
- 合并保存：`POST /update/escalation/feedback/info`（及 `/update/escalation/info`）兼容在 body 中一并携带 `isNvd`（`content` 为空、仅传 `isNvd` 也可正常保存）
- 披露接口清理：`POST /update/disclosures/info` 已停止写入 `isNvd`，前端披露页移除该字段提交后不会再覆盖上报环节维护的 NVD 状态
- 原"方案 B 复用披露接口"作废

### 4. 漏洞详情页交互与样式重构（设计稿驱动）

#### 4.1 设计稿来源与画布清单

Figma 文件《openLiBing新增功能设计汇总》（fileKey `MrNUNXDPTy7N3WKqTqTS3P`），画布"0day管理-漏洞分析详情"（node `2562:2679`），共 **16 个状态画布**，已全部逐节点解析并经截图核对：

| 画布                 | node       | 说明                                                    |
| -------------------- | ---------- | ------------------------------------------------------- |
| 1-默认               | 2570:6221  | 步骤1 初始态（全部未选、无底部操作栏）                  |
| 1-默认               | 2580:15608 | 步骤1 已填态（已评 4.3 中危、分支 tag、出现 sticky 栏） |
| 1-无效漏洞           | 2580:19563 | 步骤1 判定无效（红色选中卡 + Alert + 非漏洞原因说明）   |
| 2-默认               | 2580:20175 | 步骤2 正常流程（详情展开）                              |
| 2-默认               | 2613:13983 | 步骤2 正常流程（同构另一状态）                          |
| 2-无效漏洞           | 2613:13769 | 步骤2 无效漏洞（专属 Alert、无 NVD 卡）                 |
| 3-默认1              | 2590:1303  | 步骤3 分析报告 Tab                                      |
| 3-默认2              | 2590:1908  | 步骤3 监管反馈 Tab                                      |
| 3-上报               | 2590:2501  | 步骤3 上报操作区（未上报标签/同步时间/上报漏洞）        |
| 3-无效漏洞1          | 2613:14208 | 步骤3 无效 · 分析报告 Tab                               |
| 3-无效漏洞2          | 2613:14445 | 步骤3 无效 · 监管反馈 Tab（主按钮"保存并结束流程"）     |
| 4-默认               | 2613:13592 | 步骤4 漏洞协同                                          |
| 5-默认               | 2590:2117  | 步骤5 漏洞修复                                          |
| 6-默认               | 2613:6317  | 步骤6（待生成 / 待创建Issue）                           |
| 6-默认               | 2613:13119 | 步骤6（已生成 / 已创建）                                |
| 上报漏洞分析报告弹窗 | 2613:18211 | 上报确认弹窗                                            |

#### 4.2 页面公共框架（重构后）

| 区块               | 设计稿内容                                                                                                                                                                                                                                                                                                                             |
| ------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 页头卡             | `返回` 按钮 + 漏洞名称 + CVSS 等级标签（未评分灰色 `CVSS--`；已评分橙色实心 `CVSS4.3 中危`，无空格）+ 元信息行：软件、版本、处理责任人、创建时间 + 右上角 `展开明细 / 收起详情` 切换                                                                                                                                                   |
| 详情条             | 展开时显示：漏洞描述 ｜ CVSS 向量（两段并列，浅灰底条）；用户确认：展开态样式以当前代码实现为准，不再调整                                                                                                                                                                                                                              |
| 六步步骤条         | ①漏洞分析-有效性判定与CVSS → ②漏洞评审-清单导出、纪要 → ③漏洞上报-分析报告、监管反馈、NVD 上报 → ④漏洞协同-禁运期、披露策略、CVE → ⑤漏洞修复-受影响分支PR登记 → ⑥漏洞披露-私有披露 OSV、公开披露；横向连接线；状态样式：已完成=灰底勾选图标，进行中=蓝色实心圆白字数字+标题蓝字+副标题深色+当前步骤底部蓝色下划线，未开始=灰底灰字数字 |
| 底部 sticky 操作栏 | 左侧 `●草稿已自动保存 · 最近更新 YYYY-MM-DD HH:mm:ss`；右侧按钮组随步骤变化（上一步/保存草稿/下一步/结束分析/保存并结束流程/保存并完成披露；「结束分析」为无效漏洞专属主按钮，见 4.3 判定无效专属内容），主操作为蓝色主按钮；步骤1 初始态（未填写）不显示 sticky 栏                                                                    |

**像素级样式规格（来源 node 2580:15608 已填态）**

- 整体容器：内容区宽 1655px，位于 x=244、y=109（背景灰块 #F1F3F6 为 1696×1385，x=224、y=88）；页头卡+步骤条合为一张卡，内容卡区起点 y=257，卡间间距 16px。

> 卡头 padding 跨画布实测统一结论：所有卡头固定高 49px、内容垂直居中（等效上下 padding 9px/8px）；页头卡第一行水平 padding `9px 32px 8px 24px`（右侧 32px 容纳「展开明细/收起详情」操作区），步骤 2~6 业务卡卡头统一 `9px 24px 8px`。实现按「高 49 + 垂直居中 + 左右 24px」处理，不逐像素复刻上下 padding。

**块1 `页头卡`**

- 容器：白底 #FFFFFF，圆角 4px 4px 0 0，边框上+左右 1px #E4E7ED（strokeWeight 1px 1px 0px），min-height 49，padding 9px 32px 8px 24px；内部行宽 1599，两端对齐。
- 布局：左组 row gap 16px（返回按钮 ‖ 竖线 ‖ 漏洞名组 ‖ 竖线 ‖ 元信息组）；右侧「展开明细」row gap 4px。
- 元素：
  - 返回按钮：白底、边框 1px #DCDFE6、圆角 4、高 32、padding 4px 16px、内组 gap 6px；图标 arrow-left 16×16（fill 未标注）+ 文案「返回」14px Medium/22px #575D6C。
  - 竖分隔线：宽 0×高 20，描边 1px；漏洞名左侧线 #E9EEF5，右侧线 #E4E7ED。
  - 漏洞名组（gap 10px）：「aaa这里是漏洞名称」PingFang SC 400/15px #191919；CVSS 标签：bg #FFA034、圆角 4、padding 0 8px、gap 10，文字「CVSS4.3 中危」白字 14px Medium/22px。
  - 元信息组（gap 16px）：「软件：kernel」「版本：5.10.0」「处理责任人：chenhaixing」「创建时间：2026-06-27 14:25:41」；label 12px #86909C，值 12px #191919；值字体混用：kernel/chenhaixing 用 PingFang SC，5.10.0/时间戳用 Inter。
  - 展开明细：文字「展开明细」14px Regular/22px #006BE6 + 图标 ArrowDownBold 16×16（fill 未标注）。

**块2 `详情条（展开态内容）`**

- 歧义备注：本画布为收起态，仅见页头卡下方全宽分隔线（SVG 1655×0，描边 1px #E9EEF5，y=49）；展开态内容未在该画布呈现，几何/样式未标注。

**块3 `六步步骤条`**

- 容器：白底，padding 18px 31px 18px 24px，高 75，边框左右+下 1px #E4E7ED（strokeWeight 0px 1px 1px），圆角 0 0 4px 4px；行 gap 10px。
- 布局：步骤行 row gap 148px；每步竖排列宽固定 127/164/134/154/124/157；步骤主行 gap 8px，副标题占满列宽、右对齐。
- 元素：
  - 已完成圆（步骤1）：24×24、bg #006BE6、圆角 9999px、padding 5px 9px；数字 Inter 700/12px 白字居中。
  - 进行中/未开始圆（步骤2~6 均为未开始态）：24×24、bg #F3F4F6、边框 1px #DCDFE6（居中对齐）、圆角 9999px；数字 Inter 700/12px #86909C。
  - 标题：宽固定 95，13px Medium；当前步骤 #006BE6，未开始 #86909C；文案「漏洞分析」「漏洞评审」「漏洞上报」「漏洞协同」「漏洞修复」「漏洞披露」。
  - 副标题：11px 右对齐；当前步骤 #575D6C（「有效性判定与CVSS」），未开始 #A8ABB2。未开始副标题文案（用户确认：NVD上报 移至步骤3，与设计稿不同）：「清单导出、纪要」「分析报告、监管反馈、NVD上报」「禁运期、披露策略、CVE」「受影响分支PR登记」「私有披露 OSV、公开披露」。
  - 连接线：绝对定位 y=30、165×0，x=118/426/711/1007/1289 共 5 段；x=426 起 4 段描边 1px #E9EEF5，第一段（x=118 已完成段）描边未标注。
  - 当前步骤下划线：绝对定位 x=24、y=73，127×2，bg #006BE6。

**块4 `sticky 操作栏`**

- 容器：白底 1696×60，顶部描边 1px #E4E7ED，绝对定位 x=224、y=1360。
- 元素：
  - 左侧（x≈20、y=20、gap 6px）：绿点 6.82×7 bg #41CF79 + 文案「草稿已自动保存 · 最近更新 2026-12-21 10:05:18」12px/20px #86909C。
  - 右侧按钮组（x=1475、y=14、组宽 168、gap 8px）：
    - 次按钮「保存草稿」：80×32，白底、边框 1px #DCDFE6、圆角 4、padding 4px 16px、gap 8px；文字 14px Medium #575D6C。
    - 主按钮「下一步」：80×32，bg #006BE6、圆角 4、padding 4px 16px；文字 14px Medium 白字。

**c2（node 2580:19563 无效态）公共块差异**

- 页头卡标签：灰底 #E9EEF5、无边框、圆角 4、padding 0 8px，文字「CVSS--」14px Medium/22px #575D6C（居中对齐）；页头其余元素与已填态一致。
- 步骤1 副标题取色为 #86909C（已填态为 #575D6C）；歧义备注：两画布对“当前步骤副标题”用色不一致，用户确认取 #575D6C。
- 步骤条、sticky 操作栏：同已填态（含文案「草稿已自动保存 · 最近更新 2026-12-21 10:05:18」、绿点 #41CF79）。

#### 4.3 步骤1 漏洞分析（vulnAnalysis.vue 重构）

**卡1 `\* 漏洞有效性判定`（双选卡）**

- 左卡 **有效漏洞**：描述"确认存在安全影响，展开 CVSS 评分、计划时间及分析正文"；选中态=蓝色边框+浅蓝底+蓝色勾选图标+右侧蓝色实心 radio
- 右卡 **无效漏洞**：描述"误报或不受影响，仅填写非漏洞原因并在上报后终止流程"；选中态=红色边框+浅红底+红色 X 图标+右侧红色感叹号图标
- 判定无效联动：隐藏 CVSS 卡与正文卡，展示 Alert + 非漏洞原因说明卡

**卡2 `\* CVSS 评分与修复计划`（判定有效时展示）**

- 头部右侧：评分标准切换 `CVSS v3.0 / CVSS v3.1`（默认 v3.1）+ `清空评分` 按钮
- **攻击面指标（Exploitability）** 4 项按钮组：
  - 攻击路径 Attack Vector (AV)：网络（N）/相邻（A）/本地（L）/物理（P）
  - 攻击复杂度 Attack Complexity (AC)：低（L）/高（H）
  - 所需权限 Privileges Required (PR)：无（N）/低（L）/高（H）
  - 用户交互 User Interaction (UI)：无需（N）/需要（R）
- **影响面指标（Impact）** 4 项按钮组：
  - 影响范围 Scope (S)：不变（U）/变（C）
  - 机密性 Confidentiality (C)：无（N）/低（L）/高（H）
  - 完整性 Integrity (I)：无（N）/低（L）/高（H）
  - 可用性 Availability (A)：无（N）/低（L）/高（H）
- **右侧"实时CVSS评分定级"面板**：
  - 无数据态：`--` 大字 + `CVSSv3.1` + 绿/黄/橙/红四色分段进度条 + 蓝色浅底提示条"请选择完整8项指标生成向量"
  - 有数据态：`4.3 / 10.0` + `中危`橙色标签 + 进度条 + 向量展示框（`CVSS:3.1/AV:L/AC:L/PR:L/UI:R/S:U/C:L/I:L/A:N` + 复制图标）+ 分割线 + **漏洞修复计划时间** date-picker + 三态联动提示框
  - > **2026-12-28 设计变更（node 2580:15694，本地已实现未提交）**：**分支相关字段全部移出 CVSS 面板**——原「分支是否受影响」单选与「分支」tag 输入框删除，改为下方独立「卡3 分支影响评估」表格卡逐行维护；面板底边与左右指标卡底边 **grid 等高对齐**（`grid-template-columns: minmax(0,1fr) 439px`）；纵向节奏像素实测修正：标题行→12px→分数区→6px→进度条→20px→向量框→**32px**→分割线→32px→日期标签→8px→日期→8px→提示框（高 72）→约 20px→面板底边。
  - **漏洞修复计划时间**：date-picker（占位"请选择日期"，带日历图标）；无受影响分支时禁用并占位"无受影响分支，无需填写修复时间"；下方**三态联动提示框**（两行文案，主行 12px #191919 / 副行 12px #575D6C）：
    - 无分支 → 黄色警示："当前无受影响分支，无需填写修复计划时间 / 若全部分支均不受影响，建议确认是否改判为「无效漏洞」"
    - 存在受影响分支 → 蓝色提示："受影响分支将联动此处修复计划 / 请在下方「分支影响评估」维护多条分支及状态。"
    - 有分支但均不受影响 → 黄色警示："当前录入分支均标记为「不受影响」 / 若全部分支均不受影响，建议确认是否改判为「无效漏洞」"
    - 配色：黄=边框 #FFE1AD/底 #FFFAF0/图标 #FFA034（描边感叹三角）；蓝=边框 #BED8F9/底 #F1F7FE/图标 #006BE6（描边感叹圆）
  - > 2026-12-26 历史变更注记（**已被 2026-12-28 表格卡方案取代**）：分支区块曾改为常显 tag 输入框方案；后端契约沿用——有效漏洞必须至少 1 个分支、不受影响行必须填写原因；无效漏洞后端不校验分支，仅校验 `nonReason` 必填且 ≤4000 字符（前端 maxlength 7000）。后端 DO 字段名 `vuLnAnalyzedBranchModelList` 大小写不规则，回显需同时兼容 `vulnAnalyzedBranchModelList`/`vuLnAnalyzedBranchModelList` 双写（67c3552f8 修复项）。

**卡3 `分支影响评估`（判定有效时展示；2026-12-28 设计变更新增，位于 CVSS 卡与正文卡之间）**

- 可编辑表格（el-table）：列「序号（自动）/ `*分支名称` / `*影响状态` / 不受影响原因（不受影响时必填）/ 操作」，min-width 178/463/168/660/130。
- **分支名称**：纯文本输入框（**非下拉、非 tag 输入**），占位"请输入分支名称"；行内校验（必填、不可重复）错误红边 + 行内提示。
- **影响状态**：分段控件两芯片「受影响」（选中红字 #F5485F）/「不受影响」（选中绿字 #2CA862）；选中芯片白底+边框 #E9EEF5+12px Medium；芯片 `white-space: nowrap` + `flex-shrink: 0` 防挤压换行（134px 容器内按文字自适应）。
- **不受影响原因**：仅该行"不受影响"时启用输入（占位"*请输入不受影响原因"，12px）；"受影响"行显示禁用态输入框占位"受影响分支无需填写原因"；原因必填校验错误行内红字。
- **操作**：删除（Delete 图标 + "删除"14px #191919）。
- 空态：表格内"暂未添加分支，请点击下方按钮添加"。
- 底部添加按钮：整宽、高 48、虚线边框、主蓝「+ 添加分支PR评估」。
- 数据模型：行 `{branchName, isAffect('1'|'0'), noAffectReason}` ↔ 保存/回显契约 `vulnAnalyzedBranchModelList`；保存前逐行校验（分支名必填/不可重复、不受影响行原因必填），错误落行内。

**卡4 `漏洞分析正文`（判定有效时展示）**

- 左侧 4 节导航（竖向列表）：问题背景 / 复现情况 / 漏洞利用源代码分析 / 总结；每节展示 `已填写N字` 或 `待填写`；选中节蓝字+左侧蓝色竖条
- 富文本编辑器：工具栏（字号 14 下拉、正文样式、颜色、加粗/斜体/下划线/删除线、有序/无序列表、对齐、缩进、撤销/重做）

**判定无效专属内容**

> **2026-12-29 设计变更（node 2580:19563 复核）**：无效漏洞流程**止于步骤 1**，不再走「评审 → 上报备案 → 结束」旧链路。步骤 2～6 全部置灰跳过（新增 `is-skip` 步骤态：圆圈 bg #E4E7ED/描边 #DCDFE6、序号与副标题 #A8ABB2、标题 #86909C、不可点击；选中「无效漏洞」卡片时经 `validityChange` 事件实时置灰，切回「有效漏洞」恢复原三态）；详情页强制停留 analyzed（历史已流转数据同样回置）。

- 橙色 Alert 警告条（感叹号圆图标）：**"已判定为无效漏洞：步骤 2～6（评审、上报、协同、修复、披露）已自动置灰跳过，请填写下方原因说明。"**（2026-12-29 按设计稿最新文案修正，原记录为「步骤 4～6（协同、修复、披露）」）
- 卡 `\* 非漏洞原因说明`：多行 textarea（占位"请说明判定为非漏洞的原因……"）+ 右下角字数统计 `0/1000`（2026-12-29 对齐设计稿：前端 maxlength 1000，原实现 7000；后端校验 ≤4000 不变，见 4.10 设计变更与 proposal 验收口径）
- 底部 sticky 栏：`保存草稿` + **`结束分析`**（无效态主按钮，2026-12-29 变更：替代原「下一步」）。点击后仅保存（`POST /analysis/update` 携带 `isActive="0"` + `nonReason`，后端直接置 `state="7"` 已结束，见 VulnAnalysisServiceImpl），**不调用** `/process/next/check`、不进入评审等后续步骤；成功仅提示一条「已结束分析！」（保存链路 silent 参数抑制「已保存！」）

**像素级样式规格（来源 node 2580:15608 / 2580:19563）**

**块1 `卡1 有效/无效双选卡`**（卡头同公共框架：标题「\* 漏洞有效性判定」）

- 容器：卡体白底，padding 18px 31px 18px 24px，边框左右+下 1px #E4E7ED，圆角 0 0 4px 4px；两选项卡 row gap 16px。
- 布局：单卡 792 宽、row、padding 12px 16px、alignItems center、gap 16px、圆角 4。
- 元素：
  - 图标底座：38×38、padding 9px 10px、居中、圆角 4；内图标 24×24。
  - 右侧列：标题行（space-between、居中）+ 描述（宽固定 503、12px/20px #86909C、左对齐）。
  - 标题「有效漏洞」/「无效漏洞」：14px Medium/22px #191919。
  - 描述原文：「确认存在安全影响，展开 CVSS 评分、计划时间及分析正文」/「误报或不受影响，仅填写非漏洞原因并在上报后终止流程」。
- 默认态（c2 有效卡、c1 无效卡）：卡白底、边框 1px #DCDFE6；图标底座 bg #F1F3F6；有效图标 Select 24×24（fill 未标注）；radio 16×16 白底、边框 1px #DCDFE6（c1 无效卡为 #DBDBDB）、圆角 16、无内点（待选）。
- 选中态=有效（c1）：卡 bg #F1F7FE、边框 1px #006BE6；图标底座 bg #006BE6；radio 16×16 白底、边框 1px #006BE6、内点 8×8 #006BE6。
- 选中态=无效（c2）：卡 bg #FFF5F5、边框 1px #F5485F；图标底座 bg #F5485F；radio 16×16 bg #FFF5F5、边框 1px #F5485F、内点 8×8 #F5485F。

**块2 `卡2 CVSS 评分与修复计划`**（卡头同公共框架：标题「\* CVSS 评分与修复计划」+ 头部右侧控件）

- 头部右侧（row gap 12px，与标题组 gap 8px）：
  - 「评分标准」12px #575D6C；切换器：bg #F3F4F6、圆角 2、padding 3px 6px，内 row gap 15px；未选「CVSS v3.0」12px #575D6C；选中「CVSS v3.1」：84×22、白底、边框 1px #E9EEF5、圆角 2、padding 3px 14px 2px、文字 12px #006BE6。
  - 「清空评分」按钮：白底、边框 1px #DCDFE6、圆角 4、高 32、padding 4px 16px、gap 8px；图标 RefreshRight 16×16（fill 未标注）+ 文字 14px Medium #575D6C。
- 卡体：白底，padding 16px 32px 16px 24px，三列 row gap 16px。
- 左右指标卡（攻击面/影响面各 1 张）：392 宽、bg #F7F9FC、圆角 4、padding 16px 24px、高 392、gap 10px；标题「攻击面指标（Exploitability）」「影响面指标 \(Impact\)」14px Medium/22px #191919；标题下分割线 516×0 描边 1px #E4E7ED；指标组 column gap 24px。
  - 单项：column gap 12px；标签 12px #191919（原文含转义括号，如「攻击途径 Attack Vector \(AV\)」）；按钮组 row gap 8px。
  - 按钮：高 28、圆角 2、padding 4px 50px、宽固定（123/167/168/254 等）、文字 12px/20px；未选：白底、边框 1px #E4E7ED、文字 #575D6C；选中：bg #F1F7FE、边框 1px #006BE6、文字 12px Medium #006BE6。
  - 选项文案原文：AV「网络（N）/相邻（A）/本地（L）/物理（P）」；AC「低（L）/高（H）」；PR「无（N）/低（L）/高（H）」；UI「无需（N）/需要（R）」；S「不变（U）/变（C）」；C/I/A「无（N）/低（L）/高（H）」。歧义备注：各组选中项随画布态逐项不同，规格只描述选中/未选样式本身。
- 右侧「实时CVSS评分定级」面板：宽 439、白底、边框 1px #E4E7ED、圆角 4、padding 16px 20px；面板内分区间隔线 392×0 描边 1px #E9EEF5；**面板底边与左右指标卡底边对齐**（2026-12-28 实现为 grid 两列 `minmax(0,1fr) 439px` 等高拉伸，替代原 flex 方案）。
  - 标题行（space-between）：「实时CVSS评分定级」14px Medium/22px #191919 + 等级标签：bg #FFF7EC、边框 1px #FFD4AD、圆角 4、padding 0 8px，文字「中危」14px/22px #D96600。
  - 评分大字区（高 63）：「4.3」Inter 700/38px #191919；「/ 10.0」Inter 400/13px #86909C（x=60、y=23）；右上「CVSSv3.1」Inter 400/13px #86909C（x=331）；进度条 SVG 392×11（y=52；SVG 无 fills，分段色值经渲染图逐像素采样实测：绿 `#41CF79`（0~~3.9 分）/ 黄 `#F5C211`（4.0~~6.9 分）/ 橙 `#FFA034`（7.0~~8.9 分）/ 红 `#F5485F`（9.0~~10 分），四段宽度比 4:3:2:1，段间 1px 透明间隙）。
  - 向量框：bg #F7F9FC、边框 1px #E9EEF5、圆角 4、高 32、padding 10px；文字「CVSS:3.1/AV:L/AC:L/PR:L/UI:R/S:U/C:L/I:L/A:N」Inter 400/10.5px #191919 + 复制图标 10.5×10.5。
  - 纵向节奏（2026-12-28 设计稿 2x 导出逐段像素扫描实测）：标题行→12px→分数区→6px→进度条→20px→向量框→**32px**→分割线→32px→「漏洞修复计划时间」标签（12px #191919）→8px→date-picker→8px→提示框→约 20px→面板底边；date-picker：高 32、白底、边框 1px #DCDFE6、圆角 4、Calendar 图标 14×14 + 占位「请选择日期」14px/18px #A8ABB2；提示框：高 72、padding 16、圆角 4、两行文案 12px/20px（主行 #191919、副行 #575D6C）、图标 16×16，黄警示 #FFFAF0/#FFE1AD 与蓝提示 #F1F7FE/#BED8F9 两态（见 4.3 卡2 三态语义）。
  - > 2026-12-28 设计变更：原画布（node 2580:15608 等）中面板内的「分支是否受影响」单选（radio 16×16 + 内点 8×8 #006BE6）与「受影响分支」tag 输入框（高 32、tag bg #F1F7FE/边框 #BED8F9/删除钮 12×12）已**移出本面板**，由「卡3 分支影响评估」表格卡承接（见块 2.5）；分割线上方区域（标题/分数/进度/向量）样式不变。

**块2.5 `卡3 分支影响评估`**（2026-12-28 设计变更新增，node 2580:15694）

- 卡头：row、bg #FAFAFA、padding `9px 24px 8px`（左右对称 24px，与公共卡头 `0 32px 0 24px` 不同）、space-between、center、高约 49、边框 #E4E7ED（上/左/右 1px、下 0）、圆角 4px 4px 0 0；标题「分支影响评估」14px Medium/22px #191919（无必填星号、无右侧控件）。
- 卡体：bg #FFFFFF、padding 16px 24px 32px、边框 #E4E7ED（左/右/下 1px、上 0）、圆角 0 0 4px 4px；表格与添加按钮纵向 gap 16px。
- 表格：表头行 bg #FAFAFA、文字 12px Medium #575D6C（必填列头 `*` 红星）；列「序号（自动）/ *分支名称 / *影响状态 / 不受影响原因（不受影响时必填）/ 操作」，min-width 178/463/168/660/130。
- 行内控件：
  - 分支名称：el-input 高 32、占位「请输入分支名称」；错误态红边 + 行内红字（必填/不可重复）。
  - 影响状态：分段控件容器宽 134、bg #F3F4F6、圆角 2、padding 3px 8px、芯片 gap 8；芯片高 22、padding 0 6px、12px、`white-space: nowrap` 不换行；选中=白底+边框 1px #E9EEF5+Medium，「受影响」#F5485F、「不受影响」#2CA862；未选=#575D6C。
  - 不受影响原因：仅"不受影响"行启用，占位「*请输入不受影响原因」12px；"受影响"行为禁用态占位「受影响分支无需填写原因」。
  - 操作：删除（Delete 图标 14×14 + 文字 14px #191919、gap 6px）。
- 空态：表格内居中灰字「暂未添加分支，请点击下方按钮添加」。
- 添加按钮：整宽、高 48、虚线边框、白底、主蓝「+ 添加分支PR评估」（Plus 图标 + 14px #006BE6）。

**块3 `卡4 漏洞分析正文`**（卡头同公共框架：标题「漏洞分析正文」，右侧「已填写2/4章节」——「2/4」为蓝色 #006BE6，其余 12px #575D6C）

- 容器：卡体白底、高 388、边框左右+下 1px #E4E7ED、圆角 0 0 4px 4px。
- 左侧导航：宽 228，内部列 padding 16px 12px、bg #FAFAFA、圆角 4px 0 0 4px、gap 16px；单项高 48、padding 0 8px 0 24px、gap 7px、圆角 2。
  - 选中项：bg #F1F7FE、左竖条 2×48 #006BE6；标题 13px Medium/18px #006BE6（「问题背景」）+「已填128字」11px/20px #006BE6；绿点 7×7 #41CF79（x=9、y=10）。
  - 未选中项：无底色、左竖条 1×48（fill 未标注/空）；标题 13px/18px #191919（「复现情况」「漏洞利用源代码分析」「总结」）；已填项「已填51字」11px #86909C + 绿点 #41CF79；未填项「待填写」11px #86909C + 灰点 7×7 #DCDFE6（x=9、y=12）。
- 富文本区：绝对定位 x=244、y=16，1379×356，白底、边框 1px #E4E7ED、圆角 4。
  - 工具栏：bg #EFF3F8、高 40、padding 0 16px、gap 8px（歧义备注：工具栏标宽 1419 大于容器 1379）。
  - 工具栏元素：字号「14」Roboto 400/14px/16px #575D6C + chevron-down 16×16；分隔线 0×40 描边 1px #E4E7ED；富文本按钮 20×20、padding 2px、圆角 2；颜色按钮 20×20 内色块 16×16 bg #575D6C 圆角 1000px；图标组顺序：加粗/斜体/下划线/删除线 ‖ 对齐左/中/右 ‖ 有序/无序列表 ‖ 图片/链接（图标 16×16，fill 未标注）。
  - 正文示例：「在openEuler kernel 5.10.0 本地特定调用路径下，存在输入参数边界校验不完整的问题。」14px/22px #191919（x=16、y=61、宽 549）。

**无效态差异（node 2580:19563）**

- 布局：内容卡区仅剩 2 卡 + Alert（CVSS 卡与正文卡隐藏，画布中不渲染）；内容卡区起点 y=249（已填态 y=257）。
- 橙色 Alert：全宽、高 40、bg #FFF7EC、圆角 2、padding 9px 16px、gap 8px；图标 exclamation-circle-fill 16×16（fill 未标注）；文案原文「已判定为无效漏洞：步骤 2～6（评审、上报、协同、修复、披露）已自动置灰跳过，请填写下方原因说明。」14px/22px #1D2129（2026-12-29 按设计稿最新文案修正，原记录为「步骤 4～6（协同、修复、披露）」）。
- 卡 `\* 非漏洞原因说明`：总高 421，卡头同公共框架，卡体高 375；
  - textarea：高 319、白底、边框 1px #DCDFE6、圆角 4，位于卡体 x=24、y=16；占位文案「请说明判定为非漏洞的原因……」14px/22px #86909C（x=12、y=5）；右下角拖拽图标 8×8（x=1589、y=309）。
  - 字数统计：「0/1000」宽 200、12px/20px 右对齐 #575D6C，位于 textarea 下方右下角（与 textarea gap 4px）。2026-12-29 对齐设计稿：前端 maxlength 1000（原实现 7000；后端校验 ≤4000）。
- 底部按钮组：无效态为「保存草稿」+「结束分析」（主按钮，2026-12-29 设计变更替代「下一步」；结束分析仅保存不流转，后端置 `state="7"` 已结束），有效态/已填态保持「保存草稿」+「下一步」。

#### 4.4 步骤2 漏洞评审（vulnReview.vue 重构）

- 卡1 `漏洞评审清单` + 右上角标签 `待导出`：XLSX 绿徽标 + 文件名 `openEuler_0day评审漏洞清单_<漏洞名>_YYYYMMDD.xlsx` + 描述"包含漏洞基础档案、CVSS 3.6 评分向量、受影响分支及修复计划_约48KB" + `⬆ 导出漏洞清单` 按钮。**状态流转（2026-12-24 用户确认）**：导出漏洞清单成功后标签刷新为 `已导出`，仅表示当前次操作状态（本地会话态，不持久化，重新进入页面重置为 `待导出`）；`已导出` 标签配色沿用模块状态标签惯例（bg #D9E9FB、文字 #006BE6，同「已上报」），设计稿未提供该变体
- 卡2 `评审会议纪要与邮件通知`：
  - 虚线上传区：回形针图标 + "点击上传或将评审会议纪要文件拖拽至此" + "支持 .doc .docx .pdf，单个文件不超过50MB"（接口契约；原设计稿 ".png .jpg .pdf .log 20MB" 与接口不符，按接口为准）
  - 已上传文件条（单文件覆盖更新模型）：PDF 红徽标 + 文件名 + `上传于 YYYY-MM-DD HH:mm 上传人：xxx` + 操作 `下载 / 替换`（2026-12-24 用户确认维持原样：设计稿"删除"图标与"预览"改名本期均不做，待删除接口与设计方确认后再议；接口仅支持覆盖上传/下载）
  - 底栏：邮件图标 + "邮件通知将随附：<纪要文件名>（通知范围：安全委员会与责任人）" + `发送邮件通知` 按钮（契约缺口：接口文档未提供评审邮件接口；2026-12-24 用户确认本期不做该功能，按钮置灰 + tooltip 文案定为「当前暂不支持发送邮件通知」，不再用"接口暂未提供"表述）
- 卡3 NVD 上报卡：**已确认归属步骤3**（设计稿步骤2 两画布均无此卡，补拉画布 2613:13983 复核确认；像素规格与语义见 4.5 块1，当前代码该卡已在 vulnEscalation.vue）；vulnReview.vue 不含此卡，步骤2 副标题去掉「NVD上报」
- **无效漏洞差异**：橙色 Alert **"当前漏洞已判定为无效，评审备案后可直接跳至「漏洞上报」归档，无需执行 NVD 上报。"**；无 NVD 卡；仅保留清单+纪要两卡
  > 2026-12-29 流程变更注记：无效漏洞止于步骤 1 后，本无效态 UI 在新流程下不可达（代码保留为遗留展示路径；对应设计稿画布 2-无效漏洞 2613:13769 为旧流程稿）

**像素级样式规格（来源 node 2580:20175「2-默认」，步骤2 漏洞评审默认态）**

公共框架部分（页头卡、详情条、六步步骤条）同公共框架（4.2 节），本节不重复；两卡纵向间距 16px（同公共框架）。卡容器公共项：白底 #FFFFFF + 1px #E4E7ED 边框 + 圆角 4px，卡头 bg #FAFAFA 高 49px。⚠ 歧义备注：本画布实测卡头 padding 为 `9px 24px 8px`、卡体 padding 为 `16px 24px`（卡1 为 `16px 24px 24px`），与 4.2 公共框架描述的「卡头 padding 0 32px 0 24px / 卡体 padding 18px 32px 18px 24px」不一致，以下按本画布实测值记录。

**块1 卡1 `漏洞评审清单`**（node 2653:1314，宽 1655px）

- 卡头（#2653:1315）：row，bg #FAFAFA，padding `9px 24px 8px`，space-between，center，高 49px，边框 #E4E7ED（上/左/右 1px、下 0），圆角 `4px 4px 0 0`。
  - 左：标题 `漏洞评审清单`，PingFang SC Medium 500 / 14px / 行高 22px / #191919。
  - 右：状态标签（组件 1689:14643「类型=普通,颜色=灰色」）：row，padding `0 8px`，gap 10px，bg #E9EEF5，圆角 4px；文案 `待导出`，PingFang SC Medium 500 / 14px / 行高 22px / #575D6C，水平居中（变体样式 549:15156）。
- 卡体（#2653:1319）：row，bg #FFFFFF，padding `16px 24px 24px`，gap 16px，边框 #E4E7ED（左/右/下 1px、上 0），圆角 `0 0 4px 4px`。
  - 文件条（#2653:1320）：column，bg #F7F9FC，padding `14px 16px`，gap 10px，高 72px、宽撑满（=1655−48），边框 #E4E7ED 1px，圆角 4px。歧义备注：父级链声明固定高 162/189 与内容实际高度不一致，实现按内容 hug 还原。
    - 行（#2653:1321）：row，space-between，center。
      - 左组（#2653:1322）：row，center，gap 14px。
        - XLSX 徽标（#2653:1323）：44×44px，column，padding `15px 7px 16px`，center/center，bg #F0FFF4，边框 #B5ECC8 1px，圆角 4px；文字 `XLSX`，Inter Bold 700 / 11.5px / #2CA862。
        - 文件信息（#2653:1325）：column，stretch，gap 4px，宽 378px。
          - 文件名 `openEuler_0day评审漏洞清单_aaa_20260628.xlsx`（示例数据，格式 `openEuler_0day评审漏洞清单_<漏洞名>_YYYYMMDD.xlsx`）：PingFang SC Regular 400 / 13px / #191919（行高未标注）。
          - 描述 `包含漏洞基础档案、CVSS 3.6 评分向量、受影响分支及修复计划_约48KB`：PingFang SC Regular 400 / 11.5px / #86909C（行高未标注）。
      - 右：次要按钮（#2653:1328）：row，padding `4px 16px`，center，gap 8px，高 32px，bg #FFFFFF，边框 #DCDFE6 1px，圆角 4px；内含 upload2 图标 16×16（色值未标注）+ 文案 `导出漏洞清单`，PingFang SC Medium 500 / 14px / 行高 22px / #575D6C。
  - 卡头下另有 1px #E9EEF5 横线（绝对定位 y=49、宽 818）。歧义备注：疑似设计稿冗余描边，可忽略。

**块2 卡2 `评审会议纪要与邮件通知`**（node 2584:21163，宽 1655px 撑满，bg #FAFAFA，圆角 4px）

- 卡头（#2584:21164）：同块1 卡头规格（bg #FAFAFA、高 49、padding `9px 24px 8px`、space-between）；标题 `评审会议纪要与邮件通知` 14px Medium 500 / 行高 22px / #191919；卡头下另有 1px #E9EEF5 全宽装饰线（同块1 歧义备注）。
- 卡体（#2584:21169）：column，bg #FFFFFF，padding `16px 24px`，gap 12px，边框 #E4E7ED（左/右/下 1px）。歧义备注：声明固定高 300px，但内容实际 16+200+12+56+12+49+16=361px，实现按内容 hug 还原。
  - 虚线上传区（#2588:786）：column，center/center，gap 8px，宽 1607px（=1655−48）、高 200px，bg #FAFAFA，边框 #DCDFE6 1px 虚线（dash 4 / gap 3），圆角 8px。
    - 回形针图标（#2588:788）：23.32×25px，描边 #191919 1.8px（外层 frame padding `2px 3px`）。
    - 上传说明（#2588:789）：column，center，gap 3px。
      - `点击上传或将评审会议纪要文件拖拽至此`：12/辅助说明文字（PingFang SC Regular 400 / 12px / 行高 20px）/ #191919。
      - `支持 .png .jpg .pdf .log，单个文件不超过20MB`：12/辅助说明文字 / #575D6C。
  - 已上传文件条（GROUP 2588:793）：1607×56px。歧义备注：设计稿为绝对定位布局，实现建议改 row + space-between。
    - 底板（#2588:805）：1607×56，bg #FFFFFF，边框 #E4E7ED 1px，圆角 4px。
    - PDF 徽标（#2588:807，位于 x=14,y=10）：36×36px，column，padding `12px 8px`，center/center，bg #FFF5F5，边框 #FFC4C6 1px，圆角 4px；文字 `PDF`，Inter Bold 700 / 10.5px / #CF324C。
    - 文件名（x=62,y=12.5）：`20260628_0day漏洞评审会议纪要_aaa.pdf`（示例），13/正文-小（PingFang SC Regular 400 / 13px / 行高 18px）/ #191919。
    - 元信息（x=62,y=32）：`1.24 MB 上传于 2026-06-28 15:10  上传人：chenhaixing`，PingFang SC Regular 400 / 11px / #86909C（行高未标注）。
    - 右侧操作组（x=1503,y=19.75）：row，gap 16px：`预览` 12px Regular / #006BE6；`替换` 12px Regular / #575D6C；删除图标（delete）16×16（色值未标注）。（行高未标注）
  - 邮件通知底栏（#2590:828）：row，bg #FAFAFA，padding `9px 24px 8px`，space-between，center，高 49px，圆角 `0 0 4px 4px`。
    - 左组（#2590:829）：row，center，gap 8px：message 邮件图标 16×16（色值未标注）+ 文案组（row center）：`邮件通知将随附：` 12px Regular / #575D6C + `20260628_0day漏洞评审会议纪要_aaa.pdf` 12px Regular / #191919 + `（通知范围：安全委员会与责任人）` 12px Regular / #575D6C（行高均未标注）。
    - 右：次要按钮（#2590:847）：同块1 导出按钮规格（padding `4px 16px`、高 32、bg #FFFFFF、边框 #DCDFE6 1px、圆角 4）；内含 message 图标 16×16 + `发送邮件通知`，PingFang SC Medium 500 / 14px / 行高 22px / #575D6C。

**块3 底部 sticky 操作栏右侧按钮组**（node 2590:1283；容器 1696×60px、白底 #FFFFFF、padding `14px 45px 14px 20px`；左侧自动保存文案同公共框架/4.2 节，不重复）

- 右侧按钮组（#2580:20425）：row，center，gap 8px，顺序：`上一步` → `保存草稿` → `下一步`。
- 次要按钮（`上一步`/`保存草稿`，组件 2580:19275）：80×32px，padding `4px 16px`，center/center，gap 8px，bg #FFFFFF，边框 #DCDFE6 1px，圆角 4px；文案 14px Medium 500 / 行高 22px / #575D6C。
- 主要按钮（`下一步`，组件 2580:19271）：80×32px，padding `4px 16px`，bg #006BE6（主蓝 fill_88eacc35），圆角 4px，无边框；文案 14px Medium 500 / 行高 22px / #FFFFFF。

**块4 NVD 上报卡**：步骤2 两画布（2580:20175 默认态、2613:13769 无效态）均未包含 NVD 上报卡（仅清单卡 + 纪要卡）；已补拉画布 2613:13983 复核，同样无该卡。该卡实际呈现在步骤3 画布 2590:1303（卡头标题「漏洞评审清单」），像素规格见 4.5 块1，本节不编造。**用户已确认（2026-12-23）：NVD 卡归属步骤3。**

**无效态差异（node 2613:13769）**（与默认态相同部分不重复）

- **橙色 Alert 警告条**（实例 #2613:14198，组件 Alert「类型=警告」2580:19977）：column，stretch，padding `9px 16px`，alignItems stretch，gap 8px，高 40px，bg #FFF7EC，圆角 2px，无边框；组件属性：操作按钮=false、可关闭=false、图标=true。位于公共框架卡与两卡列表之间（全宽）。
  - 图标：`tips/exclamation-circle-fill`（感叹号实心圆）16×16（icon-wrapper「尺寸=16」居中包裹）；图标色值未标注（组件变体为「警告」橙系）。
  - 文案（单行，高 22px）：`当前漏洞已判定为无效，评审备案后可直接前往「漏洞上报」归档，无需执行 NVD 上报。`，14/CN-Regular（PingFang SC Regular 400 / 14px / 行高 22px）/ #1D2129。
- 页头卡 CVSS 标签变为灰色 `CVSS--`（同 4.2 未评分态），无橙标。
- **无 NVD 上报卡**：仅保留 卡1 `漏洞评审清单` + 卡2 `评审会议纪要与邮件通知` 两卡，结构与样式与默认态逐节点一致（标题/标签/按钮文案均相同），规格见块1/块2。
- sticky 栏右侧按钮组无差异：仍为 `上一步` / `保存草稿` / `下一步`（蓝主按钮），规格同块3。

#### 4.5 步骤3 漏洞上报（vulnEscalation.vue 重构 + 上报确认弹窗）

- NVD json 卡（卡头标题「漏洞评审清单」；设计稿步骤2 两画布均无此卡，**用户已确认归属步骤3**，像素规格见下方块1；含"是否已发布到NVD"是/否单选保存逻辑，当前代码已在 vulnEscalation.vue）
- 卡 `漏洞上报` + **Tabs："分析报告 / 监管反馈"**（选中 Tab 底部蓝色下划线）：
  - 分析报告 Tab：富文本编辑器（同步骤1 卡3）+ 已填内容
  - 监管反馈 Tab：textarea 占位"请输入监管反馈内容与要求……"（> **2026-12-24 交互细化变更（已实现，916d67aaa）**：实际实现为 **WangEditor 富文本编辑器**，字段 `detailInfo.feedbackContent`，含右上角"同步反馈数据"按钮（RefreshRight 图标），与"分析报告"Tab（`content` + 同步分析数据）结构对等；高 494，占位文案不变）
- 操作区：标签 `未上报` + "最近同步时间：YYYY-MM-DD HH:mm:ss" + `下载报告` 按钮 + 主按钮 `⬆ 上报漏洞`（2026-12-24 用户确认：无效漏洞态文案同样为 `上报漏洞`，画布原文 `上传报告` 不采用）
- **上报确认弹窗 `确认上报漏洞分析报告?`**（新增子组件）：
  - 标题行：蓝色信息图标 + 标题 + 右上角 × 关闭
  - 灰色信息面板 4 行：漏洞名称 / CVSS评分（`4.3 中危`橙色标签）/ CVSS矢量 / 计划修复时间
  - 说明文字："上报后将正式提交分析报告并记录上报回执时间，后续仍可补充监管反馈或重新上报。"
  - 按钮：`确认上报`（蓝主）+ `取消`
- **无效漏洞差异**：橙色 Alert **"该漏洞已判定为无效，完成本次上报备案后流程即终止，无需进入协同、修复与披露环节。"**；底部主按钮变为 **`保存并结束流程`**
  > 2026-12-29 流程变更注记：无效漏洞止于步骤 1 后，本无效态 UI（含「保存并结束流程」）在新流程下不可达（代码保留为遗留路径；对应设计稿画布 3-无效漏洞 2613:14208/2613:14445 为旧流程稿）

**像素级样式规格（来源 node 2590:1303「分析报告」Tab 基底；画布内容区宽 1655，置于灰底 #F1F3F6 之上；公共色值：主蓝 #006BE6、浅蓝底 #F1F7FE、边框 #E4E7ED、浅分隔线 #E9EEF5、卡头浅灰 #FAFAFA、正文 #191919、次级灰字 #86909C、灰字/图标 #575D6C、未开始步骤灰 #A8ABB2；正文样式 PingFang SC：`14/表头单项、正文加粗`=Medium 500 14/22，`16/卡片、表格标题、数字`=Medium 500 16/24，`14/正文`=Regular 400 14/22，`12/辅助说明文字`=Regular 400 12/20；图标框统一 16×16）**

**块1 `NVD json 卡（漏洞评审清单）`**

- 卡体公共框架：白底 + 1px #E4E7ED + radius 4；卡头 bg #FAFAFA 高 49（padding 9px 32px 8px 24px），标题"漏洞评审清单" 14 Medium #191919；卡体 padding 16px 24px gap 16，白底，边框 0 1px 1px，radius 0 0 4 4
- 文件条：底 #F7F9FC、1px #E4E7ED、radius 4、高 72、padding 14px 16px、内部 gap 10
  - 左徽标块 44×44：底 #F1F7FE、1px #BED8F9、radius 4，内容文字 `\{ \}`（Inter Bold 700 12，#006BE6，居中）
  - 中间文本列宽 378、gap 4：标题"生成NVD上报json文件" 13 Regular #191919（无行高标注）；描述"这里是描述文字" 11.5 Regular #86909C（未标注行高）
  - 右按钮 `去生成`：白底、1px #DCDFE6、radius 4、高 32（padding 4px 16px、gap 8）、TopRight 图标 16×16 + 文字 14 Medium #575D6C
- 文件条与表单间水平分割线 1655×1 #E9EEF5
- 表单行 gap 24：label"是否已发布到NVD：" 12 Regular #191919（12/辅助说明文字）；单选组 gap 16
  - `是`：未选中 radio（16×16 描边图标）+ 文字 12 Regular #191919
  - `否`：选中 radio 16×16 白底、1px #006BE6、radius 16 + 内圆 8×8 #006BE6 + 文字"否" 12 Regular #191919

**块2 `漏洞上报卡 Tabs 头`**

- 卡容器：radius 4、底 #FAFAFA；卡头高 49（padding 9px 24px 8px）、bg #FAFAFA、边框 1px 1px 0、radius 4 4 0 0、左右两组件 space-between
- Tabs 组（左）：两个 Tab 项「分析报告 / 监管反馈」，每项为 content 列（文字行 padding 12px 0 10px、gap 10）+ 前后各一个 20×20 padding 实例（`.Tabs/padding_20px`）
  - Tab 文字 16 Medium #575D6C（16/卡片、表格标题、数字）
  - 选中项（分析报告）：指示器 宽随文字×高 2、#006BE6；未选中项（监管反馈）：底线 高 2、#E4E7ED
  - 歧义备注：Tab 间距未直接标注 gap，由每项左右各 20px padding 实例叠加（相邻 Tab 视觉间隔约 40px），按子块宽度公式反推
- 卡头下缘另有整宽 2px #E9EEF5 线（y=48）+ 选中 Tab 下 64×2 #006BE6 高亮条（x=24,y=47），与指示器语义重复（设计稿冗余元素，按原图保留）
- 卡头右侧上报操作区见块3

**块3 `上报操作区（Tabs 卡头右侧）`**

- 左分组（row，gap 4）：
  - 标签 `未上报`：底 #E9EEF5、radius 4、padding 0 8px、文字 14 Medium #575D6C 居中（标签组件"类型=普通， 颜色=灰色"）
  - 时间"最近同步时间：2026-12-22 16:37:04"：Inter Regular 400 12、#575D6C、右对齐
- 竖分隔线：宽 0、高 20、1px #E9EEF5
- 右分组（row，gap 8）：
  - `下载报告`：白底、1px #DCDFE6、radius 4、高 32（padding 4px 16px、gap 8）、download 图标 16×16 + 文字 14 Medium #575D6C
  - 主按钮 `上报漏洞`：底 #F1F7FE、1px #006BE6、radius 4、高 32（padding 4px 16px、gap 8）、Promotion 图标 16×16（透明填充，描边样式）+ 文字 14 Medium #006BE6

**块4 `分析报告 Tab 内容（富文本编辑器）`**

- 卡体：高 566、padding 16px 24px、gap 12、白底、边框 0 1px 1px
- 编辑器容器：白底、1px #E4E7ED、radius 4、column、gap 21、自适应填充
- 工具栏"Text Editor Controls"：高 40、padding 0 16px、gap 8、底 #EFF3F8，从左到右：
  - 字号选择：文字"14"（Roboto Regular 400 14/16、#575D6C）+ chevron-down 16×16，gap 4
  - 竖分隔线：宽 0、高 40、1px #E4E7ED
  - 正文样式按钮：20×20（padding 2、radius 2）、text 图标；颜色按钮：20×20 内 #575D6C 圆点 16×16（radius 1000px）
  - 竖分隔线 + 富文本图标组（每组 row padding 2、gap 8、图标 16×16）：加粗 / 斜体 / 下划线 / 删除线｜竖分隔线｜对齐左 / 对齐中 / 对齐右｜竖分隔线｜有序列表 / 无序列表｜竖分隔线｜图片 / 链接
- 右上角"同步分析数据"按钮组（绝对定位 x=1476、y=10，gap 6）：RefreshRight 16×16 + 文字 14 Regular #575D6C
- 已填正文：绝对定位 x=30、y=65、宽 747、14 Regular #191919（14/正文）；内容文案见 4.5 语义节
- 卡头与卡体间分割线 1655×2 #E9EEF5（y=48）

**块5 `底部 sticky 栏（本步骤按钮组）`**

- 栏体：宽 1696×高 60、白底、padding 14px 45px 14px 20px、内部行 gap 10（内容行宽 1630.97，space-between）；栏上方 1px #E4E7ED 分割线
- 左侧：绿点 6.82×7 #41CF79 + "草稿已自动保存 · 最近更新 2026-12-21 10:05:18" 12 Regular #86909C（12/辅助说明文字）
- 右侧按钮组（gap 8）：`上一步`、`保存草稿` = 次要按钮（白底、1px #DCDFE6、radius 4、固定 80×32、padding 4px 16px、文字 14 Medium #575D6C）；主按钮 `下一步` = 主要按钮（底 #006BE6、radius 4、高 32、padding 4px 16px、文字 14 Medium #FFFFFF）

**监管反馈 Tab 差异（node 2590:1908）**

- Tab2 选中/内容仅体现为：编辑器区域占位文字"请输入监管反馈内容与要求……"，14 Regular、#86909C（占位灰），绝对定位 x=30、y=65、宽 196×高 22；无工具栏差异
- 歧义备注：该画布 Tab 头数据仍为「分析报告」选中（指示器 #006BE6）、「监管反馈」底线 #E4E7ED，与画布语义（监管反馈态）不一致，以数据为准记录
- **实现标注（2026-12-24）**：实现未按本画布"无工具栏差异"处理——监管反馈 Tab 与分析报告 Tab 同样使用带完整工具栏的 WangEditor 富文本，见 4.5 语义节变更标注
- 其余（NVD 卡 / Tabs 头 / 上报操作区 / sticky 栏）同块1、块2、块3、块5

**上报操作区状态差异（node 2590:2501）**

- 仅主按钮 `上报漏洞` 底色变化：#F1F7FE → #FFFFFF（白底），边框仍 1px #006BE6，Promotion 图标与文字 14 Medium #006BE6 不变
- "同步分析数据"绝对坐标 x=1475、y=9（与基底差 1px，噪声级偏移，忽略）；其余同基底

**无效态差异（node 2613:14445）**

- 页头卡与「漏洞评审清单」卡之间（列容器 gap 16）插入橙色 Alert：高 40、自适应宽、padding 9px 16px、gap 8、底 #FFF7EC、radius 2；图标 tips/exclamation-circle-fill 16×16；文字 14 Regular #1D2129（14/CN-Regular），文案原文："该漏洞已判定为无效，完成本次上报备案后流程即终止，无需进入协同、修复与披露环节。"（组件属性：无操作按钮、不可关闭、图标可见）
- 页头卡 CVSS 标签变为 `CVSS--`：底 #E9EEF5、radius 4、padding 0 8px、文字 14 Medium #575D6C（灰色普通标签，替代橙色评分标签）
- NVD 卡保留：结构同块1（文件条 + 去生成按钮 + "是否已发布到NVD"是/否单选）
- 上报操作区：主按钮文案为 `上报漏洞`（2026-12-24 用户确认与基底统一，画布原文 `上传报告` 不采用；底 #F1F7FE、1px #006BE6、样式同块3基底）；标签 `未上报` 与最近同步时间同块3
- 底部 sticky 栏：按钮组仍为 `上一步` / `保存草稿` / 主按钮，主按钮文案变为 `保存并结束流程`（底 #006BE6、radius 4、高 32、白字 14 Medium，样式同块5 主按钮）

**上报确认弹窗（node 2613:18211）**

- 弹窗容器：宽 520、白底、radius 4、阴影 0px 0px 12px 0px rgba(0, 0, 0, 0.12)、column
- 标题行：padding 20px 16px 16px、space-between、垂直居中；左组（row，gap 8）：反馈icon 26×26 + 标题"确认上报漏洞分析报告？" 18 Medium #191919（18/弹窗、卡片标题，18/26）；右上角 close 图标 16×16
- 内容区：padding 0 16px、column、gap 8
  - 灰色信息面板：底 #FAFAFA、1px #E4E7ED、radius 8、padding 12、column gap 8；四行均为 row（label 固定宽 80、行内 gap 16、**行内垂直居中**（设计稿行模板 alignItems center，多行 value 时 label 居中）；**label 无冒号**）
    - 漏洞名称 = "aaa这里是漏洞名称"
    - CVSS评分 = 标签 `4.3 中危`：底 #FFA034、radius 4、padding 0 8px、文字 14 Medium #FFFFFF（橙色实心标签，高未标注）
    - CVSS矢量 = "CVSS:3.1/AV:L/AC:L/PR:L/UI:R/S:U/C:L/I:L/A:N"
    - 计划修复时间 = "2026-12-30"
    - label 样式：12 Regular #86909C（12/辅助说明文字，行高 20）；value 样式：13 Medium #191919（13/正文-小-加粗，13/18）
  - 说明文字（原文照抄）："上报后将正式提交分析报告并记录上报回执时间，后续仍可补充监管反馈或重新上报。"（12 Regular #86909C）
- 按钮区：padding 20px 16px、水平居中、底部对齐、gap 8
  - `确认上报`：底 #006BE6、radius 4、高 32（padding 4px 16px）、文字 14 Medium #FFFFFF
  - `取消`：白底、1px #E5E7EB、radius 4、固定 80×32（padding 4px 16px）、文字 14 Medium #575D6C
- 实现注意（element-plus 2.13，2026-12-24 修正）：`.el-dialog` 根元素自带四周 16px padding（--el-dialog-padding-primary）与 header/body/footer 内边距叠加会形成外圈双边距，须将根 padding 归零；投影覆盖 `--el-dialog-box-shadow` 为设计稿 shadow/md `0 0 12px 0 rgba(0,0,0,0.12)`（EP 默认阴影偏移更大）；关闭按钮为 48×48 绝对定位（图标居中其中），取 top 9 / right 0 使 ✕(16×16) 右缘距弹窗 16px、中心与标题行（20px 上边距 + 26px 行高）垂直居中

#### 4.6 步骤4 漏洞协同（vulnSynergy.vue 重构）

- 卡1 `禁运策略`：
  - 左列："协调禁运日期" + date-picker（示例 2026-07-20）
  - 右列：`\* 是否允许向 OpenWall 披露` 单选：是（允许向 OpenWall 邮件列表披露，默认选中）/ 否（暂不向 OpenWall 披露）
- 卡2 `CVE编号分配`：
  - "上报主体" 切换按钮组：`上游社区`（选中蓝底蓝字）/ `openEuler (OE)`（白底）
  - "是否上游分配CVE编号" 单选：是（使用上游分配的CVE编号）/ 否（由openEuler分配，默认选中）
  - "openEuler分配CVE编号" 输入框（示例 CVE-2026-49030）

**像素级样式规格（来源 node 2613:13592）**

公共细节（卡白底+1px `#E4E7ED` 边框+radius 4、卡头 bg `#FAFAFA`、页面 padding、卡间 16px）同 4.2 公共框架；色值 token 同 4.10：主蓝 `#006BE6`、主文字 `#191919`、次要文字 `#575D6C`、辅助灰 `#86909C`、输入框边框 `#DCDFE6`、分割线 `#E9EEF5`、浅蓝底 `#F1F7FE`。下述为本步骤实测值。

**块1 `禁运策略` 卡**

- 卡头：bg `#FAFAFA`、height 49、padding 9px 24px 8px、下边框 1px `#E4E7ED`、radius 4 4 0 0；标题 `禁运策略` 14px Medium（行高 22px）`#191919`，无红星
- 卡体：白底、padding 16px 24px 32px、border `#E4E7ED`（0 1px 1px、radius 0 0 4 4）；卡体内容为左右分栏一行（row、gap 72px）
  - 左分栏（column、gap 12px）：
    - label `协商禁运期`：12px Regular `#191919`（行高未标注）
    - date-picker：324×32，白底、边框 1px `#DCDFE6`、radius 4；内部左侧组（x=12、y=7，row、gap 8px）：日历图标 Calendar 14×14（componentId 105:537，色值未标注）+ 文本 `2026-07-20` 14px Regular（行高 18px）`#191919`
  - 右分栏（column、gap 12px）：
    - label 行（row、gap 4px）：红星 `*` 14px Regular `#F5485F` + `是否允许向 OpenWall 披露` 12px Regular `#191919`
    - 单选组（row、gap 22px，单项内图标+文字 gap 4px）：
      - 选项1（默认选中）：单选圆 16×16（白底、描边 1px `#006BE6`、radius 16，componentSet「复选框/状态=选中,形状=圆形」）+ 内部实心圆点 8×8 `#006BE6`；文字 `是（允许向 OpenWall 邮件列表披露）` 12px Regular（行高 20px）`#191919`
      - 选项2（未选中）：默认未选中单选图标 16×16（componentId 402:692「选择类/icon/单选/默认」，色值未标注）；文字 `否（暂不向 OpenWall 披露）` 12px Regular（行高 20px）`#191919`

**块2 `CVE编号分配` 卡**

- 卡头：同块1；标题 `CVE编号分配` 14px Medium（行高 22px）`#191919`，无红星
- 卡体：白底、padding 16px 24px 32px、border `#E4E7ED`（0 1px 1px、radius 0 0 4 4）；column、gap 24px
  - 「上报主体」组（column、gap 12px）：
    - label `上报主体`：12px Regular `#191919`
    - 切换块行（row、gap 8px），两块均 254×28、padding 4px 50px、内容水平居中、radius 2：
      - 选中块：bg `#F1F7FE`、边框 1px `#006BE6`，文字 `上游社区` 12px Medium（行高 20px）居中 `#006BE6`
      - 未选块：白底、边框 1px `#E4E7ED`，文字 `openEuler (OE)` 12px Regular（行高 20px）居中 `#575D6C`
  - 内嵌面板：宽 fill、bg `#F7F9FC`、边框 1px `#E4E7ED`、radius 4、padding 16px、column gap 24px
    - 「是否上游分配CVE编号」单选组：label 12px Regular `#191919`；选项行 gap 22px、单项内 gap 4px：
      - 选项1（未选中）：单选圆 16×16（白底、描边 1px `#DCDFE6`、radius 16，无内圆点）；文字 `是（使用上游分配的CVE编号）` 12px Regular（行高 20px）`#191919`
      - 选项2（默认选中）：选中态单选同块1（描边/圆点 `#006BE6`）；文字 `否（由openEuler分配）` 12px Regular（行高 20px）`#191919`
    - CVE 输入组（width 378、column gap 12px）：
      - label `openEuler分配CVE编号`：12px Regular `#191919`
      - 输入框：宽 fill、height 32、padding 5px 12px、白底、边框 1px `#DCDFE6`、radius 4；示例值 `CVE-2026-49030` 14px Regular（行高 22px）`#191919`

**块3 底部 sticky 操作栏（右侧按钮组差异）**

- 左侧自动保存提示同公共框架（绿点 6.82×7 `#41CF79` + 文案 12px Regular（行高 20px）`#86909C`）
- 右侧按钮组（row、gap 8px，顺序）：`上一步`（次要）→ `保存草稿`（次要）→ `下一步`（主要）
  - 次要按钮：80×32、padding 4px 16px、白底、边框 1px `#DCDFE6`、radius 4、文字 14px Medium（行高 22px）`#575D6C`
  - 主要按钮：80×32、fill `#006BE6`、radius 4、文字 14px Medium（行高 22px）`#FFFFFF`（图标 off）

歧义备注：禁运卡左右分栏由卡体 row gap 72px 实现，两分栏宽度均为 hug（无固定列宽）；右分栏 label 与单选组的垂直 gap 12px 与左分栏一致，按此对齐。

#### 4.7 步骤5 漏洞修复（vulnRepair.vue 重构）

- 卡 `受影响分支与修复PR关联`：表格 4 列 **序号 / 受影响分支 / 修复PR链接 / 操作**
  - 受影响分支列：下拉选择框（示例 openEuler-24.03-LTS；占位"请输入或选择受影响分支"）
  - 修复PR链接列：链接输入框（示例 https://gitee.com/openeuler/kernel/pulls/12345；占位"请输入Gitee/GitCode修复PR完整链接或编号"）
  - 操作列：`🗑 删除`
- 底部虚线框按钮：`＋ 添加受影响分支PR`

**像素级样式规格（来源 node 2590:2117）**

公共细节同 4.2 公共框架；色值 token 同 4.10（主蓝 `#006BE6`、边框 `#E4E7ED`、输入框边框 `#DCDFE6`、主文字 `#191919`、次要文字 `#575D6C`、辅助灰 `#86909C`、表头底 `#EFF3F8`）。下述为本步骤实测值。

**块1 `受影响分支与修复PR关联` 卡（PR 登记表格）**

- 卡头：bg `#FAFAFA`、height 49、padding 9px 24px 8px、下边框 1px `#E4E7ED`、radius 4 4 0 0；标题 `受影响分支与修复PR关联` 14px Medium（行高 22px）`#191919`，无红星、右上角无标签
- 卡体：白底、padding 16px 24px 32px、border `#E4E7ED`（0 1px 1px、radius 0 0 4 4）、column gap 16px；表格内容区宽 1607
- 表格骨架：外框 1px `#E4E7ED`、radius 4 4 0 0
  - 表头行（height 48，4 列，单元格 padding 12px 16px 13px、bg `#EFF3F8`，列间 1px 竖向贯通线 `#E4E7ED`，表头文字 14px Medium（行高 22px）`#575D6C`）：
    - `序号`：列宽 178（左上角 radius 4）
    - `受影响分支`：列宽 463
    - `修复PR链接`：列宽 830
    - `操作`：列宽 136（右上角 radius 4）
  - 表体按列组织（每格 height 57、padding 12px 16px 13px、白底、下边框 1px `#E4E7ED`；示例 3 行，序号 1/2/3）：
    - 序号列：宽 177、左侧 1px 竖线 `#E4E7ED`；文字 `1`/`2`/`3` 14px Medium（行高 18px）`#86909C`
    - 受影响分支列：宽 465；每格内下拉选择框（宽 fill、height 32、padding 5px 12px、白底、边框 1px `#DCDFE6`、radius 4、两端对齐）：已选值 `openEuler-24.03-LTS`、`openEuler-22.03-LTS-SP4`（14px Regular 行高 22px `#191919`），第 3 行占位 `请输入或选择受影响分支`（同样式但色值 `#86909C`）；框尾 arrow-down 下拉图标 16×16（componentId 111:813，色值未标注）
    - 修复PR链接列：宽 829；每格内输入框（宽 577、height 32、padding 5px 12px、白底、边框 1px `#DCDFE6`、radius 4）：Link 图标 16×16（componentId 2613:6130，色值未标注）+ 链接文字 `https://gitee.com/openeuler/kernel/pulls/12345` 12px Inter Regular `#006BE6`（行 1/2）；第 3 行占位 `请输入Gitee/GitCode修复PR完整链接或编号` 12px Regular（行高未标注）`#86909C`
    - 操作列：宽 137、右侧 1px 竖线 `#E4E7ED`；每格「文字按钮」（row、gap 6px）：delete 图标 16×16（componentId 401:582，色值未标注）+ `删除` 14px Regular（行高 22px）`#191919`

**块2 `＋ 添加受影响分支PR` 虚线按钮（表格下方整行）**

- 容器：宽 1607、height 48、bg `#FAFAFA`、边框 1.2px `#DCDFE6` 虚线（dash 5,4）、radius 4、内容水平垂直居中
- 组成（row、gap 6px）：plus 图标 16×16（componentId 2613:6299，色值未标注，视觉同主蓝）+ 文字 `添加受影响分支PR` 14px Regular（行高 22px）`#006BE6`

**块3 底部 sticky 操作栏（右侧按钮组差异）**

- 左侧自动保存提示同公共框架；本步骤右侧按钮组与步骤4一致：`上一步`（次要，白底 `#DCDFE6` 边框、文字 `#575D6C`）→ `保存草稿`（次要，同上）→ `下一步`（主要，fill `#006BE6`、文字 `#FFFFFF`）；均 80×32、radius 4、文字 14px Medium（行高 22px）、组内 gap 8px

歧义备注：表头列宽（178/463/830/136）与表体列宽（177/465/829/137）逐列相差 1px，为边框归属差异，实现按总宽 1607 等分自适配；操作列与序号列的竖线分别由列容器的左/右边框承担。

#### 4.8 步骤6 漏洞披露（vulnDisclosures.vue 重构）

- 卡1 `漏洞私有披露（OSV）` + 右上角状态标签 `待生成`（灰）→ `已生成`（蓝）：
  - 文件行：DOC 蓝徽标 + `openEuler_OSV私有披露_<漏洞名>.docx` + "包含受影响版本、补丁与禁运期说明" + `⬇ 生成并下载` 按钮
  - 底栏：邮件图标 + "建议先生成披露文档后再发送邮件" + `发送邮件通知` 按钮
- 卡2 `公开披露` + 右上角状态标签 `待创建Issue`（灰）→ `已创建`（蓝）：
  - 未创建态：{} 徽标 + "一键创建CVE Issue" + 占位描述 + `⤴ 立即创建` 按钮
  - 已创建态：{} 图标 + 蓝底链接行（Issue 链接）+ "CVE-2026-49030（aaa）公开漏洞修复跟踪"
- 底部按钮：`上一步 / 保存草稿 / 保存并完成披露`（蓝主）

**像素级样式规格（来源 node 2613:13119 已生成态）**

> 块划分依据 NODES 树实际结构：页头卡（3 行）/ OSV 私有披露卡 / 公开披露卡 / 底部 sticky 栏，共 4 块；本步骤无表格或清单区块。var 引用均回 GLOBAL_VARS 解析为实际色值：fill_88eacc35=#006BE6（主蓝）、fill_4c36805d=#E4E7ED（卡边框）、fill_5479f726=#FAFAFA（卡头灰底）、fill_d8cdaa04=#F1F7FE（浅蓝底）、fill_a1196ab8=#BED8F9（浅蓝边框）、fill_dc272dcf=#575D6C、fill_51953f4d=#86909C、fill_0f8538f0=#191919、fill_6ba44ba6=#DCDFE6（次按钮边框）、fill_d9b4f7a0=#E9EEF5（浅分隔线）、fill_35d36fca=#41CF79（绿）。文字样式：`14/表头单项、正文加粗`=PingFang SC Medium 500 / 14px / 行高 22px；`14/正文`=Regular 400 / 14px / 22px；`13/正文-小-加粗`=Medium 500 / 13px / 18px；`12/辅助说明文字`=Regular 400 / 12px / 20px。

**块1 `页头卡（详情展开态）`**：公共样式同 4.2 节，以下为本画布实测差异：

- 三行结构实测：行1 漏洞信息条 h49、padding `9px 32px 8px 24px`、白底、边框 `1px 1px 0px` #E4E7ED、圆角 `4px 4px 0px 0px`；行2 详情条 h49、#FAFAFA 底、边框 `0px 1px`、内部两段 gap 32px；行3 步骤条 h75、padding `18px 31px 18px 24px`、白底、边框 `0px 1px 1px`、圆角 `0px 0px 4px 4px`；行1/行2、行2/行3 之间各有一条 1655×0 分隔线 #E9EEF5 1px
- 行1 右上角：`收起详情` 14px Regular（14/正文）#006BE6 + ArrowDownBold 图标 16×16，gap 4px
- 行1 漏洞名称 `aaa这里是漏洞名称` 15px Regular #191919；CVSS 标签为实心样式：底 #FFA034、圆角 4px、padding `0px 8px`、文字 `CVSS4.3 中危` 14px Medium 行高 22px 白色 #FFFFFF（与 4.10 中"浅橙底深橙字"的普通标签不同：页头为实心橙底白字）
- 行1 元信息 label 12px Regular（行高未标注）#86909C：`软件：`/`版本：`/`处理责任人：`/`创建时间：`；value 12px #191919，文本值用 PingFang SC、数值/时间值用 Inter（`kernel`/`5.10.0`/`chenhaixing`/`2026-06-27 14:25:41`）；标题区两侧竖分隔线 0×20，左线 #E9EEF5、右线 #E4E7ED，1px
- 行2 文案：`漏洞描述：` #86909C + `openEuler kernel 本地边界校验测试漏洞` #191919；`CVSS 向量：` #86909C + `CVSS:3.1/AV:A/AC:L/PR:N/UI:N/S:U/C:L/I:N/A:N` #191919；均 12px Regular（行高未标注）
- 行3 步骤条实测：已完成步骤（1~5）= 24×24 圆形容器（padding `5px 9px`、底 #F1F7FE、边框 #006BE6 1px、圆角 9999px）内 Select 勾选图标 16×16，标题 13px Medium #575D6C（标题容器统一宽 95），副标题 11px Regular 右对齐 #86909C（`有效性判定与CVSS`/`清单导出、纪要、NVD上报`/`分析报告、监管反馈`/`禁运期、披露策略、CVE`/`受影响分支PR登记`）；步骤 6 进行中 = 实心圆 24×24 #006BE6，数字 `6` Inter Bold 12px 白色居中，标题 `漏洞披露` 13px Medium #006BE6，副标题 `私有披露 OSV、公开披露` 11px 右对齐 #575D6C；当前步骤底部下划线 157×2 #006BE6（x=1467 y=74）；步骤间连接线 165×0 #E9EEF5 1px（x=118/426/711/1007/1289，y=30）；步骤行 gap 148px
- 歧义备注：①#2613:13205 与 #2613:13207 重叠于同一位置（x=118 y=30，165×0），前者无描边标注，疑为残留元素；②各步骤标题容器 alignItems 混用 flex-end/stretch、副标题容器混用 hug/fill（宽 127/164/134/154/124/157 不一），还原时按统一垂直对齐与自适应处理

**块2 `漏洞私有披露（OSV）卡 · 已生成态`**

- 容器：独占一行（行高 fixed 202，宽 fill≈1655），与页头卡间距 16px；卡高实算 202 = 卡头 49 + 卡体区 153
- 卡头：h49，padding `9px 24px 8px`，space-between，#FAFAFA 底，边框 `1px 1px 0px` #E4E7ED，圆角 `4px 4px 0px 0px`；标题 `漏洞私有披露（OSV）` 14px Medium 行高 22px #191919（无必填红星）；右侧状态标签（普通标签，非实心）：底 #D9E9FB、圆角 4px、padding `0px 8px`、gap 10px、高 hug，文字 `已生成` 14px Medium 行高 22px #006BE6 居中
- 卡体区：padding `16px 24px`（标注 height 104），白底，边框 `0px 1px 1px` #E4E7ED；歧义备注：标注 104 与子内容实算 153（16 + 文件条 72 + gap 16 + 底栏 49）不符，总卡高 202 与"49+153"吻合，还原以 153 为准；layout 标注 mode=row，但文件条与底栏视觉上下排列，按 column 还原
  - 文件条：宽 fill、高 72，padding `14px 16px`，gap 10px，底 #F7F9FC，边框 #E4E7ED 1px，圆角 4px
    - 上行（row，space-between，center）：左组（row，center，gap 14px）= DOC 徽标块 44×44（padding `15px 7px 16px`，内容居中，底 #F1F7FE，边框 #BED8F9 1px 居中对齐，圆角 4px，文字 `DOC` Inter Bold 11.5px #006BE6）+ 文件信息列（宽 378，gap 4px）：文件名 `openEuler_OSV私有披露_aaa.docx` 13px Regular #191919（行高未标注）；描述 `包含受影响版本、补丁与禁运期说明` 11.5px Regular #86909C；右组 = 次按钮 `生成并下载`（白底 #FFFFFF，边框 #DCDFE6 1px，圆角 4px，padding `4px 16px`，高 32，内 row gap 6px 居中：download 图标 16×16 + 文字 14px Medium 行高 22px #575D6C）
    - 分隔线：绝对定位 x=0 y=49，818×0，#E9EEF5 1px；歧义备注：宽 818 小于卡内容宽，y=49 相对卡体落在文件条内部，疑为辅助线残留，还原时以"文件行与底栏之间"的视觉边界为准
  - 底栏：高 49（padding 9+8 + 按钮高 32 推算），padding `9px 24px 8px`，space-between，center，#FAFAFA 底，边框 #E4E7ED 1px，圆角 `0px 0px 4px 4px`：左组（row，center，gap 8px）= message 图标 16×16（色值未标注，随文字色）+ 提示 `建议先生成披露文档后再发送邮件` 12px Regular #575D6C；右组 = 次按钮 `发送邮件通知`（同上按钮样式：白底、边框 #DCDFE6、圆角 4px、padding `4px 16px`、高 32，message 图标 16×16 + 文字 14px Medium #575D6C）

**块3 `公开披露卡 · 已创建态`**

- 容器：独占一行（行高 fixed 202），与块2 行间距 16px，卡宽 fill≈1655；内部 column gap 16px
- 卡头：h49，padding `9px 32px 8px 24px`，space-between，#FAFAFA 底，边框 `1px 1px 0px` #E4E7ED，圆角 `4px 4px 0px 0px`；标题 `公开披露` 14px Medium 行高 22px #191919（无必填红星）；右侧状态标签（绿色普通标签）：底 #E2F9EA、圆角 4px、padding `0px 8px`，文字 `已创建` 14px Medium 行高 22px #41CF79 居中
- 卡体：column，padding `16px 24px 24px`，gap 30px，宽 fill、高 hug，白底，边框 `0px 1px 1px` #E4E7ED，圆角 `0px 0px 4px 4px`
  - Issue 链接条：宽 fill、高 72，padding `14px 16px`，gap 10px，底 #F1F7FE，边框 #BED8F9 1px，圆角 4px；内部链接行（row，space-between，center，标注固定宽 735.5）：左组（row，center，gap 14px）= `{ }` 图标块 44×44（padding `15px 7px 16px`，居中，底 #F1F7FE，边框 #BED8F9 1px，圆角 4px，文字 `{ }` Inter Bold 12px #006BE6）+ 信息列（宽 378，gap 4px）：链接文字 `#I9K2M1` 13px Medium #006BE6（行高未标注；占位文案见 4.11）；描述 `CVE-2026-49030 (aaa) 公开漏洞修复跟踪` 11.5px Regular #191919
  - 歧义备注：①链接行声明 space-between 且固定宽 735.5，但仅有左侧一组元素（待创建态的 `⤴ 立即创建` 按钮在本画布不存在），还原时链接行宽按 fill 处理；②卡体 hug 实算约 161（卡头 49 + 卡体 16+72+24），与所在行高 202 不符（差约 41px），还原时建议卡体拉伸填满或行高 hug；③链接条下方另有一条绝对定位分隔线（x=0 y=49，818×0，#E9EEF5 1px），y=49 恰为卡头底边，疑为卡头 border-bottom 的冗余元素，可忽略

**块4 `底部 sticky 栏按钮组`**：公共样式同 4.2 节，以下为本步骤差异：

- 容器实测：fixed 1696×60，padding `14px 45px 14px 20px`，gap 10px，白底；顶部 1px #E4E7ED 分隔线（其位置标注 y=1360 超出画布高 1079，疑为标注偏移，视觉以 sticky 栏顶边为准）
- 内部行（row，space-between，center，宽 1630.97）：左侧（row，center，gap 6px）= 绿点图标 6.82×7 #41CF79 + `草稿已自动保存 · 最近更新 2026-12-21 10:05:18` 12px Regular 行高 20px #86909C
- 右侧按钮组（row，center，gap 8px），顺序与样式：
  1. `上一步`：次要按钮实例（组件 2580:19275）：80×32，白底 #FFFFFF，边框 #DCDFE6 1px，圆角 4px，padding `4px 16px`，文字 14px Medium 行高 22px #575D6C
  2. `保存草稿`：同上次要按钮（宽 hug）
  3. `保存并完成披露`：主按钮实例（组件 2580:19271）：底 #006BE6，圆角 4px，padding `4px 16px`，高 32，宽 hug，文字 14px Medium 行高 22px 白色 #FFFFFF
- 本步骤无 `下一步` 按钮，主按钮为末位 `保存并完成披露`

#### 4.9 交互规则汇总

1. 六步向导式流程：步骤条状态驱动 + 底部 sticky 操作栏随步骤显示差异化按钮组
2. 有效性判定双选卡切换页面内容：有效 → CVSS + 正文；无效 → 原因说明 + **止于步骤 1（2026-12-29 变更：步骤 2～6 全部置灰跳过，主按钮「结束分析」仅保存不流转，后端置 `state="7"`；原「跳过步骤 4~6、流程终止于上报归档」旧链路仅遗留展示，新流程不可达）**
3. CVSS v3.0/v3.1 标准切换、8 项指标实时算分（无数据 `--` / 有数据 `分值/10.0` + 等级标签 + 向量）
4. ~~分支是否受影响联动不同表单（否 → 不受影响原因；是 → 受影响分支 tag 输入）~~（2026-12-26 已变更：分支常显必填，不受影响时附加原因输入，见 4.2 卡2 标注）
5. 步骤3 Tabs（分析报告 / 监管反馈）切换
6. 上报漏洞需二次确认弹窗（展示名称/评分/矢量/计划修复时间）
7. 无效漏洞差异化：专属 Alert 文案 ×3（步骤1/2/3）、无 NVD 卡、主按钮"保存并结束流程"（2026-12-29 变更后：仅步骤1 Alert + 主按钮「结束分析」生效；步骤2/3 的无效态为遗留不可达路径）
8. 步骤6 状态标签（待生成/已生成、待创建Issue/已创建）驱动卡片内容形态
9. 草稿自动保存提示常驻 sticky 栏左侧

#### 4.10 样式规范要点（设计稿 token）

| 用途                          | 值                                                                                                                                                                                           |
| ----------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 主蓝色（选中态/主按钮/链接）  | 设计变量 `fill_88eacc35`（项目主色）                                                                                                                                                         |
| 浅蓝选中背景（选中卡/徽标底） | 设计变量 `fill_d8cdaa04`                                                                                                                                                                     |
| 画布/分区灰                   | `#F1F3F6`                                                                                                                                                                                    |
| 主文字                        | `#191919`                                                                                                                                                                                    |
| 辅助文字                      | `#575D6C`                                                                                                                                                                                    |
| 次要文字（时间/描述）         | `#86909C`                                                                                                                                                                                    |
| CVSS 中危标签                 | 浅橙底 + 字 `#D96600`（进度条橙色段 `#FFA034` 系）                                                                                                                                           |
| XLSX 徽标                     | 绿底 `#F0FFF4` / 绿字 `#2CA862`                                                                                                                                                              |
| PDF 徽标                      | 红字 `#CF324C`                                                                                                                                                                               |
| DOC 徽标                      | 浅蓝底 / 蓝字                                                                                                                                                                                |
| 进度条定级                    | 绿（低）`#41CF79`（0~~3.9 分）/ 黄（中低）`#F5C211`（4.0~~6.9 分）/ 橙（中高）`#FFA034`（7.0~~8.9 分）/ 红（高危）`#F5485F`（9.0~~10 分），四段宽度 4:3:2:1，段间 1px 间隙（渲染图采样实测） |
| 无效漏洞选中卡                | 红边框 + 浅红底 + 红色图标                                                                                                                                                                   |
| Alert 警告条                  | 浅橙底 + 橙色感叹号圆图标                                                                                                                                                                    |

> 实现时以项目既有 design token 为准映射，以上为设计稿取值参考；1:1 还原优先复用项目颜色体系，无法映射时按设计稿值落地。

#### 4.11 设计稿疑似问题（待需求方确认）

1. **双选卡右卡标题**：两处画布右卡标题均写"有效漏洞"，按语义应为"无效漏洞"（红色 X 视觉已表达无效语义）
2. **评审清单描述**"CVSS **3.6** 评分向量"——页面其他处均为 v3.0/v3.1，疑为笔误
3. NVD 卡描述"这里是描述文字"、公开披露"这里是描述文字"、已创建 Issue 链接 `#1#CVM1` 均为占位文案，开发时需与后端字段对齐
4. 步骤1 初始态（未填写）无底部 sticky 操作栏、填写后出现——需确认为有意设计

**用户确认结论（2026-12-23，开发按此执行）**：

1. 详情条展开态样式以当前代码实现为准，不再调整
2. NVD 卡归属步骤3；步骤条副标题：步骤2「清单导出、纪要」、步骤3「分析报告、监管反馈、NVD上报」（与设计稿不同）
3. 当前步骤副标题色取 #575D6C
4. 弹窗 CVSS 标签「4.3 中危」按画布原文；无效态步骤3 主按钮文案 2026-12-24 用户改判：与基底统一为 `上报漏洞`（画布 `上传报告` 不采用）
5. 纪要上传格式按接口契约（.doc/.docx/.pdf ≤50MB）；评审邮件接口缺失期间按钮置灰
6. 设计稿占位假数据（漏洞名称/CVE 编号/Issue 链接/描述文字等）仅为示例，以实际数据展示
7. 设计稿瑕疵（固定高与内容不符、冗余分隔线、调试色块、列宽 1px 差、工具栏标宽溢出等）按各块歧义备注处理，不逐像素复刻

#### 4.12 组件映射与实现策略

| 设计稿区块                    | 组件                                                                      |
| ----------------------------- | ------------------------------------------------------------------------- |
| 六步步骤条 + 详情容器         | `vulnDetail/index.vue`（步骤条重构：三态样式 + 副标题 + 下划线）          |
| 步骤1 漏洞分析                | `vulnDetail/components/vulnAnalysis.vue`                                  |
| 步骤2 漏洞评审                | `vulnDetail/components/vulnReview.vue`                                    |
| 步骤3 漏洞上报 + 上报确认弹窗 | `vulnDetail/components/vulnEscalation.vue`（弹窗新增子组件或内嵌 dialog） |
| 步骤4 漏洞协同                | `vulnDetail/components/vulnSynergy.vue`                                   |
| 步骤5 漏洞修复                | `vulnDetail/components/vulnRepair.vue`                                    |
| 步骤6 漏洞披露                | `vulnDetail/components/vulnDisclosures.vue`                               |

实现策略：

- **UI 重写、逻辑保留**：各步骤组件模板/样式按设计稿重写，既有接口调用、状态流转、goToTab 事件不变
- 富文本编辑器复用现有编辑器组件（步骤1 正文与步骤3 分析报告同款工具栏）
- 日期选择、上传、tag 输入、表格等用 Element Plus 组件对齐设计稿样式
- 无效漏洞分支由漏洞有效性状态驱动，Alert 文案按步骤差异化配置
- 步骤3 Tabs 与上报确认弹窗为新增交互，弹窗确认后复用既有上报逻辑

## API 契约（已按后端接口文档更新，路径相对于 `/openlibing-vulnerability-view`）

后端契约来源：《0-day 漏洞处理流功能增强 — 前端联调接口说明文档》——`openlibing-vulnerability` / `feat-0day-vuln-process-enhance` 已合入 master 并删除分支（原 Commit `f04f6514`），关联需求 openlibing-vulnerability#120。契约以本仓 `apps/web-openlibing/0day_vuln_frontend_api_doc(1).md`（2026-12-24 18:36 新版）为准，前端集中在 `api/Vulnerability/url.ts` + `api.ts` 定义。

### 新增接口（8 个）

| 接口                     | 方法与路径                              | 参数                                                                                                                                                              | 返回                                                                                                      | 用途                                                                                                                                                                   |
| ------------------------ | --------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 版本下拉候选             | `GET /query/version/options`            | query: `userId`、`projectId`、`productId`，`keyword`（可选，模糊过滤）                                                                                            | `result: string[]`（字典序去重版本）                                                                      | 新增/编辑漏洞-openEuler支持版本下拉候选                                                                                                                                |
| 软件包关联责任人         | `POST /query/software/handlers?userId=` | body: `projectId`、`productId`、`software`（空串返回空列表）                                                                                                      | `result: { total, rows: [{ handler, handlerId, email(脱敏), encryptedEmail, associated: true, roles }] }` | 软件包失焦/防抖时关联 maintainer/committers；脱敏 `email` 仅展示勿回传，选中保存时原样回传 `encryptedEmail`；未注册责任人 `handlerId` 取社区 ID/用户名，可正常选中保存 |
| 漏洞自检                 | `POST /selfCheck/draftBox?userId=`      | body: `id`、`projectId`、`productId`、`checkResult`（`"1"` 确定 / `"2"` 拒绝）、`checkItems?`（`["BASIC_INFO","TECH_DETAIL","FIX_SUGGESTION","POC"]`）、`remark?` | `{ code, message }`；内置发送《0-day漏洞自检通知》邮件；责任人无邮箱返回 `code: 500`                      | 待提交列表自检确定/拒绝；**不移动漏洞状态**，草稿保留在待提交列表                                                                                                      |
| 查询评审详情与纪要元数据 | `GET /query/review/info`                | query: `userId`、`id`（submitId）、`productId`、`projectId`                                                                                                       | `result: { 漏洞详情字段..., hasMinutes, minutesName, minutesUploader, minutesTime, ids }`                 | 评审步骤详情展示与"下一步"门禁判断；管理员可查全部，普通成员仅可查 `handlerId == userId`                                                                               |
| 导出评审清单             | `POST /export/review/list?userId=`      | body: `projectId`、`productId`，`id?`（单条）/ `ids?`（多选，≤1000）；均空时导出项目内 `state="2"` 全量                                                           | `.xlsx` 文件流（13 列）；失败 HTTP 403 + JSON                                                             | 评审清单导出；`responseType: 'blob'`，`blob.type === 'application/json'` 时解析错误提示                                                                                |
| 上传会议纪要             | `POST /upload/review/minutes`           | multipart: `file`（`.doc`/`.docx`/`.pdf`，≤50MB）+ `userId`、`id`、`productId`、`projectId`（Query 或 Form 均可）                                                 | `result: { id, submitId, minutesName, minutesPath, minutesUploader, minutesTime }`                        | 上传纪要，重复上传覆盖更新；后端校验文件魔数与 Office/ZIP 包结构                                                                                                       |
| 下载会议纪要             | `GET /download/review/minutes`          | query: `userId`、`id`、`productId`、`projectId`                                                                                                                   | `application/octet-stream` 文件流；失败 400/403/404 + JSON                                                | 已上传纪要下载                                                                                                                                                         |
| 保存 NVD 状态            | `POST /update/escalation/nvd?userId=`   | body: `id`、`projectId`、`productId`、`isNvd`（`"0"`/`"1"`，其他值 400）                                                                                          | `{ code, message }`                                                                                       | 上报步骤独立保存"是否已发布到 NVD"                                                                                                                                     |

### 既有接口变更（10 个）

| 接口                                                                                                                                       | 变更                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| ------------------------------------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `POST /view/pull/down`                                                                                                                     | `queryType` 新增 `"version"` 或 `"supportVersion"`（复用通用分页下拉接口获取版本候选，`screeningData` 传搜索词，分页参数照旧；2026-12-26 契约刷新双取值）                                                                                                                                                                                                                                                                                                                  |
| `POST /query/handler/info`                                                                                                                 | body 新增可选 `software`：传入后关联 maintainer/committers 自动去重置顶（带 `associated: true` + `roles`）；所有返回项新增脱敏 `email` 与 `encryptedEmail`                                                                                                                                                                                                                                                                                                                 |
| `POST /add/draftBox`                                                                                                                       | ① **独立新增 `supportVersionList`（`List<String>`，推荐）/ `supportVersion`（逗号分隔串）支持版本字段**：多选下拉或自行输入多个版本，非必填，单条 ≤255、合并总长 ≤1024、禁 `\r`/`\n`/`\0`，传空数组可清空（2026-12-26 契约刷新，原"version 下拉"方案作废，`version` 软件包版本保持原样）；② `handler` 只做关联不做平台账号限定（`handlerId` 为空时后端以 `handler` 兜底）；③ 新增 `encryptedEmail`（或 `handlerEmail` 明文邮箱，后端 AES-GCM 加密落库；勿传 `***` 脱敏串） |
| `POST /update/draftBox`                                                                                                                    | 同 `/add/draftBox`（支持更新/清空 `supportVersion` / `supportVersionList`、非限定责任人保存及 `encryptedEmail` 更新）                                                                                                                                                                                                                                                                                                                                                      |
| `POST /query/draftBox`                                                                                                                     | `rows[]` 新增 `supportVersion`（逗号分隔串）、`supportVersionList`（字符串数组）、`handlerEmail`（脱敏）、`selfCheckStatus`（`"0"` 待自检/`"1"` 已确定/`"2"` 已拒绝）、`selfCheckItems`（逗号分隔编码）、`selfCheckTime`、`selfChecker`                                                                                                                                                                                                                                    |
| `GET /query/disposal/status`                                                                                                               | `result` 新增 `reviewStatus`（`"0"` 未开启/`"1"` 已开启），位于 `analyzedStatus` 与 `escalationStatus` 之间                                                                                                                                                                                                                                                                                                                                                                |
| `POST /process/next/check`                                                                                                                 | `statusId` 新增 `"review"`（**强制校验已上传会议纪要**，未上传报错"请先上传评审会议纪要后再进入下一步！"）；`analyzed` 下一步改为开启 `reviewStatus="1"` 并推进 `state="2"`；后续阶段顺延                                                                                                                                                                                                                                                                                  |
| `POST /query/submit/details`、`/analysis/update`                                                                                           | 已提交漏洞主状态 `state` 枚举从 0~~6 扩展为 **0~~7**（新增 `2:漏洞评审`，原 `2~6` 顺延为 `3~7`；无效漏洞结案后 `state="7"`）；全链路新增支持读写/返回 `supportVersion` 与 `supportVersionList`（同 `/add/draftBox` 口径）                                                                                                                                                                                                                                                  |
| `GET /query/escalation/info`（及 `/query/escalation/child/info`）、`POST /update/escalation/feedback/info`（及 `/update/escalation/info`） | 查询 `result` 新增 `isNvd`（`"0"`/`"1"`，默认 `"0"`）；更新接口兼容携带或单独提交 `isNvd`                                                                                                                                                                                                                                                                                                                                                                                  |
| `POST /update/disclosures/info`                                                                                                            | 停止写入 `isNvd`（前端披露页需同步移除 NVD 提交字段）                                                                                                                                                                                                                                                                                                                                                                                                                      |

### `/process/next/check` 状态流转表（`statusId` 全量取值）

| 当前环节             | 传入 `statusId` | 后端前置校验                            | 流转后开启                | 流转后 `state`    |
| -------------------- | --------------- | --------------------------------------- | ------------------------- | ----------------- |
| 漏洞分析             | `"analyzed"`    | 存在分析记录                            | `reviewStatus = "1"`      | `"2"`（漏洞评审） |
| **漏洞评审（新增）** | **`"review"`**  | **必须已上传会议纪要**                  | `escalationStatus = "1"`  | `"3"`（漏洞上报） |
| 漏洞上报             | `"escalation"`  | 已完成漏洞上报（`isEscalation == "1"`） | `synergyStatus = "1"`     | `"4"`（漏洞协同） |
| 漏洞协同             | `"synergy"`     | 存在协同数据与受影响分支                | `repairStatus = "1"`      | `"5"`（漏洞修复） |
| 漏洞修复             | `"repair"`      | 存在协同数据与受影响分支                | `disclosuresStatus = "1"` | `"6"`（漏洞披露） |
| 漏洞披露             | `"disclosures"` | 有效漏洞                                | 提示"流程已处理完成！"    | —                 |

### 契约缺口（接口文档未覆盖）

| 缺口                   | 影响                                                                         | 处理                                                                |
| ---------------------- | ---------------------------------------------------------------------------- | ------------------------------------------------------------------- |
| 评审环节邮件通知接口   | 需求"记录纪要 + 邮件通知"中邮件部分无接口                                    | 发送按钮暂置灰/隐藏，待后端补充                                     |
| 会议纪要删除接口       | 纪要仅支持覆盖更新                                                           | UI 不提供删除操作                                                   |
| 详情页重构相关保存接口 | 受影响分支/PR 登记、禁运策略、CVE 分配、OSV 生成等保存点，接口文档未明确覆盖 | 数据取自现有详情接口；确认未覆盖后由后端补充，前端在 api 层集中调整 |

## 影响范围分析

### 前端影响

| 类型                        | 文件                                                                                                                                                                                                                                                                                 |
| --------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 新增                        | `vulnerabilityView/selfCheckDialog.vue`、`vulnDetail/components/vulnReview.vue`、`vulnDetail/components` 上报确认弹窗子组件（随 vulnEscalation 重构新增）                                                                                                                            |
| 修改（功能变动）            | `vulnerabilityView/config.ts`、`toBeSubmitted.vue`、`addVuln.vue`、`vulnDetail/index.vue`、`vulnDetail/components/vulnAnalysis.vue`、`vulnDetail/components/vulnEscalation.vue`、`vulnDetail/components/vulnDisclosures.vue`、`api/Vulnerability/url.ts`、`api/Vulnerability/api.ts` |
| 修改（设计稿重构，UI 重写） | `vulnDetail/index.vue`（步骤条）、`vulnAnalysis.vue`、`vulnReview.vue`、`vulnEscalation.vue`、`vulnSynergy.vue`、`vulnRepair.vue`、`vulnDisclosures.vue`                                                                                                                             |

不涉及路由、状态管理、构建配置变更。

### 后端影响（接口已由后端实现，非本仓改动）

- 后端 `openlibing-vulnerability` / `feat-0day-vuln-process-enhance` 已合入 master 并删除分支（原 Commit `f04f6514`），提供 8 个新增接口 + 10 处既有接口变更（见 API 契约节）；2026-12-26 契约刷新后支持版本字段为 `supportVersionList`/`supportVersion`（后端 VulnerabilityDTO 两个字段并存兼容）
- 漏洞处置状态机新增"漏洞评审"节点，主状态 `state` 0~7 重排，存量数据经 Liquibase 自动迁移
- 契约缺口：评审环节邮件通知接口、会议纪要删除接口未提供（前端邮件按钮置灰、不提供删除，均已按缺口处理落地）

### 兼容性

- 历史漏洞无 `reviewStatus`：前端默认 `'0'`，评审步骤置灰，详情流程展示与现状一致，不报错
- NVD 迁移：`isNvd` 为同一后端字段，历史数据继续有效
- 自检为待提交列表新增能力，不影响现有"编辑弹窗内提交"路径（addVuln 弹窗的提交按钮保留）

## 风险评估

| 风险                                                 | 等级           | 应对                                                                                                                                                                                                  |
| ---------------------------------------------------- | -------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 评审邮件通知、纪要删除无后端接口                     | 中             | 邮件按钮暂置灰/隐藏（待需求方确认），删除操作不提供；接口就绪后补充                                                                                                                                   |
| openEulerVersion 独立字段与接口 version 字段口径不一 | 已解决（两轮） | 2026-12-24 需求方确认：`version` 保持输入框；2026-12-26 二次变更落地：独立字段 `supportVersionList`（多选数组，推荐）/`supportVersion`（逗号串），非必填、单条 ≤255、总长 ≤1024                       |
| 分析分支常显必填（2026-12-26 设计变更）              | 已解决         | 有效漏洞必须 ≥1 个分支；不受影响时逐条 `isAffect='0'` 携带原因；无效漏洞仅校验 `nonReason`（后端 ≤4000，前端 maxlength 7000）；回显兼容 `vuLnAnalyzedBranchModelList` 大小写不规则字段名（67c3552f8） |
| 自检确定后是否自动提交的编排口径                     | 低             | 按接口文档自检不移动漏洞状态，前端确定事件内编排"自检 → `/submit/draftBox` 提交"；与原 spec 语义一致，待需求方最终确认                                                                                |
| 漏洞状态枚举 0~7 重排                                | 低             | 后端已定并完成存量迁移；`stateZh`/筛选 options 按新表重排，无历史数据兼容问题                                                                                                                         |
| isNvd 保存方案                                       | 已解决         | 采用独立接口 `/update/escalation/nvd`（原方案 A 已落地为后端契约）                                                                                                                                    |
| 评审权限标识未定                                     | 低             | 先不鉴权（空串），标识下发后一行配置                                                                                                                                                                  |
| 自检"确定"误提交                                     | 低             | 未勾选项二次确认（confirmDialog.warning）                                                                                                                                                             |
| 设计稿占位文案/疑似笔误（见 4.11）                   | 中             | 开发前与需求方逐项确认：无效卡标题、CVSS 3.6 文本、占位文案对齐字段                                                                                                                                   |
| 重构改动面大（7 个组件 UI 重写）                     | 中             | 逻辑与模板分离改造：先保留逻辑层仅重写模板/样式，按步骤逐个重构并回归                                                                                                                                 |

## 测试策略

### 功能测试

**自检**：按钮权限控制；弹窗渲染与 tooltip 内容；勾选交互（勾选值转编码字典）；确定（全勾选直接提交 / 有未勾选先二次确认；先自检接口后提交接口；成功提示为自检接口 message「漏洞自检已确定并发送邮件」）、拒绝（退回提示、列表保留、通知邮件）、取消（无请求）三事件；责任人无邮箱时 500 错误提示；提交成功后列表刷新。

**openEuler支持版本**：多选下拉候选查询与关键字过滤（multiple + allow-create）；自由输入（单条 ≤255、合并总长 ≤1024 校验、换行拦截）；保存透传（请求参数检查，`supportVersionList` 数组）；新增/修改弹窗（addVuln + modifyVulnInfor 共用 useSupportVersion.ts）回显与清空；软件包版本输入框回归。

**漏洞评审**：步骤条顺序与点亮/置灰；导出下载（blob 下载、错误 JSON 解析、13 列内容）；纪要上传（格式/大小校验、覆盖更新）、已上传条展示、下载；下一步纪要门禁拦截；上一步/下一步流转；漏洞分析下一步、漏洞上报上一步指向正确；邮件通知按钮（置灰态，待接口）。

**NVD 迁移**：上报步骤 NVD 区块展示、生成跳转、isNvd 保存与回显；披露步骤无 NVD 区块且其余功能回归。

**详情页重构**：六步步骤条三态渲染；步骤1 双选卡切换联动（有效/无效两分支）、CVSS 面板两态与指标联动、**分支常显必填（有效漏洞 ≥1 分支；不受影响附原因；无效漏洞不校验分支仅校验 nonReason ≤4000）**；步骤3 Tabs 切换与上报确认弹窗（监管反馈富文本编辑与同步）；步骤4 单选/切换按钮组；步骤5 表格增删行；步骤6 状态标签两态；无效漏洞全流程（步骤1~3 差异化 Alert 与按钮）；底部 sticky 栏按钮组随步骤变化；对照设计稿截图逐画布核对视觉还原。

### 兼容与回归

- 历史漏洞（无评审状态）详情五步展示兼容
- 编辑弹窗内原提交路径回归
- 待提交列表原 修改/删除/下载附件 回归

### 验证方式

- `pnpm dev:ob` 本地自测（对接 beta 环境网关）
- `pnpm lint`、`pnpm check:type`
