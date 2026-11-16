# pipeline-history-filter-cache — 技术设计

## 1. 方案设计

流水线详情页三个 tab（流水线详情 / 执行历史 / 排队列表）以 `v-if` 互斥渲染，切换 tab 会销毁并重建组件实例，导致执行历史 tab 的查询条件、页码与排序全部丢失并回到默认值（最近一个月 + 第 1 页）。目标是在组件销毁重建后自动恢复上次离开时的查询状态，且不改变现有交互与外链跳转行为。

### 候选方案对比

| 方案                                   | 优点                                                                    | 缺点                                                                  | 结论 |
| -------------------------------------- | ----------------------------------------------------------------------- | --------------------------------------------------------------------- | ---- |
| A. `keep-alive` 缓存三个 tab 组件      | 状态天然保留                                                            | 需改造父页面渲染方式，改变三个 tab 的生命周期与刷新时机，超出本次范围 | 否决 |
| B. 查询状态提升到父页面 PipelineDetail | 无存储依赖                                                              | 7 项状态需双向同步，Props/emit 噪音大、易漏字段                       | 否决 |
| C. `sessionStorage` 按 pipelineId 缓存 | 与 `pipeline.vue` 既有筛选缓存实践一致；单文件改动；无接口/数据模型变更 | 缓存需做合法性校验与归属校验                                          | 采用 |

### 关键决策

| 决策点   | 选择                                  | 原因                                                                                                                         |
| -------- | ------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| 存储介质 | `sessionStorage`                      | 临时缓存语义，标签页关闭即失效；不跨会话长期残留                                                                             |
| 键控维度 | `pipelineId`                          | 不同流水线的筛选条件互不干扰                                                                                                 |
| 写入时机 | 挂载在 `getPipelineRunHistory()` 入口 | 该函数是所有查询的唯一入口（初始加载、手动查询、翻页、排序、页大小切换），一次挂载即可覆盖全部状态变化，避免逐个字段 `watch` |
| 恢复时机 | `projectInfo` watch 的初始加载分支    | 此时 pipelineId 已就绪；带 `status` 参数的外链跳转走独立分支，以 URL 为准                                                    |
| 优先级   | URL 参数 > 缓存 > 默认值              | 消息通知等外链跳转的原有行为不能被缓存覆盖                                                                                   |
| 归属校验 | 缓存内记录 `owner`（userId）并比对    | 登出/切换账号后不恢复上一用户的筛选条件                                                                                      |
| 失败处理 | 读写均 try/catch 静默降级             | 隐私模式、站点数据被禁用、配额耗尽时不阻塞列表查询                                                                           |

## 2. 实现逻辑设计

### 写入流程

```
getPipelineRunHistory()
  └─ saveFilterCache()
       ├─ app.user?.userId 未就绪 → 直接返回（不产生无归属缓存）
       ├─ 组装快照 { owner, searchDateValue, searchStatusValue, searchMergeIdValue,
       │            pageNum, pageSize, sortField, sortType }
       └─ sessionStorage.setItem(`pipeline_history_filter_cache_${pipelineId}`, JSON)
             └─ setItem 抛异常（隐私模式/配额耗尽）→ catch 忽略
```

### 恢复流程

```
watch(app.projectInfo, immediate, deep)
  ├─ projectId 存在
  │   ├─ route.query.status 存在（外链跳转）
  │   │     searchStatusValue = [status]；searchDateValue = [startDate, endDate]；
  │   │     pageNum = 1（不读缓存）
  │   └─ 否则 restoreFilterCache()
  │         ├─ userId 未就绪 → 放弃本次恢复且不打去重标记（等 userId watch 补做）
  │         ├─ restoredCacheKey === pipelineId → 返回（同实例重复触发去重）
  │         ├─ 读缓存：无缓存 → 保持默认值
  │         ├─ owner !== userId → removeItem 后放弃恢复
  │         └─ 逐字段校验通过后覆盖内存状态
  └─ 调用 getPipelineRunHistory()（按恢复后的条件与页码查询，不强制回第 1 页）
```

### 用户信息晚于项目就绪的补做

