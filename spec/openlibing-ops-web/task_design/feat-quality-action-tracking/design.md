# 措施跟踪前端技术方案

接口契约见 `openlibing-docs/spec/openlibing-ops/task_design/feat-action-tracking/action-tracking-api.md`。

## 改动范围

| 文件                                                           | 改动                                                                                                   |
| -------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| `src/types/quality-planning.ts`                                | 新增 `ActionTrackingItem`、`ActionTrackingSaveParams`                                                  |
| `src/api/quality/quality-planning.ts`                          | 新增 `getActionTrackingPage`、`getActionTrackingDetail`、`updateActionTracking`、`syncActionTrackings` |
| `src/views/quality/quality-planning/planning-fields.ts`        | 新增 `action_tracking` 字段配置；`PlanningField` 新增 `precision`                                      |
| `src/views/quality/quality-planning/pages/action-tracking.vue` | 新增措施跟踪页面（列表 + 手动同步 + 编辑）                                                             |
| `src/views/quality/quality-planning/planning-pages.ts`         | 注册英文名 `action_tracking` 与中文名「措施跟踪」                                                      |
| `src/views/quality/components/planning-crud-table.vue`         | 新增 `hideCreate`、`hideDelete` 开关，数字输入支持 `precision`；`api.create` / `api.remove` 改为可选   |

## 关键设计

- 接口基址 `actionTrackingBaseURL = ${baseURL}/projects/product-quality/action-trackings`，所有请求携带查询参数 `milestoneId`。
- 页面通过 `PlanningCrudTable` 的 `api` 适配器复用分页、编辑弹窗与权限控制，适配器只实现 `load` 与 `update`，并配合 `hide-create` / `hide-delete` 隐藏不支持的操作。
- `rowEditableProps` 仅返回 `problemRiskCase / measure / ownerName / plannedFinishTime / status / progress / progressDescription`，来源与实际关闭时间在弹窗中只读。
- 前端不自行触发初始化同步：列表为空时由 `getPage` 后端完成初始化；手动同步只走 `sync` 接口。
- `customFlag=0` 的同步行修改后由后端回写来源行，前端不做差异化处理。

## 影响与风险

- 单仓单模块改动，不改动既有接口契约，不影响质量评估模块。
- 共用表格组件的 `create` / `remove` 变为可选，旧调用方仍传完整适配器，行为不变。
- 依赖后端目录树提供「措施跟踪」节点；未配置节点时页面不会展示。
