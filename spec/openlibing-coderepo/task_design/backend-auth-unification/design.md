# Design: 后端服务鉴权统一方案

> 本文是后端服务鉴权统一方案的设计文档，内容自包含。方案由四部分组成：鉴权模式目标态（§1.2）、各维度概览（§1.3）、接口举例（§6.2）、按鉴权维度汇总的判定规则（§2）；另含两项手工配置变更：仓库级菜单切换为项目级（§2.6）、白名单接口的菜单归属调整（§2.7）。影响仓清单见 §1.5，发布设计见第 8 章，测试策略、实施顺序与风险、设计自检核对表见文末附录。

## 1. 方案设计

### 1.1 鉴权维度

平台后端服务鉴权分为三个维度、五个子维度：

- **菜单鉴权（A）**：按菜单授权判定用户能否使用某项功能。含两个子维度——横向菜单鉴权、权限组鉴权。
- **仓库级鉴权（B）**：以仓库为粒度判定。含两个子维度——仓库级菜单鉴权、仓库级范围鉴权。
- **白名单鉴权（C）**：按请求路径和方法决定接口要不要登录、放行到哪一步。

### 1.2 鉴权模式目标态

| #   | 鉴权维度   | 子维度         | 鉴权描述                                                             | 目标态接口                                        | 入参                                                               |
| --- | ---------- | -------------- | -------------------------------------------------------------------- | ------------------------------------------------- | ------------------------------------------------------------------ |
| A   | 菜单鉴权   | 横向菜单鉴权   | 判断用户能否在某个项目、产业或仓库下使用某项菜单功能                 | POST /internal-server/check-permissions framework | userId 必传 menuUrl 必传 projectId 、 productId 、 repoId 必传一个 |
|     |            | 权限组鉴权     | 判断用户在某个权限组内能否对指定 url 执行操作                        | POST /internal-server/perm-group/check framework  | userId 必传 permGroupId 必传 menuUrl 必传                          |
| B   | 仓库级鉴权 | 仓库级菜单鉴权 | 判断用户能否对某个仓库执行某项菜单操作                               | 暂不切换 仍为 coderepo 本地判定                   | userId 必传 menuUrl 必传 repoId 必传                               |
|     |            | 仓库级范围鉴权 | 算出用户在某项目（或跨项目）内能看到哪些仓库，供列表和导出做数据过滤 | 暂不切换 仍为 coderepo 本地判定                   | userId 必传 menuUrl 必传 projectId 可传                            |
| C   | 白名单鉴权 | —              | 按请求路径和方法决定这个接口要不要登录、放行到哪一步                 | — gateway 本地过滤器，不调 framework              | path 必传 httpMethod 必传                                          |

说明：

- 横向菜单鉴权的 `projectId` / `productId` / `repoId` 三者必传一个，由 framework 逐级反查归属。
- 仓库级菜单鉴权与仓库级范围鉴权的"暂不切换"为评审结论：仍由 coderepo 本地判定。
- 白名单鉴权由 gateway 本地过滤器实现，不调 framework。

### 1.3 各维度概览：现状、目标、涉及功能

| #   | 鉴权维度   | 子维度         | 现状                                   | 目标                                                   | 涉及哪些功能（举例）                                                                                                                  |
| --- | ---------- | -------------- | -------------------------------------- | ------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------- |
| A   | 菜单鉴权   | 横向菜单鉴权   | codecheck、cicd 均为各服务本地判定     | 迁移 切到 framework 的 check-permissions，替换本地判定 | codecheck 代码检查看板、门禁结果、代码度量、问题屏蔽的提交/撤销/转审 cicd PR、分支、标签、PR 评论、PR 看板、openUBMC 特性等项目级功能 |
|     |            | 权限组鉴权     | cicd 已复用 framework perm-group/check | 已复用 已调 framework 的 perm-group/check，不迁移      | 流水线绑定权限组后的组内操作权限校验（仅操作类接口感知）                                                                              |
| B   | 仓库级鉴权 | 仓库级菜单鉴权 | coderepo 本地判定                      | 暂不切换 评审决定暂不切换，仍为 coderepo 本地判定      | 仓库详情、仓库列表与筛选、分支列表、Tag 列表、仓库成员增删、仓库设置等对单个仓库的操作                                                |
|     |            | 仓库级范围鉴权 | coderepo 本地判定                      | 暂不切换 评审决定暂不切换，仍为 coderepo 本地判定      | 项目内：项目分支列表、项目 Tag 列表、分支导出、仓库列表导出 跨项目：代码仓运营视图的仓库/分支/Tag 列表及其筛选条件                    |
| C   | 白名单鉴权 | 白名单鉴权     | gateway 本地过滤器                     | 不迁移 留在 gateway，不属于各服务的鉴权范围            | 免登录可访问的路径、不需要用户信息的路径，按请求路径和请求方法匹配                                                                    |

### 1.4 本期范围

| 子维度           | 决策                                                                                      |
| ---------------- | ----------------------------------------------------------------------------------------- |
| 横向菜单鉴权     | **迁移**：codecheck、cicd 切到 framework 的 `check-permissions`，替换本地判定             |
| 权限组鉴权       | 已复用 framework，不迁移                                                                  |
| 仓库级菜单鉴权   | 暂不切换（评审决定），仍为 coderepo 本地判定                                              |
| 仓库级范围鉴权   | 暂不切换（评审决定），仍为 coderepo 本地判定                                              |
| 白名单鉴权       | 不迁移，留在 gateway                                                                      |
| `menuUrl` 动态化 | codecheck、coderepo、sbom 三个服务改为从 controller 动态获取；cicd 已是动态，不改（§2.5） |

另有手工配置变更两项（不改代码、不改表结构，只改数据）：

| 变更项                 | 决策                                                                                                         |
| ---------------------- | ------------------------------------------------------------------------------------------------------------ |
| 仓库级菜单级别调整     | 44 个仓库级菜单切为 `menu_project`（门禁检查 100446 保留仓库级），按"子菜单先于父菜单"的顺序手工执行（§2.6） |
| 白名单接口菜单归属调整 | codecheck 6 条白名单接口调整菜单归属 / 绑定普通用户（visitor），使仅持 visitor 的登录用户可访问（§2.7）      |

### 1.5 影响仓清单与跨仓交付物

| 仓                      | 结论           | 依据                                                                                                                                                                                      |
| ----------------------- | -------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| openlibing-codecheck    | 需代码改动     | `AuthUtils.checkPermission` 内部切 framework；controller / delegate 调用点改为动态取 URL；在既有 `OpenlibingFrameworkClient` 中新增 Feign 方法（§2.1、§2.5、§3）                          |
| openlibing-cicd         | 需代码改动     | `AuthInterceptor` 默认组判定切 framework；在既有 framework Feign 客户端中新增方法（§2.2、§3）                                                                                             |
| openlibing-coderepo     | 需代码改动     | `CommonService` 三个入口读 request 取 URL；13 个 service 文件的同步链路调用点不再传 URL（§2.5、§3）；鉴权判定逻辑不变                                                                     |
| openlibing-sbom         | 需代码改动     | `SbomController` 23 处内联 URL 改为动态获取（§2.5、§3）                                                                                                                                   |
| openlibing-framework    | 依赖但无需改动 | `check-permissions` 已存在且无改动；两项手工配置变更经其 `updateMenu` 与菜单管理界面执行（§2.6、§2.7）                                                                                    |
| openlibing-gateway      | 依赖但无需改动 | 白名单不动；gateway 读取 framework 的 `menu_info` / `menu_url_info` 并缓存到 Redis，菜单切级后随缓存刷新生效                                                                              |
| openlibing-common       | 依赖但无需改动 | 新增 Feign 调用经 `InternalAuthRequestInterceptor` 注入 `X-Internal-Token`；framework 生效的 `internal.auth.path-prefix` 含 `/internal-server/`，已覆盖 `check-permissions`，无需新增前缀 |
| openlibing-web 等前端仓 | 依赖但无需改动 | 无 HTTP 接口契约变化；菜单可见性由菜单级别数据决定，随缓存刷新生效                                                                                                                        |
| docs（插件文档仓）      | 不涉及         | 无 CI 插件改动                                                                                                                                                                            |

