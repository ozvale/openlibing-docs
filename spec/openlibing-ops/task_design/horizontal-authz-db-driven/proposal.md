# Proposal: openLiBing-ops 横向越权控制（框架权限配置驱动）

## 1. 背景

openLiBing-ops 原有横向越权防护采用独立 TSV 策略表 + 资源锚点解析 + 独立授权服务，存在以下问题：

- 权限策略需在 TSV 中单独维护，与框架「URL ↔ 菜单 ↔ 角色」配置脱节，新增/调整接口要同时维护两套配置；
- 策略表与接口、动作、资源类型的对应关系需人工对照，后续维护成本高；
- 公共接口（`/common/xxx`）用请求体中的 `category` 区分业务类型，URL 级权限无法按类别区分；
- 质量模块已有自己的鉴权；备案模块有独立管理员权限判断，未纳入统一 URL 鉴权。

## 2. 目标

1. 复用框架权限配置：`menu_url_info`、`menu_info`、`role_permission_manager`、`role_type_info`，不新增权限配置表；用户角色通过 framework 内部接口分页查询，资源归属通过 Doris 表查询；
2. 应用启动时只读查询数据库，将本服务前缀（`/openlibing-ops`）下的 URL 权限配置加载到内存，形成精确规则和动态规则；运行期间每小时定时刷新一次，刷新失败保留旧规则；
3. 请求进入 Controller 前由 AOP 切面按权限类型做横向鉴权：
   - 平台类：ops 侧不再重复校验登录/角色，直接放行（纵向权限由网关校验）；
   - 组织类：从请求参数/路径变量/方法入参（含原始 JSON）提取 `productId`（或接口注解声明字段）并校验归属；
   - 项目类：提取 `projectId`、`repoId`、`pipelineId`（或接口注解声明字段），必要时从 Doris 反查项目/产业归属后校验；
4. 支持 `@ResourceId` 注解在接口方法上声明资源 ID 字段，未声明时使用默认字段；生产接口已对多资源字段接口使用该注解；
5. 支持 `ops.authz.whitelist` 白名单跳过本套鉴权：健康检查，以及已有自有鉴权的质量模块接口；
6. 公共接口的 `category` 移入 path；前端（`openlibing-ops-web`）同步适配；
7. 清理旧 `ResourcePermission*`/`AdminOnly*` 等历史横向权限实现；备案模块接入统一 URL 鉴权（业务层保留登录与管理员可见性判断）。

## 3. 范围

### 3.1 In Scope

- `openlibing-ops`：
  - 新增 `AuthzService`（启动加载、每小时定时刷新、AOP 切面、白名单、规则匹配与资源归属校验）；
  - 新增 `@ResourceId` 注解、资源类型枚举；
  - `ResourcePermissionMapper` 及 XML 提供 URL 权限查询；用户角色通过 `FrameworkUserRoleService` 调用 framework 接口分页查询；repo→project、project→product、pipeline→project 使用 Doris 表 MyBatis-Plus 查询；
  - `CommonController` 6 个公共接口的 `category` 改为 path 参数，解析逻辑内联；
  - 同步调整 Feign 客户端、调用方和受影响 DTO/测试；
  - 清理旧 `ResourcePermission*`、`AdminOnly*`、`AnyLoggedInUser`、`ResourceIdEnum`、旧 TSV 残留、`CommonRequestParser`；
  - 质量模块接口通过白名单排除；备案模块接入统一鉴权；
  - 应用配置增加 `ops.authz.whitelist`、`ops.authz.admin-roles`。
- `openlibing-ops-web`：公共接口 API 封装改为 path 携带 category、请求体移除 category，并补充对应 Vitest 单测。

### 3.2 Out of Scope

- 不修改 `openlibing-framework`、`openlibing-gateway` 代码；
- 不修改数据库表结构或数据；`menu_url_info` 等配置数据的改造由管理员按新路径格式维护（包括 `category` 路径模式）；
- 不做实时/事件驱动的规则刷新（按 1 小时定时刷新）；
- 不改变质量模块自有鉴权逻辑；
- 不新增资源级配置表。

## 4. 验收标准

1. 启动时能从数据库加载 `menu_url_info` 中 `/openlibing-ops/%` 的权限配置，生成内存精确/动态规则；运行期间每小时定时刷新，刷新失败保留旧规则；
2. 请求经 AOP 切面按 URL 匹配规则：
   - 未配置 URL：放行；配置了 URL 但无角色：拒绝；
   - 含 `visitor` 角色：放行；
   - 平台类授权：放行（依赖网关）；组织/项目类按资源归属校验，不满足拒绝；
   - 白名单路径跳过本套鉴权；
3. 资源参数支持 query/form、路径变量、方法入参（含原始 JSON 与 DTO）、`X-Project-Id` 请求头；支持 `@ResourceId` 扩展字段规格；`repoId`/`pipelineId`/`projectId` 可从 Doris 解析到项目/产业并校验一致性；参数冲突/非法统一拒绝；
4. 公共接口 `/common/{remark|export|detail|card|chart|chart/export}/{category}` 使用路径携带 category，请求体不再需要 category；前端封装同步；
5. 旧横向权限实现和旧注解清理完成，备案模块不再使用独立 AdminOnly 注解；质量模块接口由白名单排除；
6. 单元测试、Spotless、Checkstyle、PMD、SpotBugs 等质量检查通过（最终结果以提交流程实测为准）。

实现细节见同目录 `design.md`。
