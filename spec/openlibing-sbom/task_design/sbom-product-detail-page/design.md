# 【openlibing-sbom】SBOM制品详情页提为单独页面 — 技术设计

关联 Issue: https://gitcode.com/openlibing/openlibing-sbom/issues/199
变更名: `sbom-product-detail-page`
影响仓: openlibing-web（主要）、openlibing-sbom（链接常量与单测）
流程模式: Full（跨仓 + 对外链接契约变化）

## 1. 方案设计

### 1.1 总体思路

把现有单页的两个板块（制品信息 / 软件成分数据）拆成两个路由级页面：

- 概览页 `/apps/sbomManage`：只保留「制品信息」板块（筛选、列配置、列表、分页、导出声明文档入口）。
- 详情页 `/apps/sbomManage/sbomProductDetail`：承载「软件成分数据」板块，独立 URL、左上角返回；是否占用独立页签见 1.2 两种方案对比（推荐方案 A：新页签）。
- 后端对外链接（`detailLink` / `sbomRef`）统一切换到新详情页 pattern；旧 URL 仍由前端概览页承接。

### 1.2 详情页展示形态：两种方案对比（待评审确认）

两种方案的差别只在「详情是否占用独立页签」；路由地址、组件拆分、后端链接适配完全相同，切换方案只改路由 meta 的 `hideInTab` 开关。平台页签规则（`packages/stores/src/modules/tabbar.ts`）：路由不带 `hideInTab` 时，进入路由即在顶部页签栏新增页签，页签 key 默认取 `meta.title`，同一路由切换不同 `name` 时复用同一页签；路由带 `hideInTab: true` 时不新增页签，内容在当前页签内切换。

| 维度         | 方案 A：新页签（参考「代码检查详情」）                                                                                                                                                              | 方案 B：同页签切换                                                                                                                                                |
| ------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 点击「详情」 | 顶部页签栏新增「制品详情」页签，SBOM 页签保留                                                                                                                                                       | 不新增页签，SBOM 页签内容切换为详情                                                                                                                               |
| 左上角返回   | 切回 SBOM 页签并还原离开时的筛选状态 + 高亮该制品行（见 1.3「详情页返回」）；「制品详情」页签保留，可再次进入                                                                                       | 同左，切回概览内容                                                                                                                                                |
| 路由 meta    | `hideInMenu`、`noKeepAlive`、`auth: 'sbom_manage'`（不设 `hideInTab`）                                                                                                                              | 同左，另加 `hideInTab: true`                                                                                                                                      |
| 平台先例     | 代码检查详情 `/apps/codecheck/detail`、软件包详情 `/apps/sbomManage/sbomPackageDetail`、流水线详情                                                                                                  | `transitionPrDetail`（PR 详情-过渡）                                                                                                                              |
| 优点         | 1. 与平台其他详情页形态一致；2. 概览页签独立保留，返回路径稳定，列表筛选 / 分页状态不丢；3. 通过 detailLink / sbomRef / 刷新直达时，顶部有「制品详情」页签可辨识当前位置；4. 可从页签栏一键切回概览 | 1. 页签栏不增加页签；2. 始终停留在 SBOM 页签内，列表 ↔ 详情同一上下文                                                                                             |
| 缺点         | 1. 页签栏多一个常驻页签（同一页签复用，不堆积，可手动关闭）；2. 页签标题固定为「制品详情」，不支持同时打开多个制品对比；3. 返回依赖页面内「← 返回」或点击 SBOM 页签                                 | 1. 页签标题仍是概览页的，直达 / 刷新详情 URL 时当前页签与内容不一致；2. 切到其他页签再回到 SBOM 页签时显示的是概览，详情无页签可回；3. 与平台多数详情页形态不一致 |

推荐方案 A（新页签）：满足 Issue #199「详情页面单独拆一页」，与代码检查详情等平台详情页惯例一致，概览页签独立保留、返回路径稳定。方案 B 作为备选，评审时二选一。

### 1.3 链接语义矩阵

| 链接来源                                  | URL 形态                                                                                | 打开后行为                                                                            |
| ----------------------------------------- | --------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| 后端新 `detailLink` / `sbomRef`           | `/apps/sbomManage/sbomProductDetail?projectId=<id>&name=<name>`                         | 直达制品详情页                                                                        |
| 概览行内「详情」                          | `/apps/sbomManage/sbomProductDetail?projectId=<id>&name=<name>`                         | 直达制品详情页                                                                        |
| 历史 sbom-action 输出（旧 detailLink）    | `/apps/sbomManage?projectId=<id>&name=<name>`                                           | 概览页过滤 + 高亮该制品，不下钻                                                       |
| 详情页返回（有来源记录）                  | 概览离开时的完整 URL（含筛选参数，取自 sessionStorage 记录的 `route.fullPath`）         | 筛选条件与离开时完全一致（不重新请求），并高亮该制品行                                |
| 详情页返回（无来源记录，直链 / 刷新进入） | `/apps/sbomManage?projectId=<id>`                                                       | 全新进入概览（不带 name 筛选），仅尽力高亮该制品行（匹配不到则不高亮）                |
| 概览页漏洞块点击                          | `/apps/sbomManage/sbomProductDetail?projectId=<id>&name=<name>&vulSeverity=<级别\|all>` | 进入详情并按该级别筛选成分数据（替代原页内下钻联动）；`vulSeverity` 消费后从 URL 移除 |
| 旧 hash 页                                | `/#/sbomPackages?productName=<name>`                                                    | 不涉及，保持现状                                                                      |

