# openlibing-ui Select 选择器组件（select-component）

## 1. 需求背景

`@openlibing/ui` 目前只有 Button 一个组件，openlibing-web 从 Element Plus 迁移时缺少最常用的选择器。Select 同时是库内**第一个浮层类组件**（下拉面板、Teleport、手动定位、关闭交互），本需求在交付组件的同时确立后续 Dropdown / Tooltip / DatePicker 可复用的浮层约定。

功能范围对齐 `element-plus@2.13.0` 的 `ElSelect`（作为契约对照与 API 参考），实现上采用**自研定位（Teleport + 手动计算）**、不引入 popper.js 等运行时依赖。初版没有独立视觉稿，样式基于现有 `--ob-*` token 设计；2026-12-18 拿到 Figma「openLiBing设计组件与规范 / Select 选择器」（node `1161-10551`）后，增补一轮**视觉稿对齐**（触发器间距、清除图标、下拉箭头位置）并补齐视觉稿已定义的**错误态**（`invalid` / `errorMessage`）。

## 2. 功能描述

### 做什么

- 组件：`ObSelect`、`ObOption`、`ObOptionGroup`，三者均可独立按需引入。
- 值与选择模式：`model-value`（string / number / boolean / object / array），`value-key`（对象值比较键），`multiple`（标签展示 + 删除），`multiple-limit`，`clearable`，`value-on-clear`，`empty-values`。
- 数据来源：默认插槽放置 `ObOption` / `ObOptionGroup`（分组 `label` / `disabled`），或直接传 `options` 数组 + `props` 字段映射（支持嵌套分组）。
- 可搜索：`filterable`、`filter-method`、`reserve-keyword`、`default-first-option`；`no-match-text` / `no-data-text` / `loading` / `loading-text` 文案（默认值走 locale）。
- 多选折叠：`collapse-tags`、`max-collapse-tags`（"+N" 文本形式）。
- 外观与浮层：`size`（large / default / small，并响应紧凑密度）、`disabled`、`placeholder`、`teleported`、`placement`（bottom-start / top-start，空间不足自动翻转）、`offset`、`popper-class`、`fit-input-width`、`persistent`、`show-arrow`、`suffix-icon`。
- 错误态（视觉稿增补）：`invalid`（红色边框 + `aria-invalid`，优先级 禁用 > 错误 > 聚焦 > 悬浮）、`errorMessage`（`invalid` 且非空时在触发器下方渲染「反馈图标 + 提示文案」，`aria-describedby` 关联）。
- 视觉稿对齐：触发器内部间距 8px、清除图标为实心圆挖去叉形、下拉面板箭头距左 16px；其余状态（默认 / 悬浮 / 聚焦 / 禁用 / 多选标签 / 选项各态）已与视觉稿一致。
- 原生属性：`name`、`id`、`autocomplete`、`aria-label`。
- 事件：`change`、`clear`、`blur`、`focus`、`visible-change`、`remove-tag`。
- 插槽：`default`、`prefix`、`header`、`footer`、`empty`、`loading`、`label`。
- 实例方法：`focus()`、`blur()`、`selectedLabel`。
- 交互：点击展开/收起、点击外部收起、Esc 收起、键盘 ↑ ↓ Home End 移动、Enter 选中、Tab 收起；ARIA combobox / listbox / option 语义。
- 主题：亮色 / 暗色（`data-ob-theme`、`.ob-theme-dark`）与紧凑密度（`data-ob-density`、`.ob-density-compact`）下样式正确，浮层挂到 body 后仍保持触发元素所在主题。
- SSR：服务端渲染与客户端 hydration 无错误。
- 工程：契约测试（对照 ElSelect 2.13.0）、单元测试、SSR 测试、Playwright 浏览器与无障碍测试、playground 演示页、API 报告、changeset（minor）。

### 不做什么

- 远程搜索 `remote` / `remote-method` / `remote-show-suffix`、允许创建条目 `allow-create`：**不在本次视觉稿对齐 / 错误态交付范围内**；已在后续一轮（同分支 `feat-select`）实现，见第 4 节。
- 折叠标签气泡 `collapse-tags-tooltip`、标签类型 `tag-type` / `tag-effect`（库内尚无 Tooltip / Tag 组件）。
- 高级浮层参数 `popper-options` / `fallback-placements` / `append-to` / `effect`、`automatic-dropdown`、`tabindex`、`clear-icon`、表单校验事件 `validate-event`（库内尚无 Form 组件）。
- 错误态不做 Form / FormItem 校验联动，不新增 `error` 插槽或 `status` 枚举属性，完全由调用方通过 `invalid` / `errorMessage` 控制。
- 不新增运行时依赖（不引入 popper.js / floating-ui / lodash）。
- 不做虚拟滚动（超长列表性能优化另立需求）。
- 不引入全局 z-index 分层 token（本需求先用组件级变量，待第二个浮层组件出现时再抽象）。

### 验收标准

