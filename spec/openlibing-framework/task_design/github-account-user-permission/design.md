# 按 GitHub 账号查询与新增人员权限 — 详细设计

- 业务仓：`openlibing-framework`
- 业务 Issue：https://gitcode.com/openlibing/openlibing-framework/issues/227
- 开发分支：`ZZT_202612_iter1_user`
- 流程模式：Standard

## 1. 方案设计

### 1.1 需求背景

平台用户除 gitcode、gitee、openubmc、uniportal 外，还可以使用 GitHub 账号登录。管理员在产业成员、项目成员、系统成员、黑名单用户以及用户数据看板中检索或授权人员时，只能按前几个平台的账号名操作，GitHub 账号用户的检索、授权和账号信息展示缺失。

### 1.2 现状

| 能力                                                                      | 现状                                                                |
| ------------------------------------------------------------------------- | ------------------------------------------------------------------- |
| 三方账号解析（`CommonServiceImpl.getUser` / `getUsers` / 批量 `getUser`） | 已支持 `accountPlatform=github`，SQL 分支查 `user_info_github`      |
| 产业成员、系统成员、黑名单用户、用户看板的查询与新增                      | 复用上述解析链路，按 GitHub 账号精确匹配在后端已可用                |
| 项目成员批量新增                                                          | 复用批量解析链路，按 GitHub 账号新增在后端已可用                    |
| 项目成员模糊查询                                                          | `isFuzzySearchPlatform` 不含 github，SQL 无 github 的 `LIKE` 分支   |
| 列表展示                                                                  | 项目、产业、系统成员列表与黑名单列表的实体和 SQL 无 GitHub 账号字段 |
| 用户看板                                                                  | `bindFlag` 绑定判断与导出 Excel 不含 GitHub                         |

### 1.3 目标方案

1. 项目成员模糊查询的平台集合加入 github，SQL 两处查询片段同步增加 github 分支。
2. 各列表查询增加 `LEFT JOIN user_info_github`，实体增加 `githubLogin` / `githubName`。
3. 用户看板三条 SQL 增加 `LEFT JOIN user_info_github`，`bindFlag=1/2` 的判断计入 GitHub，导出 Excel 追加两列。
4. 项目成员按 GitHub 账号批量新增：沿用既有批量解析与写入链路，不改代码，用单元测试固化 GitHub 平台的既有行为。
5. 其余精确匹配的查询与新增链路不改代码，用单元测试固化 GitHub 平台的既有行为。

### 1.4 范围边界

- 不做：前端改造、表结构变更、新增接口、仓库成员的 GitHub 支持、`getUserBindInfo` 的 GitHub 展示。
- 产业成员、系统成员、黑名单用户沿用精确匹配，不做模糊查询。

## 2. 实现逻辑设计

### 2.1 项目成员模糊查询

调用入口 `ProjectUserServiceImpl.queryProjectUser`。

1. `isFuzzySearchPlatform` 增加 `PLATFORM_GITHUB`，github 账号走 UNION 双表模糊路径（`countProjectUser` + `queryProjectUserByLimit`），不再进入 `commonService.getUser` 精确路径。
2. `ProjectUserRoleInfoMapper.xml`：
   - `userQueryWithConditions`：增加 `LEFT JOIN user_info_github github`，查询列增加 `github.account_login`、`github.account_name`；账号筛选增加 github 的 `LIKE CONCAT('%', #{info.accountLogin}, '%')` 分支。
   - `projectUserQueryWithConditions`：查询列增加两个 `NULL as github_login` / `NULL as github_name`，与上一片段列数对齐；模糊平台判断加入 github。
   - `projectAndRepoUserResultMap` 增加 `githubLogin`、`githubName` 映射。
3. 结果组装：`accountPlatform=github` 且账号未登录平台时，把 `accountLogin` / `accountName` 回填到 `githubLogin` / `githubName`，与 gitcode、gitee、openubmc 的处理一致。

### 2.2 产业成员、系统成员列表

`UserRoleMapper.xml`：

- `userRoleAndBasicInfoMap`（系统成员，`queryUserByLimit`）和 `userSpaceRoleMap`（产业成员，`querySpaceRoleAndUserByLimit`）增加 `githubLogin` / `githubName` 映射。
- 两条 SQL 增加 `LEFT JOIN user_info_github` 与对应查询列。

### 2.3 黑名单列表

`BlacklistUserMapper.xml` 的 `queryByLimit` 增加 `LEFT JOIN user_info_github` 与查询列，`blacklistUserMap` 增加映射。

### 2.4 用户数据看板

`UserBasicMapper.xml`：

- `userAccountBindMap` 增加 `githubAccountLogin` / `githubAccountName` 映射。
- `queryUserAccountBindInfo`、`downloadUserAccountBindInfo`、`queryUserAccountBindCount` 三条 SQL 增加 `LEFT JOIN user_info_github github`。
- `bindFlag=1` 的条件追加 `OR github.user_id IS NOT NULL`；`bindFlag=2` 的条件追加 `AND github.user_id IS NULL`。GitHub 绑定的用户在 `bindFlag=1` 下可见、在 `bindFlag=2` 下不再被归为未绑定。

`UserDataDashboardServiceImpl.exportUserData`：表头与数据行在末尾追加“GitHub用户名”“GitHub用户昵称”两列。

### 2.5 项目成员按 GitHub 账号批量新增

调用入口 `/project/user/add-project-user`，入参 `BatchAddUserDTO`：`accountPlatform=github`，`accountLogins` 为 GitHub 账号名列表（一次最多 10 个）。

