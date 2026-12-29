# proposal — 质量管理模块

## 需求背景

`openlibing-ops-web` 计划新增质量管理域。第一阶段建立 `src/views/quality` 目录结构与路由；第二阶段（本需求）实现质量策划页面核心功能：项目里程碑管理与策划目录结构展示。

## 需求范围

- **质量管理框架**（已完成）：`src/views/quality/` 目录、路由 `/quality`（重定向 `/quality/planning`）；质量策划与质量评估为独立整页路由（无 tab 容器），后续通过 iframe 集成到其他平台。
- **质量策划页面**（本需求）：
  - 顶部项目里程碑：可折叠面板，内为横向时间轴（节点时间=计划完成时间，已完成节点显示实际完成时间并标记成功态），里程碑过多时支持左右滚动；支持新增（弹窗表单：里程碑名字必填，计划/实际完成时间选填）。
  - 下方左侧策划目录：仅展示四大分类（版本级公共策划、特性级策划、领域专项策划、其他专项策划），数据从后端接口获取。
  - 下方右侧内容区：选中左侧分类后展示该分类的下级目录树（最多三级，如版本级公共策划 → step1 策划导入 → 质量策划导入 → 内部改进要求/重点工作等三级结构），默认展开；分类无下级目录时展示空态占位，后续需求填充内容。

## 非目标

- 里程碑不支持编辑/删除（用户明确仅新增）。
- 策划目录节点的内容管理、增删改查。
- 真实后端对接（接口先以本地 mock 联调；契约已按仓库 API 规范沉淀在 `src/api/quality/quality-planning.ts`，含 `projectCode`/`milestoneName` 查询参数，mock 文件在 `/mock`（gitignore，不提交））。

## 接口契约（前端约定，待后端实现）

| 接口       | 方法 | 路径                                         | 入参/说明                                                       |
| ---------- | ---- | -------------------------------------------- | --------------------------------------------------------------- |
| 里程碑列表 | GET  | `/openlibing-ops/quality/milestone/list`     | 查询参数 `projectCode`；返回 `QualityMilestoneItem[]`           |
| 新增里程碑 | POST | `/openlibing-ops/quality/milestone/create`   | 入参 `MilestoneCreateParams`                                    |
| 策划目录   | GET  | `/openlibing-ops/quality/planning/directory` | 查询参数 `projectCode`；返回 `PlanningDirectoryNode[]` 树       |
| 策划数据   | GET  | `/openlibing-ops/quality/planning/data`      | 查询参数 `projectCode`/`milestoneName`/`nodeId`；返回 `items[]` |

类型定义见 `src/types/quality-planning.ts`。

## 验收标准

1. 访问 `/quality/planning`：顶部展示里程碑列表（mock 种子数据来自本地 `/mock/quality-planning.mock.ts` 手写 mock，`/mock` 目录 gitignore 不提交，全新 clone 默认无 mock、列表为空；按验证方式 1 本地放置 mock 文件后即可复现），点击「新增里程碑」弹出表单，名字为空提交被拦截，填写名字后提交成功提示并刷新列表（mock 内存态，新记录出现在列表末尾）。
2. 左侧树展示四大分类及子节点，默认展开；点击节点后右侧空态文案切换为「「节点名」内容建设中」。
3. `npm run type-check` 通过；占位交互无既有测试覆盖，暂不新增单测（与用户确认）。
4. 代码遵循仓库规范：TypeScript、无注释、kebab-case、API 命名 `getMilestoneList`/`createMilestone`/`getPlanningDirectory`、错误经 `to` 元组处理。
