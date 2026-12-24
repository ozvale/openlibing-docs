# 实现任务 — 后端服务鉴权统一方案

## Phase 3 编码

### 前置（配置审计，不改代码）

- [ ] 1. 审计 `role_permission_manager`：确认 codecheck、cicd 迁移范围内私有接口菜单未绑定 `visitor`，输出审计清单
- [ ] 2. 备份迁移范围内的 `role_permission_manager` 授权行（回退用）

### 手工配置变更（不改代码，design.md §2.6 / §2.7）

- [ ] M1. design.md §2.7：门禁检查（100446）下移除 4 条接口的 URL 绑定；新建通用级菜单挂载 `v2/grant/auth/problem/modify/example` 并绑定 visitor；把 `excel/v1/summary/detail/export`、`excel/v1/summary/status` 两条接口从「每日检查」迁到「导出代码检查结果」菜单（已绑定 visitor，不改动「每日检查」的绑定）；刷新菜单缓存与用户权限缓存
- [ ] M2. design.md §2.6：执行前记录 44 个菜单当前的角色绑定，确认清单外父菜单（100274、100115、100202）为项目 / 仓库 / 通用级
- [ ] M3. design.md §2.6：按清单顺序（子菜单先于父菜单）逐条通过菜单管理界面把 `menu_repo` 改为 `menu_project`；任一条被层级校验拒绝即停下排查，不跳过
- [ ] M4. design.md §2.6：按 design.md 附录 A.3 逐项核对

### codecheck openlibing-codecheck

- [ ] 3. `AuthUtils` 新增接收 `HttpServletRequest` 的 `checkPermission` 重载：读取当前请求匹配的 URL 模式，拼服务前缀 `/openlibing-codecheck` 与类级路径
- [ ] 4. 各 controller 的 `checkProjectPermission` 改为传 request，不再手写 `PERMISSION_PREFIX + "xxx"`
- [ ] 5. service 层 delegate 调用点（`RuleDelegateImpl` 14、`SensitiveDelegateImpl` 8、`RuleSetListImpl` 7、`FulltaskDelegateImpl` 4、`IgnoretreeDelegateImpl` 1，共约 34 处）逐一确认是否在同步请求链路内；是则由 controller 透传 request 或经 `RequestContextHolder` 获取，异步场景单独处理
- [ ] 6. 一次性比对脚本：每个调用点的动态 `menuUrl` 与原手写值逐一比对，输出差异清单，全部一致后切换；`PERMISSION_PREFIX` 常量保留不删（design.md §2.5）
- [ ] 7. 在既有 `OpenlibingFrameworkClient` 中新增 `check-permissions` 方法，超时沿用短超时模式，失败按拒绝处理
- [ ] 8. `AuthUtils#checkPermission(url, projectId, userId)` 内部改为调 framework，签名不变，约 49 处 `AuthUtils.checkPermission` 调用点不改（其中 service 层 delegate 约 34 处，其余为 controller 层 `checkProjectPermission` 内部调用；controller 层另有 `checkProjectPermission` 调用约 48 处）
- [ ] 9. 单测：六类行为变化场景（visitor 短路、平台级放宽、产业级新增、项目级收紧、REPO 需 repoId、general_config 跳过）在 codecheck 上的放行结果；framework 不可用时拒绝

### coderepo openlibing-coderepo（仅 URL 动态化，鉴权不切）

- [ ] 9a. `CommonService` 的 `verifyPermissionsByProduct` / `resolveAccessibleRepoScope` / `verifyAndResolveRepoScope` 三个入口内统一读取 request 获取 URL 模式，拼服务前缀 `/openlibing-coderepo` 与类级路径
- [ ] 9b. 13 个 service 文件的 65 处 `UrlConstant.*` 实参改为不再传 URL；不在同步请求链路的调用点（定时任务、异步导出）保留显式传 URL 的重载
- [ ] 9c. 比对脚本：每个调用点动态 URL 与原 `UrlConstant` 值逐一比对，零差异后切换；`UrlConstant` 常量类保留不删（design.md §2.5）
- [ ] 9d. 单测：仓库级菜单鉴权、范围鉴权行为不变（仍为本地判定）

### sbom openlibing-sbom（仅 URL 动态化，鉴权已调 framework）

- [ ] 9e. `SbomController` 23 处内联字符串改为从 request 动态获取，拼前缀 `/openlibing-sbom`；入参形态 `productName` / `packageId` 不变
- [ ] 9f. `SbomExportServiceImpl` 3 个 `PERMISSION_URL_*` 常量：确认导出链路是否在同步请求内，是则动态化，否则保留常量并注明原因
- [ ] 9g. 比对脚本零差异后切换；`PERMISSION_URL_*` 常量保留不删

### cicd openlibing-cicd

- [ ] 10. 在既有 framework Feign 客户端中新增 `check-permissions` 方法，调用失败按拒绝处理（fail-closed，见 design.md §5）
- [ ] 11. `AuthInterceptor` 默认组菜单判定（`hasDefaultGroupMenuPermission` 三个调用点）改为调 framework，替换 `UserRoleMapper.hasPermission` 本地 SQL；权限组分支不动
- [ ] 12. 单测：六类行为变化场景在 cicd 上的放行结果；`menuUrl` 动态值带服务前缀且占位符未被替换

### framework openlibing-framework

- [ ] 13. 无代码改动；确认 `check-permissions` 的 visitor 放行分支行为与 §2.2 前置条件一致

## Phase 3 自检

- [ ] 14. codecheck、coderepo、sbom：各自 `mvn test` 通过；三个服务的比对脚本均输出零差异
- [ ] 15. cicd：`mvn test` 通过
- [ ] 16. 行为变化回归：按附录 A.1 用户画像表，codecheck、cicd 各覆盖 8 类画像，结果与预期一致；coderepo、sbom 的动态 `menuUrl` 逐接口命中 `menu_url_info`
- [ ] 17. 冒烟回归：coderepo 仓库级鉴权、cicd 权限组、gateway 白名单行为未变
- [ ] 18. 接口变动检测：本次不新增 / 不修改 HTTP 接口签名，判定为"无接口变更"

## Phase 3.5 本地闸门

- [ ] 19. 增量覆盖率实测 ≥ 80%
- [ ] 20. pre-commit 全部 Passed
- [ ] 21. 本地预检视收敛（末轮零新增意见，逐轮记录）
- [ ] 22. SPEC 设计点覆盖度比对通过

## Phase 4 后续（用户自测确认后）

- [ ] 23. 刷新菜单缓存与受影响用户的权限缓存
- [ ] 24. 灰度：先 codecheck 后 cicd（鉴权切换）；coderepo、sbom 的 URL 动态化可独立灰度；重点观察被拒日志中的仓库级角色用户
- [ ] 25. 业务 PR：codecheck、cicd、coderepo、sbom 各一个，关联 Issue，`ai-assisted` 标签
