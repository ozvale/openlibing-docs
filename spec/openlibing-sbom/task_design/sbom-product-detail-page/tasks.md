# 实现任务 — sbom-product-detail-page

## Phase 3 编码

### 前端 openlibing-web

- [ ] 1. `CompositionAnalysis/index.vue`：删除「软件成分数据」板块模板与相关状态/查询/轮询调用，页面收敛为制品概览
- [ ] 2. `CompositionAnalysis/index.vue`：`openProductDetail` 改为 `goProductDetail`，经 `queryProductAttr` 解析真实制品名后，先写入 `sessionStorage['sbom-product-detail:back'] = { fullPath: route.fullPath, name }`，再 `router.push({ name: 'sbomProductDetail', query: { projectId, name } })`
- [ ] 3. `CompositionAnalysis/index.vue`：旧链接单值 `name` 改为「过滤 + 选中高亮」，移除自动下钻（`consumeUrlAutoSelect` 不再触发成分数据查询）
- [ ] 3a. `CompositionAnalysis/index.vue`：`handleProductVulBlockClick` 改为路由跳转并携带 `vulSeverity`（级别 / `all`），不再写入成分数据筛选；同样写入 `back` 记录
- [ ] 3b. `CompositionAnalysis/index.vue`：返回还原与高亮——`onActivated` / 初始化后消费 `sessionStorage['sbom-product-detail:highlight']`，命中行时设置 `selectedProduct`、展开制品表并滚动到该行；`route.query` 监听加「返回还原」一次性标记跳过重放，保证不重新请求列表；列表未加载时在 `queryProductList` 返回后消费
- [ ] 4. 新增 `CompositionAnalysis/ProductCompositionDetail.vue`：从 `index.vue` 整体迁出成分数据板块（筛选、**「导出 ▾」下拉：SPDX / CycloneDX 全量制品数据、Excel 软件成分数据、声明文档明细**、**成分表列配置**、分页、排序、漏洞刷新、扫描状态轮询、导出弹窗、依赖图弹窗、**成分表操作列「详情」**），工具条原样保留，`goDetail(row)` → `/apps/sbomManage/sbomPackageDetail`（新增「软件包详情」页签）逻辑不变；仅暴露 `productName` prop
- [ ] 4a. `ProductCompositionDetail.vue`：`defineExpose({ applyVulSeverityFilter, triggerVulRefresh })` + emit `scan-status-change`（复用 `handleProductVulBlockClick` 的筛选写入与联动气泡）
- [ ] 4b. `ProductCompositionDetail.vue` 状态持久化：筛选/排序/分页按 `projectId + productName` 写入 `sessionStorage['sbom-product-detail:state:<projectId>:<name>']`（筛选/排序/分页变更时写入、`onBeforeUnmount` 兜底），`onMounted` 优先恢复快照后再查询（抵消详情路由 `noKeepAlive` 重新挂载）
- [ ] 5. 新增 `views/SbomManagement/ProductDetail/index.vue`：面包屑 + 返回箭头 + 标题 + 制品概览信息卡（`queryProductListMultiFilter` 按 `names` 取 1 条，固定字段同概览行，**动态属性复用概览表动态属性列 `productDynamicFields`（随项目配置与顺序，上限 15 项、未填写显示 `-`，配置满 15 项时 4 列固定列宽、多行上下对齐换行、布局合理）**）+ 漏洞块点击联动 `applyVulSeverityFilter`（筛选条件只写入下方筛选栏）+ 消费并清理 `route.query.vulSeverity` + `<ProductCompositionDetail>` + `name` 缺失空态；返回逻辑：读 `back` 记录（校验 `projectId` 一致，保留不删除）→ 写 `highlight` + `router.push(fullPath)`，无记录或不一致 → 写 `highlight` 后 `router.push({ name: 'sbomManage', query: { projectId } })` 全新进入（不带 `name` 筛选），列表命中则高亮、未命中不高亮
- [ ] 6. `router/routes/modules/noMenu.ts`：注册 `/apps/sbomManage/sbomProductDetail`（`hideInMenu`、`noKeepAlive`、`auth: 'sbom_manage'`）；页签形态按评审结论设置 `hideInTab`（方案 A 不设，方案 B 设 `true`）；`noKeepAlive` 下切页签回来重新挂载，筛选/排序/分页由 `sessionStorage` 快照恢复；反馈迭代：软件包详情路由 path 改为 `/apps/sbomManage/sbomPackageDetail`（name `sbomManageDetail` 不变），补旧地址 `/apps/sbomManageDetail` redirect
- [ ] 6a. `CompositionAnalysis/detail.vue`（软件包详情页）：返回箭头与面包屑制品名跳对应制品详情页（query 传 `name`，异常直链缺制品名兜底回概览）；面包屑「SBOM / 制品名 / 软件包详情」三级可点击（SBOM 一级回概览）；标题行显示「软件包名称 | 软件包名」（`packageDetails.name`，查询不依赖默认 tab，加载前显示 `--`）
- [ ] 7. 检查 `common.ts` 等共享引用：随板块迁出调整导入路径，不新增抽象
- [ ] 7a. 概览工具条「导出声明文档」改为 `导出 ▾` 下拉（`导出概览信息（.xlsx）` / `导出声明文档`）；新增 `api/sbom/url.ts` + `api.ts` 的 `exportSbomProductExcel` 封装，提交后 toast 提示到「我的导出」下载；`MyExports/mapExportRecord.ts` 增加 `SBOM_PRODUCT` 标签映射；筛选结果为空时 xlsx 项置灰

