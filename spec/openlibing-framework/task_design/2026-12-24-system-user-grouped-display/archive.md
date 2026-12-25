# 归档：系统成员按 userId 合并展示与按用户维度增删查

## 交付内容

- `querySystemUser` 合并展示改造（按 userId 分组，total = 去重用户数）
- 新增按 userId 单独查询接口（详情回显）
- 新增按 userId 维度删除接口（超管身份保留、权限缓存刷新）
- `SystemUserServiceImplTest` 53 用例全通过，pre-commit 全过

## 经验沉淀（可复用）

1. **"多行同人"数据合并展示的通用模式**：两步查询（去重分页 + 当前页行批量查）+ 内存分组（`groupingBy(..., LinkedHashMap::new, ...)` 保持分页顺序），`total` 语义由"行数"变为"去重实体数"——项目成员、系统成员两次落地均验证有效。
2. **判断过滤条件是否为死代码**：先确认 Mapper 的唯一调用方及其实际构造的参数。系统成员查询侧永不设置 product/project/repo 字段，SQL 中对应 if 块恒为 false，应删除而非保留"以防万一"。
3. **是否加 SQL 过滤先看主导筛选**：`user_role_info` 无 `(role, perm_group_id)` 复合索引，查询主导过滤是 role；对恒为空/恒为 NULL 的列加过滤对性能无收益（不改变扫描行数），真正的性能手段是加复合索引（大表 DDL 需单独评估）。
4. **批量删除的保护策略**：含不可删实体（超管）时采用"跳过 + 提示未处理条数"而非整批拒绝，删除按钮仍可对可删数据生效；仅剩不可删数据时才报错。部分成功场景用 `DataResult.success(msg, data)` 带提示返回。
5. **遗留分支清理**：docs 仓残留旧归档分支 `spec-openlibing-framework-2026-12-17-query-project-user-grouped-display-main`，后续可走分支清理流程收敛。

## 关联

- 业务 Issue：openlibing/openlibing-framework#226
- 业务 MR：openlibing/openlibing-framework#585
- 本归档 PR：openlibing/openlibing-docs（docs(spec/openlibing-framework): system user grouped display）