- [ ] 契约测试：`tests/contract/select.contract.test.ts` 覆盖已实现 props / emits 与 ElSelect 2.13.0 的行为一致性（选项点击选中、`change` / `clear` / `visible-change` / `remove-tag` 触发时机、禁用选项不可选、`value-on-clear`、`multiple-limit`、`filterable` 过滤）
- [ ] 单元测试：展开/收起、键盘导航、外部点击收起、Esc、标签删除、无匹配 / 无数据 / 加载文案、`collapse-tags`、`placement` 翻转计算、`teleported=false` 内联渲染
- [ ] 键盘可完整操作（Tab 进入 → ↓ 展开 → 选择 → Esc 收起），axe 不报违规，亮 / 暗主题快照通过
- [ ] SSR `renderToString` 与 hydration 无警告、无错误
- [ ] `package.json` exports 新增 `./select` / `./option` / `./option-group`，`dist/styles/select.css` 产出，`check:api` / `check:package` 通过
- [ ] `lint` / `check:type` / `test:unit` / `test:contract` / `test:ssr` / `test:browser` / `test:accessibility` 全部通过
- [ ] playground 新增 Select 页，覆盖基础、多选、可搜索、分组、尺寸、插槽、错误态示例
- [ ] 视觉稿对齐：触发器 `gap` 8px、清除图标实心圆 + 叉、下拉箭头距左 16px，其余状态无回归
- [ ] 错误态：`invalid` 时根节点带 `ob-select--invalid`、输入框 `aria-invalid="true"`、边框 `--ob-color-danger` 且悬浮 / 聚焦不改色，`disabled` 同时为 true 时仍按禁用态展示；`invalid` + `errorMessage` 时渲染 `.ob-select__error` 并通过 `aria-describedby` 关联，`invalid` 为 false 或文案为空时不渲染；亮 / 暗主题颜色正确
- [ ] `.changeset/*.md` 为 `minor`

## 3. 影响范围

- 仓：`openlibing-ui`（新增 `src/components/{select,option,option-group}`，修改 `install.ts` / `index.ts` / locale / config / 构建配置 / 样式入口 / 测试 / playground / README）
- 消费方：新增公开 API，现有 Button 用法不受影响；`index.css` 新增 Select 样式体积
- 版本：minor

## 4. 远程搜索与允许创建条目（已实现，待用户自测）

### 4.1 远程搜索

- 目标：`filterable` 下由调用方异步获取选项，组件不再做本地过滤，覆盖“搜索接口返回下拉候选”的场景。
- 新增 props：`remote: boolean = false`、`remote-method: (query: string) => void`、`remote-show-suffix: boolean = false`；复用已有的 `loading` / `loading-text` / `no-data-text` / `no-match-text`。类型 `ObSelectRemoteMethod` 从入口导出。
- 行为（对齐 ElSelect 2.13.0）：
  - `remote` + `filterable` 时，展开（query 为空串）与输入变化时调用 `remote-method(query)`，不执行本地过滤（含 `filter-method`）；调用方在请求期间设置 `loading`，请求完成后更新 `options` / 插槽选项。
  - `remote` 且查询为空、选项为空时**不显示**下拉面板（避免首次展开就提示“无数据”）；有查询但无结果时显示 `no-match-text`。差异：ElSelect 在零选项且有查询时显示 `no-data-text`，本组件保持既有语义显示 `no-match-text`。
  - `remote` + `filterable` 时默认隐藏下拉箭头（输入是主要交互），`remote-show-suffix` 为 true 时保留。
  - 不内置防抖：ElSelect 2.13.0 自带 `debounce`（默认 300ms），本组件不引入该配置，由调用方在 `remote-method` 内处理。
- 依赖：无新组件依赖；仅扩展 `select.vue` 输入处理与空态判定逻辑。

### 4.2 允许创建条目

- 目标：`filterable` 下允许把输入文本作为新值选中，覆盖“自由输入标签 / 来源”的场景。
- 新增 prop：`allow-create: boolean = false`（仅在 `filterable` 时生效）。
- 行为（对齐 ElSelect 2.13.0）：
  - 输入非空且不匹配任何现有选项（按 `label` 严格匹配，区分大小写）时，在选项列表顶部渲染一条“创建条目”（`.ob-option.ob-option--create`），文本为输入内容；该条目始终位于导航顺序首位，参与 ↑ ↓ 键盘导航与 `aria-activedescendant`。
  - 选中后以输入文本（string）作为值写入 `model-value`，多选模式下生成对应标签；与 `remote` 可组合使用。
  - 配合 `default-first-option` 时，查询 / 选项变化后始终高亮首个可选项（创建条目优先），Enter 直接选中创建条目。
  - 多选达到 `multiple-limit` 时创建条目标记为 disabled（ElSelect 为静默忽略）。
- 视觉：已按普通选项样式实现，`select.less` 无需新增样式；是否需要“新建”提示图标待设计确认。

### 4.3 验收标准

- [x] 契约测试：`remote` 下输入触发 `remote-method` 且不触发本地过滤；`loading` 时显示加载文案；空查询不显示空态；`allow-create` 创建条目的渲染、键盘选中、多选行为与 ElSelect 一致（`select.contract.test.ts` 16 通过）
- [x] 单元测试覆盖上述行为及 `remote-show-suffix` 箭头显隐、`allow-create` 在非 `filterable` 时不生效（`select.test.ts` 41 通过）
- [x] playground 新增远程搜索（模拟异步）与创建条目示例，Props 表同步
- [x] API 报告更新（`ObSelectRemoteMethod` 从入口导出），changeset 为 minor（由现有 `select-component.md` 覆盖，Select 尚未发布）
- [ ] 交付用户自测
