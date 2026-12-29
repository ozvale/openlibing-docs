# select-component — 技术设计

## 方案概述

新增 `ObSelect`（组合框触发器 + 下拉面板）、`ObOption`、`ObOptionGroup` 三个组件。下拉面板通过 Vue 内置 `Teleport` 挂到 `body`，位置由组件自身基于 `getBoundingClientRect()` 计算（`position: fixed` + 自动翻转），不引入第三方定位库。选项通过 provide / inject 向 Select 注册，Select 统一维护「选项注册表 / 当前激活项 / 过滤关键词」状态，插槽与 `options` 数组两种数据来源走同一套逻辑。

## 架构决策

| 决策                     | 结论                                                                                                                                                                          | 原因                                                                                                                                                     |
| ------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| API 契约                 | 对齐 `ElSelect` 2.13.0 的 props / emits / slots / expose 命名与默认值，未实现项见 proposal「不做什么」                                                                        | 降低迁移成本；契约测试可直接对照                                                                                                                         |
| 触发元素                 | 始终渲染 `<input role="combobox">`，非 filterable 时 `readonly`                                                                                                               | 与 ElSelect 一致；`name` / `id` / `autocomplete` / `aria-label` 有天然落点；`readonly` 输入在移动端不弹软键盘                                            |
| 定位方案                 | 自研：展开时计算 `top / left / min-width`，`position: fixed`；监听 `scroll`（capture）与 `resize` 重算                                                                        | 零运行时依赖（ADR 0001）；场景只有「贴输入框的下拉」，不需要 popper 的中间件体系                                                                         |
| 翻转策略                 | `placement` 为首选方向；首选方向剩余空间小于面板高度且另一侧更大时翻转                                                                                                        | 与 ElSelect 默认 fallback 行为一致                                                                                                                       |
| 挂载模式                 | `teleported`（默认 true）→ `Teleport to="body"`；false → 面板渲染在组件根节点内（`position: absolute`）                                                                       | 内联模式用于局部容器 / 弹窗内使用，也让 `.ob-theme-dark` 子树场景不依赖主题镜像                                                                          |
| 主题继承                 | 展开时读取触发元素最近祖先的 `data-ob-theme` / `data-ob-density` / `.ob-theme-dark` / `.ob-density-compact`，镜像到面板根节点                                                 | Teleport 后面板脱离原 DOM 子树，CSS 变量需通过属性 / class 重新建立继承                                                                                  |
| 选项注册                 | `selectContextKey` provide；`ObOption` 挂载时注册 `{ value, label, disabled, element }` 响应式引用、卸载时注销，注册顺序即导航顺序                                            | 插槽内容在 Teleport 内仍保持组件层级，inject 可用；无需依赖 DOM 顺序                                                                                     |
| 过滤                     | Select 维护 `query`；默认按 label 不区分大小写包含匹配，`filter-method` 可覆盖；`ObOption` 根据注册表中的 `visible` 决定是否渲染                                              | 过滤逻辑集中，插槽与 `options` 数组两种来源共用                                                                                                          |
| `options` 数组           | 由 Select 在默认插槽位置渲染 `ObOption` / `ObOptionGroup`，字段名通过 `props` 映射                                                                                            | 复用同一套注册 / 过滤 / 导航逻辑                                                                                                                         |
| 关闭交互                 | `document` 上的 `mousedown` 不在触发器 / 面板内时收起；`Escape` 收起并焦点回到触发器；Tab 收起                                                                                | 与 ElSelect 行为一致；面板在 Teleport 内，需同时判断两个元素                                                                                             |
| 层级                     | 组件 token `--ob-select-dropdown-z-index: 1000`                                                                                                                               | 库内尚无 z-index 分层 token，先用组件级变量，待第二个浮层组件出现再抽全局层                                                                              |
| 多选标签                 | 触发器内渲染 `span.ob-select__tag` + 删除按钮；`collapse-tags` 时超出 `max-collapse-tags` 的显示 "+N"（`title` 列出被折叠项）                                                 | 库内无 Tag 组件，标签作为 Select 内部元素实现；不提供 Tooltip                                                                                            |
| 文案                     | locale 新增 `select.noData` / `select.noMatch` / `select.loading` / `select.removeTag`；props 文案优先                                                                        | 与 Button 的 `loading` 文案机制一致，`resolveLocale` 与 `t` 需同步补 key                                                                                 |
| 样式                     | `src/styles/components/select.less` + `.ob-select-tokens()`（挂到 `tokens/index.less`）；下拉阴影用 `--ob-shadow-sm`（规范中下拉菜单属第一层贴地阴影）                        | 沿用 Button 的「组件别名 + BEM + 逻辑属性」写法                                                                                                          |
| 无障碍                   | 触发器 `role="combobox"` + `aria-expanded` / `aria-controls` / `aria-activedescendant`，面板 `role="listbox"`，选项 `role="option"` + `aria-selected`；标签删除按钮带可读名称 | ARIA 1.2 Select-Only / Editable Combobox 模式                                                                                                            |
| 错误态 API（视觉稿增补） | `invalid: boolean` + `errorMessage: string` 两个 props，不引入 Form 注入                                                                                                      | 库内尚无 Form 组件；`invalid` 直接映射 `aria-invalid`；调用方拿到校验结果后自行控制                                                                      |
| 错误态优先级             | 禁用 > 错误 > 聚焦 > 悬浮（CSS 按此顺序书写，同特异性靠源码顺序）                                                                                                             | 与 Element Plus 表单错误态一致：校验失败时边框保持红色，避免聚焦后"看起来恢复正常"                                                                       |
| 错误提示 DOM             | `.ob-select__error` 为触发器的后置兄弟节点，`margin-block-start: 4px`，占文档流                                                                                               | 视觉稿中反馈文案是字段框架的子元素（紧贴 32px 触发器），需要占据布局空间；Teleport 模式面板坐标基于 `wrapperRef`，不受影响                               |
| 实心圆叉图标             | 清除图标与反馈图标均为「圆 + 叉」复合路径，`fill-rule="evenodd"` 让叉透出背景                                                                                                 | 视觉稿「❌️」(14px, `--ob-color-border-4`) 与「反馈icon 类型=错误」(16px, `--ob-color-danger`) 都是实心圆挖去叉形；挖空实现不依赖背景色，暗色主题自动适配 |
| 触发器间距 / 箭头        | `gap: 8px`；面板箭头 `inset-inline-start: 16px`                                                                                                                               | 视觉稿默认态 8px（带清除按钮的悬浮态为 12px，按悬浮切换会造成图标位移，故统一 8px）；arrow 实例 `padding: 0 16px`                                        |

