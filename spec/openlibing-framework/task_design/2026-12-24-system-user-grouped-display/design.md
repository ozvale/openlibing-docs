# 设计：系统成员按 userId 合并展示与按用户维度增删查

## 技术方案

### 1. 列表查询改造（querySystemUser）

沿用项目成员"两步查询 + 内存分组"：

1. **去重分页**：`querySystemUserIdsByUserIdLimit` —— `GROUP BY user_id` 分页查当前页去重 userId 列表（`ORDER BY MAX(id) DESC, user_id ASC`），`LIMIT offset, pageSize`。
2. **角色行批量查**：`querySystemUserRolesByUserIds` —— 按当前页 userId 集合查全量角色行（含平台账号 join）。
3. **内存分组**：`buildGroupedUsers` 按 userId 分组，构建 `SystemUserGroupVO`（userName、四平台账号、`userRoleList` 角色行列表）。
4. `total` = `countSystemUserByUserId`（`COUNT(DISTINCT user_id)`）= 去重用户数。

新增 Mapper：`SystemUserMapper.java` + `SystemUserMapper.xml`（独立文件，不动公共 `UserRoleMapper`）。

过滤条件（三个查询统一）：

```
user_id = #{info.userId}（可选）
role IN (系统角色)
perm_group_id = 0（系统成员链路只认默认组）
```

### 2. 新增接口

| 接口                                                     | 说明                                                                                                                                                                                                       |
| -------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `POST /manage/system/user/query-system-user-by-user-id`  | 按 userId 查单个用户节点：先判角色行空（`CollectionUtils.isEmpty(roleRows)`）返回"未查询到相关数据"，非空再经 `buildGroupedUsers` 组装并取首节点（角色行非空时分组结果必非空，不会越界）；空结果用例已覆盖 |
| `POST /manage/system/user/delete-system-user-by-user-id` | 按 userId 删除全部系统角色行：先查再删，超管行过滤后 `deleteByIds` 批量删除，成功后 `delUserPermission` + 强制退出登录                                                                                     |

### 3. 关键决策（评审结论）

- **不加 `product_id IS NULL` 等过滤**：系统成员三列恒为空、且唯一写入路径是 `addSystemUser`，等价匹配永不命中；增加 IS NULL 对性能无收益（主导过滤是 role），且会与列表查询口径冲突。SQL 保持不动。
- **删除不做三字段归属/同步行校验**：系统成员全部来自手动新增（`sync_flag` 恒 NULL），校验属重复防御；单条 `deleteSystemUser` 亦无同步校验。
- **超管行跳过而非整批拒绝**（用户决策）：删除按钮应对普通角色行生效，超管身份保留，返回提示"超级管理员数据未处理：n"；仅剩超管行时报"不允许删除超级管理员"。
- **不注入 @LogApi**（用户决策）：系统成员按 userId 删除/查询不写业务操作日志；删除为权限回收类操作，审计依赖平台接口调用日志与 `user_role_info` 变更记录兜底，如需业务级审计后续可补。
- 与单条删除口径：`querySystemUserRolesByUserIds` 已限定系统成员（roles + perm_group_id），不再重复校验三字段。

## 影响范围

- 业务仓 `openlibing-framework`：
  - 新增：`SystemUserMapper.java` / `SystemUserMapper.xml` / `SystemUserGroupVO.java`
  - 修改：`SystemUserService` / `SystemUserServiceImpl` / `SystemUserController` / `SystemUserServiceImplTest`
- 无数据库 schema 变更。
- **不兼容变更**：既有接口 `querySystemUser` 响应结构由角色行平铺改为按 userId 分组，属响应契约不兼容变更；后端需与前端适配同批发布（或提供兼容过渡），避免前端未适配时系统成员页面渲染失败。
- 新增接口：`query-system-user-by-user-id` / `delete-system-user-by-user-id`。

## 测试

- `SystemUserServiceImplTest`：53 用例全通过（含合并分组、按 userId 删除 8 场景、按 userId 查询 3 场景）。
- pre-commit 全过。
