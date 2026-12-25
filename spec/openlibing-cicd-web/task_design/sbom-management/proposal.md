# proposal.md — SBOM 前端业务迁移至 openlibing-cicd-web

| 项          | 值                                                                 |
| ----------- | ------------------------------------------------------------------ |
| FE 需求名称 | [需求]: 【openLiBing-Sbom】SBOM 前端业务迁移至 openlibing-cicd-web |
| 业务 Issue  | openlibing/openlibing-cicd-web#177                                 |
| 流程模式    | Full                                                               |
| change-name | sbom-management                                                    |

## 1. 需求背景

SBOM 管理页面（制品信息、软件成分数据、漏洞详情、声明文档导出）当前实现在主应用 openlibing-web（`apps/web-openlibing/src/views/SbomManagement/`，27 个文件约 8.9k 行）。构建管理域的其余三个子域（流水线 pipeline、制品仓库 mirror、安全编译选项 securityOptions）已全部运行在子应用 openlibing-cicd-web（wujie 微前端，base `/build/`）。SBOM 是构建管理域最后一个残留在主应用的页面，维护上形成两套范式并存的割裂。

本次将该模块迁入 openlibing-cicd-web，主应用只保留 WujieMiddleware 路由壳，统一构建管理域的前端架构形态。

## 2. 功能描述

- **迁移范围**：`SbomManagement/` 27 个文件中平移 26 个（20 行壳文件 `sbomHome.vue` 不迁，目标仓路由直接引 `CompositionAnalysis/index.vue`；列表主页、制品详情页、漏洞影响图表页、noticeExport 弹窗系、图表组件、echarts 配置、列配置工具及单测）；配套的 api 层（`api/sbom/` 21 个接口 + `softWareCompent.js` 中 notice 系 8 个函数）与 `usePollingTask` hook 随迁。
- **接入方式**：照抄 securityOptions 已验证的 wujie 接入范式（主应用 WujieMiddleware + meta.url，子应用静态路由 + App.vue hostRouteMap 映射）。
- **路径兼容**：宿主路径 `/apps/sbomManage`、`/apps/sbomManageDetail`、`/apps/sbomVulImpactChart` 逐字保持不变，深链/收藏/外部引用零感知。
- **后端零代码改动**：openlibing-sbom / openlibing-sca / openlibing-framework / openlibing-gateway 均无代码改动（framework 仅在管理中心新增一条临时功能级权限标识数据，属配置交付项，PR#3 后随灰度开关拆除）；接口 URL（`/gateway/openlibing-sbom/sbom-api/*`、`/gateway/openlibing-sca/project/notice/scan/*`）与权限码（`sbom_manage` / `refreshDependency`）不变。
- **灰度切换（D12 临时开关）**：PR#2 切流带临时灰度开关——管理中心功能级权限标识（建议码 `sbom_migrate_gray`）控制用户走新（子应用）或旧（本地组件）页面，新迁移有问题可摘标识随时切回旧页面（权限缓存分钟级生效）；PR#3 清理时拆除开关与临时标识。
- **不迁移项**：菜单配置仍属主应用静态路由职责（子应用不上报菜单）；`routerActive.js` 因目标态 noKeepAlive 而失效，不迁。

## 3. 验收标准

1. 主应用菜单「SBOM 管理」入口行为不变，点击后 URL 仍为 `/apps/sbomManage`，页面渲染子应用 `/build/sbom` 内容。
2. 三条宿主路径（列表/详情/漏洞影响图表）深链直达、刷新、query 透传均正常。
3. 制品筛选/排序/列配置、软件成分查询、漏洞详情弹窗、声明文档导出（单制品/批量/合并 NOTICE）、NOTICE 扫描（发起/轮询/人工补充）、刷新依赖缓存等全部既有功能行为与迁移前一致。
4. 导出任务提交后，主应用导出中心浮窗提醒与任务列表行为一致（经 `host-export-task` 总线通道）。
5. 外链跳转（漏洞 issueUrl/reference、license URL、上游补丁 URL）保留信任域校验与 `/jumpIntermediate` 中间页语义。
6. 页面切走后扫描状态轮询停止（无后台空转请求），重进恢复。
7. `openlibing-web` 中 SBOM 相关死代码全部清除（PR#3，经引用计数确认孤儿后删除）。
8. 目标仓质量闸门全过：`vue-tsc --noEmit`、vitest（含迁移单测 `productColumnSetting.test.ts`）、pre-commit、增量覆盖率达标。
9. 灰度开关行为符合设计（D12）：持临时标识用户渲染子应用新页面，无标识用户继续走旧本地组件页面（含深链与 query 同步）；摘除标识后在权限缓存刷新窗口内切回旧页面；PR#3 合入后开关与临时标识完全拆除，无残留死代码/死数据。
