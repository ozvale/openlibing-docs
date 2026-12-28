# Tooltip 组件 — 技术设计

## 方案概述

新增 `ObTooltip`：以 `cloneVNode` 向触发元素注入事件与 ref（不额外包裹 DOM），浮层 `Teleport` 到 `body`，采用 `strategy`（默认 `absolute`）+ `getBoundingClientRect` 自研定位（视口内自动翻转、按 `boundariesPadding` 夹取；2026-12-22 对标记录将原 `position: fixed` + 8px 边距调整为该口径），箭头按视觉稿用 SVG 圆角三角并通过 CSS 旋转适配四个方向。样式通过 `.ob-tooltip-tokens()` 组件 token + BEM 结构落地，dark / light 两套 effect，暗色主题下 dark effect 按 EP 同款策略反转。

## 架构决策

| 决策              | 选择                                                                                                                                                                                                                                                                                                                                                                        | 原因                                                                                       |
| ----------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------ |
| 定位实现          | 自研定位（`strategy` 默认 `absolute`；复用 feat-select 已验证的「测量 → 翻转 → 夹取 → 定位 → 校正」流程；原 `fixed` + 8px 边距口径已被 2026-12-22 对标记录替换）                                                                                                                                                                                                            | 仓库 ADR 0001 零运行时依赖；popper.js / floating-ui 体积与依赖不符合约束                   |
| 触发元素绑定      | `cloneVNode(default slot 首个元素 VNode)` 合并事件与 ref；slot 无有效元素时渲染空并在 dev 下 `console.warn`                                                                                                                                                                                                                                                                 | 与 EP `OnlyChild` 行为一致，不引入额外 DOM 节点影响布局（如 inline-flex 按钮组）           |
| 箭头              | 单个 SVG（viewBox 12×6，圆角尖三角路径取自 Figma）+ CSS rotate 适配四向                                                                                                                                                                                                                                                                                                     | 视觉稿箭头为 12×5.4 圆角三角，EP 式 45° 旋转方块无法还原比例与圆角                         |
| 箭头主轴位置      | 对齐触发元素中心，并夹取在 `[arrowPadding, 浮层宽 - arrowPadding]` 内                                                                                                                                                                                                                                                                                                       | 天然覆盖 center / start / end 三种对齐及视口夹取后的偏移，无需按 placement 硬编码          |
| effect 主题       | `.ob-tooltip--dark` / `.ob-tooltip--light` + 组件 token；暗色主题下 dark effect 反转（亮底深字）                                                                                                                                                                                                                                                                            | `--ob-color-gray-12` 在暗色主题翻转为中灰，白字对比度不足；EP 同样在暗色主题反转 dark 气泡 |
| Teleport 主题镜像 | 显示时从触发元素向上读取 `data-ob-theme` / `data-ob-density` 并写到浮层根节点                                                                                                                                                                                                                                                                                               | Teleport 到 body 后脱离 ConfigProvider 子树，token 无法解析（feat-select 已验证方案）      |
| 显隐模型          | `visible` 默认 `null` = 触发器自动显隐；非 null = 手动模式，双向 `update:visible`                                                                                                                                                                                                                                                                                           | 对齐 EP `useTooltipModelToggle` 语义                                                       |
| 延迟              | `showAfter` / `hideAfter` / `autoClose` 独立 timer，状态变化时统一清理                                                                                                                                                                                                                                                                                                      | 对齐 EP `useDelayedToggle`；避免快速移入移出残留 timer                                     |
| 浮层渲染          | `shouldRender = persistent \|\| open`：`persistent` 默认 `false`（与 EP 一致），首次显示后才渲染，隐藏后保留 DOM 并 `display:none`；`persistent=true` 时挂载即渲染隐藏浮层（SSR 输出到 teleport 缓冲区）                                                                                                                                                                    | 对齐 EP `ElTooltip` 的 `persistent` 语义；默认不产出多余 DOM                               |
| 与 EP 的有意偏差  | ① 空内容（`content` / `rawContent` 为空且无 `content` 插槽）不显示；② `appendTo` 默认声明 `'body'`、`transition` 默认声明 `'ob-tooltip-fade'`（EP 声明 `undefined` 并在内部回退，运行时行为一致）。`trigger=hover` 不响应 focus/blur（与 EP 一致，键盘经 `triggerKeys` 打开）；`disabled` 变 true 执行完整 `doHide` 亦与 EP 行为一致（2026-12-22 复核确认），二者均不是偏差 | ① 符合设计稿"无内容不展示"（EP 会显示空气泡）；② 类型声明更明确                            |
| 可访问性          | 浮层 `role="tooltip"` + 稳定 id；非 tooltip role 时触发元素改设 `aria-haspopup` / `aria-expanded` / `aria-controls`；`trigger=hover` 不响应 focus/blur（与 EP 一致），键盘通过 `triggerKeys` 打开                                                                                                                                                                           | 键盘用户可经 `triggerKeys` 获知提示内容；与 EP 事件契约一致                                |
| 动效              | `transition` prop 默认 `ob-tooltip-fade`，按 placement 带轻微位移；`prefers-reduced-motion` 下去除位移与过渡                                                                                                                                                                                                                                                                | 遵循仓库既有动效约束                                                                       |
| z-index           | 组件 token `--ob-tooltip-z-index`（默认 1000）                                                                                                                                                                                                                                                                                                                              | 与 feat-select 同层级策略，后续抽全局浮层 token 时统一                                     |