跨仓交付物：文档——openlibing-docs spec（本目录）；中间件——Redis 权限缓存刷新（见「8. 发布设计」）；Nacos / APIG / RabbitMQ / OBS / xxl-job 不涉及。

## 2. 实现逻辑设计

### 2.1 横向菜单鉴权：codecheck 判定规则

服务：codecheck（`AuthUtils.checkPermission` 约 49 处调用点，另有 controller 层 `checkProjectPermission` 约 48 处）→ `check-permissions`

| 序号 | 各服务现状                                     | 目标态                                                    | 改动点                                                                                          |
| ---- | ---------------------------------------------- | --------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| 1    | —                                              | 菜单授权角色包含 visitor → 放行                           | 新增 VISITOR 短路(影响 14 条 codecheck 接口)                                                    |
| 2    | 用户角色 = 系统管理员 → 放行                   | 用户角色 ∈ 平台级角色(type=system) + 拥有菜单权限 → 放行  | 放宽 平台级/通用级角色按 type 放行;系统管理员角色名改 type=system 且需菜单权限                  |
| 3    | —                                              | 用户角色 ∈ 产业级角色(type=product) + 拥有菜单权限 → 放行 | 新增 PRODUCT 分支——framework 反查项目归属产业,产业角色匹配即放行;本地产业角色用户被拒(行为变化) |
| 4    | 用户角色拥有菜单权限（不限角色类型）→ 放行     | 用户角色 ∈ 项目级角色(type=project) + 拥有菜单权限 → 放行 | 收紧 本地不限角色类型(仓库角色行按 Project_id 匹配可过)→ framework 仅认 type=project            |
| 5    | 仓库级角色行按 Project_id 匹配可过(类型不敏感) | —(framework 仅认 type=project,项目级场景 repoId 为空)     | 收紧 REPO 需 repoId                                                                             |
| 6    | —                                              | 通用菜单(general_config) → 放行                           | 新增 general_config 跳过                                                                        |

### 2.2 横向菜单鉴权：cicd 判定规则

服务：cicd（`hasPermission` 本地 SQL，三个调用点）→ `check-permissions`

| 序号 | 各服务现状                                     | 目标态                                                    | 改动点                                                                                                                                  |
| ---- | ---------------------------------------------- | --------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| 1    | —                                              | 菜单授权角色包含 visitor → 放行                           | 新增 VISITOR 短路生效——前提:菜单授权配置审计,私有接口菜单不绑定 visitor                                                                 |
| 2    | 用户角色 = 系统管理员 → 放行                   | 用户角色 ∈ 平台级角色(type=system) + 拥有菜单权限 → 放行  | 放宽 平台级/通用级角色按 type 放行;系统管理员角色名改 type=system 且需菜单权限                                                          |
| 3    | —                                              | 用户角色 ∈ 产业级角色(type=product) + 拥有菜单权限 → 放行 | 新增 PRODUCT 分支——framework 收到 projectId 后反查 productId,产业角色命中即放行;本地现状此类用户被拒(本地拒 → framework 放行的行为变化) |
| 4    | 用户角色拥有菜单权限（不限角色类型）→ 放行     | 用户角色 ∈ 项目级角色(type=project) + 拥有菜单权限 → 放行 | 收紧 本地不限角色类型 → framework 仅认 type=project                                                                                     |
| 5    | 仓库级角色行按 Project_id 匹配可过(类型不敏感) | —(framework 仅认 type=project,项目级场景 repoId 为空)     | 收紧 REPO 需 repoId                                                                                                                     |
| 6    | —                                              | 通用菜单(general_config) → 放行                           | 新增 general_config 跳过                                                                                                                |

**VISITOR 短路的前置条件**：菜单授权配置审计，私有接口菜单不绑定 visitor。

### 2.3 迁移后的行为变化

由 §2.1、§2.2 的改动点归纳：

| 方向 | 场景                                                                                               | 涉及服务        |
| ---- | -------------------------------------------------------------------------------------------------- | --------------- |
| 新增 | VISITOR 短路：菜单授权角色包含 visitor 即放行（codecheck 影响 14 条接口）                          | codecheck、cicd |
| 放宽 | 平台级/通用级角色按 type 放行；系统管理员角色名改为 type=system 且需菜单权限                       | codecheck、cicd |
| 新增 | PRODUCT 分支：framework 反查项目归属产业，产业角色匹配即放行；本地产业角色用户由拒变放（行为变化） | codecheck、cicd |
| 收紧 | 本地不限角色类型（仓库角色行按 project_id 匹配可过）→ framework 仅认 type=project                  | codecheck、cicd |
| 收紧 | REPO 需 repoId；项目级场景 repoId 为空，不命中                                                     | codecheck、cicd |
| 新增 | general_config 通用菜单跳过                                                                        | codecheck、cicd |

### 2.4 不切换部分的判定规则（保持现状）

**仓库级菜单鉴权**（coderepo `verifyPermissionsByProduct`，菜单锚点 + productId / projectId / repoId）

| 序号 | 各服务现状                                                | 目标态   | 改动点 |
| ---- | --------------------------------------------------------- | -------- | ------ |
| 1    | 菜单授权角色包含 visitor → 放行                           | 保持现状 | 不切换 |
| 2    | 用户角色 = 系统管理员 → 放行                              | 保持现状 | 不切换 |
| 3    | 用户角色 ∈ 产业级角色(type=product) + 拥有菜单权限 → 放行 | 保持现状 | 不切换 |
| 4    | 用户角色 ∈ 项目级角色(type=project) + 拥有菜单权限 → 放行 | 保持现状 | 不切换 |
| 5    | 用户角色 ∈ 仓库级角色(type=repo) + 拥有菜单权限 → 放行    | 保持现状 | 不切换 |
| 6    | —                                                         | 保持现状 | 不切换 |

**仓库级范围鉴权**（coderepo `resolveAccessibleRepoScope` / `verifyAndResolveRepoScope`）

| 序号 | 各服务现状                                               | 目标态   | 改动点 |
| ---- | -------------------------------------------------------- | -------- | ------ |
| 1    | 菜单授权角色包含 visitor → all                           | 保持现状 | 不切换 |
| 2    | 用户角色 = 系统管理员 → all                              | 保持现状 | 不切换 |
| 3    | 用户角色 ∈ 产业级角色(type=product) + 拥有菜单权限 → all | 保持现状 | 不切换 |
| 4    | 用户角色 ∈ 项目级角色(type=project) + 拥有菜单权限 → all | 保持现状 | 不切换 |
| 5    | 用户角色 ∈ 仓库级角色(type=repo) → repoId 并集           | 保持现状 | 不切换 |

**权限组鉴权**（cicd `AuthInterceptor` 三处调用，已复用 framework `perm-group/check`；permGroupId + menuUrl）

| 序号 | 各服务现状                                                        | 目标态   | 改动点 |
| ---- | ----------------------------------------------------------------- | -------- | ------ |
| 1    | 匿名 + 操作类 + 流水线已绑定权限组 → 401，提示登录                | 保持现状 | 不切换 |
| 2    | 已登录 + 公开仓 + 操作类 + 已绑定权限组 → 按组校验，组内无权 → 拒 | 保持     | 不切换 |
| 3    | 已登录 + 私有仓 + 操作类 + 已绑定权限组 → 按组校验，组内无权 → 拒 | 保持     | 一致   |
| 4    | 查看类、或流水线未绑定权限组 → 不走权限组，落存量菜单校验         | 保持     | 一致   |

**白名单鉴权**（gateway `AuthFilter` 读 `WhitelistProvider`）

| 序号 | 各服务现状                                                         | 目标态 | 改动点 |
| ---- | ------------------------------------------------------------------ | ------ | ------ |
| 1    | 免登录可访问的路径、不需要用户信息的路径，按请求路径和请求方法匹配 | 不动   | 无     |

### 2.5 `menuUrl` 通过 controller 动态获取

