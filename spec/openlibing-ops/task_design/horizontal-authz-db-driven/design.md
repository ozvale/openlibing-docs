# Design: openLiBing-ops 横向越权控制（框架权限配置驱动）

## 1. 文档状态与基线

- 阶段：实现后设计文档，与当前代码一致（AOP 鉴权、定时刷新、Doris 资源查询）。
- 业务仓：`openlibing-ops`，开发分支 `feat-horizontal-authz-v2`；前端配套仓 `openlibing-ops-web`，同名分支。
- 文档仓分支：`spec-openlibing-ops-horizontal-authz-db-driven`。
- 关联 Issue：`openlibing-ops#431`（前端同步关联同一 Issue）。
- 页面原型：不适用（纯后端 + 前端 API 适配，无新增页面）。
- 方案定位：替代旧 TSV 策略表方案，复用框架「URL ↔ 菜单 ↔ 角色 ↔ 用户」权限配置；ops 侧只负责横向（资源归属）鉴权，纵向（URL 是否可访问）由网关负责。

## 2. 背景与目标

### 2.1 背景

旧方案（TSV 策略表 + 资源锚点解析 + 独立授权服务）需要单独维护权限策略，与框架权限配置脱节，维护成本高；公共接口通过请求体中的 `category` 区分业务类型，URL 级权限无法按类别区分；质量模块已有自己的鉴权体系，备案模块也有独立的 `AdminOnly` 管理权限判断。

### 2.2 目标

1. 权限配置复用框架数据（`menu_url_info`、`menu_info`、`role_permission_manager`、`role_type_info`），不新增权限表；
2. 应用启动时加载本服务 URL 权限配置到内存，并每小时定时刷新一次（刷新失败保留旧规则）；
3. 请求进入 Controller 前通过 AOP 切面进行横向鉴权，支持平台/组织/项目三类权限类型：平台类由网关负责，ops 侧直接放行；组织类和项目类从请求参数/路径变量/方法入参（含原始 JSON）提取资源 ID 并校验归属；
4. 支持用 `@ResourceId` 在接口方法上声明资源 ID 字段，未声明时默认读取 `productId`/`projectId`/`repoId`/`pipelineId`；生产接口已对一批多资源字段接口添加注解；
5. 支持白名单配置（`ops.authz.whitelist`），用于豁免不参与本套鉴权的接口；
6. 公共接口的 `category` 移到 path，区分 URL 权限；
7. 将备案模块接入统一 URL 鉴权，质量模块通过白名单排除（继续使用其自有鉴权）。

## 3. 权限数据来源

| 数据                                  | 用途                                                                                                | 访问方式                                                                                     |
| ------------------------------------- | --------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------- |
| `menu_url_info`                       | URL、请求方法、所属菜单及动态参数配置                                                               | `ResourcePermissionMapper.selectUrlPermissions` 只读查询 MySQL 权限库                        |
| `menu_info`                           | 菜单级别（`menu_level`，如 `menu_system`/`menu_product`/`menu_project`/`menu_repo`/`menu_general`） | 同上（关联查询）                                                                             |
| `role_permission_manager`             | 菜单与角色绑定                                                                                      | 同上（关联查询）                                                                             |
| `role_type_info`                      | 角色及角色类型（`system`/`product`/`project`/`repo`/`general`）                                     | 同上（关联查询）                                                                             |
| `user_role_info`                      | 用户角色及所属 `product_id`/`project_id`（`perm_group_id = 0`）                                     | `FrameworkUserRoleService` 调用 framework `/internal-server/get-user-role`，分页拉取全部角色 |
| `sdi_repo_info`                       | `repo_id` → `project_id`                                                                            | Doris，`SdiRepoInfoMapper`（MyBatis-Plus）                                                   |
| `sdi_project_info`                    | `project_id` → `product_id`                                                                         | Doris，`SdiProjectInfoMapper`（MyBatis-Plus）                                                |
| `dm_rd_efc_project_pipeline_relation` | `pipeline_id` → 关联项目（一个流水线可关联多个项目）                                                | Doris，`DmRdEfcProjectPipelineRelationMapper`（MyBatis-Plus）                                |

