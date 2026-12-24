# 项目成员列表按用户/权限组合并展示 — 技术设计

## 1. 方案设计

### 1.1 目标

`queryProjectUser` 由"角色行平铺列表"改为"用户 → 权限组 → 角色明细"两级合并展示，`total` 按去重用户数统计，分页按用户维度。

### 1.2 现状（已核实）

- Service：`ProjectUserServiceImpl.queryProjectUser`（L88-140）：校验 projectId → `commonService.verifyPermissions` 横向越权 → 角色筛选（`getRole`）→ 账号筛选（三方平台 gitcode/gitee/openubmc/github 走模糊 LIKE，uniportal 走 `commonService.getUser` 精确解析 userId）→ `countProjectUserByUserId`（`COUNT(*)`）+ `queryProjectUserByUserIdLimit`（行级分页）→ `map.put("total", count); map.put("data", list)`。
- SQL（`ProjectUserRoleInfoMapper.xml`）：主查询 6 表 JOIN（`user_role_info` + `user_basic_info` + LEFT JOIN `perm_group` + LEFT JOIN 4 张三方账号表），WHERE 过滤（`project_id`、`repo_id IS NULL`、`user_id`、`roles IN`、`permGroupIds IN`、账号平台模糊 LIKE），`ORDER BY ${info.sortDbColumn} ${info.sortDirection}, id DESC LIMIT offset, size`。
- resultMap `projectAndRepoUserResultMap`：`user_id → userId` 映射（原 `user_identifier` 映射已随实体字段移除，同一属性无双列映射，MyBatis 逐列赋值无歧义）。
- 排序白名单：`applySortParams`（L643-667）仅 `createTime → create_time`，默认 `create_time DESC`；`mapSortOrder`：`ascending → ASC`，其余 → `DESC`。

### 1.3 总体方案

不改表结构、不改请求参数、不改鉴权链路，采用**「两段式查询 + 服务层内存分组」**：

| 步骤       | 职责                                 | SQL 变化                                                                                                            |
| ---------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------------- |
| ① 总数     | 去重用户数                           | `countProjectUserByUserId` 改 `COUNT(DISTINCT userrole.user_id)`                                                    |
| ② 用户分页 | 当前页的用户 id 列表（按用户级排序） | 新增 `queryProjectUserIdsByUserIdLimit`：`GROUP BY user_id` 去重 + 用户级 `ORDER BY` + `LIMIT`，返回 `List<String>` |
| ③ 角色行   | 当前页用户的全量角色行（不分页）     | 新增 `queryProjectUserRolesByUserIds`：`user_id IN (...)`, `ORDER BY user_id, perm_group_id, id`                    |
| ④ 内存分组 | 用户 → 权限组 → 角色明细             | `LinkedHashMap` 保序两级分组，输出 `List<ProjectUserGroupVO>`                                                       |

**删除旧方法**：`queryProjectUserByUserIdLimit` 不再被调用，计划删除（Phase 3 删除前逐条向用户确认）。

### 1.4 方案对比

| 备选                                                 | 结论                                                                                                                                               |
| ---------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| 单 SQL 一次性查出全部角色行 + 内存分组（服务层分页） | 拒绝：全量加载不可控，分页/排序语义混乱                                                                                                            |
| SQL 层嵌套结果（`collection` 聚合）                  | 拒绝：与既有 resultMap 风格不一致，权限组 × 用户多层嵌套映射复杂、易错，且 MyBatis 嵌套 collection 分页语义需 `RowBounds` 或内存，收益低于内存分组 |
| 两段式 + 内存分组（选定）                            | 数据量受 project_id 过滤 + 当前页用户数双重约束，两次查询均走既有索引，逻辑透明可单测                                                              |

## 2. 实现逻辑设计

### 2.1 Service 流程（改造后 `queryProjectUser`）

