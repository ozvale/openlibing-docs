# slo-distribution-table-chart — 实现任务

## 进度: 6/6 complete

- [x] Task 1: 模板与脚本重构——删 ECharts 实例/my-echart 引用/radio 图例/副标题，建表格式条形图模板（卡片头部：项目列标 + 标题 + 三项图例；产品行：名称 + 三色条 + 数值/百分比标注；空态 el-empty）与数据映射（含 unachievedCount/achievedRate）
- [x] Task 2: 样式与 i18n——卡片/头部/条/网格/刻度轴样式（对照设计稿规格）；zh/en `vulnRepair.slo.chartTitle` 新增；删除 `chart.ts`
- [x] Task 3: 验证——prettier/eslint/vue-tsc 通过 + 用户页面验收（刻度自适应、百分比口径、空态）
- [x] Task 4: hover 指标卡（设计稿 #2181-25185）——整行悬浮触发、跟随鼠标/右缘翻转、三行指标（含占比）+ SLO达成率语义色 + 平均修复时长；数据刷新经 computed 自动跟随
- [x] Task 5: 0 值条形隐藏数值标签（指标卡仍显示 0 值）；标题更新为「SLO到期与达成漏洞分布（个）」
- [x] Task 6: PR #1009 检视修复（8840aca60）——网格线 `--name-col` 208→218px 对齐条形实际起点、nice 除数 6→7、hover 卡底缘翻转、行 key 与 hover 状态改用 `row.id`

## 交付记录

| 分支                              | commit                                               | 日期       | PR                                                                                                  |
| --------------------------------- | ---------------------------------------------------- | ---------- | --------------------------------------------------------------------------------------------------- |
| feat-slo-distribution-table-chart | 1ae074690（图表重构）                                | 2026-12-11 | [openlibing/openlibing-web#1009](https://gitcode.com/openlibing/openlibing-web/merge_requests/1009) |
| feat-slo-distribution-table-chart | 01314c72d（hover 指标卡 + 0 值标签，含预警看板改动） | 2026-12-14 | [openlibing/openlibing-web#1009](https://gitcode.com/openlibing/openlibing-web/merge_requests/1009) |
| feat-slo-distribution-table-chart | 77afba8b4（标题文案更新）                            | 2026-12-14 | [openlibing/openlibing-web#1009](https://gitcode.com/openlibing/openlibing-web/merge_requests/1009) |
| feat-slo-distribution-table-chart | 8840aca60（PR #1009 检视修复）                       | 2026-12-14 | [openlibing/openlibing-web#1009](https://gitcode.com/openlibing/openlibing-web/merge_requests/1009) |
