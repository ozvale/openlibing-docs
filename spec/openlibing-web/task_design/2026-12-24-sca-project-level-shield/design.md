# 技术方案：SCA 社区管理新增项目级屏蔽模块（前端重构）

> 设计稿规格来源：Figma #2647:1139 画布 10 帧逐帧读取（语义级结构 + 像素级色值/尺寸）。
> 现状调研基线：openlibing-web 分支 `feat-0day`（本地，只读调研，未改动）。
> **2026-12-26 刷新**：C1 项目级生效已由后端落地（异步受理）；C4 email/review 读写链路已落地（项目级用户数据源仍缺）；邮件抽屉选人交互按新设计稿 2701-23023 重构——详见 1.7 / 3.1 / 3.3 / 3.5。
> **2026-12-28 变更**：项目级「屏蔽邮件发送」按钮移除，邮件抽屉仅保留仓库级形态（详见 1.7 / 3.3 / 3.5 C4）。
> **2026-12-29 刷新**：同步 PR !1056 交付状态与增量交互（未保存表单关闭二次确认、遮罩点击关闭、表头 tooltip 精简、未选仓库「全部生效」下拉高亮、MergedWorkspace 导出查询高亮），修正 3.4 userId 传参口径——详见 1.2 / 1.6 / 1.7 / 3.4 / 六。

## 方案总览

`managerConfiguration/index.vue` 由「单页 + 3 弹窗」重构为「告警条 + 双 tab + 抽屉/Modal」结构：

- 新增**项目级屏蔽**子模块（新组件，script setup + TS）
- 现有能力收拢进**仓库级屏蔽** tab（`tableList.vue` 等现有组件迁移复用）
- SCANOSS / 屏蔽邮件发送由 Dialog 改为右侧 Drawer（`el-drawer`），内嵌展开式新增表单替代二级弹窗
- 批量删除移入勾选后的批量操作浮层（新组件）

页面级约束：路由 `/apps/sca/managerConfiguration`、auth `shield_config`、项目上下文 `useAppStore().projectInfo`（projectId/projectName）不变。

> 图标实现口径（2026-12-24 二次复核）：工具栏 4 按钮 icon（`settings-2` 2682:3249 / `mail-x` 2676:3245 / `zap` 2739:931 / `plus` 2613:6299）均取设计稿原始 SVG 内联（symbol 雪碧图 + currentColor），**描边风格**，不使用 element-plus 实心图标替代。注意 `.btn-icon` 尺寸规则必须挂在 `.app-wrapper` 全局层（不能嵌套在 `.tool-btn` 下）：「添加规则」primary 按钮无 `tool-btn` 类，漏挂会导致 SVG 按默认 300×150 渲染撑爆按钮（2026-12-24 三轮修正实际踩坑）。

## 一、设计稿规格（语义级 + 像素级）

### 1.1 页面骨架

| 区块         | 规格                                                                                                                                                                                                                |
| ------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 页面背景     | 内容区 `#F1F3F6`；白色卡片 `#FFFFFF` radius 4px 承载全部内容                                                                                                                                                        |
| 卡片内边距   | 左右 24px、上 24px（内容帧 x268/y184 相对画布 1920×1080）                                                                                                                                                           |
| 告警条       | bg `#FFF7EC`、radius 2px、高 40、padding `9px 16px`、icon `exclamation-circle-fill` 16px、左 icon 与文案 gap 8                                                                                                      |
| 告警文案     | 「屏蔽规范：自研项目请屏蔽自身开源仓及镜像仓；分支演进项目（如 JDK）需同时屏蔽上游仓，且引入片段/源文件头时不可修改原始 License/Copyright 信息。」14px Regular `#1D2129`                                            |
| 查看完整说明 | 14px `#006BE6` + `ArrowDownBold` 图标 16px，位于告警条右侧；收起态文案「查看完整说明」，展开态文案「**收起规范**」；收起态箭头朝下、**展开态箭头旋转朝上**（2026-12-24 用户反馈修正，早期"两态同形不旋转"口径作废） |