### 1.4 数据流

```
概览页 /apps/sbomManage
  ├─ 解析 route.query（name → 过滤 + 高亮，不再自动下钻）
  ├─ 行内「详情」─ router.push ─┐（跳转前记录 route.fullPath + 制品名）
  └─ 历史旧链接 ───────────────┘（只落概览）

详情页 /apps/sbomManage/sbomProductDetail?projectId=&name=
  ├─ 壳层 guard 消费 projectId 恢复项目上下文
  ├─ projectName ← app.projectInfo.projectName（查询 productType）
  ├─ name → productName（制品名，服务端已 URLEncode）
  ├─ 制品概览信息卡：queryProductListMultiFilter(names=[name], 取 1 条) → 字段 + 待闭环漏洞块
  │    └─ 漏洞块点击 → applyVulSeverityFilter(级别 | all) ──┐
  ├─ 软件成分数据板块：筛选 / 列表 / 统计 / 扫描状态轮询 / 漏洞刷新 / 导出 ◀┘
  └─ 左上角返回
       ├─ 有来源记录 → router.push(记录的概览 fullPath) + 标记高亮制品名
       │                （概览 keep-alive 实例命中：不重新请求，筛选原样保留，仅高亮）
       └─ 无来源记录 → 写 highlight 标记 + router.push(/apps/sbomManage?projectId=)（全新进入，尽力高亮）

后端 openlibing-sbom
  addAndPublishProduct ──▶ detailLink = {domain}/apps/sbomManage/sbomProductDetail?projectId=&name=
  querySbomPublishResult ─▶ sbomRef   = 同一 pattern（软降级逻辑不变）
  sbom-action：零改动，透传 detailLink
```

### 1.5 模式判定依据

- 仓库范围：openlibing-web + openlibing-sbom，跨仓。
- 契约变化：`detailLink` / `sbomRef` 对外输出值变化，影响 sbom-action 产出链接。
- 结论：按 Full 模式产出 proposal / design / design-review / tasks / EDEVOPS 文档。

## 2. 实现逻辑设计

### 2.1 前端：概览页精简（`CompositionAnalysis/index.vue`）

1. 保留「制品信息」板块模板与逻辑（L3-L491），删除「软件成分数据」板块模板（L493-L1414）；该板块**连同工具条**（筛选、`导出 ▾` 下拉、`列配置`、分页、漏洞刷新）整体迁入详情页组件，不得裁剪。
2. 移除板块互斥折叠中与成分数据相关的状态：`compositionExpanded`、成分数据展开/收起联动、下钻后「只展示选中行」的逻辑（保留筛选所需的 `selectedProduct` 仅用于行高亮）。
3. `openProductDetail(row)` 改为路由跳转：

```
async function goProductDetail(row) {
  const res = await queryProductAttr({
    data: { ...(row.attribute || {}) },
    params: { productType: projectName.value },
  });
  const name = res?.data?.name || row.name;
  // 记录概览离开时的完整 URL 与制品名，供详情页返回时还原筛选 + 高亮
  sessionStorage.setItem(
    'sbom-product-detail:back',
    JSON.stringify({ fullPath: route.fullPath, name }),
  );
  router.push({
    name: 'sbomProductDetail',
    query: { projectId: app.projectInfo.projectId, name },
  });
}
```

漏洞块点击（`handleProductVulBlockClick`）同样改为路由跳转：`query` 追加 `vulSeverity`（级别值；总数块为 `all`），由详情页套用筛选，替代原页内下钻联动；概览页不再写入成分数据筛选，也无需失败回滚。该入口同样写入上述 `back` 记录，返回时仍还原概览筛选并高亮对应制品。

返回还原与高亮（概览页侧）：

- 概览 `onActivated`（keep-alive 重新激活）与组件初始化后，读取 `sbom-product-detail:highlight`（详情页返回前写入的制品名），命中 `productTableData` 中的行 → `selectedProduct.value = row`、`productExpanded.value = true`、`nextTick(revealSelectedProductRow())`，消费后清除 `highlight`。
- 返回 URL 已是概览离开时的完整筛选 URL；若 keep-alive 实例命中，`route.query` 监听以「返回还原」一次性标记跳过重放，**不重新请求列表**，筛选与分页原样保留。
- 若列表尚未加载（概览实例已销毁后重建），在 `queryProductList` 返回后消费该标记，同样只高亮、不追加过滤。

