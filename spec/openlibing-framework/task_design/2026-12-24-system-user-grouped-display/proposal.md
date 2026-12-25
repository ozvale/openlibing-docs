# 系统成员按 userId 合并展示与按用户维度增删查

## 需求背景

- 系统成员（系统角色用户）在 `user_role_info` 表中一个用户对应多条角色记录，`querySystemUser` 原有返回为"角色行平铺"结构，一个用户出现多次，不直观、无法在成员信息上维护权限。
- 与项目成员 `queryProjectUser` 合并展示改造（MR #586）同构，系统成员列表按 **userId 分组**展示。
- 系统成员数据在库中 `product_id / project_id / repo_id` 三列恒为 NULL（仅由 `addSystemUser` 手动新增写入），`perm_group_id` 恒为默认组 0。
- 前端需要：列表合并展示 + 详情回显（按 userId 单独查询）+ 按用户维度删除。

## 验收标准

1. `querySystemUser` 返回按 userId 分组的用户节点列表，`total` 为去重用户数（与项目成员口径一致）。
2. 新增 `POST /manage/system/user/query-system-user-by-user-id`：按 userId 返回单个用户节点（含全部系统角色行），供详情/编辑回显。
3. 新增 `POST /manage/system/user/delete-system-user-by-user-id`：按 userId 删除该用户全部系统角色数据；超级管理员身份不可删除（跳过并提示未处理条数）；删除后刷新权限缓存并强制退出登录。
4. 单元测试全通过；pre-commit（Spotless + CheckStyle + SpotBugs + PMD + Gitleaks）全通过。

## 关联

- 业务 Issue：openlibing/openlibing-framework#226（2026-12 迭代，第 4 点"成员权限维护不直观"）
- 业务 MR：openlibing/openlibing-framework#585
- 对照实现：项目成员分组展示（MR #586，分支 `ZZT_202612_iter2_user`）