> 展开态规格（2026-12-24 复核帧 `2682:17745`，替代早期「独立展开面板」画法）：
>
> - 展开**不新建面板**：仍在同一 Alert 容器内（bg `#FFF7EC`、radius 2px、容器 padding `9px 16px 16px`），左列（摘要行 + 展开文本）纵向排布、列内块间距 24px，右侧「收起规范」与摘要行顶部对齐
> - 摘要行与展开文本之间为**橙色虚线分隔线**：1px `#FFB85C`、dashes `2,2`，水平贯穿**整个内容区**（x=16 至右 padding 边缘，含「收起规范」按钮下方；实现用 repeating-linear-gradient 保证 2,2 间距）
> - 「收起规范/查看完整说明」箭头为设计稿 `ArrowDownBold` 组件（1390:40267）原始 SVG——**粗描边 chevron**（stroke 2.5、圆角端点、currentColor），非 element-plus 实心箭头；展开态 `rotate(180deg)` 朝上（同上，用户反馈修正）
> - 展开文本：14px Regular `#1D2129`、line-height 22px，**编号 1/2/3 三条**（措辞较旧版更新）：
>   1. 自研项目：如果你的项目属于自研项目，请屏蔽该项目自身的开源仓及其镜像仓。
>   2. 上游分支演进项目：如果你的项目属于从上游项目分支出来继续演进的项目（如毕昇JDK是从 openJDK 分支而来），请屏蔽该项目的自身和上游项目及它们的镜像仓。
>   3. 合规警示：一旦上游项目被屏蔽，将不会再显示来自该上游项目的片段引用风险，请确保当从该上游项目引入片段和源文件头时都不会修改原始源文件头部的 License/Copyright 信息；如果上游项目的某些源文件头缺乏 License/Copyright 信息，引入时需按上游项目的信息进行补充。
> - 收起态文案「查看完整说明」不变（帧内复核确认）
>   | tab | 文案「项目级屏蔽（全部仓库生效）」「仓库级屏蔽（单仓独立生效）」；16px Medium；active `#006BE6` + 2px `#006BE6` 下划线（贯通 tab 宽度）；inactive `#575D6C` + `#E4E7ED` 底线；tab 水平 padding 20px，内容区上下 padding `12px 0 10px` |

### 1.2 工具栏（tab 内容区顶部）

| 元素                     | 规格                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 仓库下拉（仅仓库级 tab） | 宽 320×32，border `#DCDFE6` radius 4，默认值「全部代码仓」，文字 14px `#191919`，右侧 `ArrowDownBold` 16px `#575D6C`                                                                                                                                                                                                                                                                                                                                               |
| 搜索框                   | 宽 277×32，padding `5px 12px`，border `#E4E7ED` radius 4，placeholder「搜索供应商/组件名称」14px `#A8ABB2`，左侧 search icon 14×14                                                                                                                                                                                                                                                                                                                                 |
| 按钮组                   | 行排 gap 8px，高 32：①「SCANOSS规则」（`settings-2` icon 16px + 文字 14px Medium `#575D6C`，白底 border `#DCDFE6` radius 4，padding `4px 16px`）②「屏蔽邮件发送」（`mail-x` icon，同款样式）③「全部生效」（`zap` icon，bg `#FAFAFA` border `#006BE6`，icon/文字 `#006BE6`；2026-12-24 复核帧 2647:1139 确认 icon 由早期 `lightning_light` 调整为 `zap`，`lightning_light` 仅保留于批量浮层「批量生效」）④「添加规则」（`plus` icon + 白字，bg `#006BE6` radius 4） |
| 布局                     | 左侧（下拉+搜索）与右侧按钮组 space-between                                                                                                                                                                                                                                                                                                                                                                                                                        |

> 工具栏增量（2026-12-28 !1056）：仓库级 tab 未选具体仓库时点击「全部生效」不发起请求，改为提示「请先选择要生效的代码仓」+ 仓库下拉红色边框高亮（`--el-color-danger`）并自动聚焦，3 秒自动消除；切换/选择仓库时清除高亮。

### 1.3 主表格（两 tab 列配置）

公共规格：

- 表头：高 48、bg `#EFF3F8`、文字 14px Medium `#575D6C`、cell padding `12px 16px 13px`、lineHeight 22px；**每格右侧 1×48px 竖向贯通线** 1px `#E4E7ED`（仅表头有竖线）、表头底部 1px 分隔
- 行：高 40、cell padding `12px 16px 13px`、行底边 1px `#E4E7ED`、正文 14px Regular `#191919`（lineHeight 18px）；**行单元格无竖向分隔线**（贯通线只在表头，el-table 不加 `border`）
- 首列为复选框列（checkbox 16×16、白底、描边 1px `#DCDFE6`、radius 2px，列宽 48）。实现口径：EP 2.13 的对钩用 left/top 50% + `translate(-45%,-60%)` 百分比位移定位（按 14px 盒子调校），与 majun 主题旧版像素定位、16px 盒子混用会错位成色块——对钩改为内联 SVG（白描边 2px round）确定性绘制，选中/半选底色与描边对齐主蓝 `#006BE6`（2026-12-24 用户反馈修正）
- 列宽为设计稿标注，实现用 min-width + 横向滚动兜底
- 表格高度：随可视区域自适应（flex 布局 height 100%），数据多时表格内部滚动，分页固定在表格下方始终可见（2026-12-24 用户要求）

项目级 tab 列：

| 列           | 宽  | 说明                                                                                                               |
| ------------ | --- | ------------------------------------------------------------------------------------------------------------------ |
| 生效范围     | 218 | tag：`globe_light` 图标 + 「全部仓库」12px `#006BE6`，bg `#F1F7FE`、border `#BED8F9`、radius 16px、padding `0 8px` |
| 平台         | 218 | 直显（gitcode / gitee）                                                                                            |
| 供应商       | 218 | 直显                                                                                                               |
| 组件名称     | 191 | 直显                                                                                                               |
| 屏蔽问题个数 | 115 | 数字                                                                                                               |
| 创建者       | 216 | 直显                                                                                                               |
| 创建时间     | 219 | `yyyy-MM-dd HH:mm:ss`                                                                                              |
| 操作         | 164 | 「立即生效」闪电（zap）图标 16×16（hover tooltip「立即生效」）+ 删除图标 16×16，gap 8                              |

