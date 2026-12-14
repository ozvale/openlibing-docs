# warning-dashboard-charts-and-hover — 技术设计

## 方案概述

预警图表从 ECharts 重构为纯 HTML/CSS 表格式条形图，分段式/累计式两种模式模板并存（`mode` 切换），数据映射与悬浮提示在 `warningDashboard/index.vue` 单文件内实现；随重构删除 `chart.ts`。

## 架构决策

| 决策               | 说明                                                                                                                                                                                                                                                                  |
| ------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 双模式模板并存     | 5 桶常量 `BUCKET_META`/`BUCKET_COLOR` 共享；分段式单行堆叠（`segSegments`，0 值段不渲染）；累计式 `cumRows` 链式结转（行 `total` = 前序 `added` 累加，`carry`/`added` 双段条）                                                                                        |
| 网格线公式         | `left: calc(var(--zero-x) + (100% - var(--zero-x) - var(--axis-right)) * var(--tick-ratio))`；分段式 `--zero-x: 158px`（无窗口列）、累计式 `--zero-x: 304px`（含窗口列）、`--axis-right: 24px`；0 处实线、其余虚线；网格层垫底（条形最上层）                          |
| 时间参数口径       | 删除 `singleMonthRange`（原把时间锁为结束月单月的旧联调口径），`loadBucketData`/`exportWarning`/下钻抽屉三处统一直传 `props.query.startTime/endTime`，与 sloDashboard 一致                                                                                            |
| 分段式 hover       | `mouseenter` 绑段（`.seg-segment`）、`mouseleave` 绑 `.seg-bar`（规避段间 3px gap 闪烁）；`hoveredSeg` 存桶 key；提示卡 5 桶行全量渲染（含 0 值），当前桶行高亮 `#F1F7FE`                                                                                             |
| 累计式 hover       | `mouseenter`/`mousemove`/`mouseleave` 绑整行 `.cum-row`（37px 行高热区大）；`hoveredCumKey` 存桶 key，提示数据经 computed 从 `cumRows` 实时 find——数据刷新（`loadBucketData` 后行重建）自动跟随；当前窗口强调通过累计数值行蓝色 `#006BE6`（含占比）实现（设计稿 ts1） |
| tooltip 定位       | 跟随鼠标：`clientX/Y` − 容器 `getBoundingClientRect()`，右下偏移 12/16px，右缘溢出翻转左侧，`pointer-events: none` 防闪烁（两种模式同构）                                                                                                                             |
| 累计式提示色块语义 | 设计稿「前期已累计」`#BED8F9`、「本区间新增」`#006BE6` 判断为占位色；实现按语义取色——结转 `#DCDFE6`（与卡片头「前期已累计（结转）」图例一致）、新增用当前桶色（与卡片头「新增：≤15天」等图例一致）                                                                    |

## 涉及文件

| 文件                                              | 操作 | 说明                                                                                                     |
| ------------------------------------------------- | ---- | -------------------------------------------------------------------------------------------------------- |
| `views/cve/vulnRepair/warningDashboard/index.vue` | 修改 | 双模式图表模板/脚本/样式 + hover 提示 + 时间参数直传                                                     |
| `views/cve/vulnRepair/warningDashboard/chart.ts`  | 删除 | 逻辑并入 index.vue，全仓无残留引用                                                                       |
| `i18n/{zh,en}/cve.js`                             | 修改 | `warningDashboard` 命名空间新增 hover 词条（`tipPct`（`（{p}）`插值）、`tipCarry`、`tipNewInWindow` 等） |

## 关键样式规格

- 5 桶色：`#F5485F` / `#FFA034` / `#FADB14` / `#4E99EF` / `#BED8F9`；结转 `#DCDFE6`
- 提示卡：宽 249（分段式）/ 270（累计式）、白底 1px `#E4E7ED` 圆角 8、阴影 `0 0 14px rgba(0,0,0,.06)`、padding 12px 14px 8px
- 分段式高亮行：`margin: 0 -11px; padding: 2px 11px; background: #F1F7FE` 圆角 2
- 桶名 11.5px `#575D6C`；数值 12px/600 `#191919`；占比 `#86909C`

## 风险 & 缓解

- **跨月区间口径**：预警接口旧口径为单月快照；直传完整时间区间后返回口径（是否跨月快照累加）需与后端确认——已向用户提示
- **设计稿 hover 色块偏差**：见架构决策（两处占位色按语义修正，已向用户说明）

## 跨仓影响

无新接口；仅请求参数口径变化（`startTime`/`endTime` 直传完整区间），后端预警接口需支持时间范围查询。