## 涉及文件

| 文件                                                                                                                                                         | 操作        | 说明                                                                                                                                                     |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------ | ----------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `src/components/select/src/{select.vue,types.ts,context.ts}`                                                                                                 | 新增 / 修改 | 组件实现、类型、注入上下文；视觉稿增补 `invalid` / `errorMessage` props、`aria-invalid` / `aria-describedby`、实心圆叉清除图标、`.ob-select__error` 节点 |
| `src/components/select/index.ts`                                                                                                                             | 新增        | 公开入口                                                                                                                                                 |
| `src/components/option/src/{option.vue,types.ts}` + `index.ts`                                                                                               | 新增        | 选项组件                                                                                                                                                 |
| `src/components/option-group/src/{option-group.vue,types.ts}` + `index.ts`                                                                                   | 新增        | 分组组件                                                                                                                                                 |
| `src/styles/components/select.less`                                                                                                                          | 新增 / 修改 | 组件样式；视觉稿增补 `gap` 8px、箭头 16px、`&--invalid` 边框、`&__error` 提示样式（含 forced-colors `Mark`）                                             |
| `src/styles/tokens/component.less`、`src/styles/tokens/index.less`、`src/styles/index.less`                                                                  | 修改        | 组件 token 混入与样式入口                                                                                                                                |
| `src/locale/{types.ts,zh-cn.ts,en.ts}`、`src/core/config/index.ts`                                                                                           | 修改        | 新增 `select` 文案 key 与解析                                                                                                                            |
| `src/install.ts`、`src/index.ts`                                                                                                                             | 修改        | 全局注册与导出                                                                                                                                           |
| `package.json`、`rollup.config.mjs`、`build/build.mjs`、`build/verify-package.mjs`、`etc/openlibing-ui.api.md`                                               | 修改        | exports / 入口 / 产物 / API 报告                                                                                                                         |
| `tests/unit/{select,install,styles}.test.ts`、`tests/contract/select.contract.test.ts`、`tests/ssr/*`、`tests/browser/{select,accessibility,layout}.spec.ts` | 新增 / 修改 | 测试；视觉稿增补错误态单元用例                                                                                                                           |
| `playground/{App.vue,pages/SelectPage.vue,demos/select/*}`、`README.md`                                                                                      | 新增 / 修改 | 演示页与文档；视觉稿增补错误态示例与 Props 表                                                                                                            |
| `.changeset/*.md`                                                                                                                                            | 新增        | minor                                                                                                                                                    |

