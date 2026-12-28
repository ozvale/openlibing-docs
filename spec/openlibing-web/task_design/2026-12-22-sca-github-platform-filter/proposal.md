# SCA 版本扫描/PR扫描代码平台新增 GitHub 类型（前端）

## 需求背景

当前 SCA 的版本扫描与 PR 扫描只覆盖 GitCode、Gitee 两类代码仓，系统按仓库地址域名判定平台，非这两类平台的仓库无法发起扫描，GitHub 仓库因此被排除在外。

本需求（后端独立推进）：版本扫描和 PR 扫描查询条件增加 github 平台标识。本文档仅覆盖**前端部分**（openlibing-web 仓，合法合规模块）：让版本扫描、PR 扫描页面上的"代码平台"查询/筛选项新增 github 类型，并排查相关联动点一并修改。

## 需求价值

- 扩大覆盖范围：托管在 GitHub 上的开源/私有仓库可纳入 SCA 版本合规扫描与 PR 增量门禁，避免用户为使用 SCA 迁移仓库
- 降低接入成本：把平台差异收敛到统一的平台适配（前端表现为平台选项与域名映射集中管理）
- 门禁能力对齐：GitHub 仓库的 PR 可获得与 GitCode/Gitee 一致的增量扫描、问题评论与阻断能力（后端能力，前端呈现一致交互）

## 需求范围

- **版本扫描**（`views/sca/componentAnalysis/`）：顶部"平台"查询下拉新增 github 选项；列表"代码平台"表头筛选项随之下发生效（同一数据源）
- **PR 扫描**（`views/sca/PRComponentAnalysis/`）：开源片段引用合规看板的表头"代码平台"筛选、详情态"平台"下拉新增 github 选项；PR 扫描详情弹窗平台下拉（共享组件）新增 github 选项
- **平台域名映射**：github 平台的代码仓地址跳转指向 `https://github.com/`（常量已在 `src/assets/js/config.json` 定义）
- gitee / gitcode 现有行为不变（回归）

## 非目标（范围外）

- 后端查询条件与扫描链路改造（独立需求）
- 社区管理（`managerConfiguration`）的平台筛选项——社区管理新增 GitHub 仓库录入属后续需求
- 合规度量（`complianceMeasure`）专项适配——因共用平台下拉组件 `communityRepoSelect`，github 选项会随本需求自动出现，属正向随动，不做专项改造
- 检测中心-sca 任务列表的发起扫描表单（后端查询条件增加 github 标识后，任务发起由后端链路承载）

## 验收标准

- [ ] 版本扫描页顶部"平台"下拉出现 github 选项；版本扫描列表"代码平台"表头筛选出现 github 选项
- [ ] PR 扫描页列表态"代码平台"表头筛选出现 github 选项；详情态"平台"下拉出现 github 选项；PR 扫描详情弹窗（PRScanDetail）平台下拉出现 github 选项
- [ ] github 平台数据的代码仓地址跳转打开 `https://github.com/{community}/{repository}/tree/{branch}`（PR 扫描详情弹窗与版本/PR 扫描任务合规详情页两处）
- [ ] gitee / gitcode 的选项展示、筛选行为、代码仓跳转与改造前完全一致（回归）
- [ ] 未知平台值回落 gitcode 域名（与改造前默认行为一致）
- [ ] 修改文件 ESLint 校验通过，无控制台报错
- [ ] 所有修改仅本地落盘（当前分支 `feature-sca-wt`），不执行 commit/push（用户明确要求）

## 依赖与风险

- 后端"查询条件增加 github 平台标识"由独立需求承载；前端先呈现 github 选项，选项选中后传给后端的参数值为字符串 `github`，与 gitee/gitcode 同构，无接口契约变化
- 树接口若暂无 github 仓库数据，github 选项仍恒展示（与 gitee/gitcode 的"已知平台恒展示"策略一致），选中后列表为空属预期，待后端数据接入后自然填充
