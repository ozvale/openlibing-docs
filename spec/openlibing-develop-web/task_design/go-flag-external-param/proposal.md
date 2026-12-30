# Proposal: 接口列表支持 go/flag 外部参数类型展示

## 背景

openlibing-api-parser 自 2026-12 起对 Go 项目扫描 `flag.Parse()` 注入的命令行参数，并作为 `language=go`、`type=flag` 的接口记录上报到 design-api-management，最终进入 develop-web 的接口管理列表。该类记录不是常规 HTTP 接口：无请求方法/路径语义，核心信息在 `parameters` JSON（含 `@default` 默认值）与 `return_type` 中，在通用接口列表/详情中呈现效果差且易被误读为普通接口。

## 目标

1. 接口列表对 `language=go` 且 `type=flag` 的记录在接口名称列追加可辨识的外部参数标识（浅黄色 tag）。
2. 该类记录的详情弹窗切换为"参数详情"视图，仅展示 4 个属性：参数名（name）、默认值（parameters 中 `@default.type`）、注释（description）、参数类型（return_type）。
3. 保留两个点击入口：接口名称列点击、操作列"查看详情"，均打开参数详情弹窗。
4. 其他语言/类型的接口展示不受影响（回归保护）。

## 非目标

- 不改动后端接口/数据结构；不动其他类型的接口详情视图。
- 不处理 `@default` 缺失时的兜底展示（展示为空即可）。

## 影响面

- 前端：`apps/develop/api/src/views/InterfaceManagement.vue`（列表名称列、详情弹窗、`flagDefaultValue` computed）。
- 测试：`src/tests/interfaceManagementRender.test.ts`（新增 5 用例）。
- Mock 样例：`src/mock/interfaceManagement.js` 新增 go/flag 样例（CI 联调用，模块开关默认关闭）。

## 风险

- 低。纯前端展示逻辑，条件分支隔离（go/flag 专属），普通接口走 `v-else` 原路径。
