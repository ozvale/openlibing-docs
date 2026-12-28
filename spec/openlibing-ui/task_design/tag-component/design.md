# Tag 组件 — 技术设计

## 方案概述

新增 `ObTag`：单文件组件，根节点为 `<span class="ob-tag">`，由 `<Transition name="ob-zoom-in-center" appear>` 包裹（`disableTransitions` 为 true 时不包裹），与 EP `ElTag` 结构一致。修饰类 `ob-tag--{type}` / `ob-tag--{effect}` / `ob-tag--{size}` / `ob-tag--round` / `ob-tag--hit`，关闭按钮为 `button[type=button].ob-tag__close` 内联 SVG。样式通过 `.ob-tag-tokens()` 组件 token + BEM 落地，色值全部映射到已有设计 token，暗色主题随 token 自动翻转；实心效果在暗色下为浅底，文字使用新增语义 token `--ob-color-text-on-solid`（浅色映射为反色白字，暗色映射为容器背景色）保证对比度。

## 架构决策

| 决策            | 选择                                                                                                                                          | 原因                                                                                                                                                        |
| --------------- | --------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| API             | 严格对标 EP 2.13 tag：8 个属性、`click` / `close` 事件、`default` 插槽、无 expose                                                             | 用户要求属性、参数严格对标；便于业务侧从 el-tag 平迁                                                                                                        |
| size 解析       | `props.size ?? (density === 'compact' ? 'compact' : 'default')`，始终输出尺寸修饰类                                                           | 与 ObButton 既有模式一致（compact 与 small 同值）                                                                                                           |
| Transition 兼容 | 复刻 EP `onVnodeMounted` 中清空内部 Transition `bum` 钩子的处理                                                                               | 父级同步卸载、标签处于离场过渡时避免 leave 钩子访问已移除节点报错（EP 同款处理）                                                                            |
| 关闭按钮        | `button[type=button].ob-tag__close` + `aria-label` 取 locale `tag.close`，`@click.stop`                                                       | 与 EP 一致：关闭不触发标签 `click`；键盘可达                                                                                                                |
| closable 视觉   | 触发「tag/用途=表单」视觉：`primary-1` 底、`primary-3` 边框、14px 圆形关闭按钮，文字与关闭按钮间距 6px；字号 / 字重沿用普通标签（14px / 500） | 视觉稿中可关闭标签为 12px / 400、关闭按钮 12px、间距 2px；用户自测要求示例中的默认标签与关闭图标统一显示 14px 并放宽间距，故不再单独缩小（2026-12-23 决策） |
| 边框占位        | 始终 `border: 1px solid transparent` + `box-sizing: border-box` + 固定高度 + flex 居中                                                        | `hit` / `closable` 切换描边时高度不抖动                                                                                                                     |
| color 属性      | 内联 `background-color`；有描边时边框同色                                                                                                     | 与 EP 一致                                                                                                                                                  |
| 动效            | `ob-zoom-in-center`：opacity 0 + scaleX(0)；`prefers-reduced-motion` 下去除过渡                                                               | 与 EP `el-zoom-in-center` 同款，遵循仓库动效约束                                                                                                            |
| locale          | 新增 `tag.close`（zh-CN「关闭此标签」/ en「Close」），`ObLocalePath` 增加 `'tag.close'`                                                       | aria-label 与 EP `t('el.tag.close')` 文案对齐                                                                                                               |

## 涉及文件

