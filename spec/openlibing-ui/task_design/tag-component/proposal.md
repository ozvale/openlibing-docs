# Tag 组件

## 需求背景

openlibing-ui 已有 Button / ConfigProvider / Tooltip 等组件，尚无标签类组件。业务侧（漏洞级别、SLO 达成状态、流水线状态、筛选条件等）需要状态标签与可关闭标签，需要提供一个与 Element Plus `el-tag` 属性、参数严格对标，视觉遵循 openLiBing 设计规范（Figma node 48-773）的 Tag 组件。

## 功能描述

### 做什么

- 新增 `ObTag` 组件（`@openlibing/ui/tag`），属性 / 事件 / 插槽严格对标 Element Plus 2.13 `el-tag`：
  - 属性：`type`（primary / success / info / warning / danger，默认 `primary`）、`closable`（默认 `false`）、`disableTransitions`（默认 `false`）、`hit`（默认 `false`）、`color`、`size`（large / default / small）、`effect`（dark / light / plain，默认 `light`）、`round`（默认 `false`）
  - 事件：`click`、`close`
  - 插槽：`default`
  - 对外暴露：无（与 EP 一致）
- 样式按视觉稿实现：
  - `effect="light"`（默认）对应「标签/类型=普通」：浅色底 + 同色文字，14px/500，padding 0 8px，圆角 4px，高 22px
  - `effect="dark"` 对应「标签/类型=实心」：实色底 + 白字
  - `effect="plain"`：浅底（`*-1`）+ 浅描边（`*-3`）+ 同色文字，即视觉稿「表单」样式去掉关闭按钮（视觉稿未单独提供 plain，按 EP 语义用设计 token 推导）
  - `closable` 对应「tag/用途=表单」：高 22px、14px/500 文字（与普通标签一致，自测反馈调整）、底色 `primary-1`、边框 `primary-3`、14px 圆形关闭按钮（自测反馈由 12px 放大）（默认 `primary-2` 底 + `primary-6` 叉 / 悬浮 `primary-3` 底 / 按下 `primary-7` 底 + 白叉），内容与按钮间距 6px（自测反馈由 2px 放宽，与 Element Plus 一致）
  - `size` large / small：视觉稿未提供，按 token 推导（large 28px / 16px，small 18px / 12px）；compact 密度与 small 同值（与 ObButton 既有模式一致）
  - `round` 胶囊圆角、`hit` 同色描边、`color` 自定义底色
- 支持 dark 主题（色值全部映射到设计 token，随主题自动翻转）
- 提供 playground 演示页、README 组件文档、changeset

### 不做什么

- 不扩展 EP 之外的属性：视觉稿「tag/状态=禁用态」没有对应 EP 属性，不实现 `disabled`
- 不实现视觉稿「tag/用途=筛选」（虚线边框 + 双色文字）与「普通文字标签」，二者均非 el-tag 概念，业务侧可用 `class` 自定义样式实现
- 实心色中的「深红（致命）」「黄色（一般）」没有对应 `type`，不额外扩展；需要时可用 `color` 属性自定义底色
- 不实现 EP 未在文档中出现的成员

## 验收标准

- [ ] `pnpm build` 成功，`dist/components/tag/index.js` 与 `dist/styles/tag.css` 产物存在，`pnpm verify:package` 通过
- [ ] `pnpm lint` / `pnpm check:type` / `pnpm check:api` 通过
- [ ] `pnpm test`（unit + contract + ssr）全部通过
- [ ] 默认渲染 `<span class="ob-tag ob-tag--primary ob-tag--light ob-tag--default">`，无关闭按钮；`type` / `effect` / `size` / `round` / `hit` 修饰类与 el-tag 一一对应
- [ ] `closable` 渲染 `button.ob-tag__close`（`aria-label` 取 locale `tag.close`），点击触发 `close` 事件且不触发标签 `click`
- [ ] 点击标签触发 `click` 事件
- [ ] `color` 写入内联 `background-color`
- [ ] 默认由 `ob-zoom-in-center` 过渡包裹（appear），`disable-transitions` 时不带过渡
- [ ] 样式与视觉稿一致：light / dark 五种 type 色值、closable 三态、圆角 4px、padding 0 8px、高 22px
- [ ] 契约测试对照 ElTag：默认值、修饰类、事件、关闭按钮行为一致
- [ ] SSR 渲染正确、无水合警告
- [ ] 浏览器测试覆盖 closable 交互；axe 无 tag 相关违规
- [ ] playground 新增「Tag 标签」页；README 新增 Tag 文档；changeset 已添加

## 影响范围

- 仓：`openlibing-ui`（单仓）
- 新增：`src/components/tag/`、`src/styles/components/tag.less`、`tests/unit/tag.test.ts`、`tests/contract/tag.contract.test.ts`、`tests/browser/tag.spec.ts`、`playground/pages/TagPage.vue`、`playground/demos/tag/*.vue`、`.changeset/add-tag-component.md`
- 修改：`src/index.ts`、`src/install.ts`、`src/locale/*`（新增 `tag.close` 文案）、`src/styles/index.less`、`src/styles/tokens/component.less`、`src/styles/tokens/map.less`（紧凑密度重映射）、`src/styles/components/button.less`（暗色主题实心 Button 文字色改用新增语义 token `--ob-color-text-on-solid`，消费者可见的暗色视觉变化）、`package.json`（exports）、`rollup.config.mjs` / `build/build.mjs` / `build/verify-package.mjs`、`etc/openlibing-ui.api.md`（api-extractor 重新生成）、`playground/App.vue`、`README.md`、`tests/unit/styles.test.ts` / `install.test.ts` / `tests/ssr/*` / `tests/browser/accessibility.spec.ts`
