# warning-dashboard-charts-and-hover — 实现任务

## 进度: 6/6 complete

- [x] Task 1: 分段式/累计式表格式图表重构（#2181-25677 / #2181-26172）+ 收起明细样式 + 网格虚线垫底
- [x] Task 2: 时间参数联动修复——删除 `singleMonthRange`，分桶查询/导出/下钻抽屉三处直传 `startTime`/`endTime`
- [x] Task 3: 分段式 hover 提示卡（#2178-16820）——段级触发、5 桶行含占比、当前桶整行高亮
- [x] Task 4: 累计式 hover 提示卡（#2201-15801）——整行触发、累计数值蓝色强调、结转/新增语义色块
- [x] Task 5: 验证——prettier/eslint/vue-tsc 通过 + 用户页面验收 + `chart.ts` 删除无残留引用
- [x] Task 6: PR #1009 检视修复（8840aca60）——`exportWarning` 补 `.catch` 兜底、导出文件名 i18n 化（原硬编码中文）、`buildAxisScale` 除数 6→7（与 SLO 看板同款算法同步）

## 交付记录

| 分支                              | commit    | 日期       | PR                                                                                                  |
| --------------------------------- | --------- | ---------- | --------------------------------------------------------------------------------------------------- |
| feat-slo-distribution-table-chart | 01314c72d | 2026-12-14 | [openlibing/openlibing-web#1009](https://gitcode.com/openlibing/openlibing-web/merge_requests/1009) |
| feat-slo-distribution-table-chart | 8840aca60 | 2026-12-14 | [openlibing/openlibing-web#1009](https://gitcode.com/openlibing/openlibing-web/merge_requests/1009) |