实际实现只读上述数据，不新增表，也不修改表结构。

## 4. 实现结构

### 4.1 `com.openlibing.ops.infrastructure.authz.AuthzService`

`AuthzService` 承担启动加载、定时刷新、AOP 切面和鉴权逻辑：

- `@Service`、`@Slf4j`、`@RequiredArgsConstructor`、`@ConfigurationProperties(prefix = "ops.authz")`、`@Order(Ordered.HIGHEST_PRECEDENCE)`、`@Aspect`；
- 实现 `ApplicationRunner`（启动加载规则）；
- 通过 `@Around("execution(* com.openlibing.ops.api.controller..*.*(..))")` 在 Controller 方法执行前调用 `check`；
- 常量：服务前缀固定为 `/openlibing-ops`；请求头 `X-Project-Id`；刷新间隔 `3_600_000` 毫秒（1 小时）；默认资源字段映射为 `productId → PRODUCT`、`projectId → PROJECT`、`repoId → REPO`、`pipelineId → PIPELINE`；
- 字段：`rules`（精确路径规则）、`patterns`（带动态段/通配符的规则）、`whitelist`（编译后的 `PathPattern` 列表），以及 `ResourcePermissionMapper`、`ObjectMapper`、`FrameworkUserRoleService`、`SdiProjectInfoMapper`、`SdiRepoInfoMapper`、`DmRdEfcProjectPipelineRelationMapper`。

### 4.2 启动加载与定时刷新（`run` / `refresh` → `load`）

1. 调用 `ResourcePermissionMapper.selectUrlPermissions("/openlibing-ops")`，查询 `menu_url_info.menu_url` 以 `/openlibing-ops/%` 开头的全部权限配置行，包含 `menu_url`、`request_method`、`menu_level`、`role`、`role_type`；
2. 去掉 `menu_url` 的 `/openlibing-ops` 前缀（无法去掉的直接忽略）；
3. 按「HTTP 方法 + 路径」合并同一 URL 的多个角色授权（`Grant(role, type)`）；请求方法为空表示任意方法；
4. 用 `PathPatternParser` 解析路径：
   - 不含 `{`、`*`、`?` 的路径放入 `rules`（精确匹配，key 为 `METHOD path` 或 ` path`）；
   - 含动态段/通配符的路径按 HTTP 方法放入 `patterns`，并按 `PathPattern.SPECIFICITY_COMPARATOR` 排序；
   - 非法模式跳过并打 warn 日志；
5. 加载完成后一次性替换 `rules`/`patterns`（volatile 字段），并记录 `loaded authz rules, exact=..., patterns=..., rows=...` INFO 日志；
6. 启动时 `run` 调用 `load`，加载失败会抛出异常，应用启动失败；
7. 定时刷新：`@Scheduled(fixedDelay = 1 小时, initialDelay = 1 小时)` 的 `refresh()` 调用 `load`；刷新异常时记录 ERROR 日志并保留旧规则。依赖 `SchedulingConfig` 的 `@EnableScheduling` 生效。

匹配逻辑先查精确规则，再查动态规则；当前请求方法未命中时，再回退到「无方法限制」的精确规则和动态规则。未配置的 URL 返回 `null`，予以放行。

### 4.3 `ResourceId` 注解与资源类型

- 注解 `@ResourceId` 仅作用于方法（不可重复标注）：
  - `ResourceTypeEnum type() default PROJECT`；
  - `String[] field()`（必填，字段名列表，同一注解声明多个字段共用该类型）。
- `ResourceTypeEnum` 值：`PRODUCT`、`PROJECT`、`REPO`、`PIPELINE`。
- 资源字段规格默认包含四个字段；若方法标注 `@ResourceId`，再把注解中的字段名加入规格（同名字段以注解类型为准）。
- 生产接口已使用 `@ResourceId` 标注 13 个方法，覆盖 `RepoController`、`OpsOverviewController`、`OpsGithubController`、`CommonController`、`CodeCheckDashboardController`，字段包括 `repoId`、`repoIdList`、`repoIds`、`projectId`、`projectIds` 等；未标注的接口继续使用默认字段。

