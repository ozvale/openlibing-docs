# design.md — SBOM 前端业务迁移至 openlibing-cicd-web

| 项          | 值                                                                 |
| ----------- | ------------------------------------------------------------------ |
| FE 需求名称 | [需求]: 【openLiBing-Sbom】SBOM 前端业务迁移至 openlibing-cicd-web |
| 业务 Issue  | openlibing/openlibing-cicd-web#177                                 |
| 流程模式    | Full                                                               |
| change-name | sbom-management                                                    |

---

## 1. 方案设计

### 1.1 背景与迁移范围

构建管理域四个子域中，流水线（pipeline）、制品仓库（mirror）、安全编译选项（securityOptions）已运行在子应用 openlibing-cicd-web（Vue3 + Vite，wujie 微前端，base `/build/`）。SBOM 管理是最后一个残留在主应用 openlibing-web 的页面（`apps/web-openlibing/src/views/SbomManagement/`，27 个文件约 8.9k 行），本次迁入（平移 26 文件，20 行壳 `sbomHome.vue` 不迁），主应用只保留 WujieMiddleware 路由壳。

迁移对象（源仓 `apps/web-openlibing/src/`）：

| 类别           | 文件                                                                                                               | 规模               |
| -------------- | ------------------------------------------------------------------------------------------------------------------ | ------------------ |
| 列表主页       | `views/SbomManagement/sbomHome.vue`（壳）→ `CompositionAnalysis/index.vue`                                         | 20 + 3930 行       |
| 详情页         | `CompositionAnalysis/detail.vue`                                                                                   | 233 行             |
| notice 弹窗系  | `CompositionAnalysis/component/`（noticeExport/index.vue、useNoticeScan.ts、BatchSupplementDialog 等 12 个子组件） | ~2.3k 行           |
| 图表与表格组件 | `components/SbomEchart.vue`、`SbomVulImpactChart.vue`、`SbomVulnerabilityTable.vue`、`ProductFormItem.tsx`         | 206/262/490/135 行 |
| 配置与工具     | `common.ts`（echarts 配置）、`components/productColumnSetting.js`                                                  | 322 + 320 行       |
| 单测           | `components/__tests__/productColumnSetting.spec.ts`                                                                | 123 行             |
| API 层         | `api/sbom/url.ts` + `api/api.ts`（21 接口 20 函数）；`api/scaApi/softWareCompent.js` 中 notice 系 8 函数           | —                  |
| hook           | `hooks/usePollingTask.js`                                                                                          | —                  |

不迁移：20 行壳文件 `sbomHome.vue`（目标仓路由直接引 `CompositionAnalysis/index.vue`）；菜单静态配置（主应用 `menu.ts` 职责，子应用不上报菜单，迁移只是把宿主路由组件指向换到子应用——灰度期经 `graySwitch` 壳分叉（D12），PR#3 后直连 `WujieMiddleware`）；`hooks/routerActive.js`（基于 onActivated/onDeactivated，目标态 noKeepAlive 下无意义）。

### 1.2 总体方案：照抄 securityOptions 接入范式

采用本仓已验证的 securityOptions 微前端接入模式，不发明新机制：

- **主应用侧**（PR#2）：`menu.ts` 中 `/apps/sbomManage` 路由组件由 `sbomHome` 改为 `graySwitch` 灰度切换壳（D12：按临时功能级权限标识分叉渲染 `WujieMiddleware` 新页面 / 旧本地组件），`meta.url = ${VITE_APP_OPENLIBING_URL}/build/sbom`，与 `/apps/pipeline`、`/apps/securityOptions` 完全一致；`noMenu.ts` 两条详情路由同步改造。
- **子应用侧**（PR#1）：cicd-web 新增静态路由 `/sbom`、`/sbom/detail`、`/sbom/vul-impact-chart`；`App.vue` 的 `hostRouteMap` 新增三条映射；两条详情路由加入 `REPLACE_ROUTES`（emit `host-router-replace` 切宿主路由而非 switch-tab）。
- **宿主路径零变化**：三条宿主路径逐字保持，菜单可见性、深链、收藏、外部引用全部无感。

路由映射表：

| 宿主路径（不变）           | 子应用路由               | meta                                                      | 页面                            |
| -------------------------- | ------------------------ | --------------------------------------------------------- | ------------------------------- |
| `/apps/sbomManage`         | `/sbom`                  | `noKeepAlive: true`，`auth: sbom_manage` 留在主应用路由上 | 制品信息 + 软件成分数据列表主页 |
| `/apps/sbomManageDetail`   | `/sbom/detail`           | `hideInMenu` + `noKeepAlive`                              | 制品详情                        |
| `/apps/sbomVulImpactChart` | `/sbom/vul-impact-chart` | `hideInMenu` + `noKeepAlive`                              | 漏洞影响图表                    |

### 1.3 关键决策点

