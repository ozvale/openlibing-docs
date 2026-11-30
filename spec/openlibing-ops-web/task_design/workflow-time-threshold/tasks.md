# workflow-time-threshold — 实现任务

## 任务清单

### 类型与接口

- [x] `WorkflowThresholdItem` 作为唯一结构定义（`workflowName` / `minDurationSeconds`），`GithubWorkflowThresholdItem`、`GithubWorkflowThresholdConfig`、`RepoWorkflowThresholdItem` 收敛为别名
- [x] 新增阈值查询参数类型（`repoId` / `page` / `pageSize`）与批量保存请求类型
- [x] `GithubMainRow` 增加 `minDurationSeconds: number | null`
- [x] `ProjectRow` 增加 `remark: RemarkItem | null`，`RemarkItem` 挂到全局类型
- [x] 新增 `getGithubWorkflowThreshold`（GET，路径 + query 透传）
- [x] 新增 `saveGithubWorkflowThreshold`（POST，`configs[].minDurationSeconds = null` 表示删除）

### 常量

- [x] 新增 `MAX_BATCH_SUBMIT_COUNT = 100`（`src/constants/index.ts`）
- [x] 阈值面板替换误用的 `MAX_PAGE_SIZE`

### 阈值配置 UI

- [x] 新增 `workflow-threshold-panel.vue`：未选仓空态、分页表格（20 条/页）、`el-input-number`（1–86400 秒、整数）
- [x] 草稿机制：`pendingEdits` 差异表 + `savedSeconds` 原值快照；改回原值移出、清空已配置记删除、清空未配置不记
- [x] 待保存上限保护：达到 100 条告警并回滚当前行
- [x] 新增通用 `pending-edits-dialog.vue`：原值 → 新值列表、逐项移除、关闭重置移除集合
- [x] 面板 `submit()`：无仓 / 无待保存的提示，有待保存时打开确认弹窗，确认后才批量提交
- [x] `e2e-config-modal.vue` 改为 Tab（E2E 达标时长 / Workflow 阈值），footer 按当前 Tab 分发提交，loading 合并两个面板状态
- [x] 保存成功提示并通知父组件关闭弹窗、刷新主表

### 阈值展示

- [x] 主表 `workflowName` 列内名称前展示 `≥Ns 计入` 标记，空阈值不展示
- [x] 打开 workflow 运行明细抽屉时透传 `minDurationSeconds`，抽屉标题旁展示同一标记
- [x] 标记比较口径由 `>` 修正为 `≥`（与后端「达到阈值即计入」一致）

### 工程能力看板备注

- [x] 主表新增「备注」列（备注人 + 时间 + 消毒后富文本，空值 `--`）
- [x] 点击备注单元格打开编辑器，复用 `useRemark`（`idKey: projectId`、`category: engineering-capability`），保存后刷新主表

### 质量

- [x] 阈值面板、E2E 配置弹窗、主表、待保存弹窗、API 单测补齐并通过
- [x] `npm run lint`、`npm run type-check` 无告警无错误

## 验证记录

| 项目                                    | 结果                                               |
| --------------------------------------- | -------------------------------------------------- |
| 全量单测（`vitest run --maxWorkers=1`） | 74 files / 923 tests passed，WARN_COUNT=0          |
| lint                                    | 0 error / 0 warning                                |
| type-check                              | 通过                                               |
| 手工验证                                | 选仓 → 配置阈值 → 待保存 → 确认保存 → 主表标记刷新 |

## 遗留 / 后续

- spec 归档（`archive.md`）与 docs PR 待需求合入后按流程触发。