4. 旧链接 `name` 参数处理：
   - `parseUrlFilters` 继续把单值 `name` 解析为 `names` 过滤条件（保留现有逻辑）。
   - `consumeUrlAutoSelect()` 改为只做选中高亮：命中行后 `selectedProduct.value = row`，不再调用 `queryList` / `queryProductStatistics` / `queryScanStatus`。
   - 删除 `pendingUrlAutoSelectName` 触发的自动下钻语义（字段可保留为选中标记）。
5. 删除概览页内的成分数据查询与轮询调用；轮询能力整体迁移到详情页组件。

### 2.2 概览页导出（下拉：概览信息 .xlsx / 声明文档）

- 入口：概览「制品信息」工具条原「导出声明文档」按钮改为 `导出 ▾` 下拉，两项：
  - `导出概览信息（.xlsx）`：提交异步导出任务，范围 = **当前筛选/排序下的全部制品（忽略分页）**；提交后提示「导出任务已提交，请到『我的导出』下载」，不阻塞页面。
  - `导出声明文档`：保持现状（`noticeDisplayEnabled` 白名单控制显隐，点击打开 `ProductExportDialog`）。
- 列口径：与概览表同源——制品名称 + 全部动态属性列（`productDynamicFields`，含未在列配置中勾选的列）+ 制品发布时间 + 任务完成时间 + 漏洞统计（总数与各严重级别数）；列顺序与概览表一致。
- 前端：新增 `exportSbomProductExcel` API（`POST /sbom-api/exportProductList`，入参 `projectId`、`productType`（项目名）、筛选条件（`names` / `attr` / 漏洞级别 / 时间范围）、排序、`userId`），经 `useExportTaskSubmit` 提交；在 `MyExports/mapExportRecord.ts` 增加任务类型标签（如 `SBOM_PRODUCT: 'SBOM制品概览'`）。
- 后端 `openlibing-sbom`：
  - `SbomExportType` 新增 `SBOM_PRODUCT`，`processExport` 增加对应分支生成 xlsx（固定列 + 动态属性列 + 漏洞统计）；
  - 新增 `POST /sbom-api/exportProductList`（入口只放 `SbomController`，参数与权限校验沿用 `exportSbomExcel` 风格）；服务层复用制品列表查询能力，按筛选/排序条件**分页分批**拉取并增量写入同一 xlsx（沿用 `writePackageExcel` 的页循环 + 分片 Sheet 模式，按稳定排序键保证跨批不重不漏），不一次性加载全量；`SBOM_PRODUCT` 显式路由到 `packageExportExecutor`（Excel 线程池），不得落入 document 池；任务被拒绝或生成失败时，失败原因写入导出记录状态，供「我的导出」展示；
  - 导出记录落现有导出任务与文件表，由平台导出中心统一下载、过期清理；不新增下载通道。
- 边界：当前筛选结果为空时该项置灰并提示「当前筛选无数据」；导出失败沿用「我的导出」的失败展示，不在概览页阻塞轮询。

### 2.3 前端：抽出成分数据组件

从 `index.vue` 抽出「软件成分数据」板块为独立组件：

`views/SbomManagement/CompositionAnalysis/ProductCompositionDetail.vue`

- Props：`productName: string`（必填）。
- 内部依赖：`app.projectInfo.projectName` 作为 `productType`。
- 自带状态与行为（**工具条原样保留，不得丢失**）：筛选条件、**「导出」下拉（SPDX / CycloneDX 全量制品数据、Excel 软件成分数据、查看软件包声明文档明细并支持导出）**、**成分数据表「列配置」**、分页、排序、包 / 许可证 / 漏洞表格、漏洞刷新、扫描状态轮询、`SbomExportDialog` / `NoticeExportDialog` 等导出弹窗、依赖图弹窗等（整体迁移，不改业务逻辑）。
- 生命周期：`onMounted` 先读取状态快照（见下条）再按 `productName` 触发查询；组件离开（`onBeforeUnmount` / `onDeactivated`）停止轮询并兜底写入快照。
- 状态持久化：筛选条件、排序与分页按 `projectId + productName` 写入 `sessionStorage['sbom-product-detail:state:<projectId>:<name>']`（筛选/排序/分页变更时写入，`onBeforeUnmount` 兜底）；`onMounted` 命中快照则恢复后再查询。用于抵消详情路由 `noKeepAlive` 在切到「软件包详情」页签再返回时的重新挂载，保持「返回后筛选与列表状态不变」。
- 组件内筛选/排序/分页不写 URL（与现有约束一致）。
- 对父组件暴露：
  - `applyVulSeverityFilter(severity)`：级别块 → `queryInfo.includeVulSeverities = [severity]`，总数块（`'all'`）→ 全部级别；同时清空 `excludeVulSeverities`、页码归 1、触发 `queryList`，并弹出「已按 X 类型筛选」联动气泡。筛选写入逻辑复用现有 `handleProductVulBlockClick`。
  - `triggerVulRefresh()` 与 `scan-status-change` 事件：刷新按钮保留在成分数据工具条（与 `导出 ▾`、`列配置` 同区，位置不变）；刷新完成后通过该事件通知父组件重新拉取概览信息卡数据。

