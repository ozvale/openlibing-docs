# 支持社区配置任意制品维度 — 实现任务

## 进度: 0/9 complete

- [ ] Task 1: 新增配置类 `sbom-web/src/main/java/org/opensourceway/sbom/config/ProductDimensionProperties.java`，读取 `sbom.product.dimension-labels`（逗号分隔的「规范名=显示名」），提供 `isSupported` / `labelOf` / `supportedNames`；各环境 `application*.properties` 写入默认值；启动时校验配置非空
- [ ] Task 2: 重写 `SbomServiceImpl.normalizeAttributeAliases`，按设计 2.3 实现并入规则（社区配置旧名取旧名，配置规范名取规范名，都未配置取规范名；新旧名同时存在时不比较取值、不报错）；`ATTRIBUTE_ALIASES` 常量不变
- [ ] Task 3: 修改 `SbomServiceImpl.validateProductType`：删除全覆盖校验；未知键改为按 `ProductDimensionProperties.isSupported` 判断（白名单含 15 个规范名与 5 个旧别名），报 `unsupported attribute keys [%s], supported keys: %s`；字典一致性校验跳过未配置的维度
- [ ] Task 4: 修改 `SbomServiceImpl.addProductInner`：新增私有方法 `createProductConfig`（label 取配置显示名，ord 取该社区最大 ord 加 1、无已配置维度时从 1 开始并依次递增，创建前按（name, product_type）判重复用），未配置的维度先创建再写字典值；方法返回本次是否创建了新维度
- [ ] Task 5: 修改 `SbomServiceImpl.addProduct`：`addProductInner` 返回创建了新维度时，注册事务提交后的回调，调用缓存清理（`addAndPublishProduct` 复用 `addProduct` 落库，无需单独注册回调）
- [ ] Task 6: `cache` 模块 `ProductConfigCache` 新增 `evictProductConfigCache()`，带 `@CacheEvict(value = CacheConstants.PRODUCT_CONFIG_CACHE_NAME, allEntries = true)`
- [ ] Task 7: 前端 `apps/web-openlibing/src/views/SbomManagement/CompositionAnalysis/index.vue`：`productTableColumns` 中动态维度列去掉 `disabled: true`；「依赖包数量」「License数量」两列宽度由 150 收窄（初步 120 / 145，在浏览器中核对表头完整显示）
- [ ] Task 8: 更新 `SbomServiceImplTest`：改写全覆盖校验、未知维度名的既有用例；新增自动新增维度、新旧名同时存在、缺维度上报成功、缓存清理触发等用例
- [ ] Task 9: 验证 — openlibing-sbom 执行 sbom-web、cache 模块单元测试与 pre-commit 门禁；openlibing-web 执行 lint 与类型检查；GAMMA 联调按 proposal 验收标准逐条验证

## 验证方式

- openlibing-sbom：sbom-web、cache 模块单元测试 + pre-commit 门禁（Spotless / CheckStyle / SpotBugs / PMD）
- openlibing-web：lint、类型检查
- GAMMA 联调：
  - 向未配置某规范名的社区上报该维度，确认 `product_config` 新增记录、`product_config_value` 新增取值、`queryProductConfig` 立即返回新维度、列表页出现新列和筛选项
  - 向只配置旧名的社区按规范名上报，确认取值记在旧名下且不新增维度
  - 请求同时带新旧名、缺少已配置维度、带白名单外维度名，分别确认成功或报错符合设计
  - 并发为同一社区创建同一维度，确认冲突请求整体回滚、重试成功
  - 前端列配置：取消勾选、拖动排序、刷新后保持；两列宽度收窄后表头完整显示
