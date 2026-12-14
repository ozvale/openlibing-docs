# 实现步骤

> 状态更新（2026-12-14，基于分支 `feat-publish-gate-compliance-alert` 刷新）：commit `214bba5e0` + `491882f12` 已随业务 PR !1000 合入 master；跳转方案由「单仓直达扫描详情 / 多仓回退列表」调整为「统一跳转列表 + 制品仓库/分支筛选回填」，字段名确定为 `compliancePendingNum`；后续修复 `3430764df` 与门禁检查 `b0b69d58b`（制品信息操作区「门禁检查」按钮，`POST /quality/gateCheck` 实时统计回显）已提交分支、待 PR 交付。

## 一、前置改造：合规列表表头多选筛选与接口 POST 化（commit 214bba5e0）

- [x] 合规列表接口 `/open/scan/repos`、`/open/person/repos` 由 GET 改 POST，支持 `platformList`/`repositoryList`/`branchList` 多选传参
- [x] 平台/代码仓/分支筛选改为表头多选，状态提升到父组件，进详情/导出往返后还原筛选
- [x] filterDropdown 支持超长选项单行省略 + title 悬浮
- [x] 社区树聚合匹配失败时兜底聚合全部社区，避免发布评审等入口 projectName 缺失导致筛选选项恒空

## 二、告警数列与跳转（commit 491882f12）

- [x] 「验签结果」后新增列「合法合规待处理告警数」，字段 `compliancePendingNum`：空/null/''/-1 蓝色「待计算」不可点击；`0` 绿底白勾；`>0` 红色数字带下划线可点击
- [x] 点击 `goComplianceDetail`：`router.push` 跳 `componentAnalysis`（开源片段引用合规），query 携带去重后的 `repositoryList`（制品 repoUrl）与 `branchList`（`branchName` 优先，`tagSource=1` 回退 `tagSourceData`）
- [x] `componentAnalysis` 解析 query 暂存 `pendingScanFilters`，社区树就绪后经 repoUrl 归一化三级匹配（URL 精确 → `owner/repo` 路径 → 仓短名）默认勾选代码仓，未匹配项跳过
- [x] 回填后 `router.replace` 清除路由参数，避免刷新重复回填 / 覆盖用户手动筛选
- [x] `communityList` watch 父组件筛选 props 回填表头多选（`filterResetToken` 重挂回显 + 重置页码刷新列表）

## 三、制品分支选择与校验（commit 491882f12）

- [x] 制品包勾选「代码仓发行版」时新增「分支」下拉（按 `repoId` 拉取 `branchList`，切换代码仓清空已选分支）
- [x] 源码包 tag 来源为分支（`tagSource === 1`）时复用同一分支下拉（值存 `tagSourceData`）
- [x] 初始进入已选代码仓且需分支数据时自动加载分支列表
- [x] 保存/提交随制品上送 `branchName`（源码包统一取 `tagSourceData`）
- [x] 提交时校验：制品包 + 代码仓发行版未选分支阻断并提示「请选择制品N的分支」（兼容 `releaseMethod` 逗号串 / `releaseMethodList` 数组）

## 四、配套修复（commit 491882f12）

- [x] `scaUtils` 社区树聚合跳过空条目并以可选链取值，避免树数据混入空对象拖垮渲染
- [x] `openSourceCompliance` 详情态下拉变更退出详情时，同步单值选择到表头多选筛选
- [x] `projectComplianceConfirmBox` 项目合规批量手动分析补传 `projectId` 查询参数
- [x] `reviewDetail` 向 `qualityGateTable` 传 `releaseArtifactList` prop（跳转筛选数据来源）

## 五、门禁检查（commit b0b69d58b，待 PR 交付）

- [x] API 新增：`url.ts` 定义 `POST_QUALITY_GATE_CHECK`（`{PLATFORM_RELEASE}/quality/gateCheck`），`api.ts` 导出 `checkQualityGate`（POST）
- [x] 制品信息区 `headerAction` 操作区首位新增「门禁检查」按钮：`v-if="!isFormDisabled"` 仅编辑态显示，点击期间 `gateCheckLoading` 置 loading 防重复触发
- [x] 入参组装（保存前口径）：遍历 `releaseArtifactInfoList`——制品包传 `branch`（取 `branchName`）；源码包 `tagSource === 2` 传 `commitId`、否则传 `branch`（均取 `tagSourceData`）；按 `repoId`+类型+值 Map 去重，无 `repoId`/未选分支或 commitId 的制品跳过
- [x] 组装结果为空时 warning「请先在制品信息中选择代码仓和分支/commitId」，不发起请求
- [x] 请求 query 携带 `userId`/`projectId`，body `{ repos }`
- [x] 结果回显：`code === 200 && res.data` 时整行替换 `qualityGateSummaryList`（版本门禁表格同步刷新），按 `compliancePendingNum` 三态提示（-1/null/undefined → warning 暂无数据；> 0 → warning 存在 N 项待处理；0 → success 暂无待处理项）
- [x] `.catch(() => {})` 空捕获 + `finally` 关 loading（统一拦截器已全局报错）

## 六、回归修复（commit 3430764df，待 PR 交付）

- [x] `communityList` 表头筛选选项经 `filterOptionsMap` computed 中转，修复环境上树接口数据晚于表头首次渲染导致代码仓/分支下拉无数据
- [x] `releaseArtifacts` 制品信息表单统一 label 宽度、输入框左对齐；非必填 tag描述 增加隐形星号占位与相邻字段对齐

## 七、自测与验证

- [x] ESLint / Prettier 通过（全量 vue-tsc 基线存在既有隐式 any 错误，非本次引入）
- [x] 待计算 / 0 / >0 三态渲染、单仓 / 多仓跳转与筛选回填验证（随 PR !1000 合入前自测完成）
- [x] 环境验证发现表头筛选下拉为空问题并修复（见六）
- [ ] `3430764df` 环境复验：表头筛选下拉数据、制品信息布局回归
- [ ] `b0b69d58b` 环境复验：门禁检查按钮编辑态显隐与 loading、无有效制品提示、入参组装（制品包分支 / 源码包分支 / 源码包 commitId / 去重）、结果三态提示与版本门禁表格回显

## 八、交付

- [x] 业务 PR openlibing/openlibing-web **!1000**（fork `www_321` 跨仓 PR，`ai-assisted` 标签，Refs https://gitcode.com/openlibing/openlibing-sca/issues/183），已合入 master
- [ ] `3430764df`（表头筛选修复）+ `b0b69d58b`（门禁检查）后续业务 PR（待发起）
- [ ] docs 仓 spec 归档 PR（本文件所在目录尚未提交 openlibing-docs）