## 风险 & 缓解

- 浮层脱离主题子树：依赖「主题镜像」方案，若消费方用自定义 class 实现暗色则无法继承 → 文档说明可改用 `teleported=false`。
- 契约测试依赖 `element-plus` 作为 devDependency（已有），仅在 `test:contract` 中加载，不影响产物。
- 定位依赖 `getBoundingClientRect`，SSR 阶段不访问 `window`（面板默认关闭，服务端不渲染面板）。
- 快照基线：新增 Select 相关截图基线需在 CI 环境首次生成并提交。
- 视觉稿对齐（2026-12-18）：`teleported=false` 内联模式下面板用 `inset-block-start: calc(100% + offset)` 贴在根节点下方，根节点含错误提示时面板会落到提示文案之下 → 该组合极少使用，暂不为它增加定位逻辑；Teleport 模式不受影响。
- 错误态为新增公开 props → Select 尚未发布，由现有 minor changeset 覆盖，需重新生成 API 报告。
- 选项注册表 `registrations` 为 shallowRef 数组，注册时原地 `push` + `triggerRef`：若 computed 直接返回该数组引用，依赖它的下游 computed 不会因 `triggerRef` 被通知（值引用未变）→ `visibleOptions` 必须 `filter` 出新数组（2026-12-21 实现创建条目时踩坑）。

## 远程搜索 / 允许创建条目设计（已实现，待用户自测）

| 主题               | 方案                                                                                                                                      | 说明                                                                                                                                                                                   |
| ------------------ | ----------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 远程搜索 API       | `remote` / `remote-method` / `remote-show-suffix` 三个 props，不新增事件；`ObSelectRemoteMethod` 类型从入口导出                           | 与 ElSelect 2.13.0 命名一致；`loading` / `loading-text` / `no-data-text` / `no-match-text` 复用现有 props                                                                              |
| 远程搜索输入链路   | 展开（query 为空串）与输入变化 → `remote` + `filterable` 时调用 `remote-method(query)`，并跳过 `filter-method` / 默认本地过滤             | 与 ElSelect 调用时机一致；选项来源仍由调用方通过 `options` 或插槽更新，组件不持有异步状态                                                                                              |
| 远程搜索空态       | `loading` 优先显示加载文案；`remote` 且查询为空、无选项时整个面板隐藏（`aria-expanded="false"`）；有查询无结果显示 `no-match-text`        | 避免首次展开即提示“无数据”；差异：ElSelect 零选项且有查询时显示 `no-data-text`，本组件保持既有语义                                                                                     |
| 远程搜索箭头       | `remote && filterable && !remote-show-suffix` 时隐藏下拉箭头                                                                              | 输入是主要交互；`remote-show-suffix` 保留箭头                                                                                                                                          |
| 防抖               | 不内置，由调用方在 `remote-method` 内处理                                                                                                 | ElSelect 2.13.0 自带 `debounce`（默认 300ms），本组件不引入该配置，避免额外配置项                                                                                                      |
| 创建条目 API       | `allow-create: boolean = false`，仅 `filterable` 时生效                                                                                   | 与 ElSelect 一致                                                                                                                                                                       |
| 创建条目渲染       | 输入非空且不匹配现有选项 `label`（严格匹配）时，在列表顶部渲染 `<li class="ob-option ob-option--create">`，文本为输入内容，值为输入字符串 | 以虚拟注册对象（`value` / `label` / `visible` 均为 computed）加入导航序列首位，参与键盘导航与 `aria-activedescendant`；复用 `.ob-option` 样式，无新增 less；多选模式下按普通值生成标签 |
| 创建条目交互       | ↑ ↓ 可达；`default-first-option` 为 true 时查询 / 选项变化后始终高亮首个可选项（创建条目优先），Enter 直接选中                            | 对齐 ElSelect `checkDefaultFirstOption`                                                                                                                                                |
| 与 ElSelect 的差异 | 多选达到 `multiple-limit` 时创建条目标记 disabled（ElSelect 静默忽略）；创建条目无“新建”图标                                              | 视觉待设计确认                                                                                                                                                                         |