### 2.4 前端：新增详情页

`views/SbomManagement/ProductDetail/index.vue`

- 数据来源：`route.query.name` → `productName`；`projectId` 由壳层 guard 保证。
- 结构复用现有软件包详情页范式（面包屑 + 返回箭头 + 标题 + 内容区）：

```
面包屑：SBOM（可点击，回概览）/ 制品详情
返回箭头：见下方「返回逻辑」
标题：制品信息 | {{ productName }}
内容：制品概览信息卡 + <ProductCompositionDetail :product-name="productName" @scan-status-change="..." />
```

- 详情页不再渲染「制品信息 / 软件成分数据」板块互斥折叠，也不保留「软件成分数据 / 漏洞视图」切换行；成分数据表直接作为页面主内容（概览信息卡在上）。

- 返回逻辑（与 1.3 返回语义一致）：
  - 读取 `sbom-product-detail:back`（概览跳转前写入的 `{ fullPath, name }`）：
    - 命中且 `projectId` 与当前一致 → 写 `sbom-product-detail:highlight = name`，`router.push(record.fullPath)` 还原概览筛选 URL；**保留 `back` 记录不删除**（方案 A 下从「制品详情」页签再次进入详情仍需还原筛选），由概览页消费 `highlight` 后清除 `highlight`；
    - 未命中或 `projectId` 不一致（直链 / 刷新进入 / 跨项目）→ 先写 `sbom-product-detail:highlight = name`，再 `router.push({ name: 'sbomManage', query: { projectId } })`，降级为「全新进入 + 尽力高亮」：概览不带 `name` 筛选（全量列表从头进入），高亮仅在列表命中该制品行时生效，匹配不到则不高亮；
  - 返回不发起任何详情页额外请求；概览侧命中 keep-alive 实例时也不重新请求列表。
- 成分数据区工具条（随 `ProductCompositionDetail` 整体迁移，**不得丢失**）：筛选条件、`导出 ▾`（SPDX / CycloneDX 全量制品数据、Excel 软件成分数据、查看软件包声明文档明细）、成分表 `列配置`、分页、漏洞刷新；对应 `SbomExportDialog` / `NoticeExportDialog` 等弹窗与 `NOTICE 导出入口白名单` 逻辑一并迁入。
- 成分表操作列「详情」（软件包）**沿用现状**：`goDetail(row)` → `router.push({ name: 'sbomManageDetail', query: { packageId: row.id, productName, projectId } })`；`sbomManageDetail` 未设 `hideInTab`，点击即新增「软件包详情」页签（`noKeepAlive: true`）。该页数据接口不改造；反馈迭代已调整其返回、面包屑与标题行：返回箭头跳对应制品详情页（query 参数与制品详情页读取口径一致，传 `name`；异常直链缺制品名时兜底回概览），面包屑为「SBOM / 制品名 / 软件包详情」三级（SBOM 一级回概览、制品名一级回制品详情），标题行显示「软件包名称 | 软件包名」（取软件包详情接口数据，不依赖默认 tab 加载，加载前显示 `--`）。

- 顶部「制品概览信息」卡（位于标题行下、成分数据板块上）：
  - 字段与概览列表行一致（同源、统计口径一致），按三区域布局：
  - **布局规则**：信息卡分三个区域（区域间用分隔线区分）：① 固定字段区：制品名称、扫描状态、制品发布时间、任务完成时间，**4 等分固定列宽（`grid-template-columns: repeat(4, 1fr)`）均匀铺满卡片**；② 动态属性区：复用概览表动态属性列 `productDynamicFields`（随项目 productType 属性配置与顺序，上限 15 项，与 sbom-action `ATTRIBUTE_INPUT_TO_FIELD` 对齐），同样 **4 等分固定列宽（`repeat(4, 1fr)`）**，与第一区域列对齐、多行时上下对齐换行（满配 15 项为 4 行）；③ 待闭环漏洞数区：总数 + CRITICAL/HIGH/MEDIUM/LOW/NONE 级别块（tooltip「全部 X · 待闭环 Y」）。未填写的属性显示 `-`；属性值单行展示、超长省略，悬浮显示完整值（`title`/tooltip）。
  - 数据来源：复用 `queryProductListMultiFilter`，按 `names=[name]`、`pageNum=1/pageSize=1` 查询取第一条（与概览同源、统计口径一致）；未命中显示「制品不存在」空态。
  - 漏洞块点击联动：全量 > 0 才可点击；级别块 → 子组件 `applyVulSeverityFilter(级别)`，总数块 → `applyVulSeverityFilter('all')`，下方成分数据按该级别筛选；**生效的筛选条件只写入成分数据筛选栏（以「漏洞级别：X」筛选项形式展示，与现状一致），信息卡内不额外显示筛选标签**。
  - 「漏洞刷新」按钮**不放进概览信息卡**：保持在成分数据工具条内、`导出 ▾` 与 `列配置` 左侧（与现状一致）；刷新完成后经 `scan-status-change` 通知卡片重新取数。
