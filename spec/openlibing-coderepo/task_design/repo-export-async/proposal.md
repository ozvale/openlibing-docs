# 「导出仓库」同步→异步迁移（repo-export-async）

> 关联 Issue：https://gitcode.com/openlibing/openlibing-coderepo/issues/337
> 前置依赖：`branch-list-export`（https://gitcode.com/openlibing/openlibing-coderepo/issues/331 ）设计落地的 ListExport 异步链路（Service / Producer / Consumer / RabbitConfig / EventDTO + `processExport` type 分发框架）先上线，本变更**复用**该链路，不新建链路组件。

## 需求背景

仓库管理页「导出仓库」是导出中心建成前的同步直下发实现：前端 `responseType: 'blob'` 请求文件流，成功直接触发浏览器下载；失败时错误文本被写进一个内容并非 Excel 的假 xlsx 文件，用户无法感知失败原因，也没有进度反馈。数据量增长后同步接口还存在超时与大内存风险。

平台统一导出中心（framework 导出任务底座 + 前端全局「导出任务」浮层）建成后，UT 原始报告导出、codecheck 静态告警导出、分支列表导出均已接入异步链路。本次把「导出仓库」迁移至异步导出中心，与分支导出及其他列表导出统一体验（提交任务 → 浮层轮询 → 成功自动下载 / 失败明确提示）。

## 功能描述

- 「导出仓库」按钮点击行为变更：提交异步导出任务（沿用既有接口路径 `/project-repo/export-repo`，仅响应契约变更）→ 返回导出任务记录 ID → 消费者异步生成 Excel 上传 OBS → 前端全局导出浮层轮询任务状态并自动下载。
- 导出 Excel 33 列口径**零改动**：既有 `RepoExportDelegateImpl` 原样复用（含公式注入转义、枚举中文映射、SXSSF 流式生成）。
- 无数据、无权限、失败场景有明确提示：同步参数/权限错误即时返回 JSON；异步生成失败回写任务失败原因（浮层可见）。
- 旧同步链路退役：`RepoController.reportExcel` / `getExportFileTime` / `RepoService.exportRepoInfo` 随本变更删除。

## 不做什么

- 不改导出内容与口径：33 列、表头、枚举映射、空值 `--` 全部沿用既有实现，仅链路从同步改异步。
- 不新建链路组件：队列 / 消费者 / Producer / 状态机全部复用 branch-list-export 已建立的 ListExport 链路，仅新增 `REPO_LIST_EXPORT` type 分发分支。
- 不新增权限点：沿用既有菜单权限锚点 `UrlConstant.REPO_EXPORT`（既有注册，无平台数据操作、无发布前置项）。
- 不做双协议并存：export-repo 响应由 blob 文件流直接改为 `DataResult<String>`，前后端必须同窗发布（导出为低频手动操作，影响面小，用户确认可接受）。

## 验收标准

- [ ] `POST /project-repo/export-repo` 响应变为 `DataResult<String>`（导出记录 ID），点击后提交任务并打开全局导出浮层。
- [ ] 异步生成 33 列 Excel（列口径与现状完全一致，`RepoExportDelegateImpl` 零改动），浮层轮询下载全链路可用。
- [ ] 旧同步链路（`reportExcel` / `getExportFileTime` / `exportRepoInfo`）无残留引用，随本变更退役。
- [ ] 权限与列表一致：提交侧无权限同步 403 JSON；消费侧数据范围与列表同口径（fresh 解析）。
- [ ] 无数据回写任务失败原因「当前筛选条件下无数据」，不产出空文件。
- [ ] 前后端同窗发布方案确认（发布窗口与回滚步骤见 design.md §7）。
- [ ] 宿主旧实现已下线：仓库管理页全部用户走 repos-web 子应用（`ReposRouteSwitch` 不再按 `repos_subapp` 权限二选一回落），export-repo 无 blob 调用方残留。
- [ ] 增量行覆盖率 ≥ 80%。

## 影响范围

- 代码仓：`openlibing-coderepo`（后端，本次交付）：`ListExportService` 扩展（提交入口 + type 分发分支）、`RepoController` 契约变更、`RepoService` 生成方法迁移、旧同步链路退役。
- `openlibing-repos-web`（子应用前端，由前端开发承接）：index.vue「导出仓库」按钮 `exportRepoClick` 从 blob 下载改提交任务 + 打开全局导出浮层；api.ts 移除 `responseType: 'blob'`。**前后端必须同窗发布**。
- `openlibing-web`（宿主）：仓库管理页双实现（`ReposRouteSwitch` 按 `repos_subapp` 权限二选一）中的宿主旧实现（`apps/web-openlibing/src/views/Repos/index.vue` 的 `exportRepoClick` blob 直下载）不做异步适配，随本迭代下线——全部用户走 repos-web 子应用，不再按 `repos_subapp` 权限回落；契约变更上线前置为宿主旧实现已下线（export-repo 无 blob 调用方残留）或与其同窗下线（详见 design.md §7）。
- `openlibing-framework` / `openlibing-gateway` / `openlibing-common`：零变更（导出中心底座、路由与鉴权、`DataResult` 均为既有能力）。
- 平台数据：无（`REPO_EXPORT` 既有注册，`menu_url_info` 无新增操作）。
- 中间件：无新增（复用 branch-list-export 已声明的 `list_export_queue*` 持久化队列与既有 `spring.rabbitmq.coderepo.*` 配置段）。
- 数据：无 DB 变更（框架 `obs_file` 表为既有结构）。
