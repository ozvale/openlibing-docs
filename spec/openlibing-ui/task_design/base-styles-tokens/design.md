# base-styles-tokens — 技术设计

## 方案概述

沿用现有「seed（Less 变量）→ map（mixin 输出 `--ob-*`）→ component（组件别名）」三层结构，仅扩充 seed 与 map，不新增文件、不改变 `tokens/index.less` 的挂载方式。

## 架构决策

| 决策         | 结论                                                                                                                                                       | 原因                                                                                                        |
| ------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------- |
| token 命名   | 色阶 `--ob-color-<hue>-<n>`；语义层 `--ob-color-text-<n>` / `bg-<n>` / `fill-<n>` / `border-<n>`；字阶 `--ob-font-size-<role>` + `--ob-line-height-<role>` | 与视觉稿 `text/1`、`primary/6`、`24/32` 一一对应；满足 stylelint `custom-property-pattern: ^ob-[a-z0-9-]+$` |
| 别名实现     | 通用别名在 map 中用 `var()` 指向语义层（如 `--ob-color-text: var(--ob-color-text-1)`）                                                                     | 运行时可被消费方按层级覆盖；原始色值仍只存在于 seed                                                         |
| 分页器选中色 | `--ob-color-pagination-active: #278DF2`                                                                                                                    | 视觉稿归类为 component 级颜色，与 mask / overlay 同层                                                       |
| info 色      | `--ob-color-info` → gray-11 `#575D6C`                                                                                                                      | 视觉稿无 info 语义，沿用中性色作为 info 按钮                                                                |
| 字重         | 仅 `--ob-font-weight-regular: 400` / `--ob-font-weight-medium: 500`                                                                                        | 字阶只定义字号与行高，字重由组件按用途选择                                                                  |
| 暗色主题     | 不派生（用户决策）                                                                                                                                         | 视觉稿未提供暗色值；新增 token 在暗色下保持亮色值，待设计稿补充                                             |

## 涉及文件

| 文件                                | 操作 | 说明                                                                                                                                 |
| ----------------------------------- | ---- | ------------------------------------------------------------------------------------------------------------------------------------ |
| `src/styles/tokens/seed.less`       | 修改 | 新增色板 / 语义色 / 字体族 / 字阶种子变量；控件字号别名对齐字阶                                                                      |
| `src/styles/tokens/map.less`        | 修改 | 拆分 `.ob-color-token-map()` / `.ob-typography-token-map()` / `.ob-size-token-map()`，由 `.ob-token-map()` 聚合；暗色 / 紧凑映射不变 |
| `tests/unit/styles.test.ts`         | 修改 | 更新 token 断言，新增色板与字阶用例                                                                                                  |
| `.changeset/align-design-tokens.md` | 新增 | patch 变更说明                                                                                                                       |

## 风险 & 缓解

- 状态色对比度（显式 waiver，需跟踪）：视觉稿 success/6 `#41CF79`、warning/6 `#FFB85C`、danger/6 `#F5485F` 作为实底按钮填充时，白色文字对比度约为 2.0 : 1、1.9 : 1、3.5 : 1，不满足 WCAG AA（4.5 : 1）。按用户决策严格采用视觉稿且不改动按钮；验收时 `test:accessibility` 仅对视觉稿规定的状态色节点按节点豁免 `color-contrast`（其余节点对比度检查保留），豁免即本 waiver 的落地形式；需另开 Issue 跟踪设计侧确认或后续调色（见 tasks.md follow-up），不得静默放宽 axe 断言。
- 视觉基线：token 换色后 `tests/browser/**/button-gallery*.png` 基线需重新生成（`npx playwright test tests/browser/**/button-gallery* --update-snapshots`）；只提交 button-gallery 基线变更，其余快照变化按回归排查后单独处理。
- 暗色主题：新增语义 token 在暗色下为亮色值，暗色场景使用这些 token 前需设计稿补充。

## 跨仓影响

无接口/契约变化；openlibing-web 等消费方若直接引用 `--ob-color-*` 别名，会随发版换色。