#### 现状对比

| 服务      | `menuUrl` 来源                                                               | 手写处数                      | 要不要改         |
| --------- | ---------------------------------------------------------------------------- | ----------------------------- | ---------------- |
| codecheck | controller 层前缀拼接（如 `PERMISSION_PREFIX + "audit"`）+ 字符串字面量      | 约 46 处                      | 要改             |
| coderepo  | `UrlConstant.*` 常量（43 个常量，值为写死的完整 URL），调用点全在 service 层 | 65 处引用，13 个 service 文件 | 要改             |
| sbom      | controller 内联字符串字面量 + 3 个 `PERMISSION_URL_*` 常量                   | 23 处内联 + 3 个常量          | 要改             |
| cicd      | 拦截器读取当前请求匹配的 URL 模式（带占位符的原始模式），再拼服务前缀        | 0                             | 不用改，已是动态 |

手写字符串与 `@RequestMapping` 路径重复维护：改路径需同步改字符串，漏改即匹配不到菜单、静默拒绝或误放行。

#### 目标态

三个服务统一改为与 cicd 相同的动态获取方式：读取当前请求匹配的 URL 模式（带占位符），拼上服务前缀与类级路径，传入鉴权。动态获取的 URL 必须与 `menu_url_info.menu_url` 的登记格式一致：带占位符、带服务前缀，占位符原样保留、不用实参替换。

#### 各服务的实施差异

| 服务      | 调用点位置                                                                                                                                                                                                                                                                                   | 实施方式                                                                                                                                                                                                                                                                                                                             |
| --------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| codecheck | 调用点以 service 层 delegate 为主：`RuleDelegateImpl`（14）、`SensitiveDelegateImpl`（8）、`RuleSetListImpl`（7）、`FulltaskDelegateImpl`（4）、`IgnoretreeDelegateImpl`（1）共约 34 处；controller 层 `checkProjectPermission` 约 48 处（11 个 controller 用 `PERMISSION_PREFIX` 前缀拼接） | controller 直接读 request；delegate 层由 controller 透传 request 或经 `RequestContextHolder` 获取。异步线程中 `RequestContextHolder` 取不到 request，须逐一确认是否在同步请求链路内                                                                                                                                                  |
| coderepo  | 全在 service 层（`RepoServiceImpl`、`CodeMetricsServiceImpl`、`RepoTagServiceImpl` 等 13 个文件），controller 不参与鉴权调用                                                                                                                                                                 | 在 `CommonService.verifyPermissionsByProduct` / `resolveAccessibleRepoScope` / `verifyAndResolveRepoScope` 三个入口内统一读取 request 并替换 url 实参，同步链路的调用方不再传 `UrlConstant.*`；不在同步请求链路的调用点（3 个 `SyncRepo*OperationLogWriter`、`SyncUserServiceImpl` 等）保留显式传 URL 的重载，继续使用 `UrlConstant` |
| sbom      | `SbomController` 23 处内联 + `SbomExportServiceImpl` 3 个常量                                                                                                                                                                                                                                | controller 直接读 request；`SbomExportServiceImpl` 为导出链路，须确认是否在同步请求内，否则保留显式传 URL                                                                                                                                                                                                                            |

sbom 的鉴权入参是 `productName` / `packageId`（`checkPermissionByProductName` / `checkPermissionByPackageId`），不用 projectId，动态化 URL 时不改变入参形态。

#### 对判定的影响

framework 按 `menuUrl` 精确匹配 `menu_url_info`（coderepo 为本地判定，同样按 URL 反查菜单）。动态获取结果若与登记格式不一致（缺服务前缀、占位符被替换为实参），将匹配不到菜单、直接拒绝。回归须覆盖每个迁移接口，验证动态 URL 能命中 `menu_url_info`。

#### 切换方式与常量类的处理

切换时用旧的手写 URL 作对照，比对动态值与原手写值，全部一致后再切换。

**URL 常量类保留，不删除。** coderepo 的 `UrlConstant`、codecheck 的 `PERMISSION_PREFIX`、sbom 的 `PERMISSION_URL_*` 在本期改造后继续保留：

- 不在同步请求链路的调用点（coderepo 的 3 个 `SyncRepo*OperationLogWriter`、`SyncUserServiceImpl` 等）仍需显式传入 URL，常量是它们的来源；
- 常量与 `menu_url_info` 的登记值一一对应，保留可作为动态值的对照基线，后续排查"匹配不到菜单"时用于核对；
- 常量类不再被同步链路的调用点引用，但本身不删、不改值。

### 2.6 仓库级菜单切换为项目级（手工配置变更）

本节为手工配置变更：不改代码、不改表结构，只改数据。鉴权判定逻辑不变（仓库级菜单鉴权仍由 coderepo 本地判定，见 §1.4），变的只是两类数据：菜单级别、角色绑定。

#### 机制

菜单级别（`menu_info.menu_level`）决定哪些层级的角色能绑定该菜单，级别从高到低：系统 `menu_system` > 产业 `menu_product` > 项目 `menu_project` > 仓库 `menu_repo` > 通用 `menu_general`。把菜单从 `menu_repo` 改为 `menu_project` 后，framework `MenuServiceImpl#updateMenu` 会自动删除该菜单上仓库级、通用级角色的绑定（`changeRole`），之后只有项目级及以上角色能访问；随后 `deleteAllUserPermission` 清理用户权限缓存。

#### 范围

仓库级菜单共 45 个，除「门禁检查」（100446，业务确认保留仓库级）外，其余 44 个全部切为 `menu_project`。这 44 个菜单的使用人群主要是仓库负责人、代码合并者、代码开发者，每个菜单当前都已绑定项目级角色，切换后不需要补齐角色。

#### 执行顺序：子菜单先于父菜单

`updateMenu` 有两道层级校验（规则：子菜单级别不能低于父菜单）：

1. `checkChildMenuLevel`：直接子菜单若仍为仓库级 / 通用级，父菜单不能升为项目级；
2. `getMenuLevel`：父菜单为项目 / 仓库 / 通用级时允许子菜单升为项目级，为系统 / 产业级时拒绝。

因此按「层级深度从深到浅」执行：切子级时父级仍是仓库级（允许），切父级时子级已是项目级（不阻断）。层级深度按清单内的父子关系计算，父菜单不在清单内记为第 1 层；深度分布为第 4 层 11 个、第 3 层 12 个、第 2 层 4 个、第 1 层 17 个。

前提：不在清单内的父菜单（100274、100115、100202）须为项目 / 仓库 / 通用级，否则无论顺序如何，`updateMenu` 都会以父级校验拒绝其子菜单升级，需先与业务确认处理方式。

#### 切换清单（按执行顺序）

