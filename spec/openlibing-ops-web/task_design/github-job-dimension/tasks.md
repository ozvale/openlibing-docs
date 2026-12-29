# github-job-dimension — 实现任务

> 流程模式：Standard；设计确认后按 RED → GREEN → REFACTOR 执行。

## 基线与设计

- [x] 识别目标仓、接口契约与现有表格/下钻结构
- [x] 基于 `upstream/main` 创建 `feat-github-job-dimension` 独立 worktree
- [x] 保留原工作区本地配置改动，不纳入本需求
- [x] GitHub 看板基线测试：5 个文件、52 条通过
- [x] 用户确认 proposal/design/tasks 后进入编码

## 测试先行

- [x] 新增 Job 汇总表测试，覆盖初始 category、继承参数、无顶部 Workflow 串参、Workflow/Job 独立筛选、名称列无排序、指标排序、分页与空值
- [x] 新增代码仓与 Workflow 行合并配置断言，验证复用既有 `spanList` 及父列层级约束
- [x] 补充跨代码仓、跨 Workflow 的行合并边界及 `jobRunCount=null` 回归测试
- [x] 新增精确下钻测试，覆盖行标识、`jobNameExact=true`、0/空值不可点击
- [x] 新增 Job 明细弹窗测试，覆盖新旧入口参数兼容
- [x] 更新 Dashboard 测试，覆盖新表挂载、顶部筛选及阈值配置后的刷新联动
- [x] 更新趋势图与散点图测试，覆盖阈值标签、Workflow 选择不变时主动刷新及选择变化时不重复请求
- [x] 运行相关测试并记录预期 RED，不修改测试适配旧行为

## 实现

- [x] 在 `src/types/github.ts` 增加 `GithubJobDimensionRow`，扩展 `GithubJobDetailParams`
- [x] 在 `src/views/dashboard/github/config.ts` 增加 Job 汇总列配置
- [x] 新增 `github-job-table.vue`，复用 `base-table` 实现查询、筛选、排序、分页和安全外链
- [x] 点击大于 0 的运行次数打开既有 Job 明细弹窗并传精确筛选参数
- [x] 修改 `job-detail-dialog.vue` 透传 `jobName/jobNameExact`，保持旧入口不变
- [x] 修改 `github-dashboard.vue` 挂载新表、复用顶部筛选并在配置成功后刷新图表与 Job 表
- [x] 修正 `getSpanData` 的父列约束，避免同名 Workflow 跨代码仓合并
- [x] 将 `jobRunCount` 类型调整为可空，保持 0 与 `null` 的展示和下钻差异
- [x] 按 `minDurationSeconds` 在 Workflow 名称前展示执行时长阈值标签
- [x] 阈值配置成功后联动刷新趋势图、散点图和 Job 汇总表，并避免散点重复请求
- [x] 重跑相关测试至全部通过

## 验证与交付

- [x] 运行受影响 Vitest 文件
- [x] 运行 `npm run type-check`
- [x] 运行 `npm run build`
- [x] 检查 diff、文件范围、无 `any`/注释/敏感信息/无关格式化
- [x] 向用户交付分支、变更摘要和验证证据，等待自测反馈
- [x] 用户确认后提交并推送业务分支，完成业务 PR #277

## 验证记录

| 项目                 | 结果                                                                                                                                                                                       |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 基线 Vitest          | 5 个文件、52 条通过                                                                                                                                                                        |
| RED                  | 新表及精确下钻测试在实现前失败；200 字符契约测试实测 `expected '100' to be '200'`；行合并测试实测 `expected '1' to be '3'`；名称列取消排序与 Workflow 过滤两条测试在实现前失败，修复后通过 |
| 相关 Vitest          | PR #277 提交时 7 个文件、64 条通过                                                                                                                                                         |
| 定向规范检查         | Oxlint、ESLint、Stylelint、Prettier 均通过                                                                                                                                                 |
| `npm run type-check` | 通过                                                                                                                                                                                       |
| `npm run build`      | 通过，3329 个模块；仅有既有大包体积警告                                                                                                                                                    |
| 独立代码复审         | 通过，无 Critical / Important / Minor 遗留问题                                                                                                                                             |
| 业务 PR              | https://gitcode.com/openlibing/openlibing-ops-web/merge_requests/277                                                                                                                       |
| 手工验收             | 未记录具体验收结果                                                                                                                                                                         |
