# select-component — 实现计划

## 进度

- [x] Phase 0 上下文加载（目标仓 `openlibing-ui`，分支 `feat-select`，模式 Full）
- [x] Phase 1 需求范围确认与 spec 落盘
- [x] Phase 2 轻量设计与计划确认
- [ ] Phase 3 AI 编码交付
- [ ] 用户自测 / 反馈循环
- [ ] Phase 4 业务 PR
- [ ] Phase 5 归档

## 实现步骤

### 基础设施

- [x] locale 新增 `select.noData / noMatch / loading / removeTag`，`resolveLocale` 与 `t` 同步
- [x] `.ob-select-tokens()` 组件 token（含 `--ob-select-dropdown-z-index`）并挂到 `tokens/index.less`
- [x] `src/styles/components/select.less`（触发器 / 标签 / 下拉 / 选项 / 分组 / 暗色 / 紧凑 / reduced-motion / forced-colors）
- [x] `src/styles/index.less` 引入 select 样式

### 组件

- [x] `src/components/select/src/context.ts`：注入 key 与上下文接口（注册表、query、activeIndex、选择 / 悬停处理）
- [x] `ObOption`：注册 / 注销、label 渲染、禁用、选中态、`aria-selected`
- [x] `ObOptionGroup`：标题、禁用、包裹默认插槽
- [x] `ObSelect`：props / emits / slots / expose；单选 / 多选值管理（`valueKey`、`emptyValues`、`valueOnClear`、`multipleLimit`）
- [x] `ObSelect`：触发器（readonly / 可输入）、placeholder、清空按钮、suffix 图标、标签渲染与删除、`collapse-tags`
- [x] `ObSelect`：下拉面板（Teleport / 内联、定位与翻转、滚动跟随、主题镜像、外部点击 / Esc / Tab 关闭、`persistent`）
- [x] `ObSelect`：过滤（`filterable` / `filter-method` / `reserve-keyword` / `default-first-option`）与空态 / 加载态文案
- [x] `ObSelect`：键盘导航（↑ ↓ Home End Enter Esc Tab Space）与 ARIA 属性
- [x] `ObSelect`：`options` 数组 + `props` 映射渲染（含嵌套分组）
- [x] 三个 `index.ts` 入口文件；`install.ts` / `src/index.ts` 注册与导出

### 工程接入

- [x] `package.json` exports（`./select` / `./option` / `./option-group`）、`rollup.config.mjs` input、`build/build.mjs` styles、`build/verify-package.mjs` requiredFiles
- [x] 重新生成 `etc/openlibing-ui.api.md`（`check:api`）
- [x] `tests/unit/install.test.ts`、`tests/unit/styles.test.ts` 补充断言；`tests/browser/layout.spec.ts` 导航图标数量更新

### 测试

- [x] `tests/unit/select.test.ts`：展开收起、键盘、外部点击、标签删除、空态文案、collapse-tags、placement 翻转、teleported=false
- [x] `tests/contract/select.contract.test.ts`：对照 ElSelect 2.13.0
- [x] `tests/ssr/*`：Select 服务端渲染与 hydration
- [x] `tests/browser/select.spec.ts` + `accessibility.spec.ts` 新增页面；快照基线

### 视觉稿对齐与错误态（2026-12-18 增补，Standard）

- [x] `select.less`：触发器 `gap` 4px → 8px，下拉面板箭头 `inset-inline-start` 20px → 16px
- [x] `select.vue`：清除图标改为实心圆挖去叉形（14px，evenodd 复合路径）
- [x] `types.ts` / `select.vue`：新增 `invalid` / `errorMessage` props，根节点 `ob-select--invalid`，输入框 `aria-invalid` / `aria-describedby`
- [x] `select.vue` 渲染 `.ob-select__error`（反馈图标 + 文案）；`select.less` 实现错误边框（禁用 > 错误 > 聚焦 > 悬浮）与提示样式，forced-colors 下边框取 `Mark`
- [x] `tests/unit/select.test.ts`：新增错误态用例（invalid 类名与 aria、errorMessage 渲染与 aria-describedby、禁用优先、空文案不渲染）
- [x] playground `SizeDemo.vue` 增加可切换的错误态示例，`SelectPage.vue` Props 表补充 `invalid` / `errorMessage`
- [x] 验证：`pnpm test:unit`（52 通过）/ `check:type` / `build` / `check:api` 通过，`etc/openlibing-ui.api.md` 已更新；改动文件 prettier / eslint / stylelint 通过（`pnpm lint` 整体失败为仓内既有 CRLF 格式问题，涉及未改动文件）
- [x] playground 截图核对默认 / 悬浮 / 聚焦 / 禁用 / 清除 / 多选标签 / 错误态与 Figma 一致
- [ ] 交付用户自测

### 演示与交付

- [x] playground `SelectPage.vue` + demos（基础 / 多选 / 可搜索 / 分组 / 尺寸 / 插槽）+ 导航入口
- [x] README 组件列表补充
- [x] `.changeset` minor
- [ ] 全量验证：lint / check:type / test:unit / test:contract / test:ssr / build / check:api / check:package / test:browser / test:accessibility
- [ ] 提交 commit，交付用户自测

### 远程搜索与允许创建条目（已实现，待用户自测）

- [x] 设计评审：对照 ElSelect 2.13.0 源码确认 `remote` / `remote-method` / `remote-show-suffix` / `allow-create` 语义；防抖差异（EP 自带 `debounce` 300ms，本组件不内置）；创建条目视觉样式待设计确认
- [x] `types.ts` / `select.vue`：新增 4 个 props（类型 `ObSelectRemoteMethod` 从入口导出）；`remote` 时展开与输入调用 `remote-method` 并跳过本地过滤；`loading` / 空查询 / 无结果的空态判定与面板可见性（`aria-expanded`）；`remote-show-suffix` 控制箭头显隐
- [x] `select.vue`：`allow-create` + `filterable` 且输入不匹配现有选项时，以虚拟注册对象在列表顶部渲染创建条目（`ob-option--create`），接入选项注册表支持键盘导航与 `aria-activedescendant`，选中后以输入文本作为值；`default-first-option` 时始终高亮首个可选项
- [x] `select.less`：创建条目复用 `.ob-option` 样式，无需新增样式（视觉待确认）
- [x] `tests/unit/select.test.ts`（41 通过）+ `tests/contract/select.contract.test.ts`（16 通过）：remote 调用时机与本地过滤跳过、loading 文案、空查询不显示空态、箭头显隐、创建条目渲染 / 键盘选中 / 多选 / 非 filterable 不生效
- [x] playground 新增 `RemoteCreateDemo.vue`（远程搜索模拟异步 + 多选 allow-create），`SelectPage.vue` Props 表同步 4 个 props
- [x] API 报告更新、changeset（minor，由现有 `select-component.md` 覆盖）；`check:type` / `test:unit`（62）/ `test:contract`（23）/ `build` / `check:api` 通过，改动文件 prettier / eslint 通过
- [ ] 交付用户自测
