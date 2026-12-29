# Tasks: openLiBing-ops 横向越权控制（框架权限配置驱动）

## 1. 方案与配置加载

- [x] 确认复用框架权限表（`menu_url_info`、`menu_info`、`role_permission_manager`、`role_type_info`），不新增配置表
- [x] 实现 `AuthzService` 启动加载：只读查询 `menu_url_info` 下 `/openlibing-ops/%` 配置，按 HTTP 方法 + 路径聚合角色授权
- [x] 精确规则与动态规则分离（`rules`/`patterns`），动态规则按 `PathPattern.SPECIFICITY_COMPARATOR` 排序；支持无方法限制回退
- [x] 实现每小时定时刷新（`@Scheduled`），刷新失败保留旧规则并记录 ERROR 日志；记录加载数量日志
- [x] 实现方法级 `@ResourceId`（`type` 默认 `PROJECT`、`field` 指定字段名数组）和 `ResourceTypeEnum`（PRODUCT/PROJECT/REPO/PIPELINE），并在生产接口上使用
- [x] `ResourcePermissionMapper` 及 XML 仅保留 URL 权限查询；用户角色通过 `FrameworkUserRoleService` 调用 framework 内部接口分页查询
- [x] repo→project、project→product、pipeline→project 使用 Doris 表 MyBatis-Plus 查询（`SdiRepoInfoMapper`、`SdiProjectInfoMapper`、`DmRdEfcProjectPipelineRelationMapper`）

## 2. 切面与鉴权

- [x] `AuthzService` 使用 `@Aspect` + `@Around` 匹配 Controller 包下方法，执行前调用 `check`；不再使用 Filter/HandlerInterceptor/请求体缓存
- [x] 白名单 `ops.authz.whitelist`（PathPattern）生效：健康检查 + 质量模块接口
- [x] 鉴权规则：未配置放行、空规则拒绝、visitor 放行、平台类型直接放行、组织/项目按资源归属校验
- [x] 资源参数从 query/form、路径变量、方法入参（DTO/集合/原始 JSON 字符串/JsonNode）、`X-Project-Id` 请求头提取；参数冲突/格式错误/关联资源不存在统一抛 `PermissionDeniedException`（403）
- [x] 支持 `repoId` 反查项目、`pipelineId` 反查多个项目、`projectId` 反查产业，并校验显式 `projectId`/`productId` 与推导结果的一致性
- [x] 用户角色通过 framework 接口分页查询，ops 侧不设进程内缓存；接口异常按拒绝处理
- [x] 备案管理员可见性判断改用 `FrameworkUserRoleService.hasAdminRole`，管理员角色由 `ops.authz.admin-roles` 配置

## 3. 公共接口 `category` 路径化

- [x] `CommonController` 6 个接口改为路径携带 `{category}`，`refresh-time` 不变；解析逻辑内联（原 `CommonRequestParser` 类移除）
- [x] 更新 `QualityPlanningDetailFeignClient`、`ProductQualityBasicMetricSyncService`、`SecurityDetailQueryReq`
- [x] `openlibing-ops-web` 同步改造：`common.ts`、`open-source-project.ts` 的 category 走 path、请求体剔除 category，并补 Vitest 测试
- [x] 更新受影响既有后端测试

## 4. 清理与模块接入

- [x] 清理旧 `ResourcePermission`/`ResourcePermissions`/`ResourcePermissionAspect`/`ResourceIdEnum`/`ResourcePermissionService`、`AdminOnly`/`AdminOnlyAspect`/`AnyLoggedInUser` 及相关测试
- [x] `ResourcePermissionMapper` 移除旧资源查询方法，仅保留 URL 权限查询；管理员角色判断改由 `FrameworkUserRoleService.hasAdminRole` 提供
- [x] 质量模块 Controller 通过白名单排除，继续走自有鉴权
- [x] 备案模块移除旧管理员注解与 `requireAdmin`，接入统一 URL 鉴权；业务层保留登录校验和 `includeDeleted`/已删除数据的管理员可见性判断
- [x] 清理旧 TSV 策略文件、旧解析器及不再使用的注解/测试类

## 5. 测试与质量

- [x] 新增/更新 `AuthzServiceTest`、`FrameworkUserRoleServiceTest`、`CommonControllerTest`、`FilingPathAppServiceTest` 及受影响既有测试
- [x] 已执行目标单元测试：`AuthzServiceTest`、`CommonControllerTest`、`FrameworkUserRoleServiceTest` 通过
- [x] 代码格式化与质量检查按当前最终实现执行
- [x] 设计文档同步为 AOP 鉴权、定时刷新、Doris 资源查询和 `@ResourceId` 已使用状态

## 6. 待确认/后续

- [ ] 管理员更新数据库 `menu_url_info.menu_url`：公共接口需改为带 `{category}` 的路径模式（如 `/openlibing-ops/common/detail/{category}`）
- [ ] 更新数据库配置后等待最多 1 小时定时刷新（或重启 ops），并清理网关用户菜单 Redis 缓存（`userIdMenuUrls:<userId>`，24h）
- [ ] 验证内部 Feign 自调用 `/common/detail/{category}`（无用户 Cookie）在受限配置下是否需要放行
- [ ] 验证网关注销/豁免路径以及质量模块白名单的边界
- [ ] 按需为剩余具体接口补充 `@ResourceId` 注解并传对应资源 ID
- [x] 按流程创建/关联业务 Issue，创建业务与前端 PR（ops PR #425、ops-web PR #269，均关联 Issue #431）