- 路由参数 `vulSeverity`（可选，级别值或 `all`）：概览页漏洞块点击跳转时携带；详情页挂载后消费一次、调用 `applyVulSeverityFilter`，并 `router.replace` 移除该参数，避免刷新时重复套用。

- `productName` 缺失时渲染空态提示（不发起查询），返回按钮仍可用。
- 路由注册（`noMenu.ts`）：

```
{
  path: '/apps/sbomManage/sbomProductDetail',
  name: 'sbomProductDetail',
  component: SbomProductDetail,
  meta: {
    hideInMenu: true,
    noKeepAlive: true,
    title: '制品详情',
    auth: 'sbom_manage',
  },
}
```

- 页签形态：默认不设 `hideInTab`（方案 A，顶部页签栏新增「制品详情」页签）；若评审选方案 B，则追加 `hideInTab: true`（同页签切换）。页签 key 默认取 `meta.title`，切换制品时复用同一页签。
- 不复用 `/apps/sbomManage/sbomPackageDetail`（该路由为软件包详情，参数为 `packageId`/`productName`，语义不同）。
- 保留 `noKeepAlive`（对齐平台详情页惯例）：组件在切页签后销毁重建，筛选/排序/分页由 `ProductCompositionDetail` 的 `sessionStorage` 快照恢复，保证从「软件包详情」页签返回后状态不变。

### 2.5 后端：对外链接适配与概览导出接口

仅调整 URL pattern 与注释，不改查询/发布业务逻辑：

- `SbomConstants.SBOM_DETAIL_PAGE_URL_PATTERN` 值改为：
  `%s/apps/sbomManage/sbomProductDetail?projectId=%s&name=%s`
  注释同步更新为「制品详情页地址」。
- `UrlUtil.generateSbomUrl` 逻辑不变（仍 decode 后 encode），Javadoc 示例更新为新 URL。
- `SbomServiceImpl.buildDetailLink` / `buildLegacySbomRef` 自动生效，无需改代码；`detailLink` 与 `sbomRef` 同时切换为新详情页地址。
- `generateLegacySbomUrl`（`/#/sbomPackages` 回落）保持不动。

### 2.6 兼容与发布顺序

- 旧 `/apps/sbomManage?projectId=&name=` 路由与解析逻辑保留，历史链接不失效。
- 新 detail URL 依赖前端新路由，**前端必须先于或同批于后端发布**；后端先发会出现「链接指向尚未上线的路由」。
- sbom-action 不改代码；其输出值随服务端 `detailLink` 自动变化。

## 3. 类设计

### 3.1 前端

| 单元                            | 类型     | 职责                                                                                 | 关键接口                                         |
| ------------------------------- | -------- | ------------------------------------------------------------------------------------ | ------------------------------------------------ |
| `ProductDetail/index.vue`       | 页面组件 | 详情页壳：面包屑、返回、标题、空态                                                   | 读 `route.query.name` / `app.projectInfo`        |
| `ProductCompositionDetail.vue`  | 业务组件 | 软件成分数据板块（含筛选、导出下拉、列配置、分页、漏洞刷新、导出弹窗、成分表操作列） | `props: { productName: string }`                 |
| `CompositionAnalysis/index.vue` | 页面组件 | 制品概览（列表 + 筛选 + 导出下拉）                                                   | `goProductDetail(row)`、`exportSbomProductExcel` |
| `api/sbom/*`                    | API 封装 | 新增 `exportSbomProductExcel`（`/sbom-api/exportProductList`）与 URL 常量            | 返回导出任务 id                                  |
| `noMenu.ts`                     | 路由     | 注册 `/apps/sbomManage/sbomProductDetail`                                            | `name: 'sbomProductDetail'`                      |

### 3.2 后端

| 单元                                       | 变更                                                                                                                                |
| ------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------- |
| `SbomConstants`                            | `SBOM_DETAIL_PAGE_URL_PATTERN` 值改为新详情页 pattern                                                                               |
| `UrlUtil`                                  | 无逻辑变更，更新 Javadoc 示例                                                                                                       |
| `SbomServiceImpl`                          | 无代码变更（复用 `buildDetailLink` / `buildLegacySbomRef`）                                                                         |
| `SbomController`                           | 新增 `POST /sbom-api/exportProductList`（参数校验 + 权限 + 提交导出任务）                                                           |
| `SbomExportType` / `SbomExportServiceImpl` | 新增 `SBOM_PRODUCT` 类型与 xlsx 生成分支（固定列 + 动态属性列 + 漏洞统计，按筛选/排序条件分批取数，路由到 `packageExportExecutor`） |

## 4. 数据模型设计

- 无数据库 schema / 实体 / DTO 结构变更。
- 仅对外字符串字段内容变化：`PublishSbomResponse.detailLink`、`PublishResultResponse.sbomRef`。
- 概览导出复用现有导出任务记录与文件存储表，仅新增 `SbomExportType.SBOM_PRODUCT` 枚举值（无新表、无字段变更）。

