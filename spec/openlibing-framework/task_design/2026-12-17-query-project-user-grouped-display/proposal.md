# 项目成员列表按用户/权限组合并展示 — 需求提案

## 需求背景

`ProjectUserServiceImpl.queryProjectUser`（`POST /project/user/query-project-user`）当前返回平铺列表：一个用户若拥有多个角色/多个权限组，会以多条记录逐行展示，前端无法直观区分"谁在哪个权限组下有哪些角色"。现需要改为**合并展示**：第一个 key 按 `userId` 分组，第二个 key 按 `permGroupName` 分组。

用户提供的 `user_role_info` 表结构中关键字段：

```sql
perm_group_id bigint NOT NULL DEFAULT '0' COMMENT '权限组id，0=默认权限组'
```

即每个用户可挂多个权限组（0=默认权限组，其余为自定义组），组下可有多条角色记录。

## 功能描述

将 `queryProjectUser` 的 `data` 从"角色行平铺列表"改为"用户维度合并列表"：

1. **第一层分组 key = userId（用户）**：同一用户的全部角色记录合并到一个用户节点下；
2. **第二层分组 key = permGroupId / permGroupName（权限组）**：用户节点下再按权限组聚合，组内是该组下的角色明细列表；
3. 响应示例：

```json
{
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
              "createTime": "2026-12-01 10:00:00"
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
              "createTime": "2026-12-10 09:30:00"
            }
          ]
        }
      ]
    }
  ]
}
```

## 已确认决策

| 决策项              | 结论                                                                                             |
| ------------------- | ------------------------------------------------------------------------------------------------ |
| data 输出结构       | `List<用户>`，每项含用户级字段 + `permGroups:[{permGroupId, permGroupName, userRoleList:[...]}]` |
| total 口径          | 按**合并后的用户数**（去重用户计数，分页按用户维度，需改 SQL）                                   |
| 流程模式            | Full（涉及外部接口/契约变化）                                                                    |
| 关联 Issue          | 先开发，Issue 后补                                                                               |
| 开发分支（业务仓）  | `ZZT_202612_iter2_user`                                                                          |
| FE 需求名称（锚点） | 先用描述性标题「项目成员列表按用户/权限组合并展示」，待用户在需求平台给出正式名称后逐字替换      |

## 验收标准

1. `data` 顶层元素按用户聚合，同一用户不再出现多个平铺节点；
2. 用户节点内按权限组聚合，`permGroupId` 升序（0=默认权限组在前），组内角色明细与现网字段一致；
3. `total` 等于去重后的用户数，分页按用户维度正确生效（页大小 = 每页用户数，而非角色行数）；
4. 现有查询条件全部保持生效：`projectId`（必传）、`userRole`、`accountLogin`+`accountPlatform`（三方平台模糊 / uniportal 精确）、`permGroupIds`、`sortColumn`/`sortOrder`、`pageNum`/`pageSize`；
5. 横向越权校验（`verifyPermissions`）行为不变；
6. 单元测试覆盖：分组结构、total 去重口径、分页按用户、默认权限组 null 名称、空页边界；
7. 前端接口适配（`projectUserManage.vue` 不在本工作区，需前端同步改造并在联调中验证）。

## 影响范围

| 范围     | 说明                                                                                                                  |
| -------- | --------------------------------------------------------------------------------------------------------------------- |
| 后端     | `ProjectUserServiceImpl.queryProjectUser`、`ProjectUserRoleInfoMapper.xml`、`ProjectUserRoleInfoMapper.java`、新增 VO |
| 数据库   | 无 schema 变更（复用 `user_role_info.perm_group_id` + `perm_group` 表）                                               |
| 接口契约 | **破坏性变化**：`data` 元素结构由平铺行变为嵌套用户节点                                                               |
| 前端     | `projectUserManage.vue`（跨仓，不在本工作区）需同步改造                                                               |
