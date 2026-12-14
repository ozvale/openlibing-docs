# vuln-overview-contract-adaptation — 实现任务

> 补记：实现已随业务 PR #999 合入主仓 master（2026-12-11）。

## 进度: 4/4 complete

- [x] Task 1: 明细数据层新增 CVSS 得分 / Issue 关闭时间两列（概览页 + 修补/预警看板明细抽屉共用）
- [x] Task 2: 状态分布 rowTree 树形渲染（概览页隐藏整体汇总行；运营看板完整层级默认收起）
- [x] Task 3: 项目行下钻仅传当前 projectId；修补看板导出去 metricId
- [x] Task 4: 概览概要仅未达成 SLO 指标；运营看板隐藏发版分支/仓库标签/责任团队筛选

## 交付记录

| 分支              | commit                        | 日期       | PR                                                                                                          |
| ----------------- | ----------------------------- | ---------- | ----------------------------------------------------------------------------------------------------------- |
| fix-vuln-overview | f67676d（head，含 4 commits） | 2026-12-11 | [openlibing/openlibing-web#999](https://gitcode.com/openlibing/openlibing-web/merge_requests/999)（merged） |