```
入参校验（projectId 非空）→ verifyPermissions（不变）
→ 角色/账号筛选条件组装（不变，复用现逻辑）
→ applySortParams（不变，白名单 createTime→create_time）
→ total = countProjectUserByUserId(info)            // COUNT(DISTINCT user_id)
→ userIds = queryProjectUserIdsByUserIdLimit(info, pageable)   // 当前页去重用户 id，有序
→ if userIds 为空：data = []（total 仍返回 count）
→ rows = queryProjectUserRolesByUserIds(info, userIds)         // 当前页用户全量角色行
→ 分组构建 data：
    rowsByUser = rows.stream().collect(groupingBy(行::getUserId, LinkedHashMap::new, toList()))
    for (String uid : userIds) {            // 按用户分页顺序输出
        userRows = rowsByUser.getOrDefault(uid, List.of())
        // 用户级字段取 userRows 首行（userId/userName/三方账号 login/name 每用户一致）
        permGroups = userRows.stream().collect(groupingBy(行::getPermGroupId, LinkedHashMap::new, toList()))
                       .entrySet() 按 permGroupId 升序 → ProjectUserPermGroupVO(permGroupId, 组首行 permGroupName, userRoleList)
        组装 ProjectUserGroupVO(用户字段, permGroups)
    }
→ map.put("total", total); map.put("data", data)
```

关键点：

- **分组 key 用 `userId`**（SQL 直接查询 `userrole.user_id`，resultMap 映射到 `userId` 属性）。
- **组内按 `permGroupId` 升序**（0=默认权限组在前），`permGroupName` 取该组首行；默认组（0）LEFT JOIN `perm_group` 无匹配 → `permGroupName=null`，与现网行为一致。
- **空页边界**：`userIds` 为空直接 `data=[]`，避免 `IN ()` 空集合生成非法 SQL。
- 若同一 `userId` 出现在分页查询与角色行查询结果不一致（理论上不可能，因筛选条件一致），以 `userIds` 为准输出，`rowsByUser` 缺失时按空列表兜底。

### 2.2 SQL 设计

**① 总数（改）**：`COUNT(*)` → `COUNT(DISTINCT userrole.user_id)`，JOIN/WHERE 全部保持不变。

**② 用户分页（新增）**：

```sql
SELECT userrole.user_id
FROM user_role_info userrole
JOIN user_basic_info userbasic ON userrole.user_id = userbasic.user_id
LEFT JOIN user_info_gitcode gitcode ON userrole.user_id = gitcode.user_id
LEFT JOIN user_info_gitee gitee ON userrole.user_id = gitee.user_id
LEFT JOIN user_info_openubmc openubmc ON userrole.user_id = openubmc.user_id
LEFT JOIN user_info_github github ON userrole.user_id = github.user_id
<where>  /* 与现查询完全相同的过滤条件 */ </where>
GROUP BY userrole.user_id, userbasic.user_name
ORDER BY MAX(userrole.${info.sortDbColumn}) ${info.sortDirection}, userrole.user_id DESC
LIMIT #{pageable.offset}, #{pageable.pageSize}
```

- `ORDER BY MAX(userrole.create_time) DESC`：用户级排序，等价于"最近一次角色变动时间"；`sortDbColumn` 仅可能为 `create_time`（服务端白名单，无注入风险）。
- `GROUP BY userrole.user_id, userbasic.user_name`：满足 ONLY_FULL_GROUP_BY；`user_name` 每用户恒定。
- 账号模糊 LIKE 过滤与 JOIN 后 WHERE 语义与现查询一致（同一用户命中任一角色行即进入分页集合）。
- 返回类型 `resultType="java.lang.String"`（只取 user_id）。

**③ 角色行（新增）**：