### 4.4 AOP 切面与鉴权流程

1. **AOP 切面**：`AuthzService.guard(ProceedingJoinPoint)` 匹配 `com.openlibing.ops.api.controller` 包下所有 Controller 方法；从 `RequestContextHolder` 获取当前请求，通过 `MethodSignature` 与 `AopUtils.getMostSpecificMethod` 获取真实方法，调用 `check(request, method, point.getArgs())`，通过后 `point.proceed()`。不再使用 `Filter`、`HandlerInterceptor` 或请求体缓存包装器。
2. **`check` 逻辑**（按顺序）：
   1. 计算请求路径：`request.getRequestURI()`，补前导 `/`；
   2. 路径命中白名单（`PathPattern.matches`）→ 直接放行；
   3. 按「方法 + 路径」匹配规则集合 `gs`：
      - `gs == null`（未配置权限）→ 放行（该 URL 不在 ops 横向鉴权范围，纵向权限由网关负责）；
      - 任意授权角色为 `visitor`（忽略大小写）→ 放行（允许匿名访问）；
      - `gs` 为空集合 → 拒绝；
   4. 获取登录用户 `userId = UserUtil.currentUserId(req)`；
   5. 若规则的全部授权类型为 `PLATFORM` → 直接放行（平台类权限由网关校验，ops 不重复校验登录/角色）；
   6. 仅当规则包含组织/项目类型时，通过 `FrameworkUserRoleService.listAllRoles(userId)` 分页获取用户全部角色（`perm_group_id = 0`；框架接口异常或返回失败抛 `PermissionDeniedException`，按拒绝处理；无进程内缓存）；
   7. 对每条授权：只在角色名与 `Grant.role` 精确相等（`equals`）的用户角色中查找；找不到则跳过；类型为 `PLATFORM`（混合规则场景）→ 放行；首次需要时懒加载资源范围 `scope(req, method, args)`；`ORGANIZATION` 用 `allows(products, 匹配角色, true)`；`PROJECT` 用 `allows(projects, 匹配角色, false)`；
   8. 全部不通过 → 抛出 `PermissionDeniedException`（HTTP 403），日志记录 `userId/method/path` 的 warn。

### 4.5 资源参数提取与归属解析

- 字段来源按顺序合并：
  1. query/form 参数（`getParameterValues`）；
  2. 路径变量（`HandlerMapping.URI_TEMPLATE_VARIABLES_ATTRIBUTE`）；
  3. 当前请求的 Controller 方法参数：对参数递归扫描，支持对象字段（仅 `com.openlibing.` 包下类）、集合、`JsonNode`；方法参数为字符串且去除空白后以 `{` 或 `[` 开头时，使用 `ObjectMapper.readTree` 解析为 `JsonNode` 后递归扫描；解析异常跳过该字符串（仅记 debug 日志）；
  4. 请求头 `X-Project-Id`（非空白时作为 `projectId` 加入）。
- 字段值仅接受整数或字符串（JSON 中的数字节点/文本节点）；空白值忽略；非数字或超出 int 范围抛 403；
- 常规字段出现不同值 → 抛 403 `conflicting <field>`；`@ResourceId` 声明的字段和 `X-Project-Id` 按多值处理，支持逗号分隔，汇总到对应资源类型集合；
- 资源归属解析：
  - `repoId` 通过 Doris `sdi_repo_info` 反查 `project_id`（查不到抛 403 `repository not found`）；若同时提供 `projectId`，必须包含所有 repo 所属项目，否则抛 403 `project mismatch`；
  - `pipelineId` 通过 Doris `dm_rd_efc_project_pipeline_relation` 反查所有关联 `project_id`（查不到抛 403 `pipeline not found`）；若同时提供 `projectId`，必须包含该流水线关联的全部项目，否则抛 403 `project mismatch`；
  - 最终项目集合 = 显式 `projectId` 集合；未提供时使用 repo/pipeline 推导出的项目集合；
  - 每个项目通过 Doris `sdi_project_info` 反查 `product_id`；显式提供 `productId` 时，若项目查不到产业或产业不一致抛 403；推导出的产业加入产品集合；
  - 组织权限判定：产品集合非空，且其中每个 ID 都能在匹配角色列表中找到 `productId` 相等的角色；
  - 项目权限判定：项目集合非空，且其中每个 ID 都能在匹配角色列表中找到 `projectId` 相等的角色；