仓库级 tab 列（替代「生效范围」列）：

| 列                                                                 | 宽   | 说明         |
| ------------------------------------------------------------------ | ---- | ------------ |
| 代码仓名称                                                         | 217  | 直显         |
| 平台 / 供应商 / 组件名称 / 屏蔽问题个数 / 创建者 / 创建时间 / 操作 | 同上 | 与项目级一致 |

> 已确认（2026-12-24）：操作列「立即生效」采用**闪电图标展示**，悬浮 tooltip 提示按钮内容（设计稿两种画法并存，按用户确认取图标方案）。
>
> C1 结论（2026-12-24 确认，2026-12-26 后端落地刷新）：项目级生效已支持——`effective(PROJECT)` 走异步后台生效任务，前端保留「立即生效」入口并透传受理文案（「项目级屏蔽规则已提交后台生效，历史扫描结果稍后自动更新，请稍后刷新查看」），原「预期返回 40052」口径作废。

### 1.4 批量操作浮层（勾选行后出现，两 tab 共用）

- 浮层样式：白底、border 1px `#7AC6FF`、radius 8px、box-shadow `0 0 14px rgba(0,0,0,0.06)`、padding `12px 24px`、行排 gap 24px、横向居中；**锚定在列表最后一行的上方**（表格底部向上偏移一行行高，2026-12-24 用户确认）
- 「N 已选」：数字 18px Medium `#006BE6` 与「已选」12px Medium `#86909C` 上下堆叠（gap 2px）
- 竖分隔线 1×28px `#DCDFE6`
- 「批量生效」：闪电 icon 16px + 文字 14px Medium `#191919`。实现口径：设计稿原引 `lightning_light`（2682:3262），其 SVG 下载接口不可用，与操作列一致采用同族描边闪电 `zap`（2739:931 原始 SVG，symbol 复用）；两者均为描边风格闪电，待设计稿图标可下载时校准（2026-12-24）
- 「批量删除」：delete icon 16px + 文字 14px Medium `#F5485F`
- 「关闭」：close icon 12×12（浮层右上）
- 批量删除触发公共二次确认（DeleteMessage / ConfirmDialog，footer 居中 gap 8px——项目弹窗规范）

### 1.5 添加规则 Modal（600px 弹窗）

> 2026-12-24 二次复核更新：设计稿规格来源改为节点 `2682:13957`（项目级）/ `2682:16696`（仓库级），帧名均为「弹窗/单列弹窗」（Figma 文件当日更新版），替代早期 `2647:1139` 画布读数；两节点逐项提取并已通过算术校验（宽 600 = 552 内容 + 2×24 padding；alert 38 = 9+20+9；input 32 = 绝对坐标核对；footer 72 = 20+32+20）。**用户已确认（2026-12-24）：表单为单列全宽（上下堆叠），早期截图的双列版本作废不采用。**
> 外层结构语义：弹窗外层帧 gap=10 分隔三段（header/表单区/footer），即 header 分隔线→表单内容 = 10+8=18px、末个表单项→footer 按钮 = 16+10+20=46px——实现为 `.el-dialog__body/.el-dialog__footer` 各加 `margin-top: 10px`。

公共规格：白底、border 1px `#C7C7C7`、radius 10px、宽 600；头部 padding `20px 24px`、border-bottom `#DCDFE6`、标题 20px/28 Medium `#191919`、close 图标色 `#575D6C`；表单区 padding `8px 24px 16px`；**表单单列全宽**（表单项 w=100% 纵向堆叠，不使用全局 `form-common` 双列 50% 布局）、表单项纵向间距 16px（末项 margin-bottom 0）；label 14px/22 `#191919` + 必填红星 `#F5485F`（EP 默认 `--el-color-danger #F56C6C` 需本地覆盖）、label→input 间距 8px；input 高 32、border `#DCDFE6` radius 4、placeholder `#A8ABB2`；footer padding `20px 24px`、**居中排布 gap 16**：「确定添加」（primary `#006BE6`）+「取消」（白底 border `#E4E7ED` 文字 `#575D6C`，80×32）

| 变体                             | 内容                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| -------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 添加项目级屏蔽规则（项目级 tab） | 标题「添加项目级屏蔽规则」；蓝色提示条：bg `#F1F7FE`、radius 2px、高 38、padding `9px 20px`、**左侧蓝色实心 info 图标 20×20 `#006BE6`（EP InfoFilled 同形，设计稿原始 SVG 已核）**、图标与文案 gap 8、文字 13px Medium `#006BE6`：「此规则将自动对 {项目名} 项目下全部仓库生效（含新增仓）」（项目名取 `app.projectInfo.projectName`，设计稿示例文案 openEuler）；表单：供应商*（placeholder「请输入供应商名称」）、组件名称*（placeholder「请输入组件名称」），均单列全宽 |
| 添加仓库级屏蔽规则（仓库级 tab） | 标题「添加仓库级屏蔽规则」；无提示条；表单：所属代码仓*（下拉，placeholder「请选择所属代码仓」，数据源=项目下仓库列表）、供应商*、组件名称*，均单列全宽                                                                                                                                                                                                                                                                                                                    |

