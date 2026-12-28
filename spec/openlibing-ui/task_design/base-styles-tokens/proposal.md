# openlibing-ui 基础样式 Token 对齐设计规范（base-styles-tokens）

## 1. 需求背景

openlibing-ui 当前 `src/styles/tokens` 中的颜色与字号 token 为脚手架占位值，未与 openLiBing 设计规范对齐。设计侧已产出《openLiBing设计组件与规范》中的颜色规范（Figma node `800-37`）与字体规范（Figma node `838-1410`），需要将基础样式文件调整为与视觉稿一致，供后续组件与 openlibing-web 使用。

## 2. 功能描述

### 做什么

- 按视觉稿补充颜色 token：灰阶（13 级）、品牌主色阶（7 级 + 分页器选中色）、状态色阶（success / warning / danger 各 7 级）、扩展色阶（orange / purple 各 7 级）、语义色（文本 5 / 背景 5 / 填充 4 / 描边 4）、遮罩与叠加层。
- 既有通用别名（`--ob-color-primary` / `--ob-color-text` / `--ob-color-muted` / `--ob-color-bg` / `--ob-color-border` / `--ob-color-success` / `--ob-color-warning` / `--ob-color-danger` / `--ob-color-info`）改为引用视觉稿值，保证 ObButton、playground 等既有消费方无需改代码。
- 按视觉稿补充字体 token：`--ob-font-family`（PingFang SC 栈）、字重（400 / 500）、13 档字阶（字号 + 行高）；控件字号 token（`--ob-font-size` / `-large` / `-small`）对齐字阶。

### 不做什么

- 不新增全局 reset（不加 `html` / `body` 规则，字号继续使用 px，不引入 rem）。
- 不改动 ObButton 等组件样式（状态色对比度问题见 design.md 风险项）。
- 不为视觉稿未覆盖的暗色主题派生新值（`data-ob-theme='dark'` 保持现有别名映射，新增 token 暂无暗色值）。
- 不新增字阶工具类（`.ob-text-*`），如需要另立需求。

### 验收标准

- [ ] `dist/styles/tokens.css` 包含视觉稿全部色值（灰阶 13、品牌 7、状态 3×7、扩展 2×7、语义 text/bg/fill/border、mask/overlay）
- [ ] `--ob-color-primary` 为 `#006BE6`、`--ob-color-text` 为 `#191919`、`--ob-color-border` 为 `#DCDFE6`
- [ ] 字体 token 包含 `PingFang SC` 字体栈、400/500 字重与 13 档字阶（36/44 … 10/auto）
- [ ] 既有别名与 ObButton 样式无需改动即可编译；`lint` / `check:type` / `test:unit` 通过
- [ ] 不引入 `--el-*`、rem、全局 reset（既有单测继续通过）

## 3. 影响范围

- 仓：`openlibing-ui`（仅 `src/styles/tokens/*`、`tests/unit/styles.test.ts`、`.changeset/*`）
- 消费方：既有 `--ob-color-*` 别名的值会变化（如 primary `#2563eb` → `#006BE6`），视觉上会换色