| #   | 决策                            | 结论                                                                                                                            | 理由                                                                                                                                                                                          |
| --- | ------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| D1  | 接入模式                        | 照抄 securityOptions 范式（WujieMiddleware + hostRouteMap）                                                                     | 同仓同 wujie 实例的成功先例，机制零新增，风险最低                                                                                                                                             |
| D2  | 后端服务                        | 纯前端迁移，sbom / sca / framework / gateway 零改动                                                                             | 接口 URL 以 `/gateway` 开头经主应用 Nginx 反代，子应用请求同源无跨域；权限码不变                                                                                                              |
| D3  | 宿主路径                        | 保持 `/apps/sbomManage*` 逐字不变                                                                                               | 深链兼容，迁移零用户感知                                                                                                                                                                      |
| D4  | 组件生命周期                    | 主应用路由 `noKeepAlive: true`（放弃 keep-alive）                                                                               | securityOptions 同款配置；子应用路由切换即销毁重建，语义更简单                                                                                                                                |
| D5  | 轮询启停                        | 删除 onActivated/onDeactivated/routerActive，由组件挂载/卸载自然驱动                                                            | noKeepAlive 下 `usePollingTask` 自带 `onUnmounted(stop)` 天然覆盖；App.vue `mainRouteChange` 保证切出 sbom 域时子应用路由同步 → 组件卸载 → 轮询停止                                           |
| D6  | 导出链路                        | `useExportTaskSubmit` 内部 `exportTaskStore.addTask` 替换为 `notifyHostExportTask`（bus `host-export-task`），hook 对外签名不变 | 导出中心 store 属主应用，子应用无法直写；既有总线通道已被 securityOptions 验证                                                                                                                |
| D7  | notice 系 API                   | 迁入 `src/api/Sbom/notice.ts`，复用 urls.ts 已预留的 `SCA` 常量                                                                 | `/gateway/openlibing-sca` 常量在目标仓已预留未用                                                                                                                                              |
| D8  | 文件形态                        | 保持源仓 js script setup 形态，不强 TS 化                                                                                       | 迁移最小 diff 原则，便于 review 与回滚比对；类型化列为后续独立优化项                                                                                                                          |
| D9  | echarts                         | 新增依赖（版本对齐源仓 6.x），vite manualChunks 独立分包                                                                        | 目标仓暂无 echarts；独立 chunk 避免污染主 bundle，路由懒加载按需拉取                                                                                                                          |
| D10 | 测试                            | `productColumnSetting.spec.ts` 重命名为 `productColumnSetting.test.ts` 迁入 `tests/unit/`                                       | 目标仓 vitest include 为 `tests/**/*.test.ts`                                                                                                                                                 |
| D11 | 交付策略                        | 三 PR 渐进（迁入不切流 → 灰度切流可回退 → 清理死代码 + 拆开关）                                                                 | 每 PR 独立可验证；PR#1 合入生产零影响；PR#2 双通道回退（D12 + revert）；PR#3 观察期后清理（源码 PR#3 前未删）                                                                                 |
| D12 | 切流灰度开关（临时，PR#3 拆除） | 管理中心功能级权限标识 `sbom_migrate_gray` + 主应用 `graySwitch` 壳分叉：有标识渲染子应用新页面，无标识/判断失败渲染旧本地组件  | 新迁移有问题可随时把用户切回旧页面；复用既有权限体系，framework 仅加临时数据零代码改动；权限经既有下发链路（gateway Redis 缓存）生效有分钟~小时级延迟——属分批放量手段，紧急回滚仍 revert PR#2 |

### 1.4 交付策略：三 PR 渐进切流

```text
PR#1 cicd-web（迁入，不切流）
  新增 views/SbomManagement/ 26 文件（壳 sbomHome.vue 不迁）+ api 层 + hook + 路由 + hostRouteMap + echarts 分包
  合入后 beta 环境直访 /build/sbom 可独立验证，主应用未引用 → 生产零影响
        │
PR#2 openlibing-web（切流 + D12 灰度开关）
  新增 graySwitch 切换壳：按临时权限标识分叉 —— 有标识 → WujieMiddleware 新页面；无标识 → 旧本地组件
  menu.ts / noMenu.ts 三条路由组件 → graySwitch（meta.url /build/sbom*，保留 auth: sbom_manage、icon，noKeepAlive）
  管理中心创建临时功能级标识 sbom_migrate_gray（配置数据交付项，framework 零代码）
  源文件保留不删 → 摘标识切回旧页面（权限缓存分钟级）/ revert 本 PR 即恢复原页面
        │（分批放量 → 全量 → 用户线上观察期确认）
PR#3 openlibing-web（清理死代码 + 开关拆除）
  逐文件引用计数，仅删确认孤儿：SbomManagement/（含 graySwitch 壳）、api/sbom/、softWareCompent.js notice 系 8 函数、usePollingTask.js
  三条路由组件改直连 WujieMiddleware；管理中心删除临时标识 sbom_migrate_gray
```

### 1.5 跨仓影响分析（requirement-design-check §0 逐仓结论）

