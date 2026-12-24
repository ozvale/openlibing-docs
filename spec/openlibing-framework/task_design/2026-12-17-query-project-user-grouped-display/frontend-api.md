# 项目用户接口文档（前端参考）

> 适用后端分支：`ZZT_202612_iter2_user`
> 接口新增/变更：查询接口改为按 userId 分组、按权限组二次分组的合并展示；新增按 userId 维度删除接口。

## 通用约定

### 响应结构 DataResult

```json
{
  "code": 200,
  "msg": "操作成功",
  "data": {}
}
```

| 字段 | 类型   | 说明                                                                |
| ---- | ------ | ------------------------------------------------------------------- |
| code | int    | 状态码，成功为 `ResultStatusConstant.SUCCESS`，失败见各接口提示信息 |
| msg  | string | 提示信息                                                            |
| data | object | 业务数据，见各接口                                                  |

### 鉴权

所有接口通过 `userId` 参数标识操作人（后端做横向越权校验），非登录态 Cookie/Session 校验。

---

## 1. 查询项目用户（合并分组展示）

`POST /project/user/query-project-user`

### Query 参数

| 参数   | 类型   | 必填 | 校验                          | 说明          |
| ------ | ------ | ---- | ----------------------------- | ------------- |
| userId | string | 是   | @NotBlank（"操作人不能为空"） | 操作人 userId |

### Body 参数（JSON，UserDTO）

| 字段            | 类型   | 必填 | 校验                     | 说明                                              |
| --------------- | ------ | ---- | ------------------------ | ------------------------------------------------- |
| productId       | int    | 否   | -                        | 产业 id                                           |
| projectId       | int    | 否   | -                        | 项目 id                                           |
| repoId          | int    | 否   | -                        | 仓库 id                                           |
| userEmail       | string | 否   | -                        | 邮箱                                              |
| userRole        | string | 否   | -                        | 用户角色                                          |
| accountLogin    | string | 否   | -                        | 三方平台登录名                                    |
| accountPlatform | string | 否   | -                        | 三方平台名                                        |
| pageNum         | int    | 是   | @NotNull、@Min(1)        | 页码                                              |
| pageSize        | int    | 是   | @NotNull、@Range(10,100) | 每页条数                                          |
| sortColumn      | string | 否   | 白名单：`createTime`     | 排序字段（非法值忽略）                            |
| sortOrder       | string | 否   | ascending / descending   | 排序方向                                          |
| permGroupIds    | long[] | 否   | -                        | 权限组 id 列表（一页化平铺列表筛选；空 = 全部组） |
| userName        | string | 否   | -                        | 用户名称模糊查询                                  |

### 返回结构 data

```json
{
  "list": [用户节点],
  "total": 20
}
```

`total` 为**去重后的用户数**（按 userId 维度分页，非角色行数）。

### 用户节点（第一层，按 userId 分组）

| 字段          | 类型   | 说明                                                        |
| ------------- | ------ | ----------------------------------------------------------- |
| userId        | string | 用户 id（user_role_info.user_id）                           |
| userName      | string | 用户名                                                      |
| gitcodeLogin  | string | gitcode 账号 login                                          |
| gitcodeName   | string | gitcode 账号名称                                            |
| giteeLogin    | string | gitee 账号 login                                            |
| giteeName     | string | gitee 账号名称                                              |
| openubmcLogin | string | openubmc 账号 login                                         |
| openubmcName  | string | openubmc 账号名称                                           |
| githubLogin   | string | github 账号 login                                           |
| githubName    | string | github 账号名称                                             |
| permGroups    | array  | 权限组列表，**按 permGroupId 升序**（0 = 默认权限组在最前） |

### 权限组节点（第二层）

| 字段          | 类型   | 说明                                         |
| ------------- | ------ | -------------------------------------------- |
| permGroupId   | long   | 权限组 id（0 = 默认权限组）                  |
| permGroupName | string | 权限组名称（默认权限组为 null）              |
| userRoleList  | array  | 该组下角色行列表（平铺数据，含三方账号字段） |

### 角色行（userRoleList 元素）

