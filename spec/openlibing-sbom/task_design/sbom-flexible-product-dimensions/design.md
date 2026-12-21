# 支持社区配置任意制品维度 — 技术设计

## 1. 方案设计

### 1.1 整体思路

| 端              | 职责                                                                                                                                            |
| --------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| openlibing-sbom | 建品时按白名单校验维度名；新旧维度名按社区已配置的名字并入；社区未配置的维度自动写入 `product_config`；新建维度后清理 `queryProductConfig` 缓存 |
| openlibing-web  | 制品列表的列配置面板中，动态维度列由锁定改为可勾选、可排序；收窄两列的列宽                                                                      |

前端列表的维度列、筛选项和导出表头按社区的维度配置动态生成，后端新增维度后不需要额外适配。

### 1.2 涉及服务范围

- openlibing-sbom：sbom-web 模块的建品校验与写入逻辑、新增一个配置类；cache 模块新增一个清缓存方法。
- openlibing-web：`apps/web-openlibing/src/views/SbomManagement/CompositionAnalysis/index.vue` 的列定义和两列宽度。
- 不涉及 sbom-action、数据库表结构、维度的管理接口。

## 2. 实现逻辑设计

### 2.1 维度名的三类

| 类别   | 数量 | 说明                                                                                                                                                     |
| ------ | ---- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 规范名 | 15   | 白名单的主体，也是自动新增维度时使用的名字                                                                                                               |
| 旧别名 | 5    | 与某个规范名含义相同的历史名字：`component`、`packageName` → `productName`；`versionName` → `version`；`arch_type` → `arch`；`service_branch` → `branch` |
| 其他   | —    | 不在以上范围内的名字一律拒绝，包括系统保留键 `productType`                                                                                               |

### 2.2 建品校验流程

`SbomServiceImpl.validateProductType` 按以下顺序执行：

1. 校验 productType 存在，加载该社区已配置的维度（不变）。
2. attribute 不能为空（不变）。
3. 别名并入（见 2.3）。
4. 白名单校验：剩余的维度名必须命中白名单（15 个规范名或 5 个旧别名），否则报错并列出支持的维度名。按 2.3 并入后，请求中的键名只会是社区已配置的名字或规范名，两者都属于白名单。
5. 取值和显示名不能为空白（不变）。
6. 字典一致性校验：只对该社区已配置的维度执行，规则不变。

与现状相比，删除了「必须覆盖全部已配置维度」的校验；未知维度名的判断依据由该社区的配置改为白名单。

### 2.3 别名并入规则

对 `ATTRIBUTE_ALIASES` 中的每一组「旧名 / 规范名」，按社区配置的情况处理。请求里新旧名同时存在时，取值和显示名是否一致不影响结果，也不报错：

| 社区现状     | 请求内容   | 处理                                                                           |
| ------------ | ---------- | ------------------------------------------------------------------------------ |
| 配置了旧名   | 只有规范名 | 值移到旧名下，移除规范名                                                       |
| 配置了旧名   | 新旧名都有 | 只保留旧名，移除规范名                                                         |
| 配置了旧名   | 只有旧名   | 不变                                                                           |
| 配置了规范名 | 只有旧名   | 键名改为规范名                                                                 |
| 配置了规范名 | 新旧名都有 | 只保留规范名，移除旧名                                                         |
| 配置了规范名 | 只有规范名 | 不变                                                                           |
| 两个都未配置 | 只有旧名   | 键名改为规范名                                                                 |
| 两个都未配置 | 新旧名都有 | 只保留规范名，移除旧名                                                         |
| 两个都未配置 | 只有规范名 | 不变                                                                           |
| 新旧名都配置 | 任意       | 不做并入，两个键都作为已配置维度处理（生产环境没有这种社区，不作为支持的场景） |

并入后，请求中的维度名只会是社区已配置的名字或规范名。

### 2.4 自动新增维度

`SbomServiceImpl.addProductInner` 写入字典值之前，对每个维度判断：

- 该社区已配置：沿用现有逻辑，取值不在字典中时新增字典值。
- 该社区未配置：先创建维度，再新增字典值。

新维度的字段取值：

| 字段         | 取值                                                                                             |
| ------------ | ------------------------------------------------------------------------------------------------ |
| name         | 规范名                                                                                           |
| label        | 配置项中该规范名对应的显示名                                                                     |
| ord          | 该社区现有维度的最大 ord 加 1，社区没有任何已配置维度时从 1 开始；一次请求新增多个维度时依次递增 |
| product_type | 当前 productType                                                                                 |