请求链路定位：浏览器（宿主页面不变）→ Nginx（openlibing-web 容器，`/gateway` 反代 + `/build` 静态资源）→ openlibing-gateway（鉴权/CSRF/限流）→ 业务服务。迁移只改变浏览器内页面代码的加载位置（主应用 chunk → 子应用 `/build` chunk），**不改变任何一段后端链路**。

| 仓                   | 结论                      | 依据                                                                                                                                                                                                                                                  |
| -------------------- | ------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| openlibing-cicd-web  | 需代码改动（PR#1）        | 迁入目标，新增 views/api/hooks/路由/依赖                                                                                                                                                                                                              |
| openlibing-web       | 需代码改动（PR#2 + PR#3） | 迁出源，路由组件切换与死代码清理                                                                                                                                                                                                                      |
| openlibing-sbom      | 依赖但无需改动            | 21 个 `/gateway/openlibing-sbom/sbom-api/*` 接口零变化；请求经宿主域 Cookie 会话同源                                                                                                                                                                  |
| openlibing-sca       | 依赖但无需改动            | notice 系 8 接口 `/gateway/openlibing-sca/project/notice/scan/*` 零变化                                                                                                                                                                               |
| openlibing-framework | 仅配置或数据              | 管理中心新增临时功能级权限标识 `sbom_migrate_gray`（D12 灰度开关，PR#3 观察期后随开关拆除删除，framework 仓零代码改动）；统一导出（导出中心）与操作权限接口 `user/get-operation-permissions` 均已存在，cicd-web App.vue 已在调用                      |
| openlibing-gateway   | 依赖但无需改动            | 无新增公开路径、无菜单规则变化（菜单为主应用前端静态配置，不经过 gateway 菜单接口）、无路由/限流变化；D12 临时标识经既有权限下发链路（framework 权限数据 → gateway Redis 缓存 → 主应用权限 store）生效，延迟为缓存刷新窗口（分钟~小时级），属既有机制 |
| openlibing-common    | 不涉及                    | 纯前端迁移，无 Java 改动                                                                                                                                                                                                                              |

---

## 2. 实现逻辑设计

### 2.1 PR#1 迁入流程（cicd-web，分支 feat-sbom-management-migrate）

文件映射与改造点：

| 源（apps/web-openlibing/src/）                                                            | 目标（openlibing-cicd-web/src/） | 改造                                             |
| ----------------------------------------------------------------------------------------- | -------------------------------- | ------------------------------------------------ |
| `views/SbomManagement/**`（26 文件平移；20 行壳 sbomHome.vue 不迁，路由直接引 index.vue） | `views/SbomManagement/**`        | import 路径替换（§2.4–§2.6）+ 轮询/导出/跳转改造 |
| `api/sbom/url.ts` + `api.ts`                                                              | `api/Sbom/urls.ts` + `api.ts`    | 前缀改 SBOM 常量；ApiClient 换目标仓实现         |
| `softWareCompent.js` 中 notice 系 8 函数                                                  | `api/Sbom/notice.ts`             | 前缀用 SCA 常量；ApiClient 换目标仓实现          |
| `hooks/usePollingTask.js`                                                                 | `hooks/usePollingTask.js`        | 原样迁入（仅依赖 vue）                           |
| `utils/extractExportId.ts`                                                                | —                                | 目标仓已存在，直接复用                           |
| `hooks/useExportTaskSubmit.ts`                                                            | `hooks/useExportTaskSubmit.ts`   | 内部 addTask → notifyHostExportTask（§2.5）      |

编码顺序：api 常量与 ApiClient 适配 → 文件平移 + import 批量替换 → 路由/hostRouteMap → 导出链路 → 轮询 → goToNotice → echarts 分包 → 测试迁移 → 构建与闸门验证。

### 2.2 PR#2 切流流程（openlibing-web，分支 feat-sbom-switch-wujie，含 D12 灰度开关）

1. 新增灰度切换壳组件 `src/views/SbomManagement/graySwitch.vue`（约 30 行）：读取主应用权限 store 判断临时功能级标识 `sbom_migrate_gray`（建议码，编码期与管理中心及权限下发链路对齐）；**有标识 → 渲染 `WujieMiddleware`**（路由上下文内按 `route.meta.url` 加载子应用）；**无标识或判断失败 → 渲染旧本地组件 `sbomHome`**（保守回退，未放量用户继续走旧页面）。菜单全员可见——标识为功能级，不挂菜单可见性。
2. `menu.ts`：`/apps/sbomManage` 路由组件 `sbomHome` → `graySwitch`；`meta.url = ${VITE_APP_OPENLIBING_URL}/build/sbom`；`meta.auth = sbom_manage`、`meta.icon` 保留；新增 `meta.noKeepAlive = true`（照抄 securityOptions；路由级 meta 对新旧两分支统一生效，灰度窗口内旧分支行为差异见本节末尾）。参照 securityOptions 模板段（menu.ts securityOptions 接入段）。
3. `noMenu.ts`：`/apps/sbomManageDetail`、`/apps/sbomVulImpactChart` 两条详情路由组件同样改指 `graySwitch`，meta.url 分别指向 `/build/sbom/detail`、`/build/sbom/vul-impact-chart`；保持 `noKeepAlive: true`。
4. 管理中心（framework 权限管理）创建临时功能级权限标识 `sbom_migrate_gray`，按放量节奏（内部测试账号 → 生产分批角色 → 全量）授予；属配置数据交付项，framework 仓零代码改动。权限数据经既有下发链路（framework 权限数据 → gateway Redis 缓存 → 主应用权限 store）生效，存在分钟~小时级缓存延迟——**开关是分批放量手段，紧急回滚仍 revert 本 PR**。
5. 主应用源文件（SbomManagement 目录、api/sbom、notice 函数）本 PR 一律不删——revert 本 PR 即完整恢复原页面，摘标识即切回旧页面。
6. 详情跳转闭环：子应用列表页 `goDetail` 改 push 子应用路由 `/sbom/detail?productId=...`，经 App.vue `emitRouteToHost`（REPLACE_ROUTES 命中 → emit `host-router-replace`）将宿主路径切到 `/apps/sbomManageDetail`，深链 query 由 `mainRouteChange` 双向同步。刷新宿主详情 URL 时反向经 hostRouteMap 映射回子应用路由还原页面。三条路由共用壳，分叉不影响深链与 query 同步。

