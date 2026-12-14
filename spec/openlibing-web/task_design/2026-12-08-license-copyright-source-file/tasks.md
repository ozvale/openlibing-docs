# Tasks: 合法合规详情本地文件 License 列表新增「来源文件」列

> 仅前端展示改动；开源软件类型列表本期暂不添加新列（2026-12-09 需求调整）；Copyright 列表本期不加新列（2026-12-10 需求调整）。spec 本地生成，暂不提交。

## 1. columns.js 列定义

- [ ] `src/views/sca/softInformation/columns.js`：新增 `sourceFileTip` 常量（['license/copyright 具体来源文件，如 LICENSE、LICENSE.txt']）
- [ ] `drawerTableColumns.localLicenses`：`source` 列后新增 `{ label: 'sourceFile', prop: 'sourceFile', tip: sourceFileTip }`
- [ ] `drawerTableColumns.localLicensesPro`：同上

## 2. 契约确认（依赖后端）

- [ ] 与后端确认来源文件字段名是否为 `sourceFile`（camelCase，随 `localLicenses` / `localLicensesPro` 既有接口下发）；不一致时调整各列 `prop`
- [ ] 确认存量数据来源文件回补范围（历史扫描记录无该字段时列表展示 `--`）

## 3. 验证

- [ ] 合法合规风险数据详情（版本扫描抽屉）：「本地文件的License」出现 `sourceFile` 列，位于 `source` 之后，空值展示 `--`
- [ ] 合法合规风险数据详情（PR 扫描抽屉）：「本地文件的License」出现 `sourceFile` 列
- [ ] 个人扫描任务详情（`personalScandTaskInfor`）：本地文件的License 列表生效
- [ ] PR 门禁扫描详情（`PRComponentAnalysis`）：本地文件的License 列表生效
- [ ] 「开源软件的License」「开源软件的Copyright」及「本地文件的Copyright」列表不出现 `sourceFile` 列，列结构与现状一致
- [ ] 列头 tooltip 悬浮文案正确；超长文件名 `show-overflow-tooltip` 省略并可悬浮查看全文
- [ ] ESLint：`pnpm lint` 改动文件无新增 error；类型检查无本次改动引入的错误

## 4. 交付

- [ ] 提交 commit（关联业务 Issue，类型建议 `feat(sca): 详情页本地文件 license 列表新增来源文件列`）
- [ ] spec 文档随 docs PR 归档（本次本地生成暂不提交）
