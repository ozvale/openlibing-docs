# tasks.md — SBOM 前端业务迁移至 openlibing-cicd-web

> 交付策略：三 PR 渐进切流。PR#1 迁入不切流（生产零影响）→ PR#2 灰度切流（D12 权限标识分批放量 + revert 兜底）→ PR#3 清理死代码 + 拆除灰度开关（切流观察期后）。
> 每个 PR 编码完成后须过 Phase 3.5 六步闸门（增量覆盖率 / pre-commit / 本地预检视收敛 / SPEC 覆盖度 / 本地联调 / 前后端联调）。

## PR#1 openlibing-cicd-web 迁入（分支 feat-sbom-management-migrate）

### A. 基础接入

- [ ] A1. 基于 fetch 后的 upstream/master 新建分支 `feat-sbom-management-migrate`
- [ ] A2. `src/api/urls.ts` 新增 `SBOM = '/gateway/openlibing-sbom'` 常量（`SCA` 已预留复用）
- [ ] A3. 新建 `src/views/SbomManagement/`，平移源仓 26 个文件（20 行壳 `sbomHome.vue` 不迁，路由直接引 `CompositionAnalysis/index.vue`；目录结构原样）
- [ ] A4. 新建 `src/api/Sbom/urls.ts` + `api.ts`（21 接口，ApiClient 换目标仓实现）
- [ ] A5. 新建 `src/api/Sbom/notice.ts`（notice 系 8 函数，SCA 前缀）
- [ ] A6. 迁入 `src/hooks/usePollingTask.js`（原样，无外部依赖）

### B. 改造适配

- [ ] B1. `router/index.ts` 新增 3 条静态路由：`/sbom`（列表）、`/sbom/detail`、`/sbom/vul-impact-chart`（后两者 hideInMenu + noKeepAlive，全部懒加载）
- [ ] B2. `App.vue` hostRouteMap 新增 3 条映射；`/sbom/detail`、`/sbom/vul-impact-chart` 加入 REPLACE_ROUTES
- [ ] B3. `hooks/useExportTaskSubmit.ts` 子应用版：内部 `exportTaskStore.addTask` 替换为 `notifyHostExportTask`（bus `host-export-task`），hook 名与调用方式不变
- [ ] B4. 列表页 `index.vue`：删除 `onActivated`/`onDeactivated`/`routerActive` 逻辑，轮询初始化移至 `onMounted`（`usePollingTask` 自带 `onUnmounted(stop)`）
- [ ] B5. 新增 `src/utils/goToNotice.ts`：跨域外链信任域判断（trustDomains 逻辑随迁）+ 非信任域拼宿主域 `/jumpIntermediate` 相对路径 `window.open`；5 个调用点 import 替换
- [ ] B6. 共享组件 import 批量替换：`@/sca/src/components/Empty.vue` → `@/components/Empty.vue`（9 处，prop 对齐核对）；`@/stores/app` → `@/stores/app`（5 处，`hasOperationPermission` 签名核对）
- [ ] B7. `goDetail`/图表页跳转改为子应用路由 push（`/sbom/detail`、`/sbom/vul-impact-chart`），由 emitRouteToHost 同步宿主路径
- [ ] B8. 逐调用点核对 ApiClient 差异：源 `checkSuccess({showError})` vs 目标 `code!==200` 统一提示，对齐错误提示预期
- [ ] B9. 新增 echarts 依赖（版本对齐源仓 6.x），`vite.config.ts` manualChunks 增 echarts 独立分包

### C. 测试与闸门

- [ ] C1. `productColumnSetting.spec.ts` → `tests/unit/productColumnSetting.test.ts`（重命名 + import 路径适配）
- [ ] C2. `vue-tsc --noEmit` 通过
- [ ] C3. vitest 全绿 + 增量行覆盖率达标
- [ ] C4. 本地构建 + DevTools 网络面板验证：`/build/sbom` 直访可用、echarts chunk 独立、切走路由轮询停止
- [ ] C5. Phase 3.5 六步闸门全过 + 本地预检视收敛
- [ ] C6. 业务 PR 提交（标题含 FE 需求名称，Refs issue #177）

## PR#2 openlibing-web 灰度切流（分支 feat-sbom-switch-wujie）

- [ ] D1. 基于 fetch 后的 upstream/master 新建分支
- [ ] D2. 新增 `src/views/SbomManagement/graySwitch.vue` 灰度切换壳：读主应用权限 store 判断临时标识 `sbom_migrate_gray`，有标识渲染 `WujieMiddleware`、无标识/判断失败渲染旧 `sbomHome`（保守回退；菜单全员可见，标识不挂菜单可见性）
- [ ] D3. `menu.ts`：`/apps/sbomManage` 组件改 `graySwitch`（参照 securityOptions 模板），meta.url = `${VITE_APP_OPENLIBING_URL}/build/sbom`，保留 `auth: sbom_manage` 与 icon，新增 `noKeepAlive: true`
- [ ] D4. `noMenu.ts`：`/apps/sbomManageDetail`、`/apps/sbomVulImpactChart` 两条详情路由组件同样改 `graySwitch`（meta.url 分别指向 `/build/sbom/detail`、`/build/sbom/vul-impact-chart`，保留 noKeepAlive）
- [ ] D5. 编码期核对：源仓列表页轮询/初始加载启动点（onActivated vs onMounted）；若仅在 onActivated 启动，补 `onMounted` 启动保证灰度窗口旧页面重进轮询恢复（PR#3 随旧代码一并删除）
- [ ] D6. 管理中心创建临时功能级权限标识 `sbom_migrate_gray` 并授内部测试账号（配置数据交付项，framework 零代码；编码期对齐标识码命名与权限下发链路）
- [ ] D7. 源文件本 PR 不删除（保 revert 可回滚）
- [ ] D8. 用户确认后提交 PR（Refs issue #177）

## PR#3 openlibing-web 清理死代码 + 拆除灰度开关（分支 feat-sbom-cleanup，切流观察期后）

- [ ] E1. 逐文件 grep 引用计数：`SbomManagement/` 28 文件（27 旧文件（含不迁壳 `sbomHome.vue`）+ `graySwitch.vue` 壳）、`api/sbom/`、`softWareCompent.js` notice 系 8 函数、`usePollingTask.js`
- [ ] E2. 仅删确认无其他引用的孤儿（`routerActive.js`、`Empty.vue` 等被其他页面引用的保留）
- [ ] E3. 灰度开关拆除：`menu.ts`/`noMenu.ts` 三条路由组件改直连 `WujieMiddleware`，删除 `graySwitch.vue` 与临时 `onMounted` 轮询启动（如有）；管理中心删除临时标识 `sbom_migrate_gray`（防死数据残留）
- [ ] E4. 构建验证 + pre-commit + PR（Refs issue #177）

## 通用

- [ ] F1. 三个 PR 均过 secret_scan（正文文件）、`--body-file` UTF-8 无 BOM、`ai-assisted` 标签
- [ ] F2. Issue #177 状态闭环：need_design / need_test 标签随阶段摘除
- [ ] F3. 灰度放量与回切事件记录进 Issue #177 评论（内部账号 → 分批角色 → 全量节奏，留审计线索）