```sql
SELECT  /* 与现 queryProjectUserByUserIdLimit 相同的列与 JOIN */
FROM user_role_info userrole
JOIN user_basic_info userbasic ON userrole.user_id = userbasic.user_id
LEFT JOIN perm_group permgroup ON userrole.perm_group_id = permgroup.id
LEFT JOIN user_info_gitcode gitcode ON userrole.user_id = gitcode.user_id
LEFT JOIN user_info_gitee gitee ON userrole.user_id = gitee.user_id
LEFT JOIN user_info_openubmc openubmc ON userrole.user_id = openubmc.user_id
LEFT JOIN user_info_github github ON userrole.user_id = github.user_id
<where>
    /* 现查询过滤条件（保留，保持与分页/总数集合一致） */
    AND userrole.user_id IN
    <foreach collection="userIds" item="uid" open="(" close=")" separator=",">#{uid}</foreach>
</where>
ORDER BY userrole.user_id ASC, userrole.perm_group_id ASC, userrole.id ASC
```

- 复用现有 resultMap `projectAndRepoUserResultMap`（叶子行实体不变：`ProjectAndRepoUserRoleAndBasicEntity`）。
- 组内确定性排序（perm_group_id, id ASC），保证前端展示稳定。
- `userIds` 用独立 `@Param` 传入（`@Param("info") QueryProjectUserEntity` + `@Param("userIds") List<String>`），不修改 `QueryProjectUserEntity`。

### 2.3 边界与异常

| 场景                         | 行为                                                          |
| ---------------------------- | ------------------------------------------------------------- |
| 项目无成员 / 筛选无命中      | `count=0`，`userIds=[]`，`data=[]`，total=0                   |
| 当前页无数据（pageNum 越界） | `userIds=[]` → `data=[]`，total 仍为去重用户总数              |
| 用户在默认权限组且无自定义组 | `permGroups=[{0, null, [...]}]`                               |
| 用户在自定义组               | `permGroups=[{gid, groupName, [...]}]`，组名取自 `perm_group` |
| uniportal 账号精确查询       | userId 过滤条件下同样走去重分组，行为一致                     |

### 2.4 删除接口流程（`deleteProjectUserByUserId`）

外层新增删除按钮，按查询维度（`userId`）删除。**先查再删**流程：

```
入参校验（userId/targetUserId 非空、projectId 非空且 ≥0）→ verifyPermissions（不变，PROJECT_USER_DELETE）
→ rows = queryProjectUserByUserId(projectId, targetUserId)      // 该项目下该用户全部项目角色行（含 repo_id IS NULL 过滤，与查询口径一致）
→ if rows 为空：提示「未查询到相关数据」
→ deletable = rows 中非同步用户行（sync_flag 为 null 或 '0'）
→ if deletable 为空：提示「未查询到可删除的数据」
→ deleteByIds(deletable 的 id 列表)                             // 批量删除
→ if 删除行数 != deletable.size：提示「删除失败」
→ 刷新权限缓存 delUserPermission + deleteRedisToken（强制退出登录）
→ 返回删除行数；若存在被跳过的同步数据（syncCount>0）：「删除成功，N 条同步用户数据未处理」
```

关键点：

- **同步用户（`sync_flag` 非空且非 '0'）不可删除**，跳过并计入未处理提示，不报错；
- **仓库级角色行（`repo_id IS NOT NULL`）不在删除范围**（外层删除按钮针对项目级成员，与查询接口口径一致）；
- 删除成功即刷新目标用户权限缓存并强制退出登录（与单条删除 `deleteProjectUser` 一致）；
- **操作日志**：`SpaceUserLogHandler` 按 `targetUserId` 参数区分新接口——`before` 快照该用户项目角色行，`after` 写 `resourceId=targetUserId`、`resourceName=用户名`、`oldData=角色行快照`（不依赖 `@LogApi`，该注解已废弃清理）。

## 3. 类设计

### 3.1 新增 VO（`business/vo/permission/` 或与既有 permission VO 同包）