| 切换顺序 | menu_id | menu_name              | identification              | parent_id | 层级深度 |
| -------- | ------- | ---------------------- | --------------------------- | --------- | -------- |
| 1        | 100038  | 查询分支信息           | `repo_branch_manage:query`  | 100034    | 4        |
| 2        | 100040  | 删除分支信息           | `repo_branch_manage:delete` | 100034    | 4        |
| 3        | 100129  | 编辑分支信息           | `repo_branch_manage:edit`   | 100034    | 4        |
| 4        | 100280  | 新建分支信息           | `repo_branch_manage:add`    | 100034    | 4        |
| 5        | 100084  | 查询仓库成员           | `repo_user_manage:query`    | 100083    | 4        |
| 6        | 100085  | 修改仓库成员           | `repo_user_manage:update`   | 100083    | 4        |
| 7        | 100086  | 删除仓库成员           | `repo_user_manage:delete`   | 100083    | 4        |
| 8        | 100087  | 新增仓库成员           | `repo_user_manage:add`      | 100083    | 4        |
| 9        | 100145  | 同步仓库成员           | `sync_openubmc_user`        | 100083    | 4        |
| 10       | 100146  | 获取角色下拉选         | `repo_user_role_select`     | 100083    | 4        |
| 11       | 101042  | 查询Tag信息            | `repo_tag_manage:query`     | 101041    | 4        |
| 12       | 100034  | 仓库分支管理           | `repo_branch_manage`        | 100033    | 3        |
| 13       | 100035  | 查询仓库信息           | `repo_manage:query`         | 100033    | 3        |
| 14       | 100037  | 修改仓库信息           | `repo_manage:update`        | 100033    | 3        |
| 15       | 100083  | 仓库成员管理           | `repo_user_manage`          | 100033    | 3        |
| 16       | 100128  | 删除仓库信息           | `repo_manage:delete`        | 100033    | 3        |
| 17       | 100141  | 判断项目是否为ubmc项目 | `check_ubmc_repo`           | 100033    | 3        |
| 18       | 100143  | 获取ubmc仓库资源列表   | `ubmc_resources`            | 100033    | 3        |
| 19       | 100203  | 获取组织仓库           | `owner_repo`                | 100033    | 3        |
| 20       | 100277  | 设置仓库webhook        | `repo_manage:webhook`       | 100033    | 3        |
| 21       | 101041  | 仓库Tag管理            | `repo_tag_manage`           | 100033    | 3        |
| 22       | 100586  | 屏蔽数据继承           | `ignored_extend`            | 100272    | 3        |
| 23       | 100715  | 忽略文件               | `ignore file`               | 100272    | 3        |
| 24       | 100270  | 规则集                 | `majun_rule`                | 100275    | 2        |
| 25       | 100271  | 防投毒规则集           | `majun_poisoning_rule`      | 100275    | 2        |
| 26       | 100272  | 检测中心               | `majun_inspection`          | 100275    | 2        |
| 27       | 100033  | 代码仓管理             | `repo_manage`               | 100276    | 2        |
| 28       | 100116  | 查询流水线             | `pipeline_list`             | 100115    | 1        |
| 29       | 100117  | 启动流水线             | `pipeline_run`              | 100115    | 1        |
| 30       | 100118  | 停止流水线             | `pipeline_stop`             | 100115    | 1        |
| 31       | 100134  | 流水线分组             | `pipeline_group`            | 100115    | 1        |
| 32       | 100149  | 重启流水线             | `pipeline_retry`            | 100115    | 1        |
| 33       | 100150  | 查询代码仓URL          | `repo_list`                 | 100115    | 1        |
| 34       | 100204  | 查询PR列表             | `prManage:list`             | 100202    | 1        |
| 35       | 100205  | 查询PR详情             | `prManage:detail`           | 100202    | 1        |
| 36       | 100206  | PR黄蓝协同操作         | `prManege:cross`            | 100202    | 1        |
| 37       | 100207  | 测试门禁状态修改       | `prManage:test`             | 100202    | 1        |
| 38       | 100208  | 更新PR状态             | `prManage:update`           | 100202    | 1        |
| 39       | 100209  | 合并PR                 | `prManage:merge`            | 100202    | 1        |
| 40       | 100223  | PR标签                 | `prManage:label`            | 100202    | 1        |
| 41       | 100224  | 更新标签               | `prManage:updateLabel`      | 100202    | 1        |
| 42       | 100874  | 多仓联合构建出包       | `multi_repo_build`          | 100202    | 1        |
| 43       | 100275  | CleanCode              | `CleanCode`                 | 100274    | 1        |
| 44       | 100276  | 代码仓管理服务         | `repo`                      | 100274    | 1        |

#### 执行步骤

手工执行，不依赖代码发布，不直接改库：

1. 执行前记录 44 个菜单当前的角色绑定（切换会删除仓库级 / 通用级绑定，便于需要回退时手工恢复），并确认不在清单内的父菜单（100274、100115、100202）为项目 / 仓库 / 通用级；
2. 按清单顺序逐条通过菜单管理界面（即 `updateMenu`）把菜单级别从 `menu_repo` 改为 `menu_project`；每条都由 `updateMenu` 完成层级校验、删除仓库级 / 通用级绑定、清理用户权限缓存；
3. 任一条被层级校验拒绝时停下排查，不要跳过：说明前序顺序有误，或该菜单下还有清单之外的仓库级 / 通用级子菜单，处理后再继续；
4. 全部完成后按附录 A.3 核对。

#### 对用户的影响

- 只持有仓库级角色、不持有项目级角色的用户：切换后无法再访问这 44 个菜单（仓库级绑定被删除），属预期收紧，执行前需业务确认并通知。
- 持有项目级及以上角色的用户：不受影响（项目级绑定保留）。
- 门禁检查（100446）及其仓库级绑定不变。

### 2.7 白名单接口的菜单归属调整（codecheck，手工配置变更）

本节同为手工配置变更：不改代码、不改表结构、不改动网关白名单（`whitelist_interface_info`），只调整菜单与 URL、角色之间的绑定数据。

#### 问题

网关白名单里有 28 条接口同时挂在菜单下（cicd 17 条、codecheck 11 条），未登录可直接访问。服务端鉴权按「URL → 菜单 → 角色 → 用户是否持有」判定：若某接口只挂在仓库级菜单下，只持有 visitor（普通用户）的登录用户菜单列表里没有它，登录后反而会被服务端鉴权拒绝——未登录能访问、登录后被拦。

framework `UserBasicServiceImpl#refreshUserPermissionCache` 给每个登录用户固定加 visitor，因此把接口放到绑定 visitor 的通用级菜单下即可对所有登录用户生效；codecheck 切到 framework 后，`check-permissions` 的 VISITOR 短路（§2.1 第 1 条）也据此命中。

#### 现状核对

- cicd 17 条：已全部挂在通用级菜单下并绑定普通用户，不需调整。
- codecheck 11 条：8 条已挂在通用级菜单并绑定普通用户，其中 3 条同时冗余挂在门禁检查下；其余 3 条未对普通用户开放。合计 6 条需要调整，见下表。

#### 调整清单

| #   | 接口                                                                        | 当前所属菜单                                                 | 普通用户当前可访问 | 调整动作                                                                                                                                 |
| --- | --------------------------------------------------------------------------- | ------------------------------------------------------------ | ------------------ | ---------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | `GET /openlibing-codecheck/ci-portal/v1/codecheck/full/task/issues/trend`   | 门禁检查（100446，仓库级）、全量查询代码检查report（通用级） | 是（经通用菜单）   | 从门禁检查中移除；保留在通用菜单「全量查询代码检查report」                                                                               |
| 2   | `POST /openlibing-codecheck/ci-portal/v1/codecheck/full/task/issues/report` | 同上                                                         | 是（经通用菜单）   | 同上                                                                                                                                     |
| 3   | `POST /openlibing-codecheck/ci-portal/v1/codecheck/inc/task/result/details` | 同上                                                         | 是（经通用菜单）   | 同上                                                                                                                                     |
| 4   | `POST /openlibing-codecheck/ci-portal/v2/grant/auth/problem/modify/example` | 门禁检查（100446，仓库级）                                   | 否                 | 从门禁检查中移除；单独新建一个通用级菜单挂载该接口，并给该菜单绑定普通用户（visitor）                                                    |
| 5   | `POST /openlibing-codecheck/ci-portal/excel/v1/summary/detail/export`       | 每日检查（通用级）                                           | 否                 | 从「每日检查」迁到「导出代码检查结果」菜单（通用级，已绑定普通用户，与 `excel/v1/summary/process` 同菜单）；不改动「每日检查」的角色绑定 |
| 6   | `GET /openlibing-codecheck/ci-portal/excel/v1/summary/status`               | 每日检查（通用级）                                           | 否                 | 同上                                                                                                                                     |

「普通用户当前可访问」按接口所在菜单当前绑定的角色是否含普通用户（general 级 visitor）判定。其余 5 条 codecheck 白名单接口（`excel/v1/mrRules/set/export`、`excel/v1/summary/process`、`v1/codecheck/event/task/issues/report`、`v1/codecheck/getDetailNum`、`v1/event/codecheck/task`）已挂在通用级菜单并绑定普通用户，不需调整。

#### 执行方式

手工在菜单管理中操作，不依赖代码发布：