> 差异决策记录（2026-12-24，二轮修正后口径）：① label 结构 =「红星 `#F5485F` + 文字 `#191919`」同行 inline（14px/22 gap 6），**问号图标与「精确匹配/模糊匹配」tooltip 已按设计稿移除**（首轮曾保留，用户反馈「修改的不对」后按设计稿对齐；行为变化已声明）；首轮红星独占一行的根因是 `#label` 模板内块级 div 把 EP `::before` 星号挤到上一行，修复为纯文本 label；② 设计稿文本输入框内右下的 `arrow-down` 矢量为组件模板残留层（绝对坐标 3848 与 SPACE_BETWEEN 推算右缘 4201 不符、非视觉呈现），实现为普通文本输入框；select 内 `arrow-down` 位于右缘 4200，是真实下拉箭头（el-select 自带）；③ 早期实现漏项——`form-common` 强制双列、提示条无图标/左距 16、label 被 `#999999` 覆盖、项间距 18、红星/close/footer padding 用 EP 默认、外层 gap=10 缺失——均已按本轮提取值修正；④ 仓库级「屏蔽问题个数」hitNumber 预览 tag 设计稿未画，按 2026-12-24 契约结论保留（仓库级功能项）。

> 与现实现的差异：现有 addRule.vue 含「此规则能屏蔽问题个数」预览（`getHitNumber`）el-tag。已确认（契约结论，2026-12-24）：**项目级 Modal 不含预览**（后端按单扫描口径需 scanId，项目级规则无 scanId，设计稿亦未画）；**仓库级 Modal 保留预览**。

### 1.6 SCANOSS 屏蔽规则抽屉（右侧 Drawer）

- 抽屉规格：右侧滑出，内容宽约 **978px**（含 body padding 20px；由 8 列表格 937px + 2×20 padding 推得），遮罩 `rgba(0,0,0,0.5)`
- 头部：项目级 = 标题「SCANOSS屏蔽规则」18px Medium `#333333` + tag「全部仓库生效」（12px `#006BE6`、bg `#F1F7FE`、border `#BED8F9`、radius 16px，带 globe 图标）；仓库级 = 标题 + **仓库下拉 374×32**（默认选中排序第一的代码仓）；头部 padding `20px 20px 0`（仓库级下拉变体 padding `14px 20px 0`、高 46）；右上 close
- body：padding 20、纵向 gap 16：
  - 工具行：「共 N 条规则」14px `#575D6C` +「添加规则」primary 按钮（plus icon）
  - **展开式新增表单**（点「添加规则」展开；bg `#F7F9FC`、radius 4px、padding 24、两列布局、item 宽 435、列 gap 20、行 gap 24、底部按钮右对齐）：
    - 屏蔽扫描目录：placeholder「/test，多个目录以 , 分割」
    - 屏蔽开源软件路径：placeholder「例如 pkg:github/fli-iam/shanoir-ng」
    - 屏蔽开源软件文件名：placeholder「例如 src/lib/component.js」
    - 备注：placeholder「选填，说明屏蔽原因」（非必填）
    - label 行高 20 gap 6（无必填红星）；input 高 32
    - footer：「取消」（白底 border `#DCDFE6`、80×32、文字 `#575D6C`）+「保存规则」（primary `#006BE6`）；表单展开态工具行按钮变为「收起表单」（`arrow-up` icon，bg `#FAFAFA`、border `#006BE6`、文字 `#006BE6`）
  - 规则表格：复选框 48 / 屏蔽扫描目录 125 / 屏蔽开源软件路径 150 / 屏蔽开源软件文件名 85 / 备注 128 / 创建者 145 / 创建时间 146 / 操作 110（删除图标）；行高 80（内容长文本换行）
- 已确认（2026-12-24）：表头第三列统一为「屏蔽开源软件文件名」（对应现有字段 `path`；设计稿原文「文件夹」不采用）。
- 关闭交互（2026-12-28 !1056 增量）：抽屉开启 `close-on-click-modal`（点击遮罩可关闭）；内联表单存在已填写内容（屏蔽扫描目录/路径/文件名/备注任一非空）时关闭抽屉——点遮罩或关闭按钮均触发——走公共 ConfirmDialog 二次确认（「有未提交的屏蔽规则，关闭后填写内容将丢失。」），确认后重置表单再关闭；loading 防误关保留
- 表头 tooltip（2026-12-28 !1056 增量）：仅「屏蔽开源软件文件名」列保留表头 tooltip（文案与列名不同）；屏蔽扫描目录/屏蔽开源软件路径/备注等 tooltip 文案与列名相同的列不再挂 tooltip

