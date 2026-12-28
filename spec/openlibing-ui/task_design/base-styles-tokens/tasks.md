# base-styles-tokens — 实现任务

## 进度: 6/6 complete

- [x] Task 1: seed.less 新增灰阶 / 品牌 / 状态 / 扩展色阶与语义色种子变量
- [x] Task 2: seed.less 新增字体族、字重与 13 档字阶种子变量，控件字号别名对齐字阶
- [x] Task 3: map.less 拆分并输出颜色 / 字体 / 尺寸 token，别名改为 var() 指向语义层
- [x] Task 4: 更新 tests/unit/styles.test.ts（色板、字阶、控件字号断言）
- [x] Task 5: 新增 changeset
- [x] Task 6: 运行 lint / check:type / test:unit / build 验证（eslint、stylelint 通过；prettier 因本机 `core.autocrlf=true` 与 `endOfLine: lf` 冲突对全仓 84 个文件报 warn，加 `--end-of-line auto` 后全仓通过，属环境问题，未改动 `.prettierrc.json`）