灰度窗口内旧分支（无标识用户）的行为差异与核对项：

- noKeepAlive 为路由级统一生效 → 旧页面同样销毁重建：切走后筛选/滚动状态不再缓存（灰度窗口内可接受，PR#3 后语义归一）；轮询停止由 `usePollingTask` 内建 `onUnmounted(stop)` 覆盖。
- **编码期核对项**：源仓列表页轮询/初始加载的启动点若仅在 `onActivated`（无 `onMounted` 启动），灰度窗口内旧页面重进后轮询不恢复——补最小侵入的 `onMounted` 启动（随旧代码 PR#3 一并删除）；若对照 layout keep-alive include 机制核对后可行，备选方案为壳内按分支动态控制缓存语义（旧分支保留 keep-alive）。

### 2.3 PR#3 清理流程（openlibing-web，切流观察期后）

1. 逐文件 grep 引用计数：`SbomManagement/` 28 文件（27 旧文件（含不迁壳 `sbomHome.vue`）+ `graySwitch.vue` 壳）、`api/sbom/`、`softWareCompent.js` notice 系 8 函数、`hooks/usePollingTask.js`。
2. 仅删除确认无其他页面引用的孤儿；被共享的保留（预期 `routerActive.js`、`@/sca/src/components/Empty.vue`、`@/stores/app` 等均有 SBOM 之外的引用方，保留不动）。
3. 灰度开关拆除：`menu.ts` / `noMenu.ts` 三条路由组件由 `graySwitch` 改直连 `WujieMiddleware`，删除 `graySwitch.vue` 与编码期为旧页面补的临时 `onMounted` 轮询启动（如有）；管理中心删除临时权限标识 `sbom_migrate_gray`（配置数据清理项，进交付清单防死数据残留）。
4. 删除属破坏性操作，删除清单先行列出让用户确认后执行；构建 + pre-commit 验证。

### 2.4 路由与组件生命周期适配（本次迁移最大行为差异点）

**现状**（源仓）：主应用菜单页默认 keep-alive。列表页 3930 行组件切走时 `onDeactivated` 停扫描状态轮询、切回 `onActivated` 恢复（index.vue onActivated/onDeactivated 段）；`routerActive()` hook 提供激活态 ref 供弹窗等消费。

**目标**：主应用路由 `noKeepAlive: true`（securityOptions 同款）→ 子应用路由切换即销毁重建组件：

- 轮询启停交给组件生命周期：`onMounted` 启动（`usePollingTask` 5s 间隔、连续失败 3 次自动停、并发去重 inFlight），`onUnmounted(stop)` 自动停止（usePollingTask 内建）。
- 删除 index.vue 的 onActivated/onDeactivated 恢复逻辑与 `routerActive` import；受激活态影响的弹窗逻辑改为挂载时取值。
- 切出 sbom 域场景：App.vue `mainRouteChange`（主应用路由变化监听）驱动子应用路由同步切换 → sbom 组件卸载 → 轮询停止。
- **验证要点**（进本地自测文档）：切到 pipeline/主应用原生页后 Network 面板确认 `queryScanStatus` 停发；重进列表页轮询恢复；NOTICE 扫描弹窗轮询（noticeScanInfo）随弹窗关闭即停（弹窗内 usePollingTask 同机制）。

### 2.5 导出任务链路适配

**现状**：源仓 `useExportTaskSubmit` 调主应用 Pinia `exportTaskStore.addTask(extractExportId(response))`；导出中心（`/apps/downloadCenter`）、右下角浮窗提醒、自动下载均由主应用 store 驱动。

**目标**：子应用无法直写主应用 store，改走既有 wujie 总线：

