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
3. 用户看板三条 SQL 增加 `LEFT JOIN user_info_github`，绑定判断计入 GitHub，导出 Excel 追加 GitHub 用户名列。
4. 项目成员按 GitHub 账号批量新增：沿用既有批量解析与写入链路，不改代码，用单元测试固化 GitHub 平台的既有行为。
5. 其余精确匹配的查询与新增链路不改代码，用单元测试固化 GitHub 平台的既有行为。
6. 用户自测阶段追加的四项调整（项目成员只查 `user_role_info`、成员列表专用 count、看板筛选与 `bindFlag` 新口径、导出列调整）见第 8 节，第 8 节与前文冲突时以第 8 节为准。

### 1.4 范围边界

- 不做：前端改造、表结构变更、新增接口、仓库成员的 GitHub 支持、`getUserBindInfo` 的 GitHub 展示。
- 产业成员、系统成员、黑名单用户沿用精确匹配，不做模糊查询。

## 2. 实现逻辑设计

### 2.1 项目成员模糊查询

调用入口 `ProjectUserServiceImpl.queryProjectUser`。

1. `isFuzzySearchPlatform` 增加 `PLATFORM_GITHUB`，github 账号走模糊路径，不再进入 `commonService.getUser` 精确路径。
2. `ProjectUserRoleInfoMapper.xml`（自测阶段已调整为只查 `user_role_info`，见 8.1）：
   - 查询只读 `user_role_info` 并关联各平台账号表，`LEFT JOIN user_info_github github`，查询列包含 `github.account_login`、`github.account_name`。
   - 模糊平台的账号筛选使用 `LIKE CONCAT('%', #{info.accountLogin}, '%')`，github 已加入模糊平台集合。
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
- 绑定判断计入 GitHub：按平台判断绑定（github）时使用 `github.user_id IS NOT NULL`，判断未绑定时使用 `github.user_id IS NULL`。仅绑定 GitHub 的用户不再被归为未绑定。
- 谓词分组要求：各 `bindFlag` 分支都必须生成独立带括号的条件组，形如 `AND (既有条件 OR github.user_id IS NOT NULL)`、`AND (... AND github.user_id IS NULL)`。禁止把 `OR github.user_id IS NOT NULL` 直接追加在 `<if>` 片段末尾，否则 `OR` 的优先级高于 `AND`，会绕过其他筛选条件。实现上三条 SQL 都用 `<choose>` 互斥生成分支，每个分支自带括号，没有顶层 `OR`。

`bindFlag` 取值、用户筛选条件和导出列在自测阶段做了调整，见 8.3。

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
| `UserDataDashboardServiceImpl`         | 导出包含 GitHub 用户名列，见 8.3                              |
| `ManageController`                     | 看板与导出的 `bindFlag` 改为可选，取值范围 0~7，见 8.3        |
| `CommonService` / `CommonServiceImpl`  | `getUsers` 改为 `queryByUserNameOrLogin`，见 8.3              |
| `ProjectUserRoleInfoMapper.xml`        | 见 2.1、8.1                                                   |
| `UserRoleMapper.xml`                   | 见 2.2、8.2                                                   |
| `BlacklistUserMapper.xml`              | 见 2.3                                                        |
| `UserBasicMapper.xml`                  | 见 2.4                                                        |

实体均使用 Lombok `@Data`，新增字段为字符串，无需防御性拷贝。

## 4. 数据模型设计

不涉及表结构变更。只读使用既有表 `user_info_github`（`account_login`、`account_name`、`user_id`）。

## 5. 性能设计

- 每条列表 SQL 增加一个按 `user_id` 关联的 `LEFT JOIN`，与现有 gitcode、gitee、openubmc 关联方式相同。
- `user_info_github.user_id` 是否有索引需在联调环境确认；缺失时按存量平台表的索引口径补建，属于独立的数据库变更。
- 行放大风险：`LEFT JOIN user_info_github` 按 `user_id` 关联，如果同一 `user_id` 在账号表中存在多行（账号改名、历史数据残留等），列表会出现重复用户，`count` 会比列表条数多。账号表 `user_id` 是否唯一在代码仓内无法确认，需在数据库核实。若存在多行，改为去重关联或使用 `COUNT(DISTINCT ...)`。项目成员、产业成员、系统成员、黑名单列表新增的关联同理。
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

调用约定：查询与新增时传 `accountPlatform=github`、`accountLogin` 为 GitHub 账号名；项目成员批量新增传 `accountPlatform=github` 与 `accountLogins`。

用户看板与导出的入参有两处对外契约调整（不兼容，前端需同步），详见 8.3：

- `bindFlag` 由必填改为可选，取值含义按平台重新定义，范围 0~7。
- 导出 Excel 由 12 列（各平台用户名 + 昵称）调整为 7 列，只保留各平台用户名。

## 7. 安全设计

### 鉴权

不涉及。各接口的横向越权校验与角色校验逻辑不变。

### 敏感信息

不涉及。只读取 GitHub 账号名与昵称，不读取 token。

### 硬编码

不涉及。平台名使用 `ProjectConstant.AccountPlatform.PLATFORM_GITHUB`；SQL 中表名由 MyBatis `choose` 白名单分支选择，账号名使用 `#{}` 参数绑定。

### 审计日志

不涉及。新增成员、新增黑名单、导出看板沿用既有 `@LogApi` 配置。

## 8. 自测阶段追加的调整

以下四项是用户自测时提出的调整，均已编码并提交到开发分支，与本节冲突的早期设计以本节为准。