## 涉及文件

| 文件                                                                 | 操作         | 说明                                                                            |
| -------------------------------------------------------------------- | ------------ | ------------------------------------------------------------------------------- |
| `src/components/tooltip/index.ts`                                    | 新增         | `withInstall(ObTooltip)` + 类型导出                                             |
| `src/components/tooltip/src/tooltip.vue`                             | 新增         | 组件实现（props/emits/触发/定位/显隐状态机/渲染）                               |
| `src/components/tooltip/src/types.ts`                                | 新增         | `TooltipPlacement` / `TooltipEffect` / `TooltipTrigger` / `TooltipProps` 等类型 |
| `src/styles/components/tooltip.less`                                 | 新增         | BEM 样式：气泡、文字、箭头、dark/light、transition、a11y 媒体查询               |
| `src/styles/tokens/component.less`                                   | 修改         | 新增 `.ob-tooltip-tokens()`                                                     |
| `src/styles/index.less`                                              | 修改         | 引入 `components/tooltip.less`                                                  |
| `src/index.ts` / `src/install.ts`                                    | 修改         | 导出与全局注册 `ObTooltip`                                                      |
| `package.json`                                                       | 修改         | `exports["./tooltip"]`                                                          |
| `rollup.config.mjs` / `build/build.mjs` / `build/verify-package.mjs` | 修改（如需） | 若存在按组件名硬编码的入口/样式拷贝/校验清单则补 tooltip                        |
| `etc/openlibing-ui.api.md`                                           | 修改         | `pnpm check:api` 重新生成                                                       |
| `tests/unit/tooltip.test.ts`                                         | 新增         | 显隐状态机、trigger、延迟、手动模式、事件、rawContent、teleport、箭头           |
| `tests/contract/tooltip.contract.test.ts`                            | 新增         | 对照 element-plus 2.13 的默认值 / 触发 / 延迟 / 手动模式 / 事件序列             |
| `tests/unit/styles.test.ts` / `install.test.ts` / `tests/ssr/*.ts`   | 修改         | 补 tooltip 样式编译、注册、SSR 用例                                             |
| `tests/browser/tooltip.spec.ts`                                      | 新增         | 12 placement 布局断言 + 视口边缘翻转                                            |
| `tests/browser/accessibility.spec.ts`                                | 修改         | 补 tooltip 打开态 axe 扫描                                                      |
| `playground/pages/TooltipPage.vue`                                   | 新增         | 演示页                                                                          |
| `playground/App.vue`                                                 | 修改         | 侧边栏「Tooltip 文字提示」入口                                                  |
| `README.md`                                                          | 修改         | 组件文档                                                                        |
| `.changeset/add-tooltip-component.md`                                | 新增         | minor                                                                           |

## 关键实现要点

### 定位算法

1. 显示前先把浮层设为 `visibility: hidden` 渲染并测量尺寸（`offsetWidth/Height`）。
2. 根据 `placement` 计算主轴/交叉轴坐标，`offset` 沿主轴外推（默认 12，与 EP 一致）。
3. 若目标方向视口空间不足且反向空间充足则翻转（如 `top` → `bottom`，`top-start` → `bottom-start`）。
4. 交叉轴夹取在视口内（按 `boundariesPadding` 夹取，默认 0；已替换原固定 `VIEWPORT_MARGIN = 8`）。
5. 写入 `left/top`，计算箭头主轴偏移 = `triggerCenter - popperStart`，夹取到气泡内。
6. 监听 `scroll`（capture）与 `resize` 实时重算；隐藏时移除监听。

### 状态机

```
hidden ──(show: trigger 满足 && !disabled)──> pending(showAfter) ──> shown ──(autoClose)──> hidden
shown ──(hide: trigger 满足 && !(enterable && mouseOnPopper))──> pending(hideAfter) ──> hidden
手动模式：visible 非 null 时忽略触发器，仅由 prop 驱动；每次变化 emit update:visible
```