- 角色类型映射（`type(roleType, menuLevel)`）：优先取非空的 `roleType`，为空回退 `menuLevel`，转小写后：
  - `system`/`general`/`menu_system`/`menu_general` → `PLATFORM`；
  - `product`/`menu_product` → `ORGANIZATION`；
  - `project`/`menu_project`/`repo`/`menu_repo` → `PROJECT`（仓库按项目维度校验：`repoId` 先反查为 `projectId`）；
  - 其他 → `null`（不匹配任何校验分支）。

### 4.6 白名单与管理员角色配置

- `ops.authz.whitelist`（`List<PathPattern>` 字符串列表），默认配置见 `application.yaml`：
  - 健康检查：`/health-check`、`/ops/health-check`、`/service-ready`、`/ops/service-ready`；
  - 质量模块：`/projects/product-quality/**`、`/projects/quality-assessment/**`、`/schedule/quality-assessment/**`（这些接口使用自有鉴权，不参与本套横向鉴权）；
- 白名单在规则匹配之前判断，命中直接放行；非法路径模式被忽略并记录 warn；
- `ops.authz.admin-roles`（管理员角色列表，默认 `super_admin,admin,platform_operater,数字化运营看板管理员`）供 `FrameworkUserRoleService.hasAdminRole` 使用，用于备案 `includeDeleted`/已删除数据的管理员可见性判断。

### 4.7 数据访问实现

- `ResourcePermissionMapper`（`domain/mapper/permission/ResourcePermissionMapper.java`，XML 位于 `resources/mapper/permission/ResourcePermissionMapper.xml`）：
  - `selectUrlPermissions(urlPrefix)`（MySQL）：`menu_url_info` 左连接 `menu_info`、`role_permission_manager`、`role_type_info`，过滤 `menu_url like concat(#{urlPrefix}, '/%')`，返回 `menu_url`、`request_method`、`menu_level`、`role`、`role_type`；
- `FrameworkUserRoleService`：
  - `listAllRoles(userId)`：调用 framework `/internal-server/get-user-role`，`pageSize=100` 分页拉取全部页（校验 `total`）；Feign 异常或返回失败抛 `PermissionDeniedException`；
  - `hasAdminRole(userId)`：基于全部角色与 `ops.authz.admin-roles` 判断管理员；
- Doris 资源查询（MyBatis-Plus）：
  - `SdiRepoInfoMapper`：按 `SdiRepoInfo::getRepoId` 查询项目 ID；
  - `SdiProjectInfoMapper`：按 `SdiProjectInfo::getProjectId` 查询产业 ID；
  - `DmRdEfcProjectPipelineRelationMapper`：按 `DmRdEfcProjectPipelineRelation::getPipelineId` 查询关联项目 ID。

## 5. 公共接口 `category` 路径化

### 5.1 后端接口

`CommonController` 保留以下接口；`category` 由请求体移到 path：

| 原接口                      | 新接口                                 |
| --------------------------- | -------------------------------------- |
| `POST /common/remark`       | `POST /common/remark/{category}`       |
| `POST /common/export`       | `POST /common/export/{category}`       |
| `POST /common/detail`       | `POST /common/detail/{category}`       |
| `POST /common/card`         | `POST /common/card/{category}`         |
| `POST /common/chart`        | `POST /common/chart/{category}`        |
| `POST /common/chart/export` | `POST /common/chart/export/{category}` |
| `POST /common/refresh-time` | 不变                                   |