| 字段            | 类型   | 说明                                      |
| --------------- | ------ | ----------------------------------------- |
| id              | int    | 主键（删除用）                            |
| userId          | string | 用户 id                                   |
| userName        | string | 用户名                                    |
| userEmail       | string | 用户邮箱                                  |
| role            | string | 角色（如项目成员、项目管理员）            |
| productId       | int    | 归属产业                                  |
| projectId       | int    | 归属项目                                  |
| repoId          | int    | 归属仓库（项目维度为 null）               |
| permGroupId     | long   | 权限组 id                                 |
| createTime      | string | 创建时间                                  |
| updateTime      | string | 更新时间                                  |
| syncFlag        | string | 同步标识（1-4 = 同步数据，空 = 手动创建） |
| accountId       | string | 三方账号 id（无 userId 场景）             |
| accountLogin    | string | 三方账号 login                            |
| accountName     | string | 三方账号名称                              |
| accountPlatform | string | 三方账号平台类型                          |
| gitRole         | string | gitee/gitcode 平台角色                    |
| gitcodeLogin    | string | gitcode 账号 login                        |
| gitcodeName     | string | gitcode 账号名称                          |
| giteeLogin      | string | gitee 账号 login                          |
| giteeName       | string | gitee 账号名称                            |
| openubmcLogin   | string | openubmc 账号 login                       |
| openubmcName    | string | openubmc 账号名称                         |
| githubLogin     | string | github 账号 login                         |
| githubName      | string | github 账号名称                           |
| permGroupName   | string | 权限组名称（默认组为 null）               |

### 请求示例

```
POST /project/user/query-project-user?userId=operator123
Content-Type: application/json

{
  "projectId": 1,
  "pageNum": 1,
  "pageSize": 10,
  "sortColumn": "createTime",
  "sortOrder": "descending",
  "userName": "张三"
}
```

### 响应示例

```json
{
  "code": 200,
  "msg": "操作成功",
  "data": {
    "total": 2,
    "list": [
      {
        "userId": "user001",
        "userName": "张三",
        "gitcodeLogin": "zhangsan",
        "gitcodeName": "张三",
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
                "id": 101,
                "userId": "user001",
                "userName": "张三",
                "userEmail": "zhangsan@example.com",
                "role": "project_member",
                "productId": 1,
                "projectId": 1,
                "repoId": null,
                "permGroupId": 0,
                "createTime": "2026-12-17 10:00:00",
                "updateTime": "2026-12-17 10:00:00",
                "syncFlag": null,
                "accountId": null,
                "accountLogin": null,
                "accountName": null,
                "accountPlatform": null,
                "gitRole": null,
                "gitcodeLogin": "zhangsan",
                "gitcodeName": "张三",
                "giteeLogin": null,
                "giteeName": null,
                "openubmcLogin": null,
                "openubmcName": null,
                "githubLogin": null,
                "githubName": null,
                "permGroupName": null
              }
            ]
          },
          {
            "permGroupId": 5,
            "permGroupName": "核心贡献者",
            "userRoleList": [
              {
                "id": 102,
                "userId": "user001",
                "userName": "张三",
                "role": "project_member",
                "projectId": 1,
                "repoId": null,
                "permGroupId": 5,
                "permGroupName": "核心贡献者",
                "syncFlag": null
              }
            ]
          }
        ]
      },
      {
        "userId": "user002",
        "userName": "李四",
        "gitcodeLogin": "lisi",
        "gitcodeName": "李四",
        "permGroups": [
          {
            "permGroupId": 0,
            "permGroupName": null,
            "userRoleList": []
          }
        ]
      }
    ]
  }
}
```

> 注意：无角色行时用户节点仍保留，`permGroups` 中默认组 `userRoleList` 为空数组。

---

## 2. 删除项目用户（按 userId 维度）

`POST /project/user/delete-project-user-by-user-id`

删除指定 `projectId` 下、指定 `targetUserId` 的**全部项目角色行**（`repo_id IS NULL`，与查询接口"按 userId 分组"的内容一致）。

### Query 参数

| 参数         | 类型   | 必填 | 校验                                  | 说明            |
| ------------ | ------ | ---- | ------------------------------------- | --------------- |
| userId       | string | 是   | @NotBlank（"操作人不能为空"）         | 操作人 userId   |
| targetUserId | string | 是   | @NotBlank（"用户输入不合法"）         | 目标用户 userId |
| projectId    | int    | 是   | @NotNull、@Min(0)（"项目ID不能为空"） | 项目 id         |

### 处理逻辑

1. 横向越权校验（操作人须有项目删除权限）
2. **先查再删**：查询该项目下该用户全部项目角色行；查无数据 → 返回提示"未查询到相关数据"
3. 过滤同步数据（`syncFlag` 非空且非 `0` 的行保留，不删除）；无可删数据 → 返回提示"未查询到可删除的数据"
4. 按可删行 id 批量删除；删除行数与预期不符 → 返回删除失败提示
5. 删除后刷新该用户权限缓存并强制退出登录

### 返回结构 data