重复上报（命中已有制品并改名）的分支在创建维度之前返回，不会产生新维度。

幂等与并发：创建维度前先按（name, product_type）判断，该维度已存在时直接复用，不重复建行；并发请求同时创建同一维度时，由唯一索引 `name_product_type_uk` 兜底（见 2.6），`product_config` 不会出现重复行。

### 2.5 缓存清理

`queryProductConfig` 的结果缓存在 `productConfig` 中，最长 45 分钟过期，没有主动失效。本次在 `ProductConfigCache` 新增带 `@CacheEvict` 的方法，在建品事务提交后调用，且仅当本次请求确实创建了新维度时触发。

选择在事务提交后清理的原因：如果在提交前清理，并发请求可能在提交前重新查询，并把不含新维度的结果写回缓存。

缓存内容是 `queryProductConfig` 的完整返回（维度级联树，包含各维度的取值字典）。已配置维度的取值新增字典值不会触发本次清理，其可见性延迟（最长 45 分钟）是既有行为，改造前后一致，本次不调整。

### 2.6 异常与边界

| 场景                                                       | 处理                                                                           |
| ---------------------------------------------------------- | ------------------------------------------------------------------------------ |
| 维度名不在白名单内                                         | 报错，提示不受支持的维度名和支持的维度范围                                     |
| 新旧名同时存在但取值或显示名不一致                         | 不报错，按 2.3 只保留一个键                                                    |
| 同一维度取值对应了不同的显示名，或同一显示名对应了不同取值 | 保持现状，报错                                                                 |
| 两个请求同时为同一社区创建同一维度                         | 其中一个请求因唯一索引 `name_product_type_uk` 冲突而整体回滚，调用方重试后成功 |
| 社区没有任何已配置维度                                     | 所有白名单内的维度都会被自动新增                                               |
| 配置项缺失或为空                                           | 服务启动时校验，缺失则启动失败                                                 |

## 3. 类设计

### 3.1 新增：`ProductDimensionProperties`

位置：`sbom-web/src/main/java/org/opensourceway/sbom/config/`。

读取配置项 `sbom.product.dimension-labels`，格式为逗号分隔的「规范名=显示名」，顺序即支持的维度顺序。沿用仓内现有的 `@Value` 写法。

```java
@Component
public class ProductDimensionProperties {
    @Value("${sbom.product.dimension-labels}")
    private String dimensionLabels;

    private Map<String, String> labels;   // 规范名 -> 显示名

    // 是否为受支持的维度名（15 个规范名或 5 个旧别名），用于白名单校验
    public boolean isSupported(String name);
    // 规范名对应的显示名，不支持时返回 null
    public String labelOf(String name);
    // 受支持的规范名列表，按配置顺序
    public List<String> supportedNames();
}
```

各环境资源文件中的默认值：

```properties
sbom.product.dimension-labels=productName=软件名,version=版本号,arch=系统架构,branch=分支,imageFormat=文件格式,imageType=镜像类型,platform=硬件平台,os=操作系统,language=编程语言,buildType=构建类型,buildFrom=构建来源,projectName=项目名,repoName=仓库名,torch_version=torch版本,py_version=python版本
```

### 3.2 修改：`SbomServiceImpl`

位置：`sbom-web/src/main/java/org/opensourceway/sbom/service/sbom/impl/`。

| 方法                               | 改动                                                                                                                                                                             |
| ---------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `validateProductType`              | 删除全覆盖校验；未知键改为按白名单判断；字典一致性校验跳过未配置的维度                                                                                                           |
| `normalizeAttributeAliases`        | 重写为 2.3 的并入规则；`ATTRIBUTE_ALIASES` 常量不变                                                                                                                              |
| `addProductInner`                  | 未配置的维度先创建再写字典值；返回本次是否创建了新维度                                                                                                                           |
| `addProduct`                       | `addProductInner` 返回创建了新维度时，注册事务提交后的回调，调用缓存清理。`addAndPublishProduct` 复用本方法落库（现状代码即调用 `addProduct`），回调单点注册即可覆盖两条建品链路 |
| 新增私有方法 `createProductConfig` | 组装并保存 `ProductConfig`，加入已加载的维度集合                                                                                                                                 |

类级 `@Transactional` 已存在，建品过程运行在同一事务内。

### 3.3 修改：`ProductConfigCache`

位置：`cache/src/main/java/org/opensourceway/sbom/cache/`。