## 检视修订（2026-12-28，对照 ElSelect 2.13.0 useSelect 源码）

### 本轮已修复

| 问题                                                                                                                                  | 修复                                                                                             |
| ------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| Enter 在「面板展开但无激活项」时不 preventDefault，过滤无匹配时按 Enter 会冒泡触发外层 `<form>` 提交                                  | 展开态一律 preventDefault，无激活项时仅阻止默认行为不选中（与 ElSelect 一致）                    |
| `options` 数组渲染用 index 作 key，远程搜索整批替换时实例就地复用，`active` 按对象引用记录导致键盘高亮 / `aria-activedescendant` 错位 | key 改用 value（`keyOf()`，对象值取 `value-key` 路径字面量），与 ElSelect 约定一致；value 需唯一 |
| 面板不跟随容器级布局变化（侧栏折叠、tab 切换、字体加载），只监听 window scroll/resize                                                 | 展开期间对触发器加 `ResizeObserver`，收起时断开；与库内 ECharts 组件惯例一致                     |

### 待设计确认的差异（暂不动）

- `automatic-dropdown` 在 `filterable` 下不生效：ElSelect 的 `afterFocus` 不排除 filterable，本组件写的是 `automaticDropdown && !filterable`。确认是刻意收敛则保留并作为契约差异对外说明。
- 非 filterable 多选不支持 Backspace 删除末位标签：ElSelect `deletePrevTag` 无 filterable 限制。确认后决定是否对齐。
- Enter / 方向键无 stopPropagation（ElSelect 对处理过的键统一 stopPropagation）：仅在外层有自己的键盘处理时才会互相干扰。

### Wujie 回归清单（验证项，非确定 bug）

- `handleBlur` 的 `relatedTarget` 在「JS 跑沙箱 iframe、DOM 在主文档 Shadow DOM」下跨文档可能为 null，内部移动焦点（如点标签删除按钮）可能被误判为离开而提前收起面板，需真机回归 focus/blur 链路。
- `Teleport to="body"` 的落点：事件 / 主题 / 定位已做 `resolveTreeRoots` 真实根解析，但 Teleport target 用的是 Vue app 的 `document.body`，需确认 wujie 代理下未落入隐藏 iframe。

### 已知小问题（记录，暂不处理）

- `types.ts` 的 `ObSelectProps` / `ObSelectEmits` 与 `defineProps` / `defineEmits` 双份手写，会漂移；至少需标注契约来源。
- `watch([query, registrations])` 不含 `filter-method` 引用，调用方运行时替换 filterMethod 后要等下一次输入才刷新。
- `restPopperWidth` 仅在 tooltip show 时测量一次，气泡展开期间窗口 resize 宽度过期。
- `labelCache` 无上界，远程搜索场景缓慢增长，影响可忽略。
- 对象值缺 `value-key` 字段时 key 为 `'undefined'` 可能撞车（多选多对象值 + valueKey 未配置的组合）。

## 跨仓影响

无外部接口契约变化；openlibing-web 可开始迁移到 `ObSelect`。API 报告新增三个入口属于新增公开 API（minor）。