- 请求体解析已内联在 `CommonController`（原独立解析器类已移除）：`category` 来自 path，请求体按 JSON 树解析后写入 `category`，再进行多态反序列化和 Bean Validation；格式/校验错误抛 `BizException(BAD_REQUEST_PARAM)`；
- `/common/export/filing-*` 被拦截并提示通过备案导出接口导出；
- 相关内部调用同步改为 path 版：`QualityPlanningDetailFeignClient` 改为 `/common/detail/{category}`，`ProductQualityBasicMetricSyncService` 传类别常量，`SecurityDetailQueryReq` 移除 `category` 字段。

### 5.2 前端（openlibing-ops-web）配套

已提交的改动：

- `src/api/dashboard/common.ts`：新增 `splitCategory`、`postCommon`；`getCommonDetail`、`getCommonCard`、`getCommonChart`、`exportCommonChart` 将 `category` 放入 path（`encodeURIComponent`），请求体移除 `category`；
- `src/api/dashboard/open-source-project.ts`：`saveRemark` 改走 `/common/remark/{category}`，`exportData` 改走 `/common/export/{category}` 并在请求体中移除 `category`；
- 新增/更新单测：`src/api/dashboard/__tests__/common.test.ts`、`src/api/dashboard/__tests__/open-source-project.test.ts`；
- `precision-test.ts` 原本已是 `/common/export/precision-file-coverage` 形式，无需调整；
- 前端所有调用需要提供资源 ID 字段（`projectId`/`repoId`/`pipelineId`/`productId`，或与后端 `@ResourceId` 声明的字段一致），否则组织/项目类接口会因缺少资源范围被拒绝（403）；请求体中的旧 `category` 字段可删除，`postCommon` 会主动剥离。

## 6. 模块边界与清理

- 删除旧横向权限与管理员注解实现：`ResourcePermission`、`ResourcePermissions`、`ResourcePermissionAspect`、`ResourceIdEnum`、`ResourcePermissionService`，以及 `AdminOnly`、`AnyLoggedInUser`、`AdminOnlyAspect` 及相关测试；
- `ResourcePermissionMapper` 保留，仅保留 `selectUrlPermissions`；旧方法和其他资源查询改为 Doris MyBatis-Plus 查询或 framework 角色接口；
- 质量相关 Controller 通过 `ops.authz.whitelist` 排除，继续使用自有鉴权；
- 备案模块接入统一鉴权：移除 Controller/Service 上的旧管理员权限注解和 `requireAdmin` 校验，改为依赖 URL 权限配置；业务层保留登录校验（`requireLogin`）以及 `includeDeleted`/已删除数据的 `isAdmin` 判断（通过 `FrameworkUserRoleService.hasAdminRole`）；
- 旧 TSV 策略文件已移除；`CommonRequestParser` 已移除（逻辑内联到 `CommonController`）。

## 7. 错误语义

- 鉴权失败、资源参数格式错误、参数冲突、关联资源不存在、角色查询失败等统一抛 `PermissionDeniedException`（HTTP 403，业务响应 `NO_PERMISSION`）；
- 公共接口 `category` 缺失/格式/校验错误仍由 `CommonController` 抛 `BizException(BAD_REQUEST_PARAM)`（HTTP 400）。

## 8. 配置与部署

- 应用配置（`application.yaml`）：
  - `ops.authz.whitelist`：健康检查和质量模块白名单；
  - `ops.authz.admin-roles`：管理员角色列表（用于备案数据可见性判断）；