```json
{
  "code": 200,
  "msg": "删除成功",
  "data": 2
}
```

`data` 为实际删除的角色行数（int）。

### 提示信息汇总

| 场景                         | code | msg                              | data     |
| ---------------------------- | ---- | -------------------------------- | -------- |
| 删除成功（无同步数据）       | 成功 | 删除成功                         | 删除行数 |
| 删除成功（有同步数据被保留） | 成功 | 删除成功，N 条同步用户数据未处理 | 删除行数 |
| 查无该用户数据               | 失败 | 未查询到相关数据                 | -        |
| 全部为同步数据               | 失败 | 未查询到可删除的数据             | -        |
| 删除行数与预期不符           | 失败 | 删除失败                         | -        |
| 参数校验失败                 | 失败 | 对应校验提示                     | -        |
| 无权限                       | 失败 | 无权限访问或操作                 | -        |

### 请求示例

```
POST /project/user/delete-project-user-by-user-id?userId=operator123&targetUserId=user001&projectId=1
```

### 响应示例

```json
{
  "code": 200,
  "msg": "删除成功，1 条同步用户数据未处理",
  "data": 2
}
```

---

## 3. 按 userId 查询项目用户角色绑定详情

`POST /project/user/query-project-user-by-user-id`

查询指定 `projectId` 下、指定 `targetUserId` 绑定的全部项目角色（`repo_id IS NULL`），返回**单个用户节点**，结构与查询接口的 list 元素完全一致，可直接用于详情查看 / 编辑回显。

### Query 参数

| 参数         | 类型   | 必填 | 校验                                  | 说明            |
| ------------ | ------ | ---- | ------------------------------------- | --------------- |
| userId       | string | 是   | @NotBlank（"操作人不能为空"）         | 操作人 userId   |
| targetUserId | string | 是   | @NotBlank（"用户输入不合法"）         | 目标用户 userId |
| projectId    | int    | 是   | @NotNull、@Min(0)（"项目ID不能为空"） | 项目 id         |

### 返回结构 data

```json
{
  "code": 200,
  "msg": "操作成功",
  "data": {
    "userId": "user001",
    "userName": "张三",
    "gitcodeLogin": "zhangsan",
    "gitcodeName": "张三",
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
            "id": 101,
            "userId": "user001",
            "userName": "张三",
            "role": "project_member",
            "projectId": 1,
            "repoId": null,
            "permGroupId": 0,
            "permGroupName": null,
            "syncFlag": null
          }
        ]
      }
    ]
  }
}
```

用户节点与权限组节点的字段定义同「接口 1」。

### 提示信息

| 场景                       | code | msg                         |
| -------------------------- | ---- | --------------------------- |
| 查询成功                   | 成功 | 操作成功（data 为用户节点） |
| 该用户在该项目下无角色绑定 | 失败 | 未查询到相关数据            |
| 参数校验失败               | 失败 | 对应校验提示                |
| 无权限                     | 失败 | 无权限访问或操作            |

---

## 4. 按 userId + 权限组删除项目用户

`POST /project/user/delete-project-user-by-user-id-and-group`

删除指定 `projectId` 下、指定 `targetUserId`、指定权限组 `permGroupId` 内的全部项目角色行（`repo_id IS NULL`）。处理逻辑与「接口 2」一致（先查再删、跳过同步数据、刷新权限缓存并强制退出登录）。

### Query 参数

| 参数         | 类型   | 必填 | 校验                                  | 说明                                        |
| ------------ | ------ | ---- | ------------------------------------- | ------------------------------------------- |
| userId       | string | 是   | @NotBlank（"操作人不能为空"）         | 操作人 userId                               |
| targetUserId | string | 是   | @NotBlank（"用户输入不合法"）         | 目标用户 userId                             |
| projectId    | int    | 是   | @NotNull、@Min(0)（"项目ID不能为空"） | 项目 id                                     |
| permGroupId  | long   | 否   | 无（缺省视为默认组）                  | 权限组 id（**null 或 0 均视为默认权限组**） |

### 返回结构与提示信息

与「接口 2」一致：`data` 为实际删除行数；提示信息含"删除成功，N 条同步用户数据未处理"（部分同步保留）、"未查询到相关数据，请确认userId是否正确"、"未查询到可删除的数据"、"删除失败，请联系运维人员"。

### 请求示例

```
POST /project/user/delete-project-user-by-user-id-and-group?userId=operator123&targetUserId=user001&projectId=1&permGroupId=5
```

### 响应示例

```json
{
  "code": 200,
  "msg": "删除成功",
  "data": 3
}
```
