# 技术方案

## 方案概述

改动分五部分，随分支 `feat-publish-gate-compliance-alert` 交付（PR !1000 已合入 master，后续修复 `3430764df`、门禁检查 `b0b69d58b` 待 PR）：

1. **前置改造**（commit `214bba5e0`）：开源片段引用合规列表接口 POST 化 + 平台/代码仓/分支表头多选筛选，为跳转筛选回填提供承载
2. **告警数列**（commit `491882f12`）：发布评审详情「质量信息-版本门禁」新增「合法合规待处理告警数」列，渲染复用既有 `metricState` 范式
3. **跳转与筛选回填**（commit `491882f12`）：告警数 > 0 点击统一跳转合法合规-开源片段引用合规列表，携带评审制品代码仓/分支作为表头筛选默认勾选
4. **制品分支选择**（commit `491882f12`）：制品表单新增分支选择并随制品上送 `branchName`，提交时校验必选——为跳转分支筛选与发布溯源提供数据来源
5. **门禁检查**（commit `b0b69d58b`）：制品信息操作区新增「门禁检查」按钮，按制品当前所选代码仓+分支/commitId 调 `POST /quality/gateCheck` 实时统计，结果整行回显版本门禁表格并三态提示

## 数据来源（已确认）

- 告警数字段 **`compliancePendingNum`** 由后端随发布评审详情门禁汇总出参下发到门禁行（并入既有接口，无独立接口，前端无取数改动）
- `null` / `undefined` / 空串 / `-1` 均视为「待计算」；`0` 绿勾；`> 0` 红色可点击
- 跳转筛选数据来源：`reviewDetail` 将 `dataList.releaseArtifactInfoList` 作为 `releaseArtifactList` prop 传入 qualityGateTable

## 告警数列设计（qualityGateTable.vue）

新增列位于「验签结果」之后，渲染规则与 `defectCriticalCount` 完全同构：

- 空/null/''/-1 → 蓝色「待计算」，不可点击（`isCompliancePending` 在既有 `isPendingCalculate` 基础上扩展空值判断）
- `0` → 绿底白勾（`gate-badge pass`）
- `> 0` → 红色数字 + 下划线（`gate-value fail clickable`），点击触发 `goComplianceDetail(row)`

## 跳转设计（方案调整：统一列表 + 筛选回填）

> 调整说明（2026-12-11 实现）：原方案为「单仓直达 `personalScandTaskInfor` 扫描详情 / 多仓回退 `componentAnalysis`」。落地时改为统一跳转列表页并携带筛选——制品仓库/分支信息已足以定位待处理告警，列表页本身按仓+分支展示待处理数并支持下钻，且无需后端下发 scanId。

### 发送端（qualityGateTable.goComplianceDetail）

```js
const goComplianceDetail = (row) => {
  const count = row.compliancePendingNum;
  if (isCompliancePending(count) || isZero(count)) {
    return;
  }
  const repositoryList = [];
  const branchList = [];
  (props.releaseArtifactList || []).forEach((artifact) => {
    if (artifact.repoUrl) {
      repositoryList.push(artifact.repoUrl);
    }
    // 分支优先取制品分支字段；未上送时回退制品来源分支（tagSource 1 为分支来源）
    const branch =
      artifact.branchName ||
      (Number(artifact.tagSource) === 1 ? artifact.tagSourceData : "");
    if (branch) {
      branchList.push(branch);
    }
  });
  const query = {};
  const repos = [...new Set(repositoryList)];
  const branches = [...new Set(branchList)];
  if (repos.length) {
    query.repositoryList = repos.join(",");
  }
  if (branches.length) {
    query.branchList = branches.join(",");
  }
  router.push({ name: "componentAnalysis", query });
};
```

### 接收端（componentAnalysis/index.vue）

1. `created` 解析 `route.query.repositoryList` / `branchList`（逗号分隔字符串，`splitRouteQueryList` 归一化）暂存 `pendingScanFilters`
2. 社区树接口返回后执行 `applyPendingScanFilters()`：
   - `router.replace` 清除两个路由参数（用后即清：停留本页刷新不重复回填、不覆盖用户后续手动调整的筛选）
   - **代码仓**：`matchRepoNameByUrl` 将制品 repoUrl 归一化（去协议 / 尾斜杠 / `.git` 后缀、小写）后与树内选项匹配（URL 精确匹配 → `repoName` = `owner/repo` 路径 → `repoName` = 仓短名），命中写入 `chooseRepositoryList`；未命中跳过，避免给列表查询传入无效筛选
   - **分支**：直接写入 `chooseBranchList`（树分支选项与制品分支名同源，无需匹配）