### 后端 openlibing-sbom

- [ ] 8. `SbomConstants.SBOM_DETAIL_PAGE_URL_PATTERN` 值改为 `%s/apps/sbomManage/sbomProductDetail?projectId=%s&name=%s`，同步注释
- [ ] 9. `UrlUtil` Javadoc 示例地址更新为新详情页（逻辑不变）
- [ ] 10. `UrlUtilTest`：`DETAIL_PATH` 期望改为 `/apps/sbomManage/sbomProductDetail?projectId=3&name=`
- [ ] 11. `SbomServiceImplTest`：`detailLink` 与 `sbomRef` 断言期望路径同步更新（含软降级场景）
- [ ] 11a. `SbomExportType` 新增 `SBOM_PRODUCT`；`SbomExportServiceImpl` 增加生成分支（制品名称 + 全部动态属性列 + 发布时间 + 任务完成时间 + 漏洞统计），按筛选/排序条件分页分批写入（复用页循环 + 分片 Sheet，稳定排序避免跨批重复/遗漏），`SBOM_PRODUCT` 显式路由到 `packageExportExecutor`；空结果正常产出空表
- [ ] 11b. `SbomController` 新增 `POST /sbom-api/exportProductList`（入参 `projectId`、`productType`、筛选条件、排序、`userId`；参数校验与权限沿用现有导出接口），返回导出任务 id
- [ ] 11c. 新增 `SbomExportServiceImplTest` 概览导出用例（筛选/排序透传、列拼接、动态属性缺值留空、空结果、分批边界不重不漏、线程池路由、失败原因落记录）

## Phase 3 自检

- [ ] 12. 后端：`mvn -pl sbom-web -am test -Dtest=UrlUtilTest,SbomServiceImplTest,SbomExportServiceImplTest` 通过
- [ ] 13. 前端：`pnpm lint`、`pnpm check:type` 通过
- [ ] 14. 浏览器验证：旧链接过滤高亮不下钻；行内详情跳新路由；返回还原（筛选/分页与离开时一致、无重新请求、高亮并滚动到该制品行）；直链进入详情后返回降级为全新进入（不带 `name` 筛选），列表命中该制品则高亮、未命中则不高亮；详情页刷新/直连/缺参/无权限；详情页筛选分页导出回归（含「导出 ▾」三项：SPDX/CycloneDX 全量制品数据、Excel 成分数据、声明文档明细；以及成分表「列配置」保存/重置）；页签形态（方案 A：新增「制品详情」页签且可切回 SBOM 页签 / 方案 B：无新页签）；概览信息卡字段与漏洞块联动筛选（动态属性跟随概览列、最多 15 项、未填写显示 `-`；筛选条件只出现在下方筛选栏）；成分表行内「详情」新增「软件包详情」页签、返回后制品详情筛选与列表不变（`noKeepAlive` 重新挂载后由 `sessionStorage` 快照恢复筛选/排序/分页）；概览页漏洞块跳转携带 `vulSeverity`；概览「导出 ▾」→ 导出概览信息（.xlsx）按当前筛选全量导出、可在「我的导出」下载、空结果置灰；软件包详情页标题行显示软件包名称（含直链进非默认 tab）、返回箭头与面包屑制品名回对应制品详情页、面包屑三级可点击、旧地址 `/apps/sbomManageDetail` 深链重定向到新地址
- [ ] 15. 接口变动检测：本次**新增** `POST /sbom-api/exportProductList`（Controller 新增方法、新增入参 DTO），命中「接口变动」；其余为 URL 字符串内容变化。交付时向用户询问是否需要生成前端接口说明文档

## Phase 4 后续（用户自测确认后）

- [ ] 16. 业务 PR（openlibing-web 主 PR + openlibing-sbom 链接适配 PR，标题含 FE 名称，`ai-assisted` 标签，关联 #199）
- [ ] 17. test 环境联调：`addAndPublishProduct` 新 `detailLink` 直达详情页；`querySbomPublishResult` 新 `sbomRef` 可打开；sbom-action 输出验证
- [ ] 18. docs PR 归档 spec + design-review.html