主应用自动登录未完成时，`app.projectInfo` 可能先于 `app.user.userId` 就绪。`restoreFilterCache()` 在 userId 缺失时直接返回且不写 `restoredCacheKey`，由 `watch(app.user?.userId)` 在 userId 到位且尚未恢复过时补做恢复并刷新列表。列表加载本身不依赖 user，自动登录失败时仍按默认条件正常展示（与改动前一致）。

### 页码越界修正

缓存页码可能因执行记录减少（早期历史被删除）而越界。首屏查询返回后按 `total` 与 `pageSize` 计算 `maxPage = max(ceil(total / pageSize), 1)`：

- `pageNum > maxPage` → 回落到 `maxPage` 并重新查询；越界响应不写入表格与 `total`，避免空白中间态
- 重新查询会经 `saveFilterCache()` 把修正后的页码写回缓存，不残留越界值

### 排序表头同步

排序状态由缓存恢复后，`el-table` 的表头排序指示需同步。组件挂载时 `default-sort` 只读取一次，因此用计算属性 `tableDefaultSort` 依据 `sortField` / `sortType` 映射为 `{ prop, order }` 绑定，避免额外调用 `sort()` 触发二次查询。

### 边界与异常处理

| 场景                                | 处理                                                            |
| ----------------------------------- | --------------------------------------------------------------- |
| 隐私模式 / 站点数据禁用             | `getItem` / `setItem` 均包在 try/catch 内，静默降级为不缓存     |
| 缓存 JSON 解析失败                  | 整体 catch 忽略，保持默认条件                                   |
| 日期区间为 `[null, null]` 等污染值  | 两个元素须均为非空且可被 dayjs 解析，否则整组放弃、保留默认区间 |
| 状态含非法枚举（如 `UNKNOWN`）      | 任一元素不在 `statusList` 白名单内则整组回落 `[]`               |
| `pageSize` 不在候选列表             | 忽略缓存值，保留默认 10                                         |
| `sortType` 非 `ASC` / `DESC` / `''` | 忽略缓存值，保留默认 `DESC`                                     |
| `projectInfo` 深度 watch 多次触发   | `restoredCacheKey` 去重，同一实例只恢复一次，不覆盖用户新改条件 |
| 用户手动查询                        | 走 `searchTable()`，显式回第 1 页（原有交互不变）               |

## 3. 类设计

改动集中在单文件 `src/views/pipeline/PipelineDetail/History.vue`，不新增组件、hook 或工具模块。

| 成员                      | 类型     | 职责                                                               |
| ------------------------- | -------- | ------------------------------------------------------------------ |
| `STORAGE_KEY_PREFIX`      | 常量     | 缓存 key 前缀 `pipeline_history_filter_cache`                      |
| `getStorageKey()`         | 函数     | 拼接 `pipelineId` 生成当前流水线的缓存 key                         |
| `saveFilterCache()`       | 函数     | 组装条件快照写入 sessionStorage，userId 未就绪时跳过，写入异常静默 |
| `restoreFilterCache()`    | 函数     | 归属 + 字段合法性校验后覆盖内存状态，同实例去重                    |
| `restoredCacheKey`        | 模块变量 | 记录已恢复的 pipelineId，防止重复恢复                              |
| `tableDefaultSort`        | 计算属性 | 把 sortField / sortType 映射为 `default-sort`，同步表头排序指示    |
| `getPipelineRunHistory()` | 函数     | 查询唯一入口，首行调用 `saveFilterCache()`；响应后做页码越界回落   |
| `watch(app.projectInfo)`  | 副作用   | 初始加载分支：URL 参数优先，否则恢复缓存；随后按当前页码查询       |
| `watch(app.user.userId)`  | 副作用   | userId 晚到时的补做恢复与刷新                                      |

组件关系：`History.vue` 由 `PipelineDetail` 以 `v-if` 渲染，通过 `useAppStore()` 读取 `app.user` / `app.projectInfo`，通过 `props.pipelineId` 与 `useRoute()` 获取上下文；缓存读写全部在组件内部完成，无对外副作用。

## 4. 数据模型设计

无后端数据模型变更。前端新增会话级缓存结构：

| 项       | 值                                            |
| -------- | --------------------------------------------- |
| 存储介质 | `sessionStorage`                              |
| Key      | `pipeline_history_filter_cache_${pipelineId}` |
| 序列化   | `JSON.stringify` / `JSON.parse`               |
| 生命周期 | 标签页会话，关闭即失效                        |