- 服务前缀 `/openlibing-ops` 为代码常量，不提供配置项；
- 数据库中的 `menu_url_info.menu_url` 必须与「网关前缀 + 新 path 模式」一致，例如公共详情接口需配置为 `/openlibing-ops/common/detail/{category}`；旧的 `/openlibing-ops/common/detail` 仅能匹配旧路径，新路径不会命中，因此不会生效；
- 规则启动加载一次，之后每小时定时刷新；修改 ops 侧 menu URL 配置后无需重启，最长约 1 小时后生效；首次启动加载失败会启动失败，刷新失败保留旧规则并记录 ERROR 日志；
- 网关侧用户菜单 URL 有 24 小时 Redis 缓存（`userIdMenuUrls:<userId>`），改库后需清理缓存或等待过期；
- `SchedulingConfig` 已启用 `@EnableScheduling`，用于保证定时刷新任务在常驻实例上生效。

## 9. 已知限制与待确认

| 项                 | 说明                                                                                                             | 状态               |
| ------------------ | ---------------------------------------------------------------------------------------------------------------- | ------------------ |
| 未配置 URL 放行    | 与框架「未配置即拒绝」语义不同，依赖网关纵向鉴权兜底；直接访问 ops 服务端口会绕过网关认证                        | 已知差异           |
| 平台类型放行       | ops 不校验平台类权限的登录/角色，由 gateway 校验                                                                 | 按设计（用户确认） |
| 用户角色查询       | 每次命中组织/项目规则通过 framework 接口分页查询用户角色，ops 侧无进程内缓存，高并发下需关注接口压力             | 已知性能事项       |
| 动态参数可用值     | 未读取 `menu_url_info.available_value/unavailable_value`，与网关 `comparePath` 的动态段校验存在差异              | 已知差异           |
| 规则刷新周期       | 定时每小时刷新一次，不是实时生效；刷新失败保留旧规则                                                             | 设计取舍           |
| URL 权限配置来源   | 当前 ops 仍通过 `ResourcePermissionMapper` 直接只读查询 MySQL 权限库的 `menu_url_info` 等表                      | 当前实现           |
| 内部 Feign 自调用  | `QualityPlanningDetailFeignClient` 调 `/common/detail/{category}` 无用户 Cookie；若该 URL 配置为受限角色会被 403 | 待验证             |
| `@ResourceId` 使用 | 已覆盖 13 个生产 Controller 方法，其他接口按默认四字段提取；后续按需补充                                         | 已部分落地         |
| 旧数据库配置       | 公共接口旧 `menu_url` 不带 `{category}`，需管理员更新数据库配置（只读约束下由用户操作）                          | 待配合             |
| 前端改造           | ops-web 已同步；其他调用方需按新 path/请求体契约适配并传资源 ID                                                  | 已完成主要接口     |

## 10. 文件清单（本次相关）

- 新增：`infrastructure/authz/AuthzService.java`、`infrastructure/authz/ResourceId.java`、`infrastructure/enums/ResourceTypeEnum.java`、`infrastructure/client/framework/FrameworkUserRoleService.java`（及 framework 相关 DTO/DTO 查询类）；
- 修改：`api/controller/CommonController.java`、`api/controller/RepoController.java`、`api/controller/OpsOverviewController.java`、`api/controller/OpsGithubController.java`、`api/controller/CodeCheckDashboardController.java`、`api/controller/filing` 相关 Controller、`app/service/filing/FilingPathAppService.java`、`app/service/productquality/ProductQualityBasicMetricSyncService.java`、`api/request/productquality/SecurityDetailQueryReq.java`、`domain/mapper/permission/ResourcePermissionMapper.java`、`resources/mapper/permission/ResourcePermissionMapper.xml`、`resources/application.yaml`；
- 删除：旧 `ResourcePermission*`、`AdminOnly*`、`AnyLoggedInUser`、`ResourceIdEnum`、`CommonRequestParser`、`ResourceIds` 等；
- 新增/调整测试：`infrastructure/authz/AuthzServiceTest.java`、`infrastructure/client/framework/FrameworkUserRoleServiceTest.java`、`api/controller/CommonControllerTest.java`、`app/service/filing/FilingPathAppServiceTest.java` 及其他受影响既有测试；
- 前端（openlibing-ops-web）：`src/api/dashboard/common.ts`、`src/api/dashboard/open-source-project.ts` 及相关单测。