1. 门禁检查（100446）下移除第 1–4 条接口的 URL 绑定；
2. 新建一个通用级菜单（`menu_general`，挂在通用菜单目录下，父菜单须为通用级）挂载第 4 条接口，菜单名建议取接口语义（如「问题修改建议示例」），并绑定角色 visitor；
3. 把第 5、6 条接口的 URL 映射从「每日检查」迁到「导出代码检查结果」菜单（该菜单已绑定 visitor，无需改绑定；「每日检查」的绑定保持不变）；
4. 刷新菜单缓存与用户权限缓存。

#### 影响与注意

- 网关白名单不变，未登录访问不受影响；仓库级用户每人固定持有 visitor，不受影响。
- 不给「每日检查」菜单补绑 visitor：该绑定会作用于菜单下**全部**接口，存在越权风险；两条导出接口改为迁到已绑定 visitor 的「导出代码检查结果」菜单（与 `excel/v1/summary/process` 同菜单），「每日检查」下其他接口的权限不变。
- 第 4 条的新建菜单为通用级，父菜单须为通用级，否则不满足「子菜单级别不能低于父菜单」的校验。

## 3. 类设计

| 服务              | 现有类 / 方法                                                                                                    | 改动                                                                                                                                                   |
| ----------------- | ---------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| codecheck         | `AuthUtils#checkPermission(url, projectId, userId)`                                                              | 签名不变，内部改为调 framework `check-permissions`；约 49 处调用点无需改签名                                                                           |
| codecheck         | 各 controller 的 `checkProjectPermission`                                                                        | `url` 改为从 controller 动态获取（§2.5）；`PERMISSION_PREFIX` 常量保留不删                                                                             |
| coderepo          | `CommonService#verifyPermissionsByProduct` / `resolveAccessibleRepoScope` / `verifyAndResolveRepoScope` 三个入口 | url 实参改为入口内统一读取 request（§2.5），同步链路的调用方不再传 `UrlConstant.*`；`UrlConstant` 常量类保留不删；鉴权本身仍为本地判定，不切 framework |
| sbom              | `SbomController` 各方法的 `authService.checkPermissionBy*` 调用                                                  | url 实参改为从 controller 动态获取（§2.5）；`PERMISSION_URL_*` 常量保留不删；鉴权已调 framework，不切                                                  |
| cicd              | `AuthInterceptor` 默认组菜单判定                                                                                 | 在既有 framework Feign 客户端中新增 `check-permissions` 方法，改为调 framework，替换 `hasPermission` 本地 SQL；权限组分支不动；`menuUrl` 已是动态获取  |
| framework         | `check-permissions`、`perm-group/check`                                                                          | 无改动                                                                                                                                                 |
| gateway           | `AuthFilter` / `WhitelistProvider`                                                                               | 无改动                                                                                                                                                 |
| openlibing-common | `InternalAuthRequestInterceptor`                                                                                 | 无改动：新增 Feign 调用经其注入 `X-Internal-Token`；framework 生效的 `internal.auth.path-prefix` 含 `/internal-server/`，已覆盖 `check-permissions`    |

## 4. 数据模型设计

本方案不新增表、不修改表结构。代码只读依赖下列既有表；其中 §2.6、§2.7 两项手工配置变更会改写标注为「手工变更」的内容：

| 表                             | 用途                                                          | 本方案关系                                                                                                                                                                    |
| ------------------------------ | ------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `user_role_info`               | 用户角色行                                                    | 只读；framework 判定依据                                                                                                                                                      |
| `menu_url_info`                | 菜单与 URL 映射                                               | 只读；framework 按 `menuUrl` 反查菜单。手工变更（§2.7）：移除门禁检查下 4 条接口的映射；2 条导出接口的映射从「每日检查」迁到「导出代码检查结果」；新建通用菜单后新增 1 条映射 |
| `role_permission_manager`      | 角色—菜单授权                                                 | 代码只读。手工变更：§2.6 切换时由 `updateMenu` 删除 44 个菜单上仓库级 / 通用级绑定；§2.7 给新建通用菜单绑定 visitor（「导出代码检查结果」已有 visitor 绑定，不改）            |
| `role_info` / `role_type_info` | 角色及角色类型（system / product / project / repo / general） | 只读                                                                                                                                                                          |
| `menu_info`                    | 菜单及级别（`menu_level`）                                    | 手工变更（§2.6）：44 个菜单 `menu_level` 由 `menu_repo` 改为 `menu_project`；§2.7 新建 1 个通用级菜单                                                                         |
| `whitelist_interface_info`     | 白名单接口                                                    | 不动                                                                                                                                                                          |

## 5. 性能设计

| 项                 | 现状                                             | 迁移后                                                                                                                                                                                                                                                                                                                                        |
| ------------------ | ------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 判定路径           | 各服务本地 SQL                                   | 一次 Feign 调用 framework                                                                                                                                                                                                                                                                                                                     |
| 失败语义           | 本地判定                                         | 调用失败按拒绝处理（fail-closed），拒绝结果不缓存                                                                                                                                                                                                                                                                                             |
| 缓存失效           | —                                                | 菜单授权变更后需刷新菜单缓存与用户权限缓存                                                                                                                                                                                                                                                                                                    |
| Feign 超时         | 本地判定                                         | 沿用各服务既有 Feign 短超时配置（连接 / 读取超时取现有值，不新增配置项）；超时按拒绝处理                                                                                                                                                                                                                                                      |
| framework 负载增量 | framework 不参与 codecheck / cicd 的横向菜单鉴权 | codecheck 约 49 处、cicd 3 处鉴权调用点，每次业务请求新增一次 Feign 判定，调用量与业务请求同量级（非新增流量）。framework prod 为 2 副本、无 HPA，近 7 天 CPU 峰值约 7%、内存峰值约 67%（性能基线为 2026-11-02 快照），增量主要是轻量判定，预计在现有 limits 内；灰度期须观察 framework 内存与 Feign 失败率，流量基线（QPS / RT）在灰度期采集 |
| 判定结果缓存       | 本地 SQL                                         | 调用方不新增鉴权结果缓存；framework 侧沿用其既有菜单 / 权限缓存                                                                                                                                                                                                                                                                               |

## 6. API 接口设计

### 6.1 目标态接口（framework，已有，无改动）

**`POST /internal-server/check-permissions`** — 横向菜单鉴权

| 入参                                 | 必填   | 说明                                                                                                        |
| ------------------------------------ | ------ | ----------------------------------------------------------------------------------------------------------- |
| `userId`                             | 是     | 用户 id                                                                                                     |
| `menuUrl`                            | 是     | 菜单请求路径；由 controller 的 `@RequestMapping` 动态获取（带占位符的原始模式 + 服务前缀），不手写。见 §2.5 |
| `projectId` / `productId` / `repoId` | 三选一 | 传其一，framework 逐级反查归属                                                                              |

**`POST /internal-server/perm-group/check`** — 权限组鉴权（cicd 已复用）

| 入参          | 必填 |
| ------------- | ---- |
| `userId`      | 是   |
| `permGroupId` | 是   |
| `menuUrl`     | 是   |

### 6.2 被鉴权的业务接口

#### 横向菜单鉴权（4 条）

| 涉及服务  | 接口                                                                       | 说明                       |
| --------- | -------------------------------------------------------------------------- | -------------------------- |
| codecheck | POST /openlibing-codecheck/ci-portal/v1/codecheck/full/task/result/summary | 查询每日检查明细           |
| codecheck | GET /openlibing-codecheck/ci-portal/shield/applyAuditNumber                | 查询我的申请和待我审核数量 |
| cicd      | POST /openlibing-cicd/project/{projectId}/pr/comments/all                  | 查询 PR 评论列表           |
| cicd      | GET /openlibing-cicd/project/{projectId}/branch                            | 分支列表                   |

#### 权限组鉴权（3 条）

| 涉及服务 | 接口                                         | 说明           |
| -------- | -------------------------------------------- | -------------- |
| cicd     | POST /openlibing-cicd/project/pipeline/run   | 启动流水线     |
| cicd     | POST /openlibing-cicd/project/pipeline/retry | 重新运行流水线 |
| cicd     | POST /openlibing-cicd/project/pipeline/stop  | 停止流水线     |

