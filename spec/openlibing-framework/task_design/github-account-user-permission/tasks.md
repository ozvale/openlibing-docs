# github-account-user-permission — 实现任务

业务 Issue：https://gitcode.com/openlibing/openlibing-framework/issues/227

## 进度: 0/6 complete

- [ ] Task 1: 项目成员支持 GitHub 模糊查询与按 GitHub 账号批量新增（`ProjectUserServiceImpl.isFuzzySearchPlatform`、`ProjectUserRoleInfoMapper.xml` 两处片段、结果组装回填、`ProjectAndRepoUserRoleAndBasicEntity`；新增链路沿用既有实现，由 Task 5 补测试固化）
- [ ] Task 2: 产业成员、系统成员列表返回 GitHub 账号（`UserRoleMapper.xml`、`UserRoleAndBasicInfoEntity`、`UserSpaceRoleEntity`）
- [ ] Task 3: 黑名单列表返回 GitHub 账号（`BlacklistUserMapper.xml`、`BlacklistUserEntity`）
- [ ] Task 4: 用户看板包含 GitHub（`UserBasicMapper.xml` 三条 SQL 的关联与 `bindFlag`、`UserAccountBindInfoEntity`、导出两列）
- [ ] Task 5: 补充与更新单元测试（Service 精确解析与模糊路径、H2 Mapper 测试、导出列）
- [ ] Task 6: 运行相关测试、格式化与静态检查，实测增量覆盖率 ≥80%，提交 commit