3. **communityList** watch `chooseRepositoryList` / `chooseBranchList` props → `applyExternalHeaderFilter`：与本地已生效筛选不同步时回填 `tableFilters`、`filterResetToken += 1` 重挂 filterDropdown 回显勾选、重置页码并刷新列表
   - 用户面板操作先更新本地再 emit 同步父组件，props 回流后与本地一致不重复请求；跳转回填发生在社区树加载后（communityList 已挂载），靠此路径生效

## 制品分支选择设计

### releaseArtifacts.vue（制品表单）

- **制品包**勾选「代码仓发行版」（`releaseMethodList` 含 `'2'`）→ 「代码仓」后新增「分支」下拉（`formInfo.branchName`），选项为按 `repoId` 拉取的 `branchList`；`changeRepo` 切换代码仓时清空已选分支，避免残留旧仓分支名
- **源码包** tag 来源为分支（`tagSource === 1`）→ 分支下拉复用同一 `branchList`，值存 `formInfo.tagSourceData`（与 commitId 来源共用字段）
- 初始进入（`initFlag`）已选代码仓且需分支数据时自动 `queryBranchList()`

### reviewDetail.vue（保存 / 提交）

- `releaseArtifactInfoList` 逐制品上送 `branchName`：制品包取表单所选；源码包（`softwareDownloadType === 2`）统一取 `tagSourceData`（分支或 commitId 均存于此字段）
- **提交校验**：制品包 + 代码仓发行版（兼容后端原始 `releaseMethod` 逗号串与编辑态 `releaseMethodList` 数组两种结构）未选分支时 `ElMessage.warning('请选择制品N的分支')` 阻断提交
- 边界：源码包 commitId 来源时上送的 `branchName` 为 commitId 值，跳转收集分支不回退该场景（`branchName` 已有值直接入列），列表分支筛选可能不命中——影响限于该制品行筛选无结果，不阻断流程

## 门禁检查设计（reviewDetail.vue，commit b0b69d58b）

### 接口

- `POST {PLATFORM_RELEASE}/quality/gateCheck`（`url.ts` 常量 `POST_QUALITY_GATE_CHECK`、`api.ts` 方法 `checkQualityGate`），query 携带 `userId`/`projectId`，body `{ repos: [{ repoId, branch | commitId, repoUrl }] }`
- 与既有门禁汇总 `queryCriticalIssuesSummary` 共用展示容器 `qualityGateSummaryList`（版本门禁表格 `data-list`），检查响应 `res.data` 直接整行替换为 `[res.data]`

### 触发与入参组装（保存前口径）

- 「门禁检查」按钮位于制品信息区 `reviewPartHeader` 的 `headerAction` 操作区首位（病毒扫描报告下载之前），`v-if="!isFormDisabled"` 仅编辑态显示，点击期间 `gateCheckLoading` 置 loading 防重复触发
- 遍历 `dataList.releaseArtifactInfoList` 按制品类型组装入参，并按 key（`repoId` + 来源类型 + 值）Map 去重：
  - 源码包（`softwareDownloadType === 2`）：`tagSource === 2`（commitId 来源）→ `{ repoId, commitId: tagSourceData, repoUrl }`；否则（分支来源）→ `{ repoId, branch: tagSourceData, repoUrl }`
  - 制品包：已选分支 → `{ repoId, branch: branchName, repoUrl }`
  - 无 `repoId` / 未选分支或 commitId 的制品跳过
- 组装结果为空时 `ElMessage.warning('请先在制品信息中选择代码仓和分支/commitId')`，不发起请求

### 结果处理

- `res.code === 200 && res.data`：`qualityGateSummaryList.value = [res.data]` 同步回显版本门禁表格，并按 `compliancePendingNum` 提示：
  - `-1` / null / undefined → warning「门禁检查完成，合法合规统计暂无数据，请重新检查」
  - `> 0` → warning「门禁检查完成，存在{N}项合法合规待处理项」
  - 其余（0）→ success「门禁检查完成，暂无合法合规待处理项」
- `.catch(() => {})` 空捕获（统一 HTTP 拦截器已全局报错），`finally` 关闭 loading

## 配套修复（同 commit 491882f12）

| 修复                   | 文件                                                            | 说明                                                                                     |
| ---------------------- | --------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| 社区树聚合空条目守卫   | `utils/scaUtils.js`                                             | 树数据混入空对象/空条目时跳过并以可选链取值，避免兜底聚合拖垮渲染                        |
| 详情态筛选同步         | `PRComponentAnalysis/components/openSourceCompliance/index.vue` | 详情态顶部下拉变更退出详情时，单值选择同步到表头多选筛选（与返回列表时还原快照语义互补） |
| 批量手动分析 projectId | `softInformation/projectComplianceConfirmBox.vue`               | 项目合规批量手动分析接口补传 `projectId` 查询参数                                        |

## 回归修复（commit 3430764df，待 PR 交付）

