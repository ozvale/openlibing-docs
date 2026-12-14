# Proposal: 合法合规详情本地文件 License 列表新增「来源文件」列

## 需求背景

合法合规详情（风险数据详情抽屉）的 License 页签中，每条 license 记录现有 `source` 字段只记录**来源类型**（枚举：`license` 来源 / `file_header` 文件头 / `scancode` scancode扫描 / `license_file` 项目license文件 / `component_declared` 组件声明），没有任何字段记录该 license **具体来自哪个文件**。

本期后端在本地数据采集时记录来源文件（如 `LICENSE`、`LICENSE.txt`）并持久化，前端在详情页对应列表中新增「来源文件」列展示。

## 需求价值

1. **可溯源**：每条 license 都能定位到具体来源文件，满足合规审计与问题追溯诉求。
2. **支撑项目级继承规则落地**：继承项目级 license 时，可明确展示「继承自哪个文件」，让判定结果可解释、可复核。
3. **提升审核与排查效率**：审核人员无需翻仓库即可判断来源是否合理，降低误报沟通成本。

## 功能描述

> 范围调整（2026-12-09）：**开源软件类型对应的列表本期暂不添加新列**，仅本地文件类型列表添加；开源软件列表预留后续需求。
> 范围调整（2026-12-10）：**Copyright 列表本期不加新列**（开源 / 本地均不加），仅 License 列表添加；Copyright 预留后续需求。

### 1. License 页签：「本地文件的License」新增「来源文件」列

- 版本扫描 / 个人扫描 / PR 门禁详情（`localLicenses` 集合）：`source` 列后新增 `sourceFile` 列
- 合法合规 PR 扫描抽屉（`localLicensesPro` 集合）：`source` 列后新增 `sourceFile` 列
- 「开源软件的License」列表：**本期不改动**

### 2. 展示规则

- 列头带 tooltip 说明来源文件语义（如「license/copyright 具体来源文件，如 LICENSE、LICENSE.txt」）
- 字段有值时展示文件名 / 文件路径原文，无值时回退 `--`
- 长文本依赖既有 `show-overflow-tooltip` 溢出省略，不换行撑开表格

## 验收标准

- [ ] 合法合规风险数据详情（`gitUrlList` 版本扫描抽屉）：「本地文件的License」列表展示 `sourceFile` 列，位于 `source` 列之后
- [ ] 合法合规风险数据详情（`gitUrlList` PR 扫描抽屉）：「本地文件的License」列表展示 `sourceFile` 列
- [ ] 个人扫描任务详情（`personalScandTaskInfor`）与 PR 门禁扫描详情（`PRComponentAnalysis`）的「本地文件的License」列表同步生效
- [ ] 「开源软件的License」「开源软件的Copyright」及「本地文件的Copyright」列表**不出现** `sourceFile` 列，列结构保持现状
- [ ] `sourceFile` 有值展示原文，空值 / 字段缺失展示 `--`，超长文本悬浮完整展示
- [ ] 列头 tooltip 文案正确展示
- [ ] 后端未返回 `sourceFile` 字段时列表其余列渲染不受影响（纯增量、无回归）
- [ ] 改动文件 ESLint 通过；类型检查无本次改动引入的错误

## 范围说明

- 本 spec 仅覆盖**前端展示**；「本地数据采集 + 持久化」由后端（openlibing-sca）实现，前端不涉及采集与存储
- **开源软件类型与 Copyright 列表本期不加新列**（需求调整），后续如需添加，`opensourceLicenses` / `copyrights` 配置按同模式扩展即可
- 前端**不新增接口**：`sourceFile` 随既有文件风险详情数据的 `localLicenses` / `localLicensesPro` 数组下发
- 字段契约假定为 `sourceFile`（与既有 `approveStatus` 等 camelCase 命名一致），以后端实际下发字段为准，不一致时仅需调整 columns 配置中的 `prop`
- 详情页导出、列表筛选条件、License / Copyright 分析结果结论区均不在本次范围

## 关联

- 业务仓：openlibing-web
- 后端配套：openlibing-sca（本地数据采集记录来源文件并持久化，另立 spec）
- 业务 Issue：待关联