| 文件                                                                 | 操作 | 说明                                                                                                                                                                |
| -------------------------------------------------------------------- | ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `src/components/tag/index.ts`                                        | 新增 | 导出 `ObTag` 与类型（与 Button 入口同款写法）                                                                                                                       |
| `src/components/tag/src/tag.vue`                                     | 新增 | 组件实现（props / emits / 修饰类 / 关闭按钮 / 过渡）                                                                                                                |
| `src/components/tag/src/types.ts`                                    | 新增 | `ObTagType` / `ObTagEffect` / `ObTagSize` / `ObTagProps` 等类型                                                                                                     |
| `src/styles/components/tag.less`                                     | 新增 | BEM 样式：基础、type × effect 配色、closable 三态、size、round / hit、过渡、a11y 媒体查询                                                                           |
| `src/styles/tokens/component.less`                                   | 修改 | 新增 `.ob-tag-tokens()`                                                                                                                                             |
| `src/styles/tokens/map.less`                                         | 修改 | `.ob-compact-token-map()` 中把未显式设置 size 的标签收紧到 small 档（CSS 级密度 `data-ob-density` 与 JS 密度 `ob-tag--compact` 同值）                               |
| `src/styles/index.less`                                              | 修改 | 引入 `components/tag.less`                                                                                                                                          |
| `src/styles/components/button.less`                                  | 修改 | 暗色主题实心 Button 文字色改用新增语义 token `--ob-color-text-on-solid`（消费者可见的暗色视觉变化，见下方 token 说明）                                              |
| `src/index.ts` / `src/install.ts`                                    | 修改 | 导出与全局注册 `ObTag`                                                                                                                                              |
| `src/locale/zh-cn.ts` / `en.ts` / `types.ts`                         | 修改 | 新增 `tag.close`                                                                                                                                                    |
| `package.json`                                                       | 修改 | `exports["./tag"]`                                                                                                                                                  |
| `rollup.config.mjs` / `build/build.mjs` / `build/verify-package.mjs` | 修改 | 入口 / 样式产物拷贝 / 校验清单补 tag                                                                                                                                |
| `etc/openlibing-ui.api.md`                                           | 修改 | `pnpm check:api` 重新生成                                                                                                                                           |
| `tests/unit/tag.test.ts`                                             | 新增 | 渲染、修饰类、事件、关闭按钮、color、过渡、size / density                                                                                                           |
| `tests/contract/tag.contract.test.ts`                                | 新增 | 对照 ElTag：默认值、修饰类、事件、关闭按钮行为                                                                                                                      |
| `tests/unit/styles.test.ts` / `install.test.ts` / `tests/ssr/*.ts`   | 修改 | 补 tag 样式编译、注册、SSR 用例                                                                                                                                     |
| `tests/browser/tag.spec.ts`                                          | 新增 | closable 交互、close 事件、布局断言                                                                                                                                 |
| `tests/browser/accessibility.spec.ts`                                | 修改 | 补 tag 页 axe 扫描（仅对视觉稿规定的状态色节点按节点豁免 `color-contrast`，其余节点对比度检查保留；豁免范围与亮色对比度挂账见 base-styles-tokens design.md 风险项） |
| `tests/browser/layout.spec.ts`                                       | 修改 | 侧边栏图标数 5 → 6                                                                                                                                                  |
| `playground/pages/TagPage.vue` + `playground/demos/tag/*.vue`        | 新增 | 演示页                                                                                                                                                              |
| `playground/App.vue`                                                 | 修改 | 侧边栏「Tag 标签」入口                                                                                                                                              |
| `README.md`                                                          | 修改 | 组件文档                                                                                                                                                            |
| `.changeset/add-tag-component.md`                                    | 新增 | minor                                                                                                                                                               |

## 样式 token（浅色主题，均映射到已有设计 token）

| token                                          | 值                                           | 来源                                                                                         |
| ---------------------------------------------- | -------------------------------------------- | -------------------------------------------------------------------------------------------- |
| `--ob-tag-height` / `-large` / `-small`        | `22px` / `28px` / `18px`（compact 同 small） | Figma 22px；large / small 按 token 推导；CSS 级紧凑密度在 `.ob-compact-token-map()` 中重映射 |
| `--ob-tag-font-size` / `-large` / `-small`     | `14px` / `16px` / `12px`                     | Figma 14/表头单项、正文加粗；12/辅助说明文字                                                 |
| `--ob-tag-font-weight`                         | `500`                                        | Figma Medium；closable 不再单独使用 Regular                                                  |
| `--ob-tag-padding-inline` / `-radius` / `-gap` | `8px` / `var(--ob-radius-base)` / `6px`      | Figma；gap 原为 2px，按自测反馈放宽为 6px（与 Element Plus 一致）                            |
| `--ob-tag-close-size`                          | `14px`                                       | Figma 关闭按钮为 12px，按自测反馈放大到 14px                                                 |
| `--ob-tag-duration`                            | `var(--ob-motion-fast)`                      | 与 Button 动效时长一致                                                                       |

type 配色（`--ob-tag-{type}-bg` / `-text` / `-border`，closable 时 bg 取 `{type}-1`、border 取 `{type}-3`）：