#### 仓库级菜单鉴权（2 条）

| 涉及服务 | 接口                                              | 说明         |
| -------- | ------------------------------------------------- | ------------ |
| coderepo | POST /openlibing-coderepo/repo/query-repo-info    | 仓库详情     |
| coderepo | POST /openlibing-coderepo/repo/user/add-repo-user | 新增仓库成员 |

#### 仓库级范围鉴权（2 条）

| 涉及服务 | 接口                                                  | 说明                     |
| -------- | ----------------------------------------------------- | ------------------------ |
| coderepo | POST /openlibing-coderepo/repo/operation/repo-list    | 运营视图仓库列表，跨项目 |
| coderepo | POST /openlibing-coderepo/branch/query-project-branch | 项目分支列表，项目内     |

#### 豁免登录（25 条）

| 涉及服务             | 接口                                             | 说明                                       |
| -------------------- | ------------------------------------------------ | ------------------------------------------ |
| openlibing-gateway   | GET /oauth2/authorization/plugin/openubmc        | 重定向到 OpenUBMC 授权页发起插件登录       |
| openlibing-gateway   | GET /oauth2/authorization/callback/github        | 处理 GitHub 授权回调完成登录或绑定         |
| openlibing-gateway   | POST /login/gitee/account                        | 用 Gitee 账号密码登录换取平台令牌          |
| openlibing-gateway   | GET /oauth2/authorization/                       | 重定向到各平台授权页发起登录的总入口       |
| openlibing-gateway   | GET /oauth2/authorization/plugin/uniportal       | 重定向到 UniPortal 授权页发起插件登录      |
| openlibing-gateway   | POST /plugin/get/access/token/by/refresh/token   | 凭刷新令牌换取插件访问令牌                 |
| openlibing-gateway   | GET /health-check                                | 健康检查探活并返回网关存活状态             |
| openlibing-framework | GET /openlibing-framework/health-check           | 检查 framework 服务健康状态，正常时返回 ok |
| openlibing-gateway   | GET /oauth2/authorization/github                 | 重定向到 GitHub 授权页发起登录             |
| openlibing-gateway   | GET /oauth2/authorization/plugin/github          | 重定向到 GitHub 授权页发起插件登录         |
| openlibing-gateway   | GET /oauth2/authorization/callback/uniportal     | 处理 UniPortal 授权回调完成登录或绑定      |
| openlibing-gateway   | GET /oauth2/authorization/plugin/gitee           | 重定向到 Gitee 授权页发起插件登录          |
| openlibing-gateway   | POST /plugin/get/access/token                    | 凭授权码换取插件访问令牌                   |
| openlibing-framework | POST /openlibing-framework/privacy/profile/agree | 记录用户对隐私条款的同意状态               |
| openlibing-gateway   | GET /oauth2/authorization/gitee                  | 重定向到 Gitee 授权页发起登录              |
| openlibing-gateway   | GET /oauth2/authorization/uniportal              | 重定向到 UniPortal 授权页发起登录          |
| openlibing-gateway   | GET /oauth2/authorization/callback/gitcode       | 处理 GitCode 授权回调完成登录或绑定        |
| openlibing-gateway   | POST /login/gitcode/token                        | 用 GitCode 个人访问令牌登录换取平台令牌    |
| openlibing-gateway   | GET /middleware                                  | 中间件健康检查探活（网关侧未定位到映射）   |
| openlibing-gateway   | GET /oauth2/authorization/gitcode                | 重定向到 GitCode 授权页发起登录            |
| openlibing-gateway   | GET /oauth2/authorization/openubmc               | 重定向到 OpenUBMC 授权页发起登录           |
| openlibing-gateway   | GET /oauth2/authorization/callback/openubmc      | 处理 OpenUBMC 授权回调完成登录或绑定       |
| openlibing-gateway   | GET /oauth2/authorization/callback/gitee         | 处理 Gitee 授权回调完成登录或绑定          |
| openlibing-gateway   | GET /privacy/cookie/consent                      | 记录 Cookie 同意状态（网关侧未定位到映射） |
| openlibing-gateway   | GET /oauth2/authorization/plugin/gitcode         | 重定向到 GitCode 授权页发起插件登录        |

#### 无认证可访问（40 条）

| 涉及服务               | 接口                                                                       | 说明                                       |
| ---------------------- | -------------------------------------------------------------------------- | ------------------------------------------ |
| openlibing-codecheck   | POST /openlibing-codecheck/ci-portal/excel/v1/mrRules/set/export           | 按项目导出多语言门禁规则集文件             |
| openlibing-anti-poison | POST /openlibing-anti-poison/shield/get-pr-result-details                  | 查询 PR 门禁扫描的防投毒问题详情           |
| openlibing-sca         | POST /openlibing-sca/review/file/review/history                            | 查询指定文件的审核历史记录                 |
| openlibing-codecheck   | POST /openlibing-codecheck/ci-portal/v1/codecheck/inc/task/result/details  | 按摘要 id 查询每日检查代码问题详情         |
| openlibing-cicd        | GET /openlibing-cicd/project/pipeline/test-report                          | 查询流水线测试用例结果报告                 |
| openlibing-codecheck   | GET /openlibing-codecheck/ci-portal/v1/codecheck/getDetailNum              | 统计检查任务概览的各类问题数量             |
| openlibing-codecheck   | POST /openlibing-codecheck/ci-portal/excel/v1/summary/detail/export        | 导出全量检查的代码问题明细表格             |
| openlibing-cicd        | GET /openlibing-cicd/project/pipeline/detailInfo                           | 获取流水线配置详情                         |
| openlibing-cicd        | POST /openlibing-cicd/project/pipeline/sched-log/export                    | 导出流水线调度日志                         |
| openlibing-cicd        | GET /openlibing-cicd/project/pipeline/obs-product                          | 获取流水线任务分析结果与 OBS 产物          |
| openlibing-cicd        | POST /openlibing-cicd/project/pipeline/exec-log/export                     | 导出流水线执行日志                         |
| openlibing-cicd        | GET /openlibing-cicd/project/pipeline/pipeline-run/detail                  | 获取流水线运行详情                         |
| openlibing-anti-poison | GET /openlibing-anti-poison/shield/getPRScanResultByScanId                 | 按扫描 ID 查询 PR 门禁防投毒检查结果       |
| openlibing-cicd        | POST /openlibing-cicd/project/pipeline/logs                                | 获取流水线调度日志                         |
| openlibing-codecheck   | POST /openlibing-codecheck/ci-portal/v1/codecheck/full/task/issues/report  | 查询版本级代码问题页面左侧概览             |
| openlibing-cicd        | POST /openlibing-cicd/project/pipeline/exec-log                            | 获取流水线执行日志                         |
| openlibing-codecheck   | GET /openlibing-codecheck/ci-portal/v1/codecheck/full/task/issues/trend    | 按任务 id 查询全量检查问题趋势             |
| openlibing-codecheck   | POST /openlibing-codecheck/ci-portal/v1/codecheck/event/task/issues/report | 查询事件级代码问题页面左侧概览             |
| openlibing-sca         | GET /openlibing-sca/open/scan/scanIssue/countPR                            | 统计 PR 扫描中已确认的问题数量             |
| openlibing-cicd        | GET /openlibing-cicd/project/pipeline/list-runtime-vars                    | 获取流水线执行参数                         |
| openlibing-codecheck   | POST /openlibing-codecheck/ci-portal/v1/event/codecheck/task               | 按门禁标识查询门禁代码问题详情             |
| openlibing-sca         | GET /openlibing-sca/open/scan/getReposContents                             | 获取扫描仓库指定路径下的文件内容           |
| openlibing-sca         | GET /openlibing-sca/open/person/scan/id                                    | 按扫描 ID 查询 PR 扫描任务详情             |
| openlibing-cicd        | POST /openlibing-cicd/project/pipeline/queuedPipeline                      | 获取流水线排队记录                         |
| openlibing-cicd        | POST /openlibing-cicd/project/pipeline/build-log/export                    | 导出构建任务日志                           |
| openlibing-codecheck   | POST /openlibing-codecheck/ci-portal/v2/grant/auth/problem/modify/example  | 按规则名称查询问题的修改建议示例           |
| openlibing-sca         | POST /openlibing-sca/open/scan/scanIssue/query                             | 按条件查询扫描问题列表，支持文件名模糊搜索 |
| openlibing-cicd        | GET /openlibing-cicd/project/pipeline/flow                                 | 获取构建记录列表                           |
| openlibing-codecheck   | GET /openlibing-codecheck/ci-portal/excel/v1/summary/status                | 查询检查结果的表格导出状态                 |
| openlibing-cicd        | POST /openlibing-cicd/project/pipeline/codecheck-result-url                | 从执行日志中获取代码检查任务报告链接       |
| openlibing-sca         | GET /openlibing-sca/open/scan/id                                           | 按扫描 ID 查询所属社区和代码仓信息         |
| openlibing-codecheck   | GET /openlibing-codecheck/ci-portal/excel/v1/summary/process               | 触发检查结果的表格导出任务                 |
| openlibing-cicd        | GET /openlibing-cicd/project/pipeline/pre-commit                           | 按运行 ID 查询预提交检查记录               |
| openlibing-cicd        | POST /openlibing-cicd/project/pipeline/obs-product                         | 重试 OBS 产物解析                          |
| openlibing-cicd        | POST /openlibing-cicd/project/pipeline/pipeline-run/list                   | 获取流水线运行列表                         |
| openlibing-framework   | GET /openlibing-framework/export/download-url                              | 获取导出文件有效期一小时的临时下载链接     |
| openlibing-sca         | GET /openlibing-sca/open/scan/showFileHash                                 | 按文件哈希值在线查看开源文件内容           |
| openlibing-cicd        | GET /openlibing-cicd/project/pipeline/build/log                            | 获取子任务构建日志                         |
| openlibing-framework   | GET /openlibing-framework/export/detail                                    | 按任务 ID 查询导出任务记录详情             |
| openlibing-anti-poison | POST /openlibing-anti-poison/shield/get-scan-pr-report                     | 查询门禁扫描详情页左侧筛选项列表           |