- `before-show/show/before-hide/hide` 在对应边沿触发；`before-*` 事件同步触发，不提供取消能力（与 EP 一致）。
- `disabled` 变为 true 时立即隐藏（完整 `doHide`，与 EP 行为一致，2026-12-22 复核确认）；`content` / `rawContent` 为空且无 `content` 插槽时不显示（有意偏差，EP 会显示空气泡）。
- `hideAfter` 期间鼠标进入浮层（`enterable`）取消隐藏；离开浮层重新计时。

### 样式 token（浅色主题，均映射到已有设计 token）

| token                                                 | 值                                                                             | 来源                                       |
| ----------------------------------------------------- | ------------------------------------------------------------------------------ | ------------------------------------------ |
| `--ob-tooltip-padding`                                | `6px 12px`                                                                     | Figma tooltip-content                      |
| `--ob-tooltip-radius`                                 | `var(--ob-radius-base)` = 4px                                                  | Figma                                      |
| `--ob-tooltip-shadow`                                 | `var(--ob-shadow-sm)`                                                          | Figma shadow/sm 逐值一致                   |
| `--ob-tooltip-font-size` / `--ob-tooltip-line-height` | `var(--ob-font-size-small)` / `20px`                                           | Figma 12/辅助说明文字                      |
| `--ob-tooltip-dark-bg` / `-text`                      | `var(--ob-color-gray-12)` / `var(--ob-color-text-inverse)`                     | #2A2A2A / #FFFFFF                          |
| `--ob-tooltip-light-bg` / `-border` / `-text`         | `var(--ob-color-bg-1)` / `var(--ob-color-border-3)` / `var(--ob-color-text-1)` | 亮色变体（token 推导，视觉稿未提供具体值） |
| `--ob-tooltip-arrow-size`                             | `12px`（底边）                                                                 | Figma 箭头                                 |
| `--ob-tooltip-z-index`                                | `1000`                                                                         | 与 feat-select 同层级                      |

暗色主题覆盖：`--ob-tooltip-dark-bg: var(--ob-color-text-1)`、`--ob-tooltip-dark-text: var(--ob-color-bg-1)`（EP 同款反转）。light effect 在暗色主题下由 bg-1 / border-3 / text-1 自动翻转，无需额外覆盖。

## 测试策略

| 层级     | 文件                                      | 覆盖                                                                                                                                                                                                                                                                            |
| -------- | ----------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| unit     | `tests/unit/tooltip.test.ts`              | 默认不渲染浮层；hover 显隐；focus/click/contextmenu；showAfter/hideAfter/autoClose（fake timers）；enterable；disabled；手动模式 + update:visible；事件序列；rawContent；teleported=false；appendTo；popperClass/popperStyle；showArrow；persistent=false 销毁；slot 无元素警告 |
| contract | `tests/contract/tooltip.contract.test.ts` | 与 ElTooltip 对照：默认 placement/offset/effect/trigger/showAfter/hideAfter/autoClose/enterable/persistent/teleported；hover 显示延迟一致；click 触发一致；disabled 一致；v-model:visible 一致；事件序列一致                                                                    |
| ssr      | `tests/ssr/*.ts`                          | 渲染仅触发元素；content 插槽；手动 visible=true 时 SSR 不报错                                                                                                                                                                                                                   |
| browser  | `tests/browser/tooltip.spec.ts`           | 12 placement 下浮层相对触发元素方位断言 + 箭头朝向；视口边缘翻转不溢出；dark/light 截图或样式断言                                                                                                                                                                               |
| a11y     | `tests/browser/accessibility.spec.ts`     | 打开态 axe 扫描                                                                                                                                                                                                                                                                 |

## 风险 & 缓解

| 风险                                                          | 缓解                                                               |
| ------------------------------------------------------------- | ------------------------------------------------------------------ |
| `cloneVNode` 注入 ref 到组件 VNode 时拿到的是组件实例而非元素 | 优先取 `$el`；单元测试覆盖「触发元素为 ObButton」场景              |
| 滚动容器内触发元素随滚动移动，浮层未跟随                      | `scroll` 监听使用 capture 并在隐藏时清理；浏览器测试覆盖           |
| `transition` 与 `persistent=false` 组合导致离场动画被打断     | 离场动画结束后再销毁（`transitionend` + 定时兜底）                 |
| 暗色主题下 dark 气泡对比度不足                                | 暗色主题覆盖 token 反转；补充样式测试断言暗色主题下 token 覆盖存在 |
| 水印/其他 fixed 浮层 z-index 冲突                             | 组件 token 可被覆盖；后续抽全局浮层 token 时统一                   |
| 中文 content 与 `rawContent` XSS                              | 默认转义；README 标注 `rawContent` 风险                            |

## 跨仓影响

无。仅 `openlibing-ui` 单仓新增组件，不涉及其他仓接口或契约。
