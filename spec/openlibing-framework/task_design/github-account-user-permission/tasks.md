# github-account-user-permission — 实现任务

业务 Issue：https://gitcode.com/openlibing/openlibing-framework/issues/227

## 进度: 6/8 complete

- [x] Task 1: 项目成员支持 GitHub 模糊查询与按 GitHub 账号批量新增（`ProjectUserServiceImpl.isFuzzySearchPlatform`、`ProjectUserRoleInfoMapper.xml`、结果组装回填、`ProjectAndRepoUserRoleAndBasicEntity`；新增链路沿用既有实现，由 Task 5 补测试固化）
- [x] Task 2: 产业成员、系统成员列表返回 GitHub 账号（`UserRoleMapper.xml`、`UserRoleAndBasicInfoEntity`、`UserSpaceRoleEntity`）
- [x] Task 3: 黑名单列表返回 GitHub 账号（`BlacklistUserMapper.xml`、`BlacklistUserEntity`）
- [x] Task 4: 用户看板包含 GitHub（`UserBasicMapper.xml` 三条 SQL 的关联与绑定判断、`UserAccountBindInfoEntity`、导出 GitHub 用户名列）
- [x] Task 5: 补充与更新单元测试（Service 精确解析与模糊路径、H2 Mapper 测试、导出列）
- [x] Task 6: 运行相关测试、格式化与静态检查，提交 commit（`65f776b35`）
- [ ] Task 7 自测调整: 项目成员只查 `user_role_info` 并带 `repo_id IS NULL`（`72c426c2e`）；成员列表专用 count `countUserWithBasicInfo`（`4d9a32b81`）；看板用户名与账号同时筛选、`bindFlag` 新口径、导出列调整（`e125418fd`）。以上三项已编码、测试通过并提交
- [ ] Task 8: 实测改动 Java 行增量覆盖率 ≥80%