```text
导出弹窗确认
  → requestFn()（POST 导出接口，code===200）
  → extractExportIdFromResponse(res.data)        // 目标仓 utils/extractExportId.ts 已存在
  → notifyHostExportTask({ id, source, taskName, type })   // bus 'host-export-task'
  → 主应用 basic 布局监听 → exportTaskStore.addTask(...)  // 宿主侧行为零变化
```

- `useExportTaskSubmit` 的对外签名（`exportLoading` + `submitExport(requestFn, meta)`）保持不变，SbomManagement 内调用点零改动；仅内部实现替换。
- 4 个导出入口全部走该通道：SbomExportDialog（SBOM 导出）、NoticeExportDialog（声明文档导出）、ProductExportDialog（制品批量导出/合并 NOTICE）、列表头「导出声明文档」按钮。
- 提示语对齐：源仓 `window.$message` → 目标仓 `ElMessage`（element-plus）；失败分支提示文案逐字保留。

### 2.6 页面外链跳转适配（goToNotice）

源仓 `utils/until.js` 的 `goToNotice(url, jumpForDownload)`：跨域外链先做信任域判断（localStorage `trustDomains`），信任域 `safeOpen`，非信任域经主应用路由 `/jumpIntermediate` 中间页确认后跳转。SBOM 内 5 个调用点全部是外链场景（漏洞 `issueUrl`/`references`、license `licenseUrl`、上游补丁 `url`），无站内路由跳转。

适配方案（新增 `src/utils/goToNotice.ts`，仅实现外链子集）：

- 信任域判断逻辑与 `safeOpen` 随迁（localStorage 同源可见，行为不变）。
- 非信任域：拼宿主域相对路径 `window.open('/jumpIntermediate?url=' + encodeURIComponent(url))`——相对路径新开标签自然落在宿主域，主应用中间页零改动，无需 wujie 通信。
- 5 个调用点 import 替换为 `@/utils/goToNotice`。

### 2.7 权限链路

- **页面可见性**：`sbom_manage` 权限码保留在主应用路由 `meta.auth`（gateway 菜单权限 → 主应用路由守卫），WujieMiddleware 改造不影响。
- **按钮/操作权限**：子应用 App.vue 既有链路——`projectInfoChange` → `GET openlibing-framework/user/get-operation-permissions` → projectStore；`stores/app.ts` 的 `hasOperationPermission(auth)`（角色级 + 仓库隔离 + 未注册权限 fail-closed）。源仓 `@/stores/app` 的 5 处引用替换为该实现，`refreshDependency`（刷新依赖缓存）等权限码不变。
- **ApiClient 行为差异核对**：源仓 `checkSuccess({showError})` 允许调用方关闭统一报错；目标仓 `code!==200` 统一提示、401 登出、403 无权限引导。迁移时逐 api 调用点核对错误提示预期（哪些接口期望静默失败自行处理），行为差异点记录进自测文档验证清单。

---

## 3. 类设计

### 3.1 目标仓模块结构（新增部分）

```text
openlibing-cicd-web/src/
├── api/
│   ├── urls.ts                 # + SBOM = '/gateway/openlibing-sbom'（SCA 已有）
│   └── Sbom/
│       ├── urls.ts             # 21 个接口路径常量（SBOM 前缀）
│       ├── api.ts              # 20 个接口函数（目标仓 ApiClient 封装）
│       └── notice.ts           # notice 系 8 函数（SCA 前缀）
├── views/SbomManagement/       # 26 文件平移（20 行壳 sbomHome.vue 不迁，路由直接引 index.vue）
│   ├── CompositionAnalysis/    # index.vue / detail.vue / component/ 12 子组件
│   ├── components/             # SbomEchart / SbomVulImpactChart / SbomVulnerabilityTable / ProductFormItem.tsx / common.ts / productColumnSetting.js
├── hooks/
│   ├── usePollingTask.js       # 原样迁入
│   └── useExportTaskSubmit.ts  # 子应用版（内部走 notifyHostExportTask）
├── utils/
│   └── goToNotice.ts           # 新增：外链安全跳转（信任域 + jumpIntermediate）
├── router/index.ts             # +3 条静态路由（懒加载）
├── App.vue                     # hostRouteMap +3；REPLACE_ROUTES +2
├── components/Empty.vue        # 复用既有（源 @/sca/src/components/Empty.vue 替换指向）
└── stores/app.ts               # 复用既有 hasOperationPermission
tests/unit/productColumnSetting.test.ts  # 迁入重命名
```

### 3.2 API 层职责

- `api/Sbom/urls.ts`：纯路径常量，无逻辑；命名沿用源仓常量名（迁移 diff 最小）。
- `api/Sbom/api.ts` / `notice.ts`：函数式封装（保持源仓形态不强类化）；GET/POST 全部经目标仓 ApiClient（withCredentials + Csrf-Token 头 + 统一错误处理）。
- 不新建 api class/store：目标仓 SecurityOptions 范式为「数据全组件内 ref/reactive，无模块级 store」，SBOM 迁入遵循同范式。

### 3.3 共享依赖替换映射表