#### 无用户信息（4 条）

| 涉及服务           | 接口                                  | 说明                                                |
| ------------------ | ------------------------------------- | --------------------------------------------------- |
| openlibing-gateway | POST /user/save-three-party-user-info | 保存三方平台用户信息                                |
| openlibing-gateway | GET /user/check-account-bind          | 校验三方账号是否已绑定并签发登录态                  |
| openlibing-gateway | GET /user/check-verification-code     | 校验邮箱验证码并重新签发登录凭证（代码注解为 POST） |
| openlibing-gateway | GET /user/enter-identity              | 录入待绑定邮箱并发送验证码（代码注解为 POST）       |

#### 三标记并存（2 条）

| 涉及服务                    | 接口                                                                         | 说明                                         |
| --------------------------- | ---------------------------------------------------------------------------- | -------------------------------------------- |
| openlibing-platform-release | POST /openlibing-platform-release/publish/externalInterface/virusScan/result | 按任务 ID 查询病毒扫描结果（代码注解为 GET） |
| openlibing-platform-release | POST /openlibing-platform-release/publish/externalInterface/virusScan/submit | 提交外部病毒扫描任务并返回任务 ID            |

## 7. 安全设计

### 7.1 鉴权

- **VISITOR 短路**：framework `check-permissions` 存在 visitor 放行分支，且该接口没有关闭此分支的参数；每个登录用户固定持有 visitor，迁移后若目标菜单授权给了 visitor，所有登录用户（含仅持 visitor 的普通用户）均可访问。上线前必须审计菜单授权配置，确认私有接口菜单未绑定 visitor（§2.2 前置条件）。
- **fail-closed**：Feign 调用 framework 失败按拒绝处理，不降级放行。
- **行为变化确认**：§2.3 中的放宽与收紧影响真实用户，上线前需逐项确认。
- **仓库级菜单切项目级**：切换会删除仓库级、通用级角色绑定，仅持仓库级角色的用户将失去这 44 个菜单的访问权（预期收紧，需业务确认并通知）；门禁检查保留仓库级，绑定不变（§2.6）。
- **白名单接口放开给 visitor**：§2.7 的调整使仅持 visitor 的登录用户可访问对应接口（经 VISITOR 短路命中）；两条导出接口通过迁到已绑定 visitor 的「导出代码检查结果」菜单放开，不给「每日检查」补绑 visitor，避免对该菜单下其他接口越权。
- **内部调用鉴权**：新增 Feign 调用经 common `InternalAuthRequestInterceptor` 携带 `X-Internal-Token`，framework 侧 `InternalAuthFilter` 按 `/internal-server/` 前缀校验；无需新增前缀（见 §1.5）。

### 7.2 敏感信息

本次不涉及：不新增令牌、密钥、用户源码等敏感数据的采集、传输与日志输出；`menuUrl`、`userId`、`projectId` 等鉴权入参不属于敏感数据。

### 7.3 硬编码

- 鉴权用 `menuUrl` 由手写字符串 / 常量改为 controller 动态获取，消除与 `@RequestMapping` 的重复维护（§2.5）；动态值须与 `menu_url_info.menu_url` 登记格式一致，切换前逐调用点比对。
- URL 常量类（coderepo `UrlConstant`、codecheck `PERMISSION_PREFIX`、sbom `PERMISSION_URL_*`）保留不删、不改值：非同步请求链路的调用点仍需显式传入 URL，常量同时作为动态值的对照基线。
- 不新增任何硬编码凭证、地址或环境信息。

### 7.4 审计日志

本次不涉及：不新增或变更写操作接口，无需接入 `X-Operation-Log` 操作日志；两项手工配置变更在菜单管理界面执行，执行人按 §2.6 执行步骤第 1 条留存切换前的角色绑定记录。

## 8. 发布设计

| 发布项                                          | 变更内容                                                                                                                                                       | 变更原因                                               |
| ----------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------ |
| 服务发布                                        | codecheck、cicd、coderepo、sbom 四个服务随各自业务 PR 发版；framework、gateway 不发版                                                                          | 四个服务有代码改动，framework / gateway 无代码改动     |
| 发布顺序与灰度                                  | coderepo、sbom（URL 动态化，鉴权判定不变）可独立灰度；codecheck 先于 cicd 切 framework；每步观察被拒日志与 Feign 失败率                                        | 鉴权行为变化集中在 codecheck / cicd，分开灰度便于定位  |
| 手工配置变更（§2.7）                            | 菜单管理界面完成 6 条白名单接口的菜单归属调整（含 2 条导出接口迁到「导出代码检查结果」），随后刷新菜单缓存与用户权限缓存；与上线前审计同期执行，不依赖代码发布 | 使仅持 visitor 的登录用户可访问白名单接口              |
| 手工配置变更（§2.6）                            | 菜单管理界面按清单顺序逐条 `updateMenu` 把 44 个菜单切为 `menu_project`，每条由 `updateMenu` 自动清理用户权限缓存；独立排期                                    | 仓库级菜单升级为项目级；无需发版                       |
| 缓存                                            | 发布后刷新 Redis：`userIdMenuUrls:*`（gateway 鉴权缓存）、`USER_PERMISSION_*`（framework 页面初始化缓存）                                                      | 菜单授权 / 级别变更后旧权限缓存最长残留 24 小时（TTL） |
| 告警与日志                                      | 灰度期监控 codecheck / cicd 调 framework `check-permissions` 的 Feign 失败率与 framework 内存（prod 无 HPA，内存峰值约 67%）                                   | framework 成为鉴权单点，fail-closed 下失败即拒绝       |
| Nacos 配置                                      | 本次不涉及（Feign 超时沿用各服务既有短超时配置，不新增配置键）                                                                                                 | —                                                      |
| 数据库（Liquibase / 人工迁移 SQL / 运行期语句） | 本次不涉及：无表结构变更、无迁移 SQL、不新增运行期 DDL / DML                                                                                                   | 手工配置变更经菜单管理界面执行，不直接改库             |
| XXL-JOB / RabbitMQ / OBS / APIG / CCE 工作负载  | 本次不涉及                                                                                                                                                     | —                                                      |
| 插件 tag / docs 仓文档                          | 本次不涉及（无 CI 插件改动）                                                                                                                                   | —                                                      |

