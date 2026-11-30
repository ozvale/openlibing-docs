# workflow-time-threshold — 技术设计

## 方案概述

在 GitHub PR 门禁看板现有「配置」弹窗内以 Tab 方式扩展 workflow 级秒级阈值配置；编辑走「内存草稿 + 待保存确认」两步，避免误提交。看板侧的阈值标记改由主表接口随行返回的 `minDurationSeconds` 驱动，前端不再额外拉取配置。工程能力运营看板主表新增可编辑备注列，复用既有 `useRemark` + `remark-editor`。

## 架构决策

1. **配置入口复用现有弹窗**：`e2e-config-modal.vue` 改为 `el-tabs`（card 风格），Tab1 保留原仓级 E2E 达标时长配置，Tab2 `lazy` 挂载 `workflow-threshold-panel.vue`。footer「确定」按 `activeTab` 分发到 E2E 提交或阈值面板 `submit()`；按钮 loading 取 `submitLoading || thresholdPanelRef.submitLoading`。
2. **阈值单位为秒**：接口字段为 `minDurationSeconds`，表格列标题「执行时长阈值(s)」，输入框范围 1–86400、`precision=0`。与后端口径一致，避免分钟/秒换算误差。
3. **输入控件使用 `el-input-number`**：以整数秒输入，清空时 `v-model` 变为 `undefined`，由 `change` 事件统一折算为 `null`（删除语义）；`min/max/precision` 在控件层拦截非法输入，无需额外表单校验。
4. **草稿表 + 原值快照**：
   - `pendingEdits: Map<workflowName, number | null>` 保存待提交差异，翻页不丢失。
   - `savedSeconds: Map<workflowName, number | null>` 记录首次加载到的服务端原值，用于判断「改回原值 / 删除 / 新增」以及回滚行内输入。
   - 规则：与原值相同 → 移出草稿；`null` 且原值为空 → 移出草稿；`null` 且原值非空 → 记为删除。
5. **批量上限常量**：新增 `MAX_BATCH_SUBMIT_COUNT = 100`（`src/constants/index.ts`）；达到上限时告警并回滚当前行输入。
6. **提交前二次确认**：新增通用 `pending-edits-dialog.vue`（dashboard 级复用），以「原值 → 新值」列表展示待保存项，支持逐项移除；「取消」不落库，关闭时清空本地 `removedKeys`。「确认保存」后才调用批量保存接口。移除项通过 `confirm(removedKeys)` 回传，面板同步清空草稿并回滚对应行。
7. **展示数据由后端下发**：主表行新增 `minDurationSeconds`（当前 workflow 的生效阈值），`workflowName` 列内在名称前插入 `el-tag` 显示 `≥Ns 计入`；打开运行明细抽屉时透传该值，抽屉标题旁展示同一标记。前端不做阈值配置的额外拉取与 Map 匹配。
8. **备注渲染与编辑**：备注列展示 `remark.user` / `remark.time` 与 `getCleanHtml(remark.remark)` 消毒后的富文本；空备注显示 `--`。单元格点击走 `useRemark`（`idKey: projectId`、`category: 'engineering-capability'`、`openSource: 'all'`），保存后触发 `remarkSaved` 事件刷新主表。

## 接口使用

| 接口                                                       | 方法 | 用途                                                                   |
| ---------------------------------------------------------- | ---- | ---------------------------------------------------------------------- |
| `/openlibing-ops/ops/github/workflow-time-threshold`       | GET  | 分页查询仓库下全部 workflow 及当前阈值（`repoId`、`page`、`pageSize`） |
| `/openlibing-ops/ops/github/workflow-time-threshold/batch` | POST | 批量保存/删除阈值（`configs[].minDurationSeconds = null` 表示删除）    |
| 看板图表/明细/趋势图接口                                   | -    | 签名不变，阈值由服务端统一应用                                         |
| 备注保存                                                   | POST | 复用开源项目看板既有 `saveRemark`，`category=engineering-capability`   |

浏览器实际地址为 `/gateway` + 上述路径；看板路由名 `GithubDashboard` 不在 `MANAGE_ROUTE_NAMES` 中，不会注入 `/manage` 段。