| 源 import（apps/web-openlibing） | 目标 import（cicd-web）                  | 处数 | 核对点                          |
| -------------------------------- | ---------------------------------------- | ---- | ------------------------------- |
| `@/sca/src/components/Empty.vue` | `@/components/Empty.vue`                 | 9    | `descriptContent` prop 命名一致 |
| `@/stores/app`（useAppStore）    | `@/stores/app`（hasOperationPermission） | 5    | 方法签名/返回语义对齐           |
| `@/utils/until.js` goToNotice    | `@/utils/goToNotice`（新增）             | 5    | §2.6 外链子集                   |
| `@/utils/extractExportId`        | `@/utils/extractExportId`                | —    | 目标仓已存在同实现              |
| `@/stores/exportTask`            | 删除（改 notifyHostExportTask）          | 1    | §2.5                            |
| `hooks/usePollingTask.js`        | `hooks/usePollingTask.js`                | —    | 原样                            |
| `hooks/routerActive.js`          | 删除（调用点随轮询改造移除）             | 1    | §2.4                            |
| element-plus 组件/图标           | element-plus                             | —    | 目标仓同版本体系                |

### 3.4 hooks 设计

- `usePollingTask(fn, interval=5000, opts)`：定时器 + inFlight 并发去重 + 连续失败 3 次自动停 + `onUnmounted(stop)`。零外部依赖，原样迁入。
- `useExportTaskSubmit()`：对外 `{ exportLoading, submitExport(requestFn, meta) }` 签名不变；内部流程 `requestFn → code!==200 静默返回 false（ApiClient 已提示）→ extractExportIdFromResponse → notifyHostExportTask → ElMessage.success('已提交导出任务')`。

### 3.5 图表组件

`SbomEchart.vue`（制品漏洞概览）、`SbomVulImpactChart.vue`（漏洞影响图）+ `common.ts`（echarts 通用配置）随迁；echarts 引入方式保持源仓写法（全量 import），分包由构建层解决（§5.1）。

---

## 4. 数据模型设计

纯前端迁移：**无表结构变化、无后端 DTO 变化、无接口契约变化**。本节固化前端消费的数据结构基线（迁移对照用）。

### 4.1 接口数据结构（既有契约，零变化）

- 制品行（queryProductListMultiFilter 分页返回）：`name`（制品名）、`attribute`（动态属性 map，列由 queryProductConfig 驱动）、`publishTime`、`finishTime`、扫描状态、漏洞分级统计列。
- 软件包行（querySbomPackagesMultiFilter）：`packageName`、`version`、`licenses`、`copyright`、purl/homepage 来源、漏洞统计、NOTICE 扫描状态（`productName/status(0-3)/totalCount/failCount/directTotalCount/directFailCount`）。
- 漏洞行（queryVulnerability / queryPackageVulnerability）：`cveId`、`severity`、`cvss score`、描述、`issueUrl`/`references`、修复建议。
- 漏洞影响图（queryVulImpact）：层级依赖关系 + 节点漏洞权重。
- 导出响应：`{ code, msg, data: { fileName } | "<taskId>" }`——`extractExportIdFromResponse` 兼容对象与纯 id 字符串两种。

### 4.2 前端状态结构（组件内，无全局 store）

- `productFilters`：`{ names: string[], attr: Record<string, string[]>, vulSeverities: { include, exclude } }`——多选过滤，"不传即不过滤"。
- 列配置：`productColumnSetting.js` 管理的 checked keys + 分组 + 拖拽排序，localStorage 持久化（key 命名随源仓，同域同 key 用户配置无缝延续）。
- 轮询状态：usePollingTask 内部私有（timer/inFlight/failCount），组件不感知。
- `selectedProduct`：制品块与软件成分块联动（选中制品收起制品块仅显选中行，软件成分块按制品过滤）。

---

## 5. 性能设计

### 5.1 echarts 依赖与分包

- 目标仓新增 `echarts`（版本对齐源仓 6.x 系列）。
- `vite.config.ts` manualChunks 新增 `'echarts': ['echarts']` 独立 chunk（对齐源仓分包策略）；路由懒加载（dynamic import）下仅访问 `/sbom` 系页面才拉取，主 chunk 与其他路由零膨胀。
- 预期 echarts chunk 约 1MB（gzip 约 330KB），首次进入 SBOM 页一次加载后长缓存（/build 资源独立缓存域）。

### 5.2 轮询与请求

- 扫描状态轮询 5s 间隔 + inFlight 去重 + 连续失败 3 次自停；noKeepAlive 卸载即停 → 无后台空转（§2.4 验证要点）。
- 弹窗轮询（NOTICE 扫描信息 noticeScanInfo）随弹窗组件卸载自停。

### 5.3 包体积与渲染

- 子应用 bundle 增量 ≈ 8.9k 行业务代码 + echarts 独立 chunk；不影响主应用加载时序。
- 列表页 3930 行大组件**迁移不顺手拆分**（最小 diff 原则），拆分列为后续独立优化项；表格性能维持源仓现状（max-height 虚拟滚动由 el-table 既有配置承载）。

---