## 附录 A 测试策略

### A.1 回归重点

按 §2.3 行为变化清单，对 codecheck、cicd 各覆盖以下用户画像：

| 画像                                    | 预期                                           |
| --------------------------------------- | ---------------------------------------------- |
| admin / 平台级角色（type=system）       | 放行                                           |
| 产业级角色，匹配项目归属产业            | 放行（迁移前被拒）                             |
| 项目级角色，`project_id` 匹配           | 放行                                           |
| 仓库级角色行，项目级场景（repoId 为空） | 拒（迁移前按 project_id 可过）                 |
| 菜单绑定 visitor                        | 放行（需确认是否预期）                         |
| 通用菜单 general_config                 | 放行                                           |
| framework 不可用                        | 拒（fail-closed）                              |
| 每个迁移接口的动态 `menuUrl`            | 能命中 `menu_url_info`，与原手写值一致（§2.5） |

### A.2 不切换部分

coderepo 仓库级鉴权、cicd 权限组、gateway 白名单做冒烟回归，确认行为未变。

### A.3 手工配置变更核对

手工变更完成后，在菜单管理界面逐项核对：

| 项                      | 预期                                                        |
| ----------------------- | ----------------------------------------------------------- |
| 44 个菜单级别           | 全部 `menu_project`；门禁检查（100446）仍为 `menu_repo`     |
| 仓库级 / 通用级绑定     | 44 个菜单上不再存在仓库级 / 通用级角色绑定                  |
| 层级不变量              | 44 个菜单的父级均非系统 / 产业级，直接子级均非仓库 / 通用级 |
| 仅持仓库级角色的用户    | 访问 44 个菜单内接口被拒                                    |
| 仅持 visitor 的登录用户 | 调用 §2.7 的 6 条接口成功；未登录仍经网关白名单放行         |
| 仓库级用户              | 调用 §2.7 的 6 条接口不受影响                               |

## 附录 B 实施顺序与风险

| 步骤 | 内容                                                                                     | 闸门                                 |
| ---- | ---------------------------------------------------------------------------------------- | ------------------------------------ |
| 1    | 菜单授权配置审计（visitor 绑定、私有接口）                                               | 审计清单确认                         |
| 2    | 手工：§2.7 白名单接口菜单归属调整（与审计同期，不依赖代码发布）                          | 6 条调整完成，缓存已刷新             |
| 3    | codecheck、coderepo、sbom `menuUrl` 改为动态获取，比对与原手写值一致                     | 全部一致                             |
| 4    | codecheck `AuthUtils.checkPermission` 切 framework，回归附录 A.1                         | 画像回归通过                         |
| 5    | cicd `AuthInterceptor` 默认组判定切 framework，回归附录 A.1                              | 画像回归通过                         |
| 6    | 刷新菜单缓存与用户权限缓存                                                               | 缓存刷新完成                         |
| 7    | 灰度观察，重点看被拒日志中的仓库级角色用户                                               | 无异常放量                           |
| 8    | 手工：§2.6 仓库级菜单切项目级（独立于代码发布，可单独排期；按清单顺序逐条 `updateMenu`） | 44 个菜单切换完成、附录 A.3 核对通过 |

**风险**：VISITOR 短路导致私有接口暴露（靠步骤 1 兜底）；仓库级角色用户被收紧（需业务确认）；framework 成为鉴权单点（fail-closed，需监控 Feign 失败率）；§2.6 未按"子菜单先于父菜单"执行会被 `updateMenu` 层级校验拒绝；§2.7 两条导出接口迁移后依赖「导出代码检查结果」菜单的既有 visitor 绑定，不得改为给「每日检查」补绑 visitor（会放开该菜单下全部接口）。

## 附录 C 设计自检核对表

| 检查项                    | 结论   | 依据或原因                                                                                                                           |
| ------------------------- | ------ | ------------------------------------------------------------------------------------------------------------------------------------ |
| 0 架构与跨仓影响面        | 符合   | 见 §1.5：codecheck / cicd / coderepo / sbom 需代码改动；framework / gateway / common 依赖但无需改动                                  |
| 0.3.1 团队维护边界        | 符合   | 代码改动均在 codecheck / cicd / coderepo / sbom（本组维护）；framework / gateway / common 为共同维护框架仓且无改动；口径已与用户确认 |
| 0.4.1 Feign 内部鉴权前缀  | 符合   | 新增调用 `/internal-server/check-permissions`，framework 生效前缀含 `/internal-server/`，无需新增前缀（§1.5、§7.1）                  |
| 0.8 性能容量基线          | 符合   | 见 §5：framework 无 HPA、内存峰值约 67%，负载增量评估与灰度观察项已列                                                                |
| 1 筛选能力分级            | 不适用 | 本需求不新增列表 / 筛选能力                                                                                                          |
| 2 分页与排序契约          | 不适用 | 无列表接口变更                                                                                                                       |
| 3 二级页面链接直达        | 不适用 | 无页面改动                                                                                                                           |
| 4 接口精简与复用          | 符合   | 复用 framework 既有 `check-permissions`，不新增 HTTP 接口                                                                            |
| 5 数据变更批量支持        | 不适用 | 无数据变更接口                                                                                                                       |
| 6 网关注入身份参数        | 符合   | `userId` 仍由 gateway 从 Cookie 解析注入，鉴权只用注入值；`check-permissions` 入参 `userId` 来自注入值                               |
| 7 主键与 ID 契约          | 不适用 | 不新增表 / 字段                                                                                                                      |
| 8 表结构与索引            | 不适用 | 不新增表 / 索引                                                                                                                      |
| 9 新字段存量取值          | 不适用 | 不新增字段                                                                                                                           |
| 10 可扩展性               | 符合   | URL 常量类保留作对照基线；Feign 客户端只新增方法，向后兼容                                                                           |
| 11 筛选与展示口径一致     | 不适用 | 无列表接口                                                                                                                           |
| 12 跨入口能力一致         | 不适用 | 无多入口查询                                                                                                                         |
| 12.1 文档与版本口径       | 不适用 | 本 spec 不面向插件用户；docs 插件文档仓不涉及                                                                                        |
| 13 接口授权设计           | 符合   | 鉴权锚点不变，动态 URL 须与 `menu_url_info` 登记一致并逐接口比对（§2.5）；不新增鉴权 URL                                             |
| 14 敏感数据全链路         | 不适用 | 不涉及令牌 / 密钥 / 源码等敏感数据的新增采集与传输（§7.2）                                                                           |
| 15 外部回调与幂等         | 不适用 | 无 webhook / 外部回调改动                                                                                                            |
| 16 资源上限与容量         | 不适用 | 无文件 / 批量入参新增                                                                                                                |
| 17 内部 / 机机接口鉴权    | 符合   | 新增 Feign 调用经 common `InternalAuthRequestInterceptor` 携带 `X-Internal-Token`，framework 侧 `InternalAuthFilter` 校验（§7.1）    |
| 18 状态字段自愈           | 不适用 | 无状态字段变更                                                                                                                       |
| 19 对外契约向后兼容       | 符合   | 无 HTTP 接口签名变化；Feign 客户端只新增方法                                                                                         |
| 20 写操作接入操作日志     | 不适用 | 无新增 / 变更写操作接口（§7.4）                                                                                                      |
| 21 发布设计               | 符合   | 见「8. 发布设计」                                                                                                                    |
| 22 数据库迁移变更耗时评估 | 不适用 | 无 Liquibase、无人工迁移 SQL；手工配置变更经菜单管理界面（`updateMenu`）执行，不直接改库                                             |
| 23 运行期数据库语句       | 不适用 | 不新增运行期 DDL / DML；cicd 移除 `hasPermission` 本地 SQL 查询                                                                      |
