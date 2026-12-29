# Tooltip 组件

## 需求背景

openlibing-ui 目前仅有 Button 与 ConfigProvider，尚无文字提示类浮层组件。业务侧普遍存在图标按钮说明、长文本截断提示、字段帮助信息等场景，需要提供一个与 Element Plus `el-tooltip` 参数对齐、视觉遵循 openLiBing 设计规范（Figma node 462-9438）的 Tooltip 组件，作为 master 上第一个浮层组件。

## 功能描述

### 做什么

- 新增 `ObTooltip` 组件（`@openlibing/ui/tooltip`），API 对标 Element Plus 2.13 `el-tooltip` 参数集（2026-12-22 按用户要求逐项对照补齐）：
  - 内容：`content` / `rawContent` / `content` 插槽
  - 位置：`placement`（12 种）/ `offset` / `arrowOffset` / `showArrow` / `strategy`（默认 `absolute`）/ `boundariesPadding`（默认 0）/ `fallbackPlacements`（默认对侧位置）
  - 主题：`effect`（dark / light）
  - 触发：`trigger`（hover / focus / click / contextmenu）/ `triggerKeys` / `showAfter` / `hideAfter` / `autoClose` / `enterable` / `disabled`
  - 显隐：`visible`（支持 `v-model:visible`，非 null 即手动模式）/ `persistent` / `transition`
  - 浮层：`teleported` / `appendTo` / `popperClass` / `popperStyle` / `role` / `id` / `ariaLabel`
  - 虚拟触发：`virtualTriggering` / `virtualRef`
  - 插槽：`default`（触发元素）、`content`
  - 事件：`update:visible` / `before-show` / `show` / `before-hide` / `hide`，以及 `open` / `close`
  - 对外暴露：`hide()` / `onOpen()` / `onClose()` / `updatePopper()` / `isFocusInsideContent()` / `popperRef`
- 样式严格按视觉稿实现：深色气泡 `#2A2A2A`、圆角 4px、padding 6px 12px、阴影 `0 0 14px rgba(0,0,0,.06)`、文字 12px/20px 白色；箭头为圆角尖三角（底 12px、高约 5.4px），12 种 placement 均有对应箭头位置
- 支持 dark / compact 主题与密度切换（Teleport 到 body 后仍正确镜像主题属性）
- 提供 playground 演示页、README 组件文档、changeset

### 不做什么

- 不引入第三方定位库（popper.js / floating-ui），延续仓库零运行时依赖约束
- 不实现强绑定 popper.js 的参数：`popperOptions` / `gpuAcceleration`（本组件为自研定位引擎，没有可配置的 popper 修饰器；`strategy` / `virtualTriggering` / `virtualRef` 已于 2026-12-22 补齐）
- 不提供 EP 的 `contentRef`（EP 暴露的是 content 组件实例，依赖内部实现）以及未在文档中出现的 `referenceEl` / `triggerTargetEl`
- `stopPopperMouseEvent` 仅为对齐 EP 签名而声明，与 EP 2.13 一样不产生任何效果（EP 自身声明后也未使用）
- 不实现 `showArrow` 之外的箭头自定义（如箭头插槽）
- 不做暗色主题专属视觉调整（视觉稿未提供暗色变体，dark effect 在暗色主题下按 EP 同款反转策略处理，见 design.md）
- 不抽离通用 Popper/浮层基础设施（仅 Tooltip 一个浮层消费方，待第二个浮层组件出现时再抽）

## 验收标准

- [ ] `pnpm build` 成功，`dist/components/tooltip/index.js` 与 `dist/styles/components/tooltip.css` 产物存在，`pnpm verify:package` 通过
- [ ] `pnpm lint` / `pnpm check:type` / `pnpm check:api` 通过
- [ ] `pnpm test`（unit + contract + ssr）全部通过
- [ ] 组件默认渲染不产出浮层 DOM；hover 触发后 `role="tooltip"` 浮层出现在 body 下，文字与 placement 正确
- [ ] 12 种 placement 渲染位置与箭头方向正确；视口空间不足时自动翻转，且不超出视口
- [ ] `effect` dark / light 两套样式正确；light 为白底 + 边框 + 常规文字色
- [ ] `trigger` 四种触发方式、`showAfter` / `hideAfter` / `autoClose` 延迟、`enterable` 可进入、`disabled` 禁用行为与 el-tooltip 一致
- [ ] `v-model:visible` 手动模式可用，`update:visible` / `before-show` / `show` / `before-hide` / `hide` 事件按序触发
- [ ] `rawContent` 渲染 HTML 字符串，默认转义
- [ ] 契约测试对照 element-plus 2.13 行为：默认值、触发、延迟、手动模式、事件序列一致
- [ ] SSR 渲染仅输出触发元素，不报错
- [ ] 浏览器测试覆盖 12 placement 布局与 a11y（axe）无 tooltip 相关违规
- [ ] playground 新增「Tooltip 文字提示」页，覆盖基础、12 种 placement、主题、触发方式、手动控制、延迟、禁用
- [ ] README 新增 Tooltip 组件文档（Props / Slots / Events / Expose / 与 EP 的差异）
- [ ] changeset 已添加（minor，新增组件）

## 影响范围

- 仓：`openlibing-ui`（单仓）
- 新增：`src/components/tooltip/`、`src/styles/components/tooltip.less`、`tests/unit/tooltip.test.ts`、`tests/contract/tooltip.contract.test.ts`、`tests/browser/tooltip.spec.ts`、`playground/pages/TooltipPage.vue`、`.changeset/add-tooltip-component.md`
- 修改：`src/index.ts`、`src/install.ts`、`src/styles/index.less`、`src/styles/tokens/component.less`、`package.json`（exports）、`rollup.config.mjs` / `build/build.mjs` / `build/verify-package.mjs`（若按组件名硬编码）、`etc/openlibing-ui.api.md`（api-extractor 重新生成）、`playground/App.vue`、`README.md`、`tests/unit/styles.test.ts` / `install.test.ts` / `ssr` 用例