### 1.7 屏蔽邮件发送抽屉（右侧 Drawer，宽 600）

> 2026-12-26 交互刷新：选人交互按新设计稿 **2701-23023** 由「下拉直加」重构为「标签多选 + 面板」；名单表格新增**选中横幅批量删除**（2793:2057）。

- 头部：标题「屏蔽邮件发送」18px Medium `#191919` + **仓库下拉 231×32**（默认排序第一的代码仓）；右上 close（2026-12-28 变更：项目级「全部仓库生效」tag 形态移除，仅保留仓库级形态）
- 抽屉开启 `close-on-click-modal`（点击遮罩可关闭，2026-12-28 !1056 增量）
- body：padding 20、纵向 gap 16：
  - 蓝色提示条：bg `#F1F7FE`、radius 2px、高 38、padding `9px 0 9px 20px`、提示 icon 20×20：「添加至下方名单的用户，将不再接收当前范围的合规屏蔽邮件通知。」13px Medium `#006BE6`
  - 选人行：**标签多选下拉**（433×32，设计稿 2701:23023）：
    - 面板顶部搜索框（placeholder「输入关键字搜索用户」、28px 高），命中片段 `#006BE6` 高亮
    - 选项行 = 复选框 16×16 + 姓名；勾选写入**面板暂存** `checkedIds`（不直接成为已选）；底部「全选」左置（含半选态）+「确定/清空」右置（28px 高按钮）
    - 「确定」把暂存提交为触发器**已选标签**：首标签展示姓名、× 可移除；多于 1 个折叠为 `+N`，hover 气泡回显全称并可移除（2701:23012）；面板关闭未确定时回滚暂存
    - 空态「无匹配的用户 / 请尝试更换搜索关键字」（设计稿原文「无匹配的权限组」为组件拷贝痕迹，按语境修正）
    - 「添加用户」primary 按钮保留（不采用设计稿模板文字「添加规则」）：无已选标签时禁用 + tooltip「请先选择要屏蔽邮件的用户」
  - 选中横幅（2793:2057）：名单表格勾选后出现「已选择 n 项 + 批量删除」（浅红按钮 `#FFF5F5` 底 / `#F5485F` 文字），删除走公共 ConfirmDialog 二次确认
  - 名单表格：复选框 48 / 姓名 125 / 添加时间 246 / 操作 140（删除图标）；无分页；空值显示 `--`
- 数据源：`selectGetCommitter`（framework，按 repoId）仓库级可用（2026-12-28 变更：项目级入口移除后，C4 项目级用户数据源事项不再需要）

### 1.8 分页（两 tab 主表格）

- 左：「共 N 条」13px `#575D6C` + 条/页 select 128×32（border `#DBDBDB` radius 2，文字 13px `#575D6C`，ArrowDownBold 14×14）
- 右：页码按钮 32×32（active bg `#278DF2` 白字 14px Medium；默认 13px `#575D6C`）、前后箭头 32×32、「前往 [n] 页」input 56×32
- 沿用 `ScaPagination` 封装按设计稿样式定制

## 二、信息架构与组件划分

```text
managerConfiguration/
├── index.vue                    # 重构入口：告警条 + tab 容器 + 搜索/按钮组 + 批量浮层挂载
├── components/
│   ├── ShieldStandardAlert.vue  # [新] 告警条 + 查看完整说明展开
│   ├── ProjectShieldTable.vue   # [新] 项目级规则表格（生效范围 tag/立即生效/删除/勾选）
│   ├── AddShieldRuleModal.vue   # [新] 添加规则 Modal（项目级/仓库级两变体，props 区分）
│   ├── BatchActionBar.vue       # [新] 批量操作浮层
│   ├── ScanOssShieldDrawer.vue  # [重构] ScanOssDialog.vue + ScanOssAddRuleDialog.vue 合并：抽屉 + 内嵌展开式表单
│   ├── EmailShieldDrawer.vue    # [重构] ScanEmailDialog.vue + ScanEmailAddRuleDialog.vue 合并：抽屉 + 下拉选人
│   ├── tableList.vue            # [迁移] 仓库级表格保留（列头/样式按设计稿调整）
│   └── DeleteMessage.vue        # [复用] 删除二次确认
└── common.less
```

- 项目级组件统一 `<script setup lang="ts">`（与 ScanOss 系列现写法一致）；`tableList.vue` 保留 Options API 现状，仅做必要迁移调整，不强制改写
- tab 实现参考公开漏洞模块（PublicVulnerability）tab bar 样式（下划线贯通、内部 padding 实现 tab 间距）

## 三、后端接口契约（ms_scan 分支已实现）

