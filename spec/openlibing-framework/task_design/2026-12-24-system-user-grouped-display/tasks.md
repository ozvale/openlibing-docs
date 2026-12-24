# 任务清单：系统成员按 userId 合并展示与按用户维度增删查

## 列表合并展示

- [x] 新增 `SystemUserMapper.java`：`querySystemUserIdsByUserIdLimit` / `querySystemUserRolesByUserIds` / `countSystemUserByUserId`
- [x] 新增 `SystemUserMapper.xml`：三个查询（userId 去重分页 / 角色行批量查 / 去重计数）
- [x] 新增 `SystemUserGroupVO.java`：用户节点（userId、userName、四平台账号、userRoleList）
- [x] `SystemUserServiceImpl.querySystemUser` 改造为两步查询 + 内存分组，total 按去重用户数
- [x] 删除 service 中 productId/projectId/repoId 三段过滤（系统成员三列恒为空）
- [x] 清理 `SystemUserMapper.xml` 中 9 个死 if 块（productIds/projectId/repoId，永不命中）

## 按 userId 删除

- [x] `deleteSystemUserByUserId`：查角色行 → 超管行跳过 → `deleteByIds` 批量删除 → 刷新权限缓存 + 强制退出登录
- [x] Controller `POST /delete-system-user-by-user-id`

## 按 userId 单独查询

- [x] `querySystemUserByUserId`：复用角色行批量查 + 分组组装，返回单个 `SystemUserGroupVO`
- [x] Controller `POST /query-system-user-by-user-id`

## 测试与验证

- [x] `SystemUserServiceImplTest` 补充用例（删除 8 场景 + 查询 3 场景）
- [x] 全量用例 53 通过，BUILD SUCCESS
- [x] pre-commit 全过
- [ ] 业务 MR #585 合入
- [ ] 前端按分组结构适配
