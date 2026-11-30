# vuln-overview-redesign — 实现任务

## 进度: 8/8 complete（Task 8 随 PR #962 在途合入）

- [x] Task 1: 菜单与包装页（0bc67e933）——工程能力运营新增「漏洞运营看板」菜单与路由；vulnOperationDashboard 薄包装页复用概览页，projectTreeLoader prop 差异化项目数据源，CSS 变量校正撑高偏移
- [x] Task 2: 概览页 Figma 重构（0ca3b8fd4）——筛选栏/概要卡/图表卡/指标工具栏还原设计稿；高危指标拆分致命/严重（暂共用 level-12 数据）；状态分布表格 + 卡片/pill/表格点击联动；概览入口查询限定框架选中项目，看板入口保持全项目树；禁用筛选项暗色 tooltip
- [x] Task 3: 导出中心接入与社区名隐藏（c49031d74）——导出短暂切换全局导出中心（useExportTaskSubmit）；看板入口隐藏状态分布副标题社区前缀与维度 pill（后于 11-26 撤销导出中心，恢复 exportEditions 同步文件流）
- [x] Task 4: 状态分布下钻（a1efec0da）——总数列下钻全部漏洞、状态列按 issueState 预过滤回填头部筛选（filterDropdown initChecked 经 myTable 透传）；mock 行携带真实 projectId
- [x] Task 5: /view 契约切换与抽屉 UX（d7bf47835）——概览接口切 /overview/view 新契约，getDetails 双模式；抽屉导出统一走 /view/exportDetails（导出防重）；等级文案统一致命/高危/中危/低危；入口表格展开策略与骨架屏
- [x] Task 6: severity None 标签与 filterDropdown 回填（63d9606aa）——None 归一「无」标签（#86909c）；filterDropdown 关闭未确认回填 initChecked；抽屉表格高度 calc(100vh - 200px)
- [x] Task 7: level 筛选透传（a17a6501e）——/view getDetails/exportDetails 透传 level（OR 匹配，buildLevelParam 统一构造）；exportDetails metricId 按等级口径首档推导
- [x] Task 8: SLO 达成率 100% 口径（0dcbf9b41，fix_vuln_repair 分支，PR #962 在途）——totalCount 与 unachievedCount 均为 0 时 sloDisplayRate 按 100% 展示，环形图与概要卡统一口径

## 交付记录

| commit                                                                            | 日期          | PR                                     |
| --------------------------------------------------------------------------------- | ------------- | -------------------------------------- |
| 0bc67e933 / 0ca3b8fd4 / c49031d74 / a1efec0da / d7bf47835 / 63d9606aa / a17a6501e | 11-18 ~ 11-27 | PR #929（已合入，squash 为 6c277846d） |
| 0dcbf9b41                                                                         | 11-30         | PR #962（在途）                        |
