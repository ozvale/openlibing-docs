# repo-export-async — 实现任务

> 依赖 branch-list-export（ListExport 异步链路 + 分支导出）全部任务落地后执行；链路骨架任务见该设计 tasks.md。
>
> 编号映射（与 design.md 实施任务清单 R1–R7 对账）：本文档 R1+R1b 对应 design.md R1（提交侧 + 消费侧分发），R3a+R3b 对应 design.md R3（契约改造 + 旧链路退役）；R2 / R4 / R5 / R6 / R7 与 design.md 同号一一对应，共 9 个执行条目。

## 进度: 0/9 complete

### 提交侧

- [ ] Task R1: `ListExportService(Impl)`：+ type 常量 `REPO_LIST_EXPORT`、+ `submitRepoListExport(userId, dto)`（骨架同 `submitProjectBranchExport`：参数校验 → `verifyAndResolveRepoScope` 权限冒泡 → 序列化 `QueryRepoDTO` → 摘要 data → `frameworkExportClient.createExportTask`（type/fileName=`代码仓列表<ts>.xlsx`/identifier/data）→ 发 MQ → 返回 `DataResult<String>`）
- [ ] Task R3a: `RepoController.exportRepo`：返回类型 void → `DataResult<String>`，改调 `listExportService.submitRepoListExport`

### 生成侧

- [ ] Task R2: `RepoService(Impl)`：+ `generateRepoListExcel(userId, dto)`（原样迁移既有 `exportRepoInfo` 主链路：`resolveAccessibleRepoScope` fresh 范围 → `buildRepoQueryEntity` + `applyRepoScope` → `queryRepoInfoExport` 全量（空返回 null=无数据）→ `getRepoBranchCount` → `repoExportDelegate.exportRepoList`；权限拒绝抛 `PermissionException`）

### 消费侧（既有组件零改动，仅新增分发分支）

- [ ] Task R1b: `ListExportServiceImpl.processExport` type 分发 + `REPO_LIST_EXPORT` → `repoService.generateRepoListExcel`（CAS 状态机 / 临时文件 / OBS 上传 / 终态回写 / 异常分层 catch 全部既有复用）

### 退役

- [ ] Task R3b: 删除旧同步链路：`RepoController.reportExcel` / `getExportFileTime` 私有方法、`RepoService.exportRepoInfo` 声明/实现（确认无其他引用残留）

### 前端（openlibing-repos-web 子应用，前端开发承接；宿主旧实现随本迭代下线，见 Task R6 前置）

- [ ] Task R5: 子应用 index.vue `exportRepoClick` 去 blob（移除 `responseType: 'blob'` 与 `exportFile` 直下载）改提交任务 + 复用 `useExportTaskSubmit` / `notifyHostExportTask` 打开全局导出浮层；api.ts `exportRepo` 方法改普通 JSON 返回 `DataResult<String>`。宿主旧实现（`apps/web-openlibing/src/views/Repos/index.vue`，`ReposRouteSwitch` 无 `repos_subapp` 权限时的回落实现）不做异步适配

### 测试与发布

- [ ] Task R4: 单测增补：`ListExportServiceImplTest`（`submitRepoListExport` 参数校验/权限冒泡/创建失败；`processExport` 分发 `REPO_LIST_EXPORT`、无数据 FAILED、权限 FAILED）、`RepoServiceImplTest`（`generateRepoListExcel` 范围落查询/空数据 null/权限异常）、`RepoControllerTest`（export-repo 契约变更 `DataResult<String>`）；跑全量 `mvn test` + 增量覆盖率 ≥80% + pre-commit 全 Passed + 本地预检视收敛
- [ ] Task R6: 发布：后端 + 前端**同窗**上线（后端先部署、前端紧随同窗）；BETA 验证 export-repo 全链路（成功/无数据/无权限）后 PROD；确认回滚步骤（前后端一起回滚至同步直下发版本）；发布前置：宿主旧实现已下线（export-repo 无 blob 调用方残留，全部用户走 repos-web 子应用、不再按 `repos_subapp` 权限回落）或与其同窗下线（design.md §7）

### 文档

- [ ] Task R7: api.md：更新 export-repo 响应契约（blob 文件流 → `DataResult<String>`，含失败响应矩阵与生效版本标注），随设计归档到同目录