## 涉及文件

| 文件                                                                   | 操作 | 说明                                                                                                                                                                                           |
| ---------------------------------------------------------------------- | ---- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `src/types/github.ts`                                                  | 修改 | `WorkflowThresholdItem` 为唯一结构定义，`GithubWorkflowThresholdItem` / `GithubWorkflowThresholdConfig` 作为别名；新增查询参数与批量请求类型；`GithubMainRow` 增加 `minDurationSeconds: number | null` |
| `src/types/engineering-capability.ts`                                  | 修改 | `RepoWorkflowThresholdItem` 收敛为 `WorkflowThresholdItem` 别名；`ProjectRow` 增加 `remark: RemarkItem \| null`                                                                                |
| `src/types/global.d.ts`                                                | 修改 | 新增全局 `RemarkItem`                                                                                                                                                                          |
| `src/api/dashboard/github.ts`                                          | 修改 | 新增 `getGithubWorkflowThreshold`、`saveGithubWorkflowThreshold`                                                                                                                               |
| `src/constants/index.ts`                                               | 修改 | 新增 `MAX_BATCH_SUBMIT_COUNT`                                                                                                                                                                  |
| `src/views/dashboard/github/components/workflow-threshold-panel.vue`   | 新增 | 阈值配置面板（分页表格 + 草稿 + 待保存确认 + 上限保护）                                                                                                                                        |
| `src/views/dashboard/components/pending-edits-dialog.vue`              | 新增 | 通用待保存确认弹窗（view / save 两种模式）                                                                                                                                                     |
| `src/views/dashboard/github/components/e2e-config-modal.vue`           | 修改 | 改为 Tab 结构，footer 按当前 Tab 分发提交                                                                                                                                                      |
| `src/views/dashboard/github/components/github-table.vue`               | 修改 | workflow 行级阈值标记；配置成功后刷新主表；向运行明细抽屉透传 `minDurationSeconds`                                                                                                             |
| `src/views/dashboard/github/components/workflow-run-drawer.vue`        | 修改 | 标题旁展示 `≥Ns 计入`                                                                                                                                                                          |
| `src/views/dashboard/engineering-capability/config/columns.ts`         | 修改 | 主表追加「备注」列                                                                                                                                                                             |
| `src/views/dashboard/engineering-capability/components/main-table.vue` | 修改 | 备注列渲染 + 点击编辑 + 保存后刷新                                                                                                                                                             |

## 测试

- `src/api/dashboard/__tests__/github.test.ts`：两个阈值接口的路径与参数透传、`null` 删除语义。
- `src/views/dashboard/github/components/__tests__/workflow-threshold-panel.test.ts`：加载回填、草稿增删、清空语义、上限回滚、待保存弹窗移除与确认保存、保存失败不通知父组件。
- `src/views/dashboard/github/components/__tests__/e2e-config-modal.test.ts`：Tab 切换后确定按钮委托、保存成功关闭并通知父组件。
- `src/views/dashboard/github/components/__tests__/github-table.test.ts`：阈值标记展示与权限控制。
- `src/views/dashboard/components/__tests__/pending-edits-dialog.test.ts`：移除项透出、关闭重置、取消不提交。

## 风险 & 缓解

- **草稿丢失**：弹窗 `destroy-on-close`，关闭即丢弃未提交修改；通过「待保存 X/100 项」入口与二次确认强化感知。
- **误操作删除**：清空即删除属接口既定语义，待保存弹窗以「原值 → 未配置」直观呈现，可逐项移除。
- **上限 100 条**：达到 100 条后禁止继续新增待保存项并告警，提示先保存当前修改；后端批量接口同为 100 上限。
- **标记与配置不一致**：标记取自后端主表行字段，配置保存后需刷新主表才更新；已通过配置成功回调自动刷新。
- **权限**：保存接口 403 由 http 拦截器统一提示；配置入口继续由 `github_config_btn` 控制显隐。

## 跨仓影响

- 后端 `openlibing-ops` 阈值接口与主表 `minDurationSeconds` 字段已提供，前端仅消费，无契约变更。
