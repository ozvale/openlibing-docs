# base-styles-tokens — 实现任务

## 进度: 6/6 complete

- [x] Task 1: seed.less 新增灰阶 / 品牌 / 状态 / 扩展色阶与语义色种子变量
- [x] Task 2: seed.less 新增字体族、字重与 13 档字阶种子变量，控件字号别名对齐字阶
- [x] Task 3: map.less 拆分并输出颜色 / 字体 / 尺寸 token，别名改为 var() 指向语义层
- [x] Task 4: 更新 tests/unit/styles.test.ts（色板、字阶、控件字号断言）
- [x] Task 5: 新增 changeset
- [x] Task 6: 运行 lint / check:type / test:unit / build 验证（eslint、stylelint 通过；prettier 因本机 `core.autocrlf=true` 与 `endOfLine: lf` 冲突对全仓 84 个文件报 warn，加 `--end-of-line auto` 后全仓通过，属环境问题，未改动 `.prettierrc.json`）

## follow-up（挂账跟踪）

- [ ] 状态色对比度 waiver：亮色实底状态色（success/6、warning/6、danger/6 + 白字）不达 WCAG AA，待设计侧确认或调色；需另开 Issue 登记（含对比度验算 2.0 : 1 / 1.9 : 1 / 3.5 : 1 与负责人），在此之前 `test:accessibility` 仅按节点豁免这些色值、不得整页关闭 `color-contrast`（2026-12-28 检视意见补记）