```java
@CacheEvict(value = CacheConstants.PRODUCT_CONFIG_CACHE_NAME, allEntries = true)
public void evictProductConfigCache() {}
```

该缓存最多只保留一条记录，因此直接清空全部。方法由 `SbomServiceImpl` 跨 bean 调用，保证缓存注解生效。

### 3.4 修改：前端 `CompositionAnalysis/index.vue`

位置：`apps/web-openlibing/src/views/SbomManagement/CompositionAnalysis/`。

| 位置                  | 改动                                                                      |
| --------------------- | ------------------------------------------------------------------------- |
| `productTableColumns` | 动态维度列去掉 `disabled: true`，与「制品发布时间」等列一样可以勾选和排序 |
| 「依赖包数量」列      | 固定宽度由 150 收窄，初步设为 120                                         |
| 「License数量」列     | 固定宽度由 150 收窄，初步设为 145（表头多一个提示图标）                   |

列宽以表头刚好完整显示为准，包含排序箭头、提示图标和单元格两侧留白；开发时在浏览器中核对并调整这两个数值。用户手动拖动过列宽后，浏览器会保存拖动后的宽度，保存值优先于默认值。

### 3.5 类间关系

```text
ApigController → SbomServiceImpl.addProduct / addAndPublishProduct
                      │ validateProductType ──► ProductDimensionProperties（白名单、显示名）
                      │ addProductInner ──► ProductConfigRepository（保存新维度和字典值）
                      └─ 事务提交后 ──► ProductConfigCache.evictProductConfigCache
```

## 4. 数据模型设计

表结构没有变化，不需要迁移脚本。

| 对象                   | 变化                                                               |
| ---------------------- | ------------------------------------------------------------------ |
| `product_config`       | 新增行的来源增加：除直接改库外，建品时也会自动写入。已有行不受影响 |
| `product_config_value` | 行为不变：取值不在字典中时新增                                     |
| `product.attribute`    | 结构不变。不再要求包含该社区的全部维度键                           |

自动写入的行满足现有约束：`(name, product_type)` 唯一，`label` 和 `ord` 非空。

## 5. 性能设计

- 校验阶段增加的开销是对请求中的每个维度名做一次集合查询，可以忽略。
- 新增维度时的额外操作是保存一条 `product_config` 记录，只在社区首次使用某个维度时发生。
- 缓存清理后，下一次 `queryProductConfig` 请求会重新计算维度级联树，计算方式与缓存过期后的重建相同。

## 6. API 接口设计

没有新增接口，入参和出参结构不变。

### 6.1 `POST /apig-api/addProduct`、`POST /apig-api/addAndPublishProduct`

| 情况                                     | 现状 | 改后                         |
| ---------------------------------------- | ---- | ---------------------------- |
| 请求缺少该社区已配置的部分维度           | 报错 | 成功                         |
| 请求带有社区未配置、但在白名单内的规范名 | 报错 | 成功，并为该社区新增该维度   |
| 请求只带规范名，社区配置的是旧名         | 成功 | 不变                         |
| 请求带有白名单外的维度名                 | 报错 | 报错，文案调整               |
| 请求同时带有同一组新旧名                 | 报错 | 成功，只保留社区已配置的名字 |

错误文案：

| 场景           | 文案                                                  |
| -------------- | ----------------------------------------------------- |
| 维度名不受支持 | `unsupported attribute keys [%s], supported keys: %s` |

### 6.2 `GET /sbom-api/queryProductConfig`、`GET /internal-api/queryProductConfig`

接口定义不变。新增维度后，返回结果会立即包含新维度，不再有最多 45 分钟的延迟。

### 6.3 前端使用的接口

`queryProductFilterFields`、`queryProductListMultiFilter`、`exportProductList` 的定义不变。后端新增维度后，列表的列、筛选项和导出表头自动包含新维度。

## 7. 安全设计

- **输入校验**：维度名必须命中白名单，白名单由配置项维护。放开后可接受的维度名范围仍然是有限的，调用方不能写入任意键名。
- **保留键**：`productType` 不在白名单内，作为维度名传入时会被拒绝，不会覆盖制品所属社区。
- **注入风险**：维度名在列表查询中作为 JSON 参数传入，没有拼接进 SQL，本次改动不改变这一方式。配置项中的显示名只用于写入 `label` 列和前端展示。
- **鉴权**：接口的鉴权和权限逻辑不变。
- **敏感信息**：配置项中只有维度名和显示名，不包含敏感信息。