```json
{
  "owner": "user-id",
  "searchDateValue": ["2026-10-16", "2026-11-16"],
  "searchStatusValue": ["COMPLETED", "FAILED"],
  "searchMergeIdValue": "123",
  "pageNum": 2,
  "pageSize": 20,
  "sortField": "runTime",
  "sortType": "DESC"
}
```

| 字段                 | 类型       | 校验规则                                                      |
| -------------------- | ---------- | ------------------------------------------------------------- |
| `owner`              | `string`   | 必须与当前 `app.user.userId` 严格相等，否则清除缓存并放弃恢复 |
| `searchDateValue`    | `string[]` | 长度 2，两元素均为非空且 dayjs 可解析的日期字符串             |
| `searchStatusValue`  | `string[]` | 每个元素都在 `statusList` 枚举白名单内，否则整组回落 `[]`     |
| `searchMergeIdValue` | `string`   | 类型为 string                                                 |
| `pageNum`            | `number`   | 正整数；且首屏查询后不得大于 `maxPage`                        |
| `pageSize`           | `number`   | 必须属于 `pagination.pageSizes`（10/20/50/100）               |
| `sortField`          | `string`   | 类型为 string                                                 |
| `sortType`           | `string`   | 取值限于 `ASC` / `DESC` / `''`                                |

## 5. 性能设计

- 缓存对象为 8 个标量/小数组字段，单次 `JSON.stringify` 与 `setItem` 为 O(1) 开销，无网络请求。
- 写入挂在查询入口，每次查询只写一次，不新增额外请求。
- 恢复只在 `projectInfo` / `userId` 就绪时执行一次，`restoredCacheKey` 去重避免深度 watch 重复解析。
- 页码越界时额外产生一次查询，仅在越界场景发生，且可避免用户停留在空白页手动重试。
- 未引入定时器、轮询或内存缓存，无长期内存增长。

## 6. API 接口设计

不适用。本次复用既有接口 `getPipelineRunListAxios`，入参（`projectId`、`pipelineId`、`offset`、`limit`、`startTime`、`endTime`、`sortKey`、`sortDir`、`status`、`mergeId`）与出参均未变化，无新增/变更/废弃接口，故不产出 `api.md`。

## 7. 安全设计

- 输入校验：缓存内容被视为不可信输入，恢复时逐字段做类型、范围、枚举白名单校验，避免脏数据进入查询入参（尤其是状态枚举与日期区间）。
- 归属隔离：缓存写入 `owner` 并在恢复时比对当前 userId，登出/切换账号后清除不匹配缓存，防止跨账号恢复他人筛选条件。
- 敏感信息：缓存仅存筛选条件、页码与排序，不含 token、凭证或业务敏感数据。
- 降级安全：存储不可用时静默降级为不缓存，不影响鉴权链路与列表展示。
- 无新增外部依赖，无新增接口暴露面。

## 涉及文件

| 文件                                          | 操作 | 说明                                                               |
| --------------------------------------------- | ---- | ------------------------------------------------------------------ |
| src/views/pipeline/PipelineDetail/History.vue | 修改 | 新增缓存读写与校验逻辑、表头排序同步、初始化分支重写、页码越界回落 |

## 风险 & 缓解

| 风险                                | 缓解                                                             |
| ----------------------------------- | ---------------------------------------------------------------- |
| 缓存脏数据进入查询参数              | 逐字段类型/枚举/范围校验，不合格字段单独回落默认值或整组回退     |
| 用户信息晚于项目就绪导致无法恢复    | userId watch 补做恢复；缺失归属时不写缓存                        |
| 缓存页码越界导致空白页              | 按 total 计算最大页码并回落重查，修正值写回缓存                  |
| 深度 watch 多次触发覆盖用户新改条件 | `restoredCacheKey` 同实例去重                                    |
| 排序恢复后表头指示与实际排序不一致  | `default-sort` 绑定计算属性同步                                  |
| 条件改动但未触发查询，缓存保持旧值  | 预期行为：缓存语义是"上次实际生效的查询条件"，未生效条件无需保存 |

## 跨仓影响

无。改动仅涉及前端仓 `openlibing-cicd-web` 单文件，无接口契约、数据模型与部署配置变化，不涉及后端或其他仓。