> 契约基线：openlibing-sca fork 仓 `qq_39751731/openlibing-sca` 分支 `ms_scan`（2026-12-24 读取源码确认）。数据模型：`tbl_shield_role` / `tbl_scanoss_shield` 各新增 `rule_scope`（VARCHAR(16)，缺省 REPO，取值 REPO/PROJECT）与 `project_id` 两列（liquibase `20261224/project-level-shield-rules.xml`），并建 `(project_id, rule_scope, repository)` 索引；存量行回填 REPO 语义。扫描链路 `OpenScanDMServiceImpl` 将 REPO/PROJECT 规则按 REPO → PROJECT → id 排序、首次命中归因，**扫描时动态应用项目级规则——新仓（含新增仓）自动生效，无需逐仓落规则副本**。请求参数 `ruleScope` 缺省视为 REPO，非法值报 40052（不静默降级）。

### 3.1 组件/供应商屏蔽 `shield/role/*`

| 接口       | 定义                                                         | 关键参数                                                                                                                                                                                                                                                                                                                                                                                                      |
| ---------- | ------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 新增       | POST `/shield/role/add?userName&userId`，body `ShieldRoleVO` | `communityName, repository, vendor, shieldRole, platform, projectId, ruleScope`；`ruleScope=PROJECT` 时 repository 必须为空（后端置 null），REPO 级 repository 必填并校验仓库归属；vendor/shieldRole 必填（trim）；组件规则校验：≤256 字符、通配符（`*`/`?`）总数 ≤10、不允许相邻通配符；查重键 = projectId+ruleScope+repository+vendor+shieldRole（platform 仅参与查重过滤，可选字段）                       |
| 删除       | POST `/shield/role/delete?userId`，body `ShieldRoleVO`       | `ids[]`（批量）+ `projectId` + `ruleScope` + `communityName/repository`；逐条归属校验，任一未命中整批回滚                                                                                                                                                                                                                                                                                                     |
| 列表       | GET `/shield/role/list?userId`，query `ShieldRoleQueryPo`    | `communityName`（必填）、`repository`、`vendor`、`scanId`、`platform`、`projectId`、`ruleScope`；`ruleScope=PROJECT` 时仅按 projectId 查 repository 为 NULL 的直接规则，**不计算命中数（hitsNumber 恒为 0）**；REPO 级命中数 = 每平台每分支最新一次扫描的命中合计；返回行 `TblShieldRole { id, communityName, repository, vendor, shieldRole, creator, created, hitsNumber, platform, ruleScope, projectId }` |
| 生效       | POST `/shield/role/effective?userId`，body `ShieldRolePo`    | REPO 级 `repository` 必填、同步生效；**`ruleScope=PROJECT` 校验 projectId 归属后走异步后台生效任务**（受理返回 message「项目级屏蔽规则已提交后台生效，历史扫描结果稍后自动更新，请稍后刷新查看」）——2026-12-26 后端已落地，原 40052 拒绝口径作废（C1）                                                                                                                                                        |
| 命中数预览 | GET `/shield/role/get/shield/hit/number`                     | `scanId`（必填）+ `vendor/component/userId/projectId`；单扫描口径 → **项目级添加表单无 scanId，无法预览命中数**（与设计稿 Modal 无该字段一致）                                                                                                                                                                                                                                                                |

### 3.2 SCANOSS 屏蔽 `scanoss/shield/*`（全部 POST + `?userId`）

| 接口                                    | body                                                                                                                                                                   | 关键点                                                                                                                          |
| --------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| `/addScanossShield`（另带 `?userName`） | `ScanossShiledVo`：`communityName`（必填）、`repository`（PROJECT 级必须为空）、`purl`、`path`、`remark`、`scanDirectory`、`filterDirectory`、`projectId`、`ruleScope` | `ruleScope` 缺省 REPO；创建人由后端从 userName 写入 `createdName`；前端「屏蔽扫描目录」对应 `filterDirectory`（逗号分隔多目录） |
| `/queryScanossShield`                   | `ScanossShieldReq`：`communityName/repository/purl/path/projectId/ruleScope`（ids 可空）                                                                               | PROJECT 级按 projectId 查 repository 为空规则                                                                                   |
| `/batchDeleteScanossShield`             | `ScanossShieldReq`：`ids[]` + `projectId/ruleScope`                                                                                                                    | 原生批量删除                                                                                                                    |

### 3.3 屏蔽邮件发送 `email/review/*`（POST + `?userId`，2026-12-26 契约刷新：项目级读写已落地）

> 后端 ms_scan 已为 `tbl_email_review` 增加 `rule_scope`（REPO/PROJECT，缺省 REPO）与 `project_id` 列（liquibase 迁移）；2026-12-28 变更后前端邮件抽屉仅走 REPO 级传参，PROJECT 级链路不再使用（见 3.5 C4）。

