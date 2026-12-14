# Design: 合法合规详情本地文件 License 列表新增「来源文件」列

## 方案概述

> 范围调整（2026-12-09）：开源软件类型列表本期暂不添加新列，仅本地文件类型列表添加。
> 范围调整（2026-12-10）：Copyright 列表（开源 / 本地）本期均不加新列，仅 License 列表添加。

改动集中在 `src/views/sca/softInformation/columns.js`：

| 改动点                                | 内容                                                               |
| ------------------------------------- | ------------------------------------------------------------------ |
| `drawerTableColumns.localLicenses`    | `source` 后新增 `{ label: 'sourceFile', prop: 'sourceFile', tip }` |
| `drawerTableColumns.localLicensesPro` | 同上                                                               |

`opensourceLicenses`（开源软件的License）与 `copyrights`（开源软件的Copyright **与** 本地文件的Copyright，共用）**保持现状不动**。

## 现状结构

### 数据流

```text
文件风险详情接口（既有）
  └─ row.localLicenses[]
        │  每条记录：{ name, source, ... }          ← 现状
        │  本期新增：{ name, source, sourceFile, ... } ← 后端随既有接口下发
        ▼
columns.js drawerTableColumns（列定义，本期核心改动点）
        ▼
vulnerList.vue 通用渲染（scope.row[item.prop] || '--'，show-overflow-tooltip）
```

- 前端不新增接口、不改数据加工逻辑；`checkObjRecord` 等既有 `localLicenses` 赋值链路透传 `sourceFile`，无需调整
- `personalScandTaskInfor/analysisTable.vue` 对 `localLicenses` 仅重映射 `approveStatus`（展开运算符透传其余字段），`sourceFile` 自然通过

### column 集合与列表的对应关系（改动前）

| column 集合          | 对应列表                                               | 现有列                                      | 本期改动    |
| -------------------- | ------------------------------------------------------ | ------------------------------------------- | ----------- |
| `opensourceLicenses` | 开源软件的License                                      | name / copyleft / patentHints / source      | 不动        |
| `localLicenses`      | 本地文件的License（版本扫描 / 个人扫描 / PR门禁）      | name / source / approve_status              | +sourceFile |
| `localLicensesPro`   | 本地文件的License（合法合规 PR 扫描抽屉）              | name / repoLicense / compatibility / source | +sourceFile |
| `copyrights`         | 开源软件的Copyright **与** 本地文件的Copyright（共用） | name / source                               | 不动        |

## 改动设计

### 新列定义（columns.js）

```js
const sourceFileTip = ['license/copyright 具体来源文件，如 LICENSE、LICENSE.txt'];

// localLicenses / localLicensesPro 集合内 source 列后新增：
{ label: 'sourceFile', prop: 'sourceFile', tip: sourceFileTip },
```

- **label 取 `sourceFile`**：与集合内既有 `name` / `source` / `approve_status` / `repoLicense` 等字段名风格一致
- **prop 取 `sourceFile`**：camelCase，与后端下发字段对齐（同 `approveStatus` 命名习惯）；后端字段名不一致时仅改此处 `prop`
- **tip**：列头问号图标悬浮说明，与 `source` 列的 `sourceTip` 交互一致
- **空值**：`vulnerList.vue` 已有 `|| '--'` 兜底，无感知兼容后端灰度 / 存量数据

### 不受影响 / 不处理

- 「开源软件的License」「开源软件的Copyright」与「本地文件的Copyright」列表：`opensourceLicenses` / `copyrights` 配置不动，列结构保持现状（Copyright 列表本期不加列）
- `gitUrlList.vue` PR 扫描抽屉的「项目的License」列表：`opensourceLicenses.filter((i) => i.label === 'name')` 不受影响
- `personalScandTaskInfor/analysisTable copy.vue`：未被路由引用的遗留死文件，不处理
- 漏洞列表（`vulnerLists` 集合）：不在改动范围，`source`（漏洞来源）保持原样

## 影响范围

- 改动文件（1 个，约 +6 行）：
  - `apps/web-openlibing/src/views/sca/softInformation/columns.js`
- 不改动：渲染组件 `vulnerList.vue`、API 层、路由、状态管理、各详情页 `.vue` 模板
- 无接口契约变更（消费后端在既有响应体中新增的 `sourceFile` 字段）

## 风险与兼容

- **后端未上线前**：字段缺失 → 新列全部展示 `--`，纯增量无回归
- **既有集合零改动面**：`copyrights` / `opensourceLicenses` 集合本体不动，开源与本地 Copyright 列表零影响
- `src/views/sca/` 未被 ESLint 忽略（忽略的是 `src/sca/`），改动需过 lint；改动为对象字面量级增量，风险低