链路：`ProjectUserServiceImpl.addProjectUserData` → `commonService.getUser(userEmails, accountPlatform, accountLogins)` → `getUserByAccountLogin` → `ThreePartyUserInfoMapper.queryByPlatformAndLogins` 查 `user_info_github`，得到每个账号对应的 openLiBing 用户 id，再走既有的查重、批量写入与权限缓存刷新。

该链路没有按平台做限制的分支，Java 代码不变。本次补充单元测试固化以下行为：

- `accountPlatform=github` 时以小写 `github` 调用 `queryByPlatformAndLogins`。
- 账号未登录过平台、未关联平台用户、已有角色时，返回与现有平台一致的提示；解析成功的账号正常写入项目成员。

约束：与现有平台一致，只有登录过 openLiBing 并已关联平台用户 id 的 GitHub 账号才能新增为项目成员；从未登录过平台的 GitHub 账号会提示“用户未登录过openLiBing平台，请确认”。

### 2.6 其余精确匹配查询与新增

产业成员、系统成员、黑名单用户、用户看板的查询与新增，通过 `accountPlatform` 路由到 `user_info_github`，Java 代码不变。本次补充单元测试固化以下行为：

- `accountPlatform=github` 时以小写 `github` 调用 `ThreePartyUserInfoMapper`。
- 账号不存在、未关联平台用户、关联用户不存在时，返回与现有平台一致的提示。

## 3. 类设计

| 类 / 文件                              | 变更                                                          |
| -------------------------------------- | ------------------------------------------------------------- |
| `ProjectUserServiceImpl`               | `isFuzzySearchPlatform` 加入 github；结果组装回填 github 账号 |
| `ProjectAndRepoUserRoleAndBasicEntity` | 新增 `githubLogin`、`githubName`                              |
| `UserRoleAndBasicInfoEntity`           | 新增 `githubLogin`、`githubName`                              |
| `UserSpaceRoleEntity`                  | 新增 `githubLogin`、`githubName`                              |
| `BlacklistUserEntity`                  | 新增 `githubLogin`、`githubName`                              |
| `UserAccountBindInfoEntity`            | 新增 `githubAccountLogin`、`githubAccountName`                |
| `UserDataDashboardServiceImpl`         | 导出增加两列                                                  |
| `ProjectUserRoleInfoMapper.xml`        | 见 2.1                                                        |
| `UserRoleMapper.xml`                   | 见 2.2                                                        |
| `BlacklistUserMapper.xml`              | 见 2.3                                                        |
| `UserBasicMapper.xml`                  | 见 2.4                                                        |

实体均使用 Lombok `@Data`，新增字段为字符串，无需防御性拷贝。

## 4. 数据模型设计

不涉及表结构变更。只读使用既有表 `user_info_github`（`account_login`、`account_name`、`user_id`）。

## 5. 性能设计

- 每条列表 SQL 增加一个按 `user_id` 关联的 `LEFT JOIN`，与现有 gitcode、gitee、openubmc 关联方式相同。
- `user_info_github.user_id` 是否有索引需在联调环境确认；缺失时按存量平台表的索引口径补建，属于独立的数据库变更。
- github 模糊查询沿用 `LIKE '%关键字%'`，与现有平台行为一致。

## 6. API接口设计

不新增、不修改接口路径与入参。

返回体新增字段（向后兼容）：

| 接口                                                    | 新增字段                                  |
| ------------------------------------------------------- | ----------------------------------------- |
| `/project/user/query-project-user`                      | `githubLogin`、`githubName`               |
| `/manage/product/user/query-product-user`               | `githubLogin`、`githubName`               |
| `/manage/system/user/query-system-user`                 | `githubLogin`、`githubName`               |
| `/manage/system/user/query-blacklist-user`              | `githubLogin`、`githubName`               |
| `/manage/user-data-dashboard/query-user-data-dashboard` | `githubAccountLogin`、`githubAccountName` |

调用约定不变：查询与新增时传 `accountPlatform=github`、`accountLogin` 为 GitHub 账号名；项目成员批量新增传 `accountPlatform=github` 与 `accountLogins`。导出 Excel 在原 10 列之后追加两列。

## 7. 安全设计

### 鉴权

不涉及。各接口的横向越权校验与角色校验逻辑不变。

### 敏感信息

不涉及。只读取 GitHub 账号名与昵称，不读取 token。

### 硬编码

不涉及。平台名使用 `ProjectConstant.AccountPlatform.PLATFORM_GITHUB`；SQL 中表名由 MyBatis `choose` 白名单分支选择，账号名使用 `#{}` 参数绑定。

### 审计日志

不涉及。新增成员、新增黑名单、导出看板沿用既有 `@LogApi` 配置。

## 附录：测试策略

- `CommonServiceImplTest`：GitHub 平台的精确解析路径与错误提示。
- `ThreePartyUserInfoMapperTest`（H2）：补建 `user_info_github`，覆盖 `queryByLogin`、`queryByPlatformAndLogins` 的 github 分支。
- `ProjectUserServiceImplTest`：github 走模糊路径；结果组装回填 github 账号；按 GitHub 账号批量新增项目成员（成功、未登录平台、已有角色）。
- `UserDataDashboardServiceImplTest`：导出包含 GitHub 两列。
- 新增 H2 Mapper 测试：项目成员 UNION 两片段列对齐与 github 模糊匹配；看板 `bindFlag=1/2` 对仅绑定 GitHub 用户的判定；产业、系统成员列表与黑名单列表返回 GitHub 字段。
- 改动 Java 行增量覆盖率 ≥80%。
