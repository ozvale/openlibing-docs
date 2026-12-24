# 任务清单 — 项目成员列表按用户/权限组合并展示

> 实现步骤 checkbox，对齐 design.md；阶段为 Phase 3（AI 编码交付）+ Phase 3.5（本地闸门）。

## T0 前置（Phase 2 已完成的串讲与 docs PR 为前置，此处仅列编码任务）

- [ ] 用户组内设计串讲完成，回写点已同步到 design.md / design-review.html（本需求用户决定先编码，串讲待补）
- [x] 设计归档 docs PR 已提交（`docs(spec-openlibing-framework): 2026-12-17-query-project-user-grouped-display`），未合入也可编码

## T1 新增 VO

- [x] 新增 `ProjectUserGroupVO`（`userId` / `userName` / `gitcodeLogin` / `gitcodeName` / `giteeLogin` / `giteeName` / `openubmcLogin` / `openubmcName` / `githubLogin` / `githubName` + `List<ProjectUserPermGroupVO> permGroups`）
- [x] 新增 `ProjectUserPermGroupVO`（`permGroupId` / `permGroupName` + `List<ProjectAndRepoUserRoleAndBasicEntity> userRoleList`）
- [x] 两个 VO 的集合字段 getter/setter 做防御性拷贝（`new ArrayList<>(...)`，遵守 ai_memory 规则 8）
- [x] 确认 VO 落位包路径（与既有 permission VO 同包）

## T2 Mapper SQL 与接口（ProjectUserRoleInfoMapper.xml + .java）

- [x] `countProjectUserByUserId`：`COUNT(*)` → `COUNT(DISTINCT userrole.user_id)`，JOIN/WHERE 不变
- [x] 新增 `queryProjectUserIdsByUserIdLimit(info, pageable)`：返回 `List<String>`（user_id），`GROUP BY userrole.user_id, userbasic.user_name`，`ORDER BY MAX(userrole.${sortDbColumn}) ${sortDirection}, userrole.user_id DESC`，`LIMIT offset, size`
- [x] 新增 `queryProjectUserRolesByUserIds(info, userIds)`：复用现有列/JOIN/过滤条件 + `userrole.user_id IN (foreach userIds)`，`ORDER BY userrole.user_id ASC, userrole.perm_group_id ASC, userrole.id ASC`，复用 `projectAndRepoUserResultMap`
- [x] `userIds` 用独立 `@Param("userIds")` 传入，不修改 `QueryProjectUserEntity`
- [x] 删除旧方法 `queryProjectUserByUserIdLimit`（Mapper.java + .xml）——**提交前逐条向用户确认删除**

## T3 Service 改造（ProjectUserServiceImpl.queryProjectUser）

- [x] 保留：projectId 校验、`verifyPermissions` 横向越权、角色/账号筛选条件组装、`applySortParams`
- [x] total = `countProjectUserByUserId(info)`（语义改为去重用户数）
- [x] userIds = `queryProjectUserIdsByUserIdLimit(info, pageable)`；**userIds 为空 → data=[]，total 仍返回**
- [x] rows = `queryProjectUserRolesByUserIds(info, userIds)`（仅当 userIds 非空）
- [x] 私有分组方法：`rowsByUser`（key=userId，LinkedHashMap 保序）→ 按 userIds 顺序输出用户节点
- [x] 组内按 `permGroupId` 升序聚合（LinkedHashMap），`permGroupName` 取组首行，默认组(0) 为 null
- [x] 用户级字段取该用户首行；`map.put("total", total); map.put("data", data)`

## T4 测试（行为变化必须覆盖）

- [x] `ProjectUserServiceImplTest`：改造 queryProjectUser 相关 stub 用例
  - 多角色/多权限组同用户 → 单个用户节点 + 多 permGroups
  - 多用户 → total=去重用户数、data 数量=用户数、顺序=userIds 顺序
  - 默认权限组（permGroupId=0）→ permGroupName=null
  - 空页（userIds=[]）→ data=[]、total=count
  - userIds 为空时不再调用角色行查询（verify 不调用新方法）
  - 集合防御性拷贝：外层改 data 不影响内部
- [x] `GithubAccountMapperH2Test`：适配/新增 H2 用例——`countProjectUserByUserId` 去重计数、`queryProjectUserIdsByUserIdLimit` 返回去重 id 且排序、`queryProjectUserRolesByUserIds` 返回该组用户全部行
- [x] 编译 + 相关测试全绿

## T5 质量与闸门（Phase 3 收尾 + Phase 3.5）

- [x] 增量行覆盖率 ≥80%（`python .agents/scripts/incremental_coverage.py --repo <repo-path>`）
- [x] pre-commit 全部 Passed（对变更文件）
- [ ] 本地预检视多轮收敛（末轮零新增意见）
- [ ] SPEC 覆盖度比对表输出（design.md / design-review.html / tasks.md / proposal.md）
- [x] 按《本地自测文档》执行本地联调（A 部分纯后端；用户已在本地验证接口通过）
- [ ] 前后端联调：**未完成**（前端 `projectUserManage.vue` 跨仓不在本工作区）→ 待前端仓排期，验证责任方：前端 owner + 后端 owner 联调确认（不得以豁免结束破坏性契约变更的验证）
- [x] 接口契约变化 → 询问用户是否需要前端接口说明文档（已产出 `frontend-api.md`）

## T6 提交（每轮 AI 编码交付一个 commit）

- [x] commit message 遵循 Commit 规范（`feat(permission): ...` + body + `Refs #<issue>` + trailers）
- [x] 删除操作已在提交前获用户逐条确认

## T7 删除接口（按 userId 维度，Phase 3 追加）

- [x] `UserRoleMapper` 新增 `queryProjectUserByUserId(projectId, userId)`（项目级角色行，含 `repo_id IS NULL`）与 `deleteByIds(List<Long>)`（批量删除，XML 同步）
- [x] `ProjectUserServiceImpl.deleteProjectUserByUserId`：先查再删——越权校验 → 查无数据提示 → 跳过同步用户（`sync_flag`）→ 无可删提示 → 按 id 批量删除 → 删除数校验 → 刷新权限 + 强制退出登录；成功且存在跳过数据时提示「删除成功，N 条同步用户数据未处理」
- [x] `ProjectUserController` 新增 `POST /project/user/delete-project-user-by-user-id`（`userId` + `targetUserId` + `projectId` 校验）
- [x] `SpaceUserLogHandler` 按 `targetUserId` 参数区分新接口：before 快照角色行，after 写 `resourceId/resourceName/oldData`（新日志机制，不依赖 `@LogApi`）
- [x] 清理 `ProjectUserServiceImpl` 中 4 处已废弃 `@LogApi` 注解及失效 import
- [x] 测试：删除成功 / 查无数据 / 全部同步用户 / 删除失败 / 同步跳过提示（ProjectUserServiceImplTest）+ 日志补数分支（SpaceUserLogHandlerTest 4 用例）
- [x] 编译 + 全量测试绿 + 增量覆盖率 ≥80%（97.44%）+ pre-commit 全 PASS
- [x] 已提交 commit `99a2d3cbf` 并 push（`ZZT_202612_iter2_user`，远端钩子 PASSED）
