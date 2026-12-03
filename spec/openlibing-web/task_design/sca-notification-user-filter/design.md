# design: sca-notification-user-filter

## 现状分析

### 组件链路

```text
src/views/sca/notification/index.vue            # 页签容器（confirm/review/history）
  └─ components/notificateInfors.vue            # 列表组件，每个页签独立实例（v-if 切换销毁）
       ├─ 模块级常量 combinationCondition        # 5 个条件配置，当前三页签共用
       └─ ScaCombinationCondition                # 公共组合筛选组件
            ├─ input 类型已支持 placeholder / clearable / v-model.trim
            ├─ conSwitch(): 空值条件不进 conditionList → tag 不展示
            └─ submit(): 仅将 conditionList 中的条件 emit 给父组件
```

### 关键机制（复用既有能力，公共组件零改动）

1. **placeholder**：`combinationCondition/index.vue` 中 `:placeholder="con.placeholder || '请输入'"`，条件配置对象新增 `placeholder` 字段即可生效。
2. **清空后不参与过滤**：`conSwitch()` 里 `isEmptyValue(con.value)` 为 true 时条件不入 `conditionList`；`submit()` 只收集 `conditionList`，因此清空后该 key 不会出现在 emit 的 condition 对象里；`adjustUpdateParams()` 里 `Object.assign(params, condition)` 自然也不会带该参数。`UtilCompent.isEmptyValue('') === true`（String 按 length 判断），清空即满足"不参与过滤"。
3. **页签隔离**：`index.vue` 用 `v-if="activeName === item.props"` 渲染列表组件，切换页签即销毁重建，条件状态天然互不串扰。

## 实现方案

### 改动文件

仅 `apps/web-openlibing/src/views/sca/notification/components/notificateInfors.vue`。

### 具体变更

1. 将模块级常量 `combinationCondition` 重命名为 `baseCombinationCondition`（2026-11-28 起内容为：文件名、审核状态、审核时间、申请时间——「消息Id」条件已按需求移除，dataId 条件项已删除）。
2. 新增两个输入型条件配置（以工厂方式生成，避免多实例共享引用）：

| 条件   | 适用页签                                 | 参数 key          | placeholder        |
| ------ | ---------------------------------------- | ----------------- | ------------------ |
| 申请人 | 待我审核（review）                       | `applyUserLogin`  | 请输入申请人登录名 |
| 审核人 | 我的申请（confirm）、审批历史（history） | `reviewUserLogin` | 请输入审核人登录名 |

3. 新增按页签拼装条件数组的工厂函数：基于 `baseCombinationCondition` 生成全新对象数组（防止多实例间 value 串扰），页签为 review 时取「申请人」条件、其余页签取「审核人」条件，并插入到「文件名」之后（2026-11-28 前锚点为「消息Id」，消息Id 移除后顺移；最终顺序：文件名、申请人/审核人、审核状态、审核时间、申请时间）。
4. 组件 `data()` 中以工厂函数按当前 `activeType` 生成 `combinationCondition`，替换原模块级常量引用。

### 后端参数契约（已确认，对齐 openlibing-sca ms_apply 分支）

`adjustUpdateParams()` 通过 `Object.assign(params, condition)` 将条件 key 直通并入 `review/list` 请求参数。后端接口（`ReviewPo` / `ReviewQueryPo`）接收的字段为 `applyUserLogin` / `reviewUserLogin`，按 `user_basic_info.user_name` 模糊匹配（LIKE %v%）：

| 页签     | 请求 type 参数 | 后端过滤字段      | 说明           |
| -------- | -------------- | ----------------- | -------------- |
| 我的申请 | `type=confirm` | `reviewUserLogin` | 审核人模糊匹配 |
| 待我审核 | `type=review`  | `applyUserLogin`  | 申请人模糊匹配 |
| 审批历史 | 不传 type      | `reviewUserLogin` | 审核人模糊匹配 |

后端提交记录：`728da1c7`（confirm/review 分支支持）、`3af854a7`（history 分支支持）。空值条件前端不提交、后端 isNotBlank 兜底，空过滤保持既有行为。

注意：后端 SQL 匹配的是 `user_basic_info.user_name`，若「gitee login」与「用户名」在用户表中不是同一字段，按 login 搜索可能命中不了；该语义由后端保证，前端 placeholder 文案维持需求原文。

## 风险与对策

| 风险                                                                         | 对策                                                                             |
| ---------------------------------------------------------------------------- | -------------------------------------------------------------------------------- |
| 多实例共享条件对象引用导致 value 串扰                                        | 工厂函数每次返回全新对象数组                                                     |
| 后端按 `user_name` 匹配，gitee login 与用户名不一致时按 login 搜索可能命不中 | 属后端匹配语义，前端 placeholder 维持需求文案；如需精确 login 匹配由后端调整 SQL |

## 测试策略

- 手动验证（无既有单测基建，本模块改动以人工验证为主）：
  1. 三页签分别检查条件项与 placeholder。
  2. 输入关键字搜索 → 请求 payload 含对应参数（DevTools 校验）。
  3. 清空/关 tag/重置后搜索 → payload 不含对应参数。
  4. 回归既有 4 条件（2026-11-28 起消息Id 已移除）与分页/批量操作。
- 若后端未就绪：前端可先合入，过滤条件传参后端忽略时表现为无过滤，不影响既有功能（前提：后端对未知参数容错，联调时确认）。