## 5. 性能设计

- 路由懒加载：详情页组件按需加载（与现有页面一致）。
- 概览页拆分后不再在首屏加载成分数据相关组件与查询，首屏请求量下降。
- 详情页仅在 `productName` 有效时发起查询，避免空参请求。
- 概览页继续使用 keep-alive；详情页 `noKeepAlive`，避免多制品详情缓存堆积。
- 从详情返回概览时复用缓存的概览实例，仅还原离开时的 query（命中缓存不触发列表重新请求），避免整页重建；仅当概览实例已销毁时才按 query 重新加载。

## 6. API 接口设计

- 新增 1 个导出接口（异步任务）：`POST /sbom-api/exportProductList`，入参 `projectId`、`productType`、筛选条件（`names` / `attr` / `vulSeverities` / 时间范围）、排序、`userId`，返回导出任务 id（与 `exportSbomExcel` 返回结构一致）。
- 其余接口无新增、无删除、无入参出参结构变更；两个响应字段的值格式变化（均为 string）：

| 接口                                   | 字段         | 旧值                                        | 新值                                                          |
| -------------------------------------- | ------------ | ------------------------------------------- | ------------------------------------------------------------- |
| `POST /apig-api/addAndPublishProduct`  | `detailLink` | `{domain}/apps/sbomManage?projectId=&name=` | `{domain}/apps/sbomManage/sbomProductDetail?projectId=&name=` |
| `GET /apig-api/querySbomPublishResult` | `sbomRef`    | 同上（软降级时 `/#/sbomPackages`）          | 同上新 pattern（软降级规则不变）                              |

- 详情页/概览页沿用现有查询接口：`queryProductAttr`、软件成分数据列表查询、`queryProductStatistics`、`queryScanStatus`、`refreshSbom`、导出类接口，均无签名变化。
- 制品概览信息卡复用 `queryProductListMultiFilter`（`names=[name]`、`pageNum=1/pageSize=1` 取 1 条），漏洞刷新复用 `refreshSbom`；无新增接口。

## 7. 安全设计

| 维度     | 评估                                                                                                |
| -------- | --------------------------------------------------------------------------------------------------- |
| 鉴权     | 详情页 `auth: 'sbom_manage'`，与 SBOM 菜单权限一致；无权限走平台无权限页                            |
| 越权     | 项目上下文由壳层 guard 按当前登录用户恢复，不信任 URL 中的 projectId 作为鉴权依据                   |
| 输入     | `name` 由后端 URLEncode 生成；前端读 `route.query` 后仅作为查询参数传给后端，后端沿用现有参数化查询 |
| 注入     | URL 拼接仍走 `URLEncoder.encode`；不新增 HTML 拼接，`productName` 由 Vue 模板转义渲染               |
| 信息暴露 | URL 仅含 projectId 与制品名，不含凭证或内部路径                                                     |
| 兼容风险 | 旧链接不删除、不重定向到外部域，避免开放重定向面                                                    |

## 8. 修改清单

### 8.1 openlibing-web

| 文件                                                                                            | 变更                                                                                                                                                                                                                         |
| ----------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `apps/web-openlibing/src/router/routes/modules/noMenu.ts`                                       | 新增 `/apps/sbomManage/sbomProductDetail` 路由（hideInMenu、noKeepAlive、auth `sbom_manage`）；反馈迭代：软件包详情路由 `/apps/sbomManageDetail` 改名 `/apps/sbomManage/sbomPackageDetail`（补旧地址 redirect 兼容存量深链） |
| `apps/web-openlibing/src/views/SbomManagement/CompositionAnalysis/detail.vue`（软件包详情页）   | 反馈迭代：返回箭头与面包屑制品名改跳对应制品详情页（异常直链缺制品名兜底回概览），面包屑「SBOM / 制品名 / 软件包详情」三级可点击，标题行显示「软件包名称 \| 软件包名」（不依赖默认 tab 取数）                                |
| `apps/web-openlibing/src/views/SbomManagement/ProductDetail/index.vue`                          | 新增详情页（面包屑 + 返回 + 标题 + 成分数据组件 + 空态）                                                                                                                                                                     |
| `apps/web-openlibing/src/views/SbomManagement/CompositionAnalysis/ProductCompositionDetail.vue` | 新增，从 `index.vue` 抽出软件成分数据板块及其状态与查询（含筛选工具条、导出下拉、列配置、分页、漏洞刷新、导出弹窗）                                                                                                          |
| `apps/web-openlibing/src/views/SbomManagement/CompositionAnalysis/index.vue`                    | 删除成分数据板块与下钻逻辑；「详情」改路由跳转；旧 `name` 参数改为过滤 + 高亮；工具条「导出声明文档」改为 `导出 ▾` 下拉（概览信息 .xlsx / 声明文档）                                                                         |
| `apps/web-openlibing/src/api/sbom/url.ts`、`api.ts`                                             | 新增 `/sbom-api/exportProductList` URL 常量与 `exportSbomProductExcel` 封装                                                                                                                                                  |
| `apps/web-openlibing/src/views/MyExports/mapExportRecord.ts`                                    | 新增导出类型标签映射（`SBOM_PRODUCT` → 「SBOM制品概览」）                                                                                                                                                                    |
| `apps/web-openlibing/src/views/SbomManagement/common.ts`                                        | 如存在跨板块共享常量/工具，按抽出结果调整引用（无新增抽象）                                                                                                                                                                  |