| 接口      | body                                                                                                               | 关键点                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| --------- | ------------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `/add`    | **批量数组 `List<EmailReviewAddPo>`**：`[{reviewerId, reviewerName, communityId, ruleScope, projectId?, repoId?}]` | `EmailReviewAddPo` 增 `ruleScope`（REPO 缺省 / PROJECT）+ `projectId`；**`repoId` 为 Integer：REPO 级必传、PROJECT 级必须不带**（传 repoId 报 40052「项目级免通知不能指定仓库」；传空串 Jackson 反序列化失败——前端不得用空串占位）；查重 PROJECT 行按 projectId+reviewerId、REPO 行按 repoId+reviewerId，**重复行静默跳过**（返回实际插入行）；PROJECT 行落库 communityId=projectId、repoId=null，REPO 行 projectId 由 repo_info 回填归属项目 |
| `/query`  | `EmailReviewQueryPo`：`reviewerId/communityId/repoId/ruleScope/projectId`                                          | `ruleScope` 缺省不过滤；项目级传 `ruleScope=PROJECT + projectId`、不传 repoId；权限按 communityId 校验                                                                                                                                                                                                                                                                                                                                        |
| `/delete` | `ids[]`                                                                                                            | 原生批量，按记录 communityId 反查权限后删除                                                                                                                                                                                                                                                                                                                                                                                                   |

### 3.4 前端对接要点

1. 两套规则接口统一传 `ruleScope`：项目级 tab 固定 `PROJECT`（不传 repository），仓库级 tab 缺省/`REPO`
2. 所有请求带 `projectId`；add 需带 `userName`（后端写 creator）。`userId` 由登录态注入，前端不显式传参（2026-12-28 已清理 managerConfiguration 5 文件 15 处 2026-11-26 联调临时传参，保留 `userName` 与业务 `item.userId`）；本地联调由 vite 代理 `withDebugUserId` 统一补传（含 GET query 与 POST URL query，请求自带时不覆盖）
3. 批量删除后端原生支持（`ids[]`，两套规则与邮件名单均适用）；批量生效后端无批量接口，由前端循环逐条调用 `effective`（项目级单条为异步受理，受理文案透出，见 3.1/C1）
4. 权限：后端仅做 `verifyCommunityPermission(userId, projectId)` 项目归属校验，**无新增按钮权限码**——前端沿用现有权限码集合
5. 业务错误统一 40052（adviceMsg 为中文提示），前端错误提示与后端 adviceMsg 口径对齐
6. API 落点：URL 常量在 `src/api/url.ts`、shield 系列函数在 `src/api/scaApi/systemConfiguration.js`；ScanOSS/Email 沿用 `apiClientInstant` + `url.ts` 常量模式

### 3.5 契约与设计稿冲突清单（已确认结论，2026-12-24；2026-12-26 契约刷新）

| #   | 冲突                                                                                           | 结论（2026-12-26 刷新）                                                                                                                                                   |
| --- | ---------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| C1  | 项目级 tab 操作列设计稿画「立即生效」（图标/文字两版），后端 effective 原拒绝 PROJECT（40052） | **已解决（2026-12-26 后端落地）**：`effective(PROJECT)` 走异步后台生效任务，前端保留「立即生效」入口并透传受理文案                                                        |
| C2  | 项目级「屏蔽问题个数」设计稿有数值，后端 PROJECT 级不计算命中数                                | 项目级列表该列显示 `--`                                                                                                                                                   |
| C3  | 项目级「平台」列设计稿有值（gitcode），但添加表单无平台字段且 add 的 platform 可空             | 列表平台列空值显示 `--`（或按后端实际返回直显）                                                                                                                           |
| C4  | 项目级邮件抽屉设计稿有「全部仓库生效」形态，后端 email/review 原无项目级维度                   | **已关闭（2026-12-28）**：项目级「屏蔽邮件发送」按钮按用户决策移除，前端邮件抽屉仅保留仓库级、不再使用 `ruleScope=PROJECT` 传参；原「项目级用户数据源待后端」待办随之取消 |

> **结论（2026-12-24 用户确认；2026-12-26 刷新；2026-12-28 变更）**：C1 已落地（项目级异步生效）；C4 已关闭（项目级邮件入口移除，仅仓库级保留，用户数据源待办取消）。C2、C3 无需后端改动，按推荐结论实施（项目级「屏蔽问题个数」「平台」列空值显示 `--`）。前端项目级生效按 `ruleScope=PROJECT + projectId` 真传参（非预埋）；邮件抽屉仅仓库级（REPO + repoId 传参）。分支策略：前端在 openlibing-web 当前分支（feat-0day）本地开发，仅本地修改不提交，提 PR 时由用户切换到正确分支。

## 四、设计决策

### 1. 双 tab 单页承载，项目级/仓库级状态隔离

两 tab 各自维护列表、分页、勾选与筛选状态（组件级隔离），切换不互相污染；仓库级 tab 完整保留现有数据流（社区树 `getCommunityTreeData` → 仓库下拉 → `shieldList` 本地过滤/排序/分页），回归风险最小。

### 2. 现有「批量删除」顶部按钮移入批量浮层，并扩展批量生效

设计稿工具栏仅 4 个按钮（SCANOSS规则/屏蔽邮件发送/全部生效/添加规则），勾选后的浮层承载批量生效+批量删除。「批量生效」为新增能力（后端无批量接口，由前端循环逐条调用 `effective`；项目级单条为异步受理，见 3.1/C1）；「全部生效」按钮保留（语义：当前范围内全部规则生效）。

