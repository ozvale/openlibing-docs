# vuln-repair-dashboard — 实现任务

## 进度: 11/11 complete（Task 9~11 随 PR #962 在途合入）

### UI 搭建（feat_vuln_repair 分支）

- [x] Task 1: 页签容器与 SLO 看板 UI（142b17220，11-20）——修补页签容器（筛选行/二级页签/子面板）挂载概览页；SLO 看板按设计稿还原：分段切换器、双 y 轴分组柱状图、折叠明细、两级表头明细表；sloDashboard/ 独立组件；mock 数据
- [x] Task 2: 预警看板 UI 与图表打磨（c24c65258 / c104da640，11-23~24）——预警看板分段式/累计式双模式、并排分组柱状图、radio+色块图例、两级表头明细表；SLO 图表 tooltip item→axis 触发、自定义 radio 图例行；i18n warning 命名空间重命名为 warningDashboard
- [x] Task 3: 图例与标题打磨（1599d1d5d，11-23）——折线图例色拆分（实际能力 #FFA034 / 达成率 #5D5FEF）、「按项目分布」改「整体分布」、图例未勾选统一置灰、分段切换器暂只保留整体分布
- [x] Task 4: 表格与交互打磨（c2d507c74，11-24）——SLO 明细表补充例外决策/未达成原因列组（mock）、项目列 fixed、预警表列宽按视觉稿对齐、图例交互拆分（radio 切数字标注 / 色块切系列显隐）

### 联调与精修（feat_vuln_repair → cve_vuln 分支，PR #961 已合入）

- [x] Task 5: API 联调（ea60a9717，11-27）——SLO 看板接 getSloFixEditionData（树/维度双模式）；预警接 getSloWarningBucketData（单月口径）与 getStatisticsTable 动态表头；明细抽屉补责任 SIG/责任人/是否达成 SLO 三列（详细口径见 2026-11-27 spec 的 8 个联调任务）
- [x] Task 6: 联调精修（4f68ffc2c，11-28）——预警 projectList 行消费 + projectId 下钻；等级枚举透传两看板 API；全局 loading 解除 + 陈旧请求取消；项目切换后概览刷新延迟到页签激活；SLO 图表去固定 90% 目标线；移除无用行复选框；抽屉等级筛选随外层预选
- [x] Task 7: 预警导出与下钻标签（79bb03fc3，11-28）——exportWarningBucket 导出（模式化文件名 + in-flight 置灰）；预警表格列各自映射 detailTagType 下钻；概览加载序号守卫；'--' 指标格不下钻；抽屉补 None 严重程度档位
- [x] Task 8: 入口与页签控制（5a49d550b，11-27）——预警表格按 bucket 数据两级表头；修补/预警子页签懒加载；抽屉等级档位更名对齐概览页标签色 + 导出防重；运营看板入口隐藏修补页签；页签下划线收敛

### 导出与体验修复（fix_vuln_repair 分支，PR #962 在途）

- [x] Task 9: SLO 看板导出与抽屉宽度对齐（116693426，11-30）——明细表导出接 /view/exportStatistics 同步 xlsx（参数与表格查询同口径、未选项目回退整树 ID、导出中置灰）；抽屉宽度对齐概览页（70% / 720~1100px）；exportDetails 适配预警下钻旧版契约
- [x] Task 10: 导出守卫与文案（05895c2fc，11-30）——表格加载中导出置灰（exportTable 同步 return）；空数据提示改「暂无可导出的项目数据」
- [x] Task 11: 图表口径收口——明细抽屉等级分组展开为具体等级透传（含 None 档预选回填）

## 交付记录

| 分支             | commit                                                                            | 日期          | PR                                                     |
| ---------------- | --------------------------------------------------------------------------------- | ------------- | ------------------------------------------------------ |
| feat_vuln_repair | 142b17220 / c24c65258 / 1599d1d5d / c2d507c74 / c104da640 / ea60a9717 / 5a49d550b | 11-20 ~ 11-27 | 经 cve_vuln 分支合入 master（PR #961 已合入）          |
| fix_vuln_repair  | 4f68ffc2c / 79bb03fc3                                                             | 11-28         | 同上（PR #961 已合入）                                 |
| fix_vuln_repair  | 116693426 / 05895c2fc                                                             | 11-30         | PR #962（在途，head=fix_vuln_repair，关联 issue #104） |

## 备注

- Task 5 的完整联调口径（接口对应表、验收标准）沉淀在 `2026-11-27-vuln-repair-slo-warning-api-integration` spec，本 tasks 只索引不重复。
- 概览侧同 PR #962 交付的 0dcbf9b41（SLO 达成率 100% 口径）归档在 `2026-11-18-vuln-overview-redesign` spec。