## 6. API 接口设计

**零新增、零变更**。以下为迁移后前端调用清单（与源仓契约逐字一致），供 PR 检视与联调对照。

### 6.1 SBOM 接口（21 个，前缀 SBOM = `/gateway/openlibing-sbom`）

| 常量（沿用源仓命名）                  | 路径（/sbom-api 下）             | 用途                                     |
| ------------------------------------- | -------------------------------- | ---------------------------------------- |
| QUERY_PRODUCT_CONFIG                  | queryProductConfig               | 制品动态属性列配置                       |
| QUERY_PRODUCT_LIST_MULTI_FILTER       | queryProductListMultiFilter      | 制品列表（多选过滤 + 服务端分页排序）    |
| QUERY_PRODUCT_FILTER_FIELDS           | queryProductFilterFields         | 制品筛选字段选项                         |
| QUERY_PRODUCT_ATTR                    | queryProduct                     | 制品属性                                 |
| QUERY_PRODUCT_STATISTICS              | queryProductStatistics           | 制品统计                                 |
| QUERY_SBOM_PACKAGES                   | querySbomPackagesMultiFilter     | 软件包列表（多选过滤分页）               |
| QUERY_VULNERABILITY                   | queryVulnerability               | 漏洞列表                                 |
| QUERY_PACKAGE_VULNERABILITY           | queryPackageVulnerability        | 软件包漏洞                               |
| QUERY_VUL_IMPACT                      | queryVulImpact                   | 漏洞影响图数据                           |
| QUERY_SBOM_PACKAGE_BY_PACKAGE         | querySbomPackageByPackage        | 按包名查软件包                           |
| QUERY_PACKAGE_STATISTICS              | queryPackageStatistics           | 软件包统计                               |
| QUERY_PACKAGE_BINARY_MANAGEMENT       | queryPackageBinaryManagement     | 二进制管理                               |
| QUERY_UPSTREAM_AND_PATCH_INFO         | queryUpstreamAndPatchInfo        | 上游与补丁信息                           |
| QUERY_PACKAGE_LICENSE_AND_COPYRIGHT   | queryPackageLicenseAndCopyright  | 许可与版权                               |
| EXPORT_SBOM_OPTIONS_URL               | exportSbomOptions                | SBOM 选项导出                            |
| EXPORT_SBOM_EXCEL_URL                 | exportSbomExcel                  | SBOM Excel 导出                          |
| EXPORT_SBOM_DOCUMENT_URL              | exportSbomDocument               | SBOM 文档导出                            |
| QUERY_SCAN_STATUS                     | queryScanStatus                  | 扫描状态轮询                             |
| REFRESH_DEPENDENCY_CACHE              | dependencyCache/refresh          | 刷新依赖缓存（权限码 refreshDependency） |
| REFRESH_SBOM_URL                      | refresh                          | 刷新 SBOM                                |
| QUERY_SBOM_PACKAGES_VUL_COUNT_SUMMARY | querySbomPackagesVulCountSummary | 漏洞计数汇总                             |

### 6.2 NOTICE 系接口（8 个，前缀 SCA = `/gateway/openlibing-sca`）

| 函数（沿用源仓命名）          | 路径（/project 下）                 | 方法 | 用途                           |
| ----------------------------- | ----------------------------------- | ---- | ------------------------------ |
| exportNoticeScan              | notice/scan/export                  | POST | 单制品声明文档导出             |
| noticeScanStart               | notice/scan/start                   | POST | 扫描启动                       |
| noticeScanInfo                | notice/scan/info                    | POST | 扫描信息（弹窗轮询）           |
| noticeScanSupplement          | notice/scan/supplement              | POST | 失败软件人工补充               |
| exportNoticeBatch             | notice/scan/exportBatch             | POST | 批量导出合并 NOTICE            |
| noticeScanStatusByMultiFilter | notice/scan/scanStatusByMultiFilter | POST | 多选过滤查扫描状态             |
| generateVersionNoticeBatch    | notice/scan/startBatch              | POST | 批量发起扫描                   |
| noticeScanDisplayConfig       | notice/scan/display/config          | GET  | 展示白名单（后端 fail-closed） |

### 6.3 会话与鉴权（既有机制，零变化）

- Cookie 会话 + `withCredentials`；POST 带 `Csrf-Token` 头（目标仓 ApiClient 既有实现，getCsrfTokenForHeader 语义对齐源仓）。
- 页面菜单权限 `sbom_manage`（gateway → 主应用路由 auth）；操作权限 `refreshDependency` 等（framework get-operation-permissions → hasOperationPermission）。
- 401 统一登出、403 无权限引导（目标仓 ApiClient 既有行为）。

---

## 7. 安全设计

### 7.1 鉴权