| type    | light 背景          | 文字（light / plain） | dark 背景         | plain 边框  | closable 背景 / 边框      | 关闭按钮底 / 悬浮 / 按下 / 叉色                       |
| ------- | ------------------- | --------------------- | ----------------- | ----------- | ------------------------- | ----------------------------------------------------- |
| primary | `primary-2` #D9E9FB | `primary-6` #006BE6   | `primary-6`       | `primary-3` | `primary-1` / `primary-3` | `primary-2` / `primary-3` / `primary-7` / `primary-6` |
| success | `success-2` #E2F9EA | `success-6` #41CF79   | `success-6`       | `success-3` | `success-1` / `success-3` | `success-2` / `success-3` / `success-7` / `success-6` |
| info    | `gray-5` #E9EEF5    | `gray-11` #575D6C     | `gray-10` #86909C | `gray-4`    | `gray-2` / `gray-4`       | `gray-5` / `gray-4` / `gray-11` / `gray-11`           |
| warning | `warning-3` #FFF1D6 | `warning-7` #FFA034   | `warning-7`       | `warning-4` | `warning-1` / `warning-4` | `warning-3` / `warning-4` / `warning-7` / `warning-7` |
| danger  | `danger-2` #FFEDED  | `danger-6` #F5485F    | `danger-6`        | `danger-3`  | `danger-1` / `danger-3`   | `danger-2` / `danger-3` / `danger-7` / `danger-6`     |

dark effect 下关闭按钮：底色与实色填充上的文字同色（`--ob-tag-close-bg-on-solid`，浅色为白 20%、暗色为黑 12%，悬浮 30% / 18%），按下为文字色底 + 实色叉；plain effect 配色与「表单」相同（`*-1` 浅底 + `*-3` 浅描边），因此 plain + closable 无需额外覆盖。暗色主题：品牌 / 状态色阶翻转为浅色，`.ob-dark-token-map()` 新增 `--ob-color-text-on-solid: var(--ob-color-bg-1)` 并重映射关闭圆钮底色；实心 Button 同步改用该 token。自定义 `color` 不随主题翻转，组件内联 `--ob-tag-type-solid-text: var(--ob-color-text-inverse)` 保持白字。半透明色使用 Less `fade()` 而非 `rgb(r g b / a)`：`build.mjs` 以 `math: 'always'` 编译，斜杠写法会被当作除法计算出错误颜色。浏览器用例在暗色主题下断言各实心标签对比度 ≥ 4.5:1；亮色主题下视觉稿状态色实底白字对比度不达 AA 已在 base-styles-tokens design.md 显式挂账（用户决策保留视觉稿色值），axe 用例仅按节点豁免该范围。

## 测试策略

| 层级     | 文件                                  | 覆盖                                                                                                                                                                  |
| -------- | ------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| unit     | `tests/unit/tag.test.ts`              | 默认结构与修饰类；type / effect / size / round / hit / density；closable 结构与 aria-label；close 触发且不冒泡；click；color 内联样式；disableTransitions；卸载无报错 |
| contract | `tests/contract/tag.contract.test.ts` | 与 ElTag 对照：默认修饰类、各 prop 修饰类、close / click 事件、关闭按钮阻止冒泡、color 样式、disableTransitions                                                       |
| ssr      | `tests/ssr/*.ts`                      | 渲染输出、水合无警告                                                                                                                                                  |
| browser  | `tests/browser/tag.spec.ts`           | closable 点击触发 close、布局不溢出                                                                                                                                   |
| a11y     | `tests/browser/accessibility.spec.ts` | tag 页 axe 扫描                                                                                                                                                       |

## 风险 & 缓解

| 风险                                                                         | 缓解                                                                                                                                              |
| ---------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| 过渡期间父级同步卸载报错                                                     | 复刻 EP 的 `bum` 清空处理；单测覆盖带过渡卸载                                                                                                     |
| closable 字号 / 间距与视觉稿不一致的困惑风险（视觉稿 12px / 400 / 间距 2px） | 已按 2026-12-23 决策消除：closable 与普通标签统一为 14px / 500、间距 6px；README 说明内容为关闭按钮尺寸（14px）与关闭三态色，不再描述独立字号样式 |
| 视觉稿禁用态 / 筛选标签无法通过 props 表达                                   | README 说明用 `class` 自定义；后续需求再评估扩展                                                                                                  |

## 跨仓影响

无。仅 `openlibing-ui` 单仓新增组件，不涉及其他仓接口或契约。
