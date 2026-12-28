# vuln-repair-page-followup — 实现步骤（补记，已全部完成）

## Phase 3 实现清单

- [x] 三页面术语统一：i18n zh/en cve.js 中 CVSS评分 / Issue创建时间 / 漏洞修补（commit `51a9c9c94`）
- [x] SLO 明细抽屉新增社区评分（organizationScore）/ NVD 评分（nvdScore）列（commit `96afc2c25`）
- [x] 漏洞概览与修补 SLO 看板新增全量漏洞数 / SLO未到期漏洞数列及表头问号提示（commit `4fc7a4742`）
- [x] SLO 图表卡片图例重构与指标 tooltip（commit `82e2c5654`）
- [x] 明细抽屉标题随触发入口透传（`drawerTitle`）（commit `3199fcadb`）
- [x] 三看板明细抽屉标题统一为 `<表格名>（<列名>）明细`，状态分布下钻标题随筛选联动（commit `ea0b895e0`）
- [x] V1.18 验收缺口补齐与后端字段联调：sloTotalCount/sloNotDueCount、syncRule 直出、修补时长 repairDurationDays、移除「Issue修补开始时间」列（commit `ca88c92f6`）
- [x] SLO 达标判定消费后端 achieved 字段，缺失退回 achievedRate 比较（commit `d0a2fb7f2`）
- [x] 全量/未到期列支持下钻明细（detailTagType = 'sloTotalCount'/'sloNotDueCount'）（commit `e9678e8db`）
- [x] PR #1062 检视意见修复：下钻与明细抽屉细节（commit `888afb64c`）
- [x] myTable 带 tip 表头支持筛选图标并存并垂直居中；达成/未达成表头加宽防换行（commit `a897629d8`）

## 验证

- [x] ESLint 通过
- [x] TypeScript 类型检查通过
- [x] 用户自测确认后合并