| 类                       | 字段                                                                                                                                                                                    | 说明                                                                               |
| ------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------- |
| `ProjectUserGroupVO`     | `userId`、`userName`、`gitcodeLogin`、`gitcodeName`、`giteeLogin`、`giteeName`、`openubmcLogin`、`openubmcName`、`githubLogin`、`githubName`、`List<ProjectUserPermGroupVO> permGroups` | 集合字段 getter/setter 防御性拷贝（`new ArrayList<>(...)`，遵守 ai_memory 规则 8） |
| `ProjectUserPermGroupVO` | `Long permGroupId`、`String permGroupName`、`List<ProjectAndRepoUserRoleAndBasicEntity> userRoleList`                                                                                   | 同上，防御性拷贝                                                                   |

### 3.2 修改类

| 类                              | 操作                                                                                                                                                              | 说明                           |
| ------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------ |
| `ProjectUserServiceImpl`        | 修改 `queryProjectUser` + 新增私有分组方法                                                                                                                        | 分组逻辑收敛为私有方法便于单测 |
| `ProjectUserRoleInfoMapper`     | 改 `countProjectUserByUserId` 注释（去重用户数）；删除 `queryProjectUserByUserIdLimit`；新增 `queryProjectUserIdsByUserIdLimit`、`queryProjectUserRolesByUserIds` | 删除需用户确认                 |
| `ProjectUserRoleInfoMapper.xml` | 同上同步                                                                                                                                                          | 删除需用户确认                 |

### 3.3 不变项

- `ProjectAndRepoUserRoleAndBasicEntity`（叶子行实体）、`QueryProjectUserEntity`（查询条件）、`UserDTO`、Controller、`applySortParams` 排序白名单、横向越权校验。

## 4. 数据模型设计

**不适用（无数据库变更）**：本次不新增/修改任何表、索引、字段，无 Liquibase changelog。复用：

- `user_role_info.perm_group_id`（`bigint NOT NULL DEFAULT '0'`，0=默认权限组）+ `idx_user_id` / `idx_user_role_info_project_repo(project_id, repo_id)`；
- `perm_group` 表（`perm_group_id` → `group_name`，LEFT JOIN 取组名）。

## 5. 性能设计

| 环节                      | 分析                                                                                                                                                                                                    |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ① COUNT(DISTINCT user_id) | 与现 COUNT(*) 同表同过滤，走 `idx_user_role_info_project_repo`；DISTINCT 开销受 project 下用户数约束，可控                                                                                              |
| ② 用户分页 GROUP BY       | 需对过滤后结果做分组/排序（`MAX(create_time)` 为 varchar 无法走索引），但仅限单项目数据量，无全表扫描；与现查询的 filesort 同级                                                                         |
| ③ 角色行 IN 查询          | `user_id IN (当前页用户)` 走 `idx_user_id`，行数 = 当前页用户 × 每用户角色数（受限）                                                                                                                    |
| 内存分组                  | 数据规模 = 当前页用户数 × 每用户权限组/角色数，远小于全量，无内存风险                                                                                                                                   |
| 对比现网                  | 原实现"行级分页"在"每用户多角色"时页内容碎片化；新实现每页展示整用户，页大小语义更贴合需求。总查询次数 3 次（现为 2 次），新增的一次为按当前页 userIds 的 `IN` 查询，行数受当前页用户数约束，无明显退化 |

**未决验证（部署后）**：真实库 EXPLAIN 确认 GROUP BY 分支执行计划与耗时（本仓无真实库连接，测试在 H2 验证等价性/结构）。

## 6. API接口设计

### 6.1 请求（不变）

`POST /gateway/openlibing-framework/project/user/query-project-user`，请求体：`projectId`（必传）、`userRole`、`accountLogin`、`accountPlatform`、`permGroupIds`、`sortColumn`、`sortOrder`、`pageNum`、`pageSize`。

### 6.2 响应（破坏性变化）