### 3. SCANOSS/邮件弹窗升级为抽屉，合并二级弹窗

设计稿将两类配置收纳进右侧抽屉（宽 978/600），新增表单以「展开式面板」内嵌（添加规则 ↔ 收起表单 切换），替代现有 1080px Dialog + 二级新增 Dialog 的三层结构；名单添加从 committer 多选二级弹窗改为抽屉内标签多选面板（2026-12-26 按 Figma 2701-23023 刷新，见 1.7）。重构时保留 `destroy-on-close`、loading 防误关（`:before-close`）等现有防护；2026-12-28 !1056 增量：抽屉支持点遮罩关闭，且 SCANOSS 内联表单有未保存内容时关抽屉走公共 ConfirmDialog 二次确认（见 1.6）。

### 4. 告警条承载屏蔽规范，完整说明展开收起

现 descript-box 两条说明+警示（近屏 1/4 高度）压缩为一行告警条；「查看完整说明」展开完整文案。规范文案作为常量收敛，避免项目级/仓库级重复展示。

### 5. 样式按设计稿像素规格实现，遵守项目既有 UI 约定

表头 `#EFF3F8` 48px、行高 40、贯通竖分隔线、tag/alert/浮层等均按本文档第一节规格实现；弹窗 footer 居中 gap 8/16、删除确认走公共组件，符合项目记忆中的弹窗规范；状态色沿用 `#006BE6` 主蓝/`#F5485F` 危险红体系。

## 五、确认记录与待确认项

### 已确认（2026-12-24 用户确认）

| 原编号                                    | 结论                                                                                                                                   |
| ----------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| 1                                         | SCANOSS 抽屉表头第三列统一为「屏蔽开源软件文件名」（不采用设计稿「文件夹」文案，与现有字段 `path` 语义一致）                           |
| 2                                         | 操作列「立即生效」采用闪电图标展示，悬浮 tooltip 提示按钮内容                                                                          |
| 6                                         | 现有表头筛选（platform/vendor/shieldRole 下拉）与创建时间排序保留；顶部搜索框为增量能力                                                |
| 7（文案部分）                             | 邮件抽屉按钮文案为「添加用户」                                                                                                         |
| 3（契约结论 2026-12-24）                  | 命中数预览：项目级 Modal 不含预览（后端单扫描口径需 scanId，项目级规则无 scanId，设计稿亦未画）；仓库级 Modal 保留现 getHitNumber 预览 |
| 5（契约结论 2026-12-24）                  | 权限码：后端无新增按钮权限码（仅 `verifyCommunityPermission` 项目归属校验），前端沿用现有权限码集合                                    |
| 6（契约结论 2026-12-24；2026-12-26 刷新） | 批量生效：后端无批量接口，由前端循环逐条调用 `effective`；项目级生效已落地（异步受理，见 C1）                                          |
| 1（契约事实 2026-12-24）                  | 平台列：`platform` 为 add 可选字段、列表直显规则 platform；项目级添加无平台字段 → UI 呈现见冲突清单 C3                                 |
| 2（契约事实 2026-12-24）                  | 命中数：后端 PROJECT 级不计算命中数（hitsNumber 恒为 0）→ UI 呈现见冲突清单 C2                                                         |

### 待确认

无——C1~C4 已全部确认（见第三节 3.5 结论）：C1 项目级生效已落地（异步受理）；C4 已关闭（2026-12-28 项目级邮件入口移除，仅仓库级保留）；C2/C3 按推荐结论（空值显示 `--`）实施。原「项目级邮件名单用户数据源」待办随入口移除一并取消。

## 六、影响范围

- **仓**：openlibing-web 单仓（`apps/web-openlibing/src/views/sca/managerConfiguration/` + `src/api/`）；交付：feat-community-manage 分支提交 14b399b6e / 93c1acd7d，经 fork（www_321）PR !1056（base master）2026-12-28 合入（开发期 feat-0day 本地修改约束随交付解除）
- **同 PR 捎带**（非本 spec 模块）：`src/views/MergedWorkspace/index.vue` 工具栏「导出查询」激活态 `isActiveTool`（弹窗打开或深链 queryExportRecord 高亮、disabled 不高亮）+ `__tests__/index.spec.ts` tab 切换用例
- **模块**：仅社区管理页面及屏蔽相关 API 定义；不触碰 `src/sca/src/` 旧子系统
- **接口**：按 ms_scan 分支已实现契约对接（ruleScope 维度，见第三节）；后端 fork 分支合入主仓节奏独立跟进
- **权限**：沿用页面级 `shield_config` + 按钮级权限码（`scanoss_shield_list`/`add_scanoss_shiled_rule`/`delete_scanoss_shield_rule` 等），后端无新增权限码（已确认）
- **风险**：中等——设计稿与后端契约存在 4 处冲突（C1~C4）需产品/设计拍板；仓库级回归面较大（现有全部交互需重验）；新旧写法混存需在重构中收敛