### 8.2 openlibing-sbom

| 文件                                                                                                                              | 变更                                                                                     |
| --------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| `model/src/main/java/org/opensourceway/sbom/model/constants/SbomConstants.java`                                                   | `SBOM_DETAIL_PAGE_URL_PATTERN` 值改为 `/apps/sbomManage/sbomProductDetail?...`，更新注释 |
| `utils/src/main/java/org/opensourceway/sbom/utils/UrlUtil.java`                                                                   | 更新 Javadoc 示例地址                                                                    |
| `sbom-web/src/test/java/org/opensourceway/sbom/utils/UrlUtilTest.java`                                                            | `DETAIL_PATH` 期望改为新路径                                                             |
| `sbom-web/src/test/java/org/opensourceway/sbom/service/sbom/impl/SbomServiceImplTest.java`                                        | `detailLink` / `sbomRef` 断言期望路径同步修改                                            |
| `sbom-web/src/main/java/org/opensourceway/sbom/controller/SbomController.java`                                                    | 新增 `exportProductList` 接口（校验、权限、提交任务）                                    |
| `sbom-web/src/main/java/org/opensourceway/sbom/service/sbom/SbomExportType.java`（或同等枚举位置）及 `SbomExportServiceImpl.java` | 新增 `SBOM_PRODUCT` 类型与 xlsx 生成分支                                                 |
| `sbom-web/src/test/java/.../SbomExportServiceImplTest.java`                                                                       | 新增概览导出单测（列与动态属性拼接、筛选参数透传、空结果）                               |

### 8.3 不改动

- `sbom-action`（源码与 `dist`）。
- `#/sbomPackages` 旧页及其路由。
- `/apps/sbomManage/sbomPackageDetail` 软件包详情页的数据接口（页面返回/面包屑/标题行已随反馈迭代调整，见 §8.1）。

## 9. 边界与异常场景

| 场景                                          | 行为                                                                                                                                                           |
| --------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 旧链接 `sbomManage?...&name=`                 | 概览过滤 + 高亮，不展开详情                                                                                                                                    |
| 旧链接 name 未命中任何制品                    | 列表为空，停留概览，无报错                                                                                                                                     |
| 新链接缺少 `name`                             | 详情页空态提示，返回按钮可用，不发起查询                                                                                                                       |
| 新链接 name 为历史编码值                      | 后端生成侧已 decode→encode，前端 `route.query` 自动解码后查询                                                                                                  |
| 详情页刷新 / 直接访问                         | guard 恢复项目上下文后正常加载                                                                                                                                 |
| 从详情返回概览（有来源记录）                  | 还原离开时的筛选 URL，keep-alive 实例命中时不重新请求，仅高亮该制品行并展开制品表                                                                              |
| 从详情返回概览（无来源记录，直链 / 刷新进入） | 降级为全新进入概览（仅带 `projectId`，不带 `name` 筛选），尽力高亮：列表命中该制品则定位高亮，匹配不到则不高亮                                                 |
| 返回时高亮制品不在当前筛选结果中              | 保持筛选原样，不高亮（不追加过滤）                                                                                                                             |
| 概览实例已销毁后重建并带返回标记              | 列表返回后消费高亮标记，仅高亮，不追加过滤                                                                                                                     |
| 方案 A 下从「制品详情」页签再次进入详情       | `back` 记录保留但校验 `projectId` 一致才使用；不一致或不存在时按降级语义全新进入（不带 `name` 筛选）+ 尽力高亮                                                 |
| 制品概览信息未命中（制品已删除 / 名称不存在） | 卡片显示「制品不存在」空态，成分数据区同样为空，不报错                                                                                                         |
| `vulSeverity` 参数非法（非级别值且非 `all`）  | 忽略该参数，不套用筛选                                                                                                                                         |
| 页签栏切换（方案 A）                          | 「制品详情」页签与 SBOM 页签并存；点 SBOM 页签回概览，再点「制品详情」页签按 URL 重新挂载，并从 `sessionStorage` 快照恢复筛选/排序/分页后查询（`noKeepAlive`） |
| 点击浏览器后退                                | 回到概览，URL query 与视图一致                                                                                                                                 |
| 成分表行内「详情」                            | 沿用现有 `goDetail(row)`，新增「软件包详情」页签（`sbomManageDetail`）；该页数据接口不改造，返回箭头与面包屑已随反馈迭代调整（回制品详情 / 三级面包屑）        |
| 概览导出：当前筛选结果为空                    | 「导出概览信息（.xlsx）」置灰并提示「当前筛选无数据」，不提交任务                                                                                              |
| 概览导出任务提交失败                          | toast 报错，不阻塞页面；可在「我的导出」查看失败记录并重试                                                                                                     |
| 概览导出动态属性缺值                          | 单元格留空（与列表展示口径一致）                                                                                                                               |
| 概览导出列配置被用户关闭部分列                | 导出仍输出全部固定列 + 全部动态属性列，不受概览列配置影响                                                                                                      |
| 从软件包详情返回制品详情                      | 制品详情页签保留；组件重新挂载后从 `sessionStorage` 快照恢复漏洞筛选、排序与分页，列表状态不变                                                                 |
| 详情页无权限                                  | 平台无权限流程                                                                                                                                                 |
| projectId 反查失败（后端）                    | `detailLink=null` / `sbomRef` 软降级，行为与现状一致                                                                                                           |
| domain 未配置                                 | `detailLink=null` / `sbomRef=null`，不阻塞主流程                                                                                                               |