```json
{
  "code": 200,
  "msg": "success",
  "data": {
    "total": 2,
    "data": [
      {
        "userId": "u1001",
        "userName": "张三",
        "gitcodeLogin": "zhangsan",
        "gitcodeName": "zhangsan",
        "giteeLogin": null,
        "giteeName": null,
        "openubmcLogin": null,
        "openubmcName": null,
        "githubLogin": null,
        "githubName": null,
        "permGroups": [
          {
            "permGroupId": 0,
            "permGroupName": null,
            "userRoleList": [
              {
                "id": 1,
                "role": "项目管理员",
                "permGroupId": 0,
                "createTime": "..."
              }
            ]
          },
          {
            "permGroupId": 3,
            "permGroupName": "前端组",
            "userRoleList": [
              {
                "id": 5,
                "role": "项目成员",
                "permGroupId": 3,
                "createTime": "..."
              }
            ]
          }
        ]
      }
    ]
  }
}
```

### 6.3 契约变化说明

- `data.data` 元素：平铺角色行 → 用户节点（含 `permGroups` 子数组）；
- `total`：角色行数 → 去重用户数；
- 旧字段保持可用：用户节点内字段名与现叶子行字段名一致（`userId`、`userName`、`gitcodeLogin/Name` 等）；角色明细保留在 `userRoleList` 内（`id`、`role`、`permGroupId`、`createTime` 等）。
- 前端 `projectUserManage.vue`（跨仓，不在本工作区）需同步适配；后端部署需与前端发版协同确认。

### 6.4 删除接口（新增）

`POST /project/user/delete-project-user-by-user-id`

| 参数           | 必填 | 校验                                 | 说明                          |
| -------------- | ---- | ------------------------------------ | ----------------------------- |
| `userId`       | 是   | `@NotBlank`（OPERATION_USER_MSG）    | 操作人标识（与现有接口一致）  |
| `targetUserId` | 是   | `@NotBlank`（USER_INPUT_MSG）        | 被删除用户（查询维度 userId） |
| `projectId`    | 是   | `@NotNull @Min(0)`（PROJECT_ID_MSG） | 项目 ID                       |

响应：`DataResult<Integer>`（删除行数）；同步数据被跳过时 `msg` =「删除成功，N 条同步用户数据未处理」。

## 7. 安全设计

| 维度      | 分析                                                                                                                                                                         |
| --------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 鉴权/越权 | 横向越权校验 `verifyPermissions`（L93-94）原样保留，不因分组改造绕过                                                                                                         |
| SQL 注入  | `sortDbColumn`/`sortDirection` 仅由服务端白名单 `applySortParams` 赋值（仅 `create_time`/`ASC`/`DESC`）；新增 `userIds` 用 MyBatis `#{}` foreach 参数绑定；不引入 `${}` 拼接 |
| 输入面    | 请求参数与校验逻辑不变，无新增输入字段                                                                                                                                       |
| 敏感信息  | 不新增任何敏感字段输出；日志仅按现网风格（不打印请求/响应全量）                                                                                                              |
| 数据泄露  | 输出范围与现接口一致（同一 project 下成员），未扩大                                                                                                                          |
| 删除越权  | 删除接口同样先 `verifyPermissions(操作人, null, projectId, null, PROJECT_USER_DELETE)`；仅删除 `projectId + targetUserId` 精确命中的项目级行，参数全部 `#{}` 绑定，无拼接    |

## 8. 设计自检清单

- [x] 只修改用户指定业务仓（openlibing-framework）与允许的 openlibing-docs 归档范围；
- [x] 遵循目标仓既有架构：Service 层组装、Mapper XML 管理 SQL、resultMap 复用、VO 防御性拷贝（ai_memory 规则 8）；
- [x] 避免无关重构：不改 `applySortParams`、不改鉴权、不改 `QueryProjectUserEntity`/`UserDTO` 结构、不格式化无关代码；
- [x] 无硬编码凭证/敏感信息/危险默认值/注入风险（见 §7）；
- [x] 行为变化提供匹配测试：新增分组/去重/分页/空页/默认组单测，H2 用例适配新 mapper 方法（见 tasks.md）；
- [x] 破坏性契约变化：明确记录并需要前端同步（§6.3）；
- [x] 删除旧 mapper 方法：Phase 3 逐条向用户确认后再删（§1.3）。