| 修复               | 文件                                | 说明                                                                                                                                                                                                                                                           |
| ------------------ | ----------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 表头筛选下拉无数据 | `softInformation/communityList.vue` | el-table 表头插槽内直接读 `column.filters`（普通对象属性）不构成 TableHeader 渲染依赖，树选项异步就绪后表头不刷新、已挂载 filterDropdown 收不到更新；经 `filterOptionsMap` computed 中转后成为响应式依赖，选项就绪自动刷新（与 PRtableComponent.vue 同款修法） |
| 制品信息布局统一   | `releaseArtifacts.vue`              | 制品表单去掉分支 / tag名称 局部 `label-width`，统一 label 宽度、输入框左对齐；非必填 tag描述 增加隐形星号占位与相邻字段文字对齐                                                                                                                                |

## 改动文件

均位于 `apps/web-openlibing/src/` 下：

| 文件                                                                                                                              | 改动说明                                                                                                              |
| --------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| `views/Publish/publishReview/detail/components/qualityGateTable.vue`                                                              | 新增「合法合规待处理告警数」列（`compliancePendingNum`）、`goComplianceDetail` 跳转、`releaseArtifactList` prop       |
| `views/Publish/publishReview/detail/reviewDetail.vue`                                                                             | 传入 releaseArtifactList；保存/提交上送 branchName；提交分支必选校验；（`b0b69d58b`）门禁检查按钮、入参组装与结果回显 |
| `api/PlatformRelease/url.ts`、`api/PlatformRelease/api.ts`                                                                        | （`b0b69d58b`）新增 `POST_QUALITY_GATE_CHECK`（`/quality/gateCheck`）与 `checkQualityGate` 方法                       |
| `views/Publish/publishReview/detail/components/releaseArtifacts.vue`                                                              | 制品分支下拉、分支加载与切换清空、（`3430764df`）表单布局统一                                                         |
| `views/sca/componentAnalysis/index.vue`                                                                                           | query 解析暂存、repoUrl 归一化匹配、树就绪后回填、路由参数清除                                                        |
| `views/sca/softInformation/communityList.vue`                                                                                     | 外部筛选 props 回填表头多选、（`3430764df`）filterOptionsMap computed 修复                                            |
| `utils/scaUtils.js`                                                                                                               | （`214bba5e0`）聚合重构 + 空条目守卫                                                                                  |
| `views/sca/PRComponentAnalysis/components/openSourceCompliance/index.vue`                                                         | 详情态下拉筛选同步表头多选                                                                                            |
| `views/sca/softInformation/projectComplianceConfirmBox.vue`                                                                       | 批量手动分析补传 projectId                                                                                            |
| `components/filterDropdown.vue`、`api/scaApi/softWareCompent.js`、`views/sca/PRComponentAnalysis/components/PRtableComponent.vue` | （`214bba5e0`）多选筛选超长选项省略、接口 POST 化、表格筛选，详见该 commit                                            |

## 影响范围

- **影响页面**：发布评审详情页（质量信息-版本门禁 + 制品信息表单与操作区门禁检查按钮）、合法合规-开源片段引用合规列表（多选筛选与跳转回填）、项目合规批量手动分析
- **依赖后端**：门禁行 `compliancePendingNum` 已随发布评审详情接口下发（sca#183 第 4 项查询接口支撑）；`b0b69d58b` 新增依赖发布平台 `POST /quality/gateCheck` 实时门禁统计接口，需后端配套上线
- **不影响**：版本门禁其余列渲染与 Issue 详情弹窗、发布评审列表/设置、SCA 其余页面（只读跳转消费方）

## 风险分析

1. ~~字段名未定~~ → 已确认 `compliancePendingNum` 并入既有门禁汇总出参，前端单点读取
2. **未匹配仓/分支**：制品 repoUrl 与树内筛选选项不匹配时不勾选（仓库维度有归一化三级匹配兜底；分支直接回填，不命中时该筛选无结果）——跳转后如列表为空需人工调整筛选
3. **待计算语义**：字段未下发时该列恒显「待计算」——后端分批上线期间属预期展示，评审人员需理解该列无数据 ≠ 无告警
4. **回填时机**：跳转筛选依赖社区树异步就绪，树接口失败时不回填（保留列表默认全量视图，路由参数已清除不会残留）
5. **门禁检查结果覆盖**：检查结果整行替换 `qualityGateSummaryList`，实时统计与详情接口下发口径不一致时以最近一次检查为准；重新进入详情页仍按详情接口数据渲染
6. **保存前口径**：门禁检查入参取制品表单当前值（未保存内容也参与统计），检查通过 ≠ 制品信息已保存，评审人需确认保存后再提交；后端 `gateCheck` 接口未上线时按钮可点但结果提示「暂无数据」，不影响详情既有门禁数据展示