- 权限模型零变化：页面可见性 `sbom_manage`（保留在主应用宿主路由 `meta.auth` 上，路由组件改 `graySwitch` 壳不影响守卫语义）；操作级 `hasOperationPermission` fail-closed（未注册权限一律拒绝，仓库隔离）。临时灰度标识 `sbom_migrate_gray`（D12）为功能级开关，仅决定新旧页面渲染分支，不扩大也不缩小任何用户可见性/操作权限，PR#3 拆除后无长期权限面变化。
- 子应用请求经宿主域 Cookie 会话同源发送，无跨域鉴权面、无新增公开路径、无机机接口。
- CSRF：POST 统一带 `Csrf-Token` 头（目标仓 ApiClient 既有）。

### 7.2 敏感信息

- 页面数据（制品/依赖/漏洞/开源合规元数据）非个人敏感信息；无新增敏感数据存储/传输/日志/回显点。
- localStorage 仅存列配置 key 与信任域白名单 `trustDomains`（既有行为随迁，非敏感）。

### 7.3 硬编码

- 迁入代码零新增硬编码凭证/密钥/内部 IP；接口前缀收敛到 `GATEWAY`/`SCA`/`SBOM` 常量。
- 既有闸门覆盖：pre-commit gitleaks + 提交前 secret_scan。

### 7.4 审计日志

- 操作审计由后端框架（openlibing-framework 操作日志）在接口层记录，前端零改动。
- 导出任务经 `host-export-task` 总线进入主应用统一导出中心，任务记录与审计链路与迁移前完全一致（导出与列表同口径）。

---

## 8. 设计自检核对表

按 `requirement-design-check` 自检清单逐项核对（纯前端迁移，后端专项多为不适用）：

| 检查项                                  | 结论   | 依据或原因                                                                                                                   |
| --------------------------------------- | ------ | ---------------------------------------------------------------------------------------------------------------------------- |
| 0.x 架构与跨仓影响面                    | 符合   | §1.5 逐仓结论：cicd-web/web 需代码改动；framework 仅配置或数据（D12 临时标识）；sbom/sca/gateway 依赖无需改动；common 不涉及 |
| 筛选能力按字段类型分级                  | 符合   | 沿用源仓既有能力（枚举多选/IncludeExcludeFilter、名称模糊、时间区间+排序），契约零变化（§4.2）                               |
| 筛选项"不传即不过滤"                    | 符合   | 既有契约语义，迁移不变更                                                                                                     |
| 服务端分页 + pageSize 上限 + 排序白名单 | 符合   | queryProductListMultiFilter 等既有分页契约不变（§6.1）                                                                       |
| 二级页面 URL 直达（唯一标识定位）       | 符合   | /apps/sbomManageDetail 深链保持，hostRouteMap + REPLACE_ROUTES + query 双向同步（§2.2）                                      |
| 跨页跳转链接对齐目标页参数              | 符合   | goToNotice 保留信任域校验与 jumpIntermediate 语义，不臆造参数（§2.6）                                                        |
| 新增接口前复用三问                      | 不适用 | 纯前端迁移，零新增零变更接口（§6）                                                                                           |
| 数据变更批量 List\<DTO\> + @Size        | 不适用 | 无数据变更接口；批量导出已有 exportNoticeBatch 既有契约                                                                      |
| 网关注入身份参数不属于前端契约          | 符合   | 前端不传身份参数，既有契约不变（§6.3）                                                                                       |
| 长整型 ID 字符串传递                    | 符合   | 既有契约不变                                                                                                                 |
| 复合唯一/索引长度                       | 不适用 | 无表结构变化                                                                                                                 |
| 索引命中真实查询路径                    | 不适用 | 无表结构变化                                                                                                                 |
| 新字段默认值/存量值 + Liquibase         | 不适用 | 无 schema 变化                                                                                                               |
| 固定顺序稳定排序                        | 不适用 | 无后端集合输出变化                                                                                                           |
| 展示与筛选口径一致                      | 符合   | 迁移不改任何口径                                                                                                             |
| 枚举消费方先兼容发布顺序                | 不适用 | 无枚举变更                                                                                                                   |
| 用户文档能力与钉住版本一致              | 不适用 | 纯前端架构迁移，用户可见行为零变化，无对外文档变化                                                                           |
| 资源标识入参授权锚点                    | 符合   | 权限锚点 sbom_manage/refreshDependency 不变；导出与列表同口径（§7.4）                                                        |
| 敏感数据全链路方案                      | 符合   | §7.2 无敏感数据新增                                                                                                          |
| 外部回调验签防重放幂等                  | 不适用 | 无 webhook/回调                                                                                                              |
| 容量上限写入契约                        | 不适用 | 无新契约                                                                                                                     |
| 机机接口应用层验签                      | 不适用 | 无机机接口                                                                                                                   |
| Feign internal.auth 前缀核对            | 不适用 | 无 Feign 变更                                                                                                                |
| 带状态字段自愈路径                      | 符合   | 扫描状态轮询语义保留：失败 3 次自停、重进自愈重启（§5.2）                                                                    |
| 对外契约向后兼容（发布顺序/回滚）       | 符合   | 接口与 URL 契约零变化；三 PR 渐进交付，PR#2 摘标识切回旧页面（缓存分钟级）+ revert 双通道回退（§1.4、D12）                   |
