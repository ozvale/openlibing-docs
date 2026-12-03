# proposal: sca-notification-user-filter

## 需求背景

开源合规申请模块（`/apps/sca/notification`，路由标题「开源合规」）现有三个页签：我的申请（confirm）、待我审核（review）、审批历史（history），共用 `notificateInfors.vue` 列表与 `ScaCombinationCondition` 组合筛选组件。当前筛选条件仅有：文件名、消息Id、审核状态、审核时间、申请时间（**2026-11-28 起移除「消息Id」条件**，见下方变更记录）。

用户在多页签场景下无法按人员维度快速定位申请单，需要补充按人过滤的能力。

## 需求内容

按页签差异化新增一个输入型筛选条件：

| 页签                | 新增条件 | 输入框 placeholder |
| ------------------- | -------- | ------------------ |
| 我的申请（confirm） | 审核人   | 请输入审核人登录名 |
| 待我审核（review）  | 申请人   | 请输入申请人登录名 |
| 审批历史（history） | 审核人   | 请输入审核人登录名 |

### 交互要求

1. 均为文本输入框形式，出现在「所有筛选」弹层中，位置在「文件名」之后（2026-11-28 前为「消息Id」之后，消息Id 移除后顺移），与既有条件同布局（每行 3 个）。
2. 输入框支持一键清空（clearable）。
3. 清空后（含点击 tag 的 × 关闭、点击「重置」按钮），该条件不参与列表过滤。
4. 输入值前后空格由组件 `v-model.trim` 自动去除。

## 验收标准

- [ ] 我的申请页签筛选弹层中可见「审核人」输入条件，placeholder 与上表一致。
- [ ] 我的申请页签筛选弹层中可见「审核人」输入条件、审批历史页签可见「审核人」输入条件；待我审核页签可见「申请人」输入条件、placeholder 与上表一致；且我的申请页签不出现「申请人」条件，待我审核页签不出现「审核人」条件。
- [ ] 输入审核人/申请人关键字并点击「搜索」后，列表仅返回匹配数据；已选条件区展示对应 tag（label: 值）。
- [ ] 点击输入框清空按钮（或关闭 tag、点击重置）后再次搜索，该条件不出现在请求参数中，列表恢复未过滤状态。
- [ ] 既有 5 个筛选条件行为不变；分页、全选、批量撤销/审核等既有功能不受影响。（2026-11-28 起为 4 个：消息Id 条件已移除）

## 2026-11-28 变更记录

1. **移除「消息Id」筛选条件**（commit 7217f6e2e）：`baseCombinationCondition` 删除 `dataId`（消息Id）条件项
2. **人员条件插入点调整**：`buildCombinationCondition` 定位锚点由「消息Id」（dataId）改为「文件名」（scanFile），人员条件插入到「文件名」之后
3. **placeholder 文案调整**（commit 9270eb517）：申请人/审核人输入框 placeholder 由「输入xxgitee login或用户名」改为「请输入申请人登录名」「请输入审核人登录名」

- [ ] 切换页签后各页签条件互不串扰（每页签独立实例，条件各自初始化）。

## 影响范围

- 仓库：`openlibing-web`（单仓）。
- 模块：`apps/web-openlibing/src/views/sca/notification/`，仅改 `components/notificateInfors.vue` 的筛选条件配置。
- 公共组件 `ScaCombinationCondition` 无需改动（已支持 input/placeholder/clearable/空值不提交）。
- 后端：`openlibing-sca` 的 `review/list` 接口需支持按申请人/审核人过滤（见 design 中的开放问题）。

## 流程模式

Standard（预估改动 < 100 行，单仓单模块，无前端接口契约变化，但依赖后端新增过滤参数）。
