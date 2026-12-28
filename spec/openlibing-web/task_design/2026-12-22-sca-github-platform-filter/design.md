# 技术方案：SCA 版本扫描/PR扫描代码平台新增 GitHub 类型（前端）

## 方案总览

前端平台选项均为**白名单数组**（gitee/gitcode），平台值直接透传后端、列展示直显后端返回值，因此本次改动为：在各白名单数组中加入 `github`，并把两处"平台→跳转域名"三元判断收敛为映射表。无接口变化、无新增组件、无样式改动。

## 修改点清单（5 个文件）

| #   | 文件                                                                                                      | 改动                                                                                                                                             | 生效位置                                                                                                                             |
| --- | --------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------ |
| 1   | `apps/web-openlibing/src/views/sca/componentAnalysis/index.vue`                                           | `platformOptions` 计算属性 base 数组 `['gitee','gitcode']` → `['gitee','gitcode','github']`；同步更新注释                                        | 版本扫描顶部"平台"查询下拉；同时经 `:platform-filter-options` 下发给版本扫描列表"代码平台"表头筛选（同源，无需改 communityList.vue） |
| 2   | `apps/web-openlibing/src/views/sca/PRComponentAnalysis/components/openSourceCompliance/index.vue`         | ① data 中 `platformOptions` 增加 `github`；② `prColumns` 计算属性中 `platformFilters` base 增加 `github`（保持 `...platformSet` 动态追加在最后） | PR 扫描详情态"平台"下拉；PR 扫描列表态"代码平台"表头筛选                                                                             |
| 3   | `apps/web-openlibing/src/views/sca/component/communityRepoSelect/index.vue`                               | data 中 `platformOptions` 增加 `github`                                                                                                          | 共享平台下拉组件：PR 扫描详情弹窗（PRScanDetail）主用；合规度量（complianceMeasure）随动出现 github 选项（正向影响）                 |
| 4   | `apps/web-openlibing/src/views/sca/PRComponentAnalysis/components/openSourceCompliance/analysisTable.vue` | import 增加 `GITHUB_BASE_URL`；新增模块级 `PLATFORM_BASE_URL_MAP` 映射；`openReposUrl` 由三元判断改为映射取值，未知平台回落 `GITCODE_BASE_URL`   | PR 扫描详情弹窗源/目标分支代码仓地址跳转                                                                                             |
| 5   | `apps/web-openlibing/src/views/sca/personalScandTaskInfor/analysisTable.vue`                              | 同 #4（import + `PLATFORM_BASE_URL_MAP` + `openReposUrl` 映射取值）                                                                              | 版本/PR 扫描任务合规详情页（`/apps/personalScandTaskInfor/:type/:scanId`，检测中心-sca 与发布评审进入）代码仓地址跳转                |

`GITHUB_BASE_URL`（`https://github.com/`）已存在于 `src/assets/js/config.json`，静态告警模块（StaticAlarm）已有同款映射先例，本次直接复用，不新增常量。

## 设计决策

### 1. 已知平台"恒展示"策略延续，github 加入 base

`componentAnalysis` 的 `platformOptions` 现有策略：已知平台（gitee/gitcode）恒展示，树数据中的新增平台动态追加、不与树平台取交集（避免树中暂无该平台仓库时选项被过滤）。github 作为本需求确认接入的平台，加入 base 恒展示——即使树接口暂无 github 仓库，选项也可见，与后端"查询条件增加 github 平台标识"对齐；PR 扫描 `platformFilters` 同理。

### 2. 跳转域名收敛为映射表，未知平台回落 gitcode

原实现为三元判断 `platform === 'gitee' ? GITEE_BASE_URL : GITCODE_BASE_URL`，隐含"非 gitee 一律按 gitcode"的默认回落。改造为显式映射表：

```js
const PLATFORM_BASE_URL_MAP = {
  gitee: GITEE_BASE_URL,
  gitcode: GITCODE_BASE_URL,
  github: GITHUB_BASE_URL,
};
// 使用处
const baseUrl =
  PLATFORM_BASE_URL_MAP[this.chooseScand?.platform] || GITCODE_BASE_URL;
```

- 三平台各自命中正确域名，行为语义不变
- 未知平台（含 platform 缺失）回落 gitcode，与改造前默认行为完全一致（回归安全）
- 后续新增平台只改映射表一处，不扩散三元链

### 3. 共享组件随动影响（communityRepoSelect）

该组件被 PR 扫描详情弹窗（PRScanDetail）与合规度量（complianceMeasure）共用。github 加入后合规度量平台下拉也会出现 github 选项——与"平台差异收敛到统一平台适配层"的需求价值一致，属正向随动，不做隔离（为单一使用方做 props 白名单隔离反而增加复杂度）。

## 排查后确认不需要修改的点

| 位置                                                                                                            | 原因                                                                                                                                              |
| --------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| `softInformation/communityList.vue`                                                                             | "代码平台"表头筛选选项经 `platform-filter-options` props 从版本扫描容器下发，随 #1 生效                                                           |
| `utils/scaUtils.js`                                                                                             | 平台维度全部从树数据 key / repo.platform 字段动态推导（`getPlatformRepos` / `getAllPlatformRepos` / `filterRepositories` 等），无平台白名单硬编码 |
| `analysisTable.config.js`                                                                                       | "代码平台"为列定义，值直显后端返回；无需改                                                                                                        |
| `gitUrlList.vue` / `binaryList.vue` / `binaryLicenseList.vue` / `openSourceDetail.vue` / `PRtableComponent.vue` | 无平台逻辑（grep 核实）                                                                                                                           |
| `queryExportRecord`                                                                                             | 无平台逻辑（grep 核实）                                                                                                                           |
| `managerConfiguration/components/tableList.vue`                                                                 | 社区管理平台筛选，属范围外（见 proposal 非目标）                                                                                                  |

## 影响范围

- **仓**：openlibing-web（单仓）；分支 `feature-sca-wt` 本地修改，不 commit/push
- **模块**：仅合法合规（sca）下版本扫描 + PR 扫描相关文件，共 5 个文件、净增约 15 行
- **接口**：无新增/变更，`github` 作为平台字符串值与 gitee/gitcode 同构透传
- **风险**：低——纯选项数组扩展与等价重构（三元→映射），已知回落行为保持；无数据模型、无部署影响