### 8.1 项目成员只查询 `user_role_info`

调用入口 `ProjectUserServiceImpl.queryProjectUser`。

- 项目成员列表不再合并查询 `project_user_role_info`（同步的仓库成员），只查询 `user_role_info` 一张表，总数和列表合并为一条查询。
- SQL 增加 `userrole.repo_id IS NULL`，只取项目级角色记录。仓库级角色记录 `repo_id` 不为空，不属于项目成员列表范围。生产环境已确认 `user_role_info` 无脏数据，可以使用该条件。
- 角色条件只在传入 `userRole` 时生效；未传 `userRole` 时返回项目下的全部项目级角色，包括 `committer_project`。
- 测试环境 EXPLAIN 对比（项目 3）：带 `repo_id IS NULL` 时命中索引 `idx_user_role_info_project_repo`，`key_len=10`、`rows=237`；不带时 `key_len=5`、`rows=3988`。
- 删除不再使用的 `queryProjectUserByLimit`、`countProjectUser` 和 `source_table` 列。

### 8.2 成员列表专用 count

现象：产业成员（`ProductUserController.queryProductUser`）和系统成员（`SystemUserController.querySystemUser`）两个接口的总数与列表条数不一致，总数偏多。

原因：两个接口的列表 SQL（`querySpaceRoleAndUserByLimit`、`queryUserByLimit`）关联了 `user_basic_info`，没有基础信息记录的角色行不会出现在列表里，但共用的 `count` SQL 没有这个关联，仍会统计这些行。

方案：`UserRoleMapper.xml` 新增 `countUserWithBasicInfo`，筛选条件与 `count` 相同，并增加 `JOIN user_basic_info`。两个接口改用新方法统计。

共用的 `count` 保持不变，其余调用方对应的列表 SQL 不带该关联（`UserBasicServiceImpl`、`PermGroupInternalServiceImpl` 两处、`InternalServerImpl`），改了会造成新的不一致或改变权限可见性判断。

说明：该调整解决“总数比列表多”。如果出现“列表比总数多”，原因是同一用户在同一平台有多条账号记录导致列表重复，需要另行排查。

### 8.3 用户看板筛选、`bindFlag` 与导出列

涉及接口：`ManageController.queryUserDataDashboard`、`ManageController.exportUserData`。

用户筛选：

- `userName` 与 `accountLogin` 可以同时作为查询条件，两者同时传入时取交集。
- `accountLogin` 与 `accountPlatform` 绑定使用，`accountLogin` 代表 `accountPlatform` 所指平台的账号。只传 `accountLogin` 不传平台时返回“已传入用户账号信息，但未选择账号平台”。
- `CommonService.getUsers` 改为 `queryByUserNameOrLogin`，对应新增 SQL `UserBasicMapper.queryByUserNameOrLogin`，一条 SQL 完成筛选，替代原来“账号优先于用户名”的分支逻辑。
- 账号在对应平台查不到时，沿用 `getUser` 的提示（未登录 openLiBing、未关联平台用户 id、用户信息不存在）。未知平台直接返回空结果，避免退化为全量查询。
- 删除不再使用的 `queryByUserName`、`updateUserEmail`。

`bindFlag` 取值（三条看板 SQL 同步调整）：

| 取值   | 含义                     |
| ------ | ------------------------ |
| 空 / 0 | 查询全量                 |
| 1      | 查询绑定 w3 账号的       |
| 2      | 查询绑定 gitcode 账号的  |
| 3      | 查询绑定 gitee 账号的    |
| 4      | 查询绑定 github 账号的   |
| 5      | 查询绑定 openubmc 账号的 |
| 6      | 查询未绑定账号的         |
| 7      | 查询绑定任一三方账号的   |

- `bindFlag` 由必填改为可选，入参校验范围由 0 到 2 调整为 0 到 7。
- 原取值 1（已绑定）、2（未绑定）的含义已变，属于不兼容调整，前端需同步修改。

导出 Excel：

- 表头依次为：账号标识、用户名、Uniportal用户名、GitCode用户名、Gitee用户名、GitHub用户名、OpenUBMC用户名。
- 去掉各平台昵称列，只保留用户名，列数由 12 调整为 7。同样属于不兼容调整。

## 附录：测试策略

- `CommonServiceImplTest`：GitHub 平台的精确解析路径与错误提示。
- `ThreePartyUserInfoMapperTest`（H2）：补建 `user_info_github`，覆盖 `queryByLogin`、`queryByPlatformAndLogins` 的 github 分支。
- `ProjectUserServiceImplTest`：github 走模糊路径；结果组装回填 github 账号；按 GitHub 账号批量新增项目成员（成功、未登录平台、已有角色）。
- `UserDataDashboardServiceImplTest`：导出包含 GitHub 用户名列。
- 新增 H2 Mapper 测试（`GithubAccountMapperH2Test`）：项目成员 github 模糊匹配且只读 `user_role_info`；看板各 `bindFlag` 取值对仅绑定 GitHub 用户的判定；看板用户名与账号同时筛选、平台不匹配、未知平台；产业、系统成员列表与黑名单列表返回 GitHub 字段；成员列表 count 与列表条数一致。
- 改动 Java 行增量覆盖率 ≥80%（尚未实测）。
- 待补充：在 H2 Mapper 测试中构造同一 `user_id` 多行账号数据，验证看板列表无重复用户、count 与列表条数一致；带 `userName` 等其他筛选条件时，GitHub 绑定用户仍须满足这些筛选条件，count 与列表条数一致。