## 10. 测试策略

- **后端 UT**
  - `UrlUtilTest`：全部用例期望路径改为 `/apps/sbomManage/sbomProductDetail?projectId=3&name=`（普通名称、特殊字符、历史编码、字面 %、控制字符字面量）。
  - `SbomServiceImplTest`：`addAndPublishProduct` 的 detailLink 用例、`getSbomPublishResult` 的 sbomRef 用例（含软降级）期望同步更新。
  - `SbomExportServiceImplTest`：概览导出用例——筛选/排序参数透传、固定列 + 动态属性列 + 漏洞统计拼接、动态属性缺值留空、空结果、分批边界不重不漏、线程池路由、失败原因落记录。
- **前端**
  - `pnpm lint`、`pnpm check:type`。
  - 手工/浏览器验证：
    1. 旧链接打开 → 过滤 + 高亮 + 不展开；
    2. 行内「详情」→ 新路由详情页数据正确；
    3. 返回 → 概览筛选/分页与离开时完全一致（不重新请求）且高亮该制品行；直链进入详情后返回 → 全新进入概览（不带 `name` 筛选），列表命中制品则高亮、未命中则不高亮；
    4. 详情页刷新、直接访问、无权限、缺少 name；
    5. 详情页内筛选/分页/漏洞刷新/导出功能回归；
    6. 概览信息卡字段与概览行一致；动态属性跟随概览表动态属性列（随项目配置，最多 15 项；配置满 15 项时换行布局合理，未填写显示 `-`）；漏洞块点击联动筛选（总数块 = 全部类型，0 值块不可点击）；概览页漏洞块跳转携带 `vulSeverity`，套用后 URL 已清理；
    7. 成分表行内「详情」→ 新增「软件包详情」页签；返回制品详情页签后漏洞筛选与列表状态不变。
    8. 概览「导出 ▾」→「导出概览信息（.xlsx）」：按当前筛选/排序导出全部（忽略分页），列含固定列 + 全部动态属性列；提交后「我的导出」出现对应任务并可下载；空筛选结果时置灰。
- **联调**
  - test 环境配置 `sbom.service.website.domain`，验证 `addAndPublishProduct` 返回的新 `detailLink` 可直达详情页；
  - `querySbomPublishResult` 完成态 `sbomRef` 可打开；
  - sbom-action 不改代码，确认其输出链接随服务端变化。

## 11. 风险

| 风险                                              | 等级 | 缓解                                                                                                                         |
| ------------------------------------------------- | ---- | ---------------------------------------------------------------------------------------------------------------------------- |
| `index.vue` 体量大（约 135KB），拆组件引入回归    | 中   | 先纯迁移不改逻辑；按板块清单逐项回归（筛选/列配置/分页/导出/轮询）                                                           |
| 前后端发布顺序错位导致新链接 404                  | 中   | 前端先发或同批发布；发布检查项核对                                                                                           |
| 概览页 keep-alive 下 URL query 变化重放逻辑受影响 | 中   | 保留 `isSbomRoute` 精确匹配；验证后退/返回/直接访问                                                                          |
| 历史链接行为变化（不再自动进详情）                | 低   | 符合需求点 2；发布说明告知                                                                                                   |
| 详情页组件状态较集中，Props 设计不足导致隐式耦合  | 低   | 首次只暴露 `productName`；项目信息从 `app` 读取，避免 prop 透传链                                                            |
| `sbomRef` 软降级旧 hash 链接仍存在                | 低   | 保持 `generateLegacySbomUrl` 不动，旧页路由保留                                                                              |
| 详情页页签形态未定（新页签 / 同页签）             | 低   | 两方案仅差 `hideInTab` 一个 meta 开关，评审确认后落地                                                                        |
| 导出中心对新导出类型未登记导致记录不展示          | 中   | 新类型字符串随任务写入文件记录；同步在前端 `mapExportRecord.ts` 增加标签映射，并在 test 环境验证「我的导出」列表可见、可下载 |
