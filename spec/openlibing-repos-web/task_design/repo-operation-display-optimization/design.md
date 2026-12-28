# 代码仓运营指标与代码仓展示优化 — 设计文档

> FE 需求名称：代码仓运营指标与代码仓展示优化
>
> 关联 Issue：https://gitcode.com/openlibing/openlibing-repos-web/issues/14
>
> 版本：v1.0（2026-12-25，设计评审稿）
>
> 影响仓：openlibing-repos-web（前端）、openlibing-coderepo（后端）
>
> 本文档为 Phase 1 / Phase 2 设计产物，评审通过前不进入编码。

## 1. 方案设计

### 1.1 现状与问题

**前端（openlibing-repos-web）**

- 运营页 `src/views/repoOperation/index.vue` 提供仓库 / 分支 / Tag 三个页签。
- `BranchUsageTable.vue` 的 7 个指标列（`staticAlertCount`、`codeScale`、`avgFunctionLoc`、`avgCyclomaticComplexity`、`totalCodeDuplicationRate`、`totalFileDuplicationRate`、`utLineCoverage`）只渲染数值，未渲染每个指标各自的更新时间。
- `BranchUsageTable.vue` 直接渲染 `row.repoUrl` / `row.utLineCoverage` 等平铺字段；`row.repoUrl` 为带 host 的完整地址，快照负哨兵 `-1` 会原样展示为 `-1`。
- `RepoOperationCell.vue`（仓库视图）同样直接渲染完整 `repoUrl`。
- `TagUsageTable.vue` 的「代码仓」列使用 `repoName`（仓库别名），不是 `owner/repo` 路径。
- 分支视图已从后端拿到 `metricRecordIds` / `utRecordId` 用于下钻，但未消费 `metrics_snapshot_meta` 中的 `updateTime`。

**后端（openlibing-coderepo）**

- `RepoOperationServiceImpl#branchList` 查询 `RepoOperationBranchRowEntity`，通过 `copyBranchVO` 组装 `RepoOperationBranchVO`；`metrics_snapshot_meta` JSON 已在 Service 中解析用于 `metricRecordIds` / `utRecordId`，但没有下发每个指标的 `updateTime`。
- `RepoOperationBranchVO` 的度量字段为平铺字符串；`RepoOperationBranchRowEntity` 的 `codeScale` / `avgFunctionLoc` 等字段直取 `repo_branch` 快照列，负哨兵 `-1` 会原样返回。
- 管理页分支列表（`RepoServiceImpl#buildBranchMetricsVo` / `buildBranchUtCoverage`）已通过 `MetricItemVO.updateTime`、`staticAlertCountSyncedAt`、`utCoverage.syncedTime` 透出时间，并在 data 顶层返回 `serverTime`；前端 `Branches.vue` 已实现相对时间与 `not_applicable` 展示。
- Tag 查询 DTO 的排序白名单只有 `repoName` / `tagName` / `platformCreateTime`；`repoUrlLike` 筛选参数尚不存在。

**参考实现与语义来源**

- 指标时间原样透出 + `serverTime`：https://gitcode.com/openlibing/openlibing-coderepo/issues/330
- `not_applicable` 语义：https://gitcode.com/openlibing/openlibing-coderepo/issues/295
- 原代码仓运营模块：https://gitcode.com/openlibing/openlibing-coderepo/issues/332

### 1.2 目标

1. 分支视图 7 个指标列在值旁展示各自更新时间，展示口径与管理页分支列表一致。
2. 快照负哨兵 `-1` 在页面展示为「不适用」，与管理页一致。
3. 仓库 / 分支 / Tag 三个页签「代码仓」列统一展示 `owner/repo` 短路径，不带 host；链接仍指向原仓库地址。
4. 保持现有接口路径、权限、分页、下钻、列设置不变；Tag 代码仓列同步调整排序 / 筛选口径。

### 1.3 影响仓清单与结论

| 仓库                 | 结论           | 依据                                                                                                              |
| -------------------- | -------------- | ----------------------------------------------------------------------------------------------------------------- |
| openlibing-repos-web | 需代码改动     | 三个运营页签的展示、Tag 排序 / 筛选、工具函数与单测；见 §3.2                                                      |
| openlibing-coderepo  | 需代码改动     | branch-list 响应新增 `metricUpdateTimes` / `serverTime`；Tag 查询新增 `repoUrlLike` / `repoUrl` 排序；见 §3.1、§6 |
| openlibing-gateway   | 依赖但无需改动 | 本次不新增 / 修改接口路径，不涉及鉴权、CSRF、限流、路由；现有 `repo-operation/*` 接口路径不变                     |
| openlibing-framework | 依赖但无需改动 | 不新增菜单、权限锚点、公共方法、定时任务；现有 `repo_operation` 权限与菜单保持不变                                |
| openlibing-common    | 依赖但无需改动 | 不修改公共返回结构、加解密、日志注解；时间格式化复用 `BranchMetricsSnapshotMetaUtil`                              |
| openlibing-web       | 依赖但无需改动 | 宿主菜单 / wujie 路由已登记 `reposOperation` 三页签，本次不改路由与菜单                                           |
| openlibing-docs      | 仅设计文档     | 本文档及五件套；不涉及业务代码                                                                                    |

说明：本地工作区未 clone `openlibing-framework` / `openlibing-common`，本次不依赖其源码改动；上述结论以现有接口契约、现有权限锚点与本次不新增公共能力为前提，开发阶段若发现关联再补充设计。

### 1.4 关键决策

| 编号 | 决策                                                                                                                                                 | 理由                                                                                                      |
| ---- | ---------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| D1   | 后端在 `branch-list` 行上新增 `metricUpdateTimes`（7 个 key 的 Map），在 data 顶层新增 `serverTime`；不新增数据库字段                                | 直接复用已解析的 `metrics_snapshot_meta`；管理页已有 `serverTime` 先例；响应只增不改，旧前端可忽略        |
| D2   | `-1` 在**前端展示层**归一为「不适用」：扩展共享 `isNotApplicable` 识别数值 / 字符串 `-1` 与 `not_applicable` 标记；运营分支列表 API 继续返回快照原值 | 不改变运营分支 API 既有值语义，避免与 `MetricItemVO` 嵌套结构不一致；避免 -1 展示改造引入额外发布顺序约束 |
| D3   | 三个页签统一用 `formatRepoPath` 展示 `owner/repo` 短路径；链接仍使用 `repoUrl`；解析失败回退仓库别名或 `--`                                          | 对齐代码仓管理页（截图 3）；复用已有 `dealRepoUrl` 解析；不改变链接与筛选的完整 URL 语义                  |
| D4   | Tag 页签「代码仓」列从 `repoName` 改为 `repoUrl`，排序字段切换为 `repoUrl`；新增 `repoUrlLike` 文本筛选，原「代码仓别名」筛选保留                    | 展示、排序、筛选口径一致；与仓库 / 分支页签的「代码仓」筛选对齐                                           |
| D5   | 不新增接口、不新增权限 / 菜单 / 路由；不修改数据库、Nacos、MQ、Redis、OBS                                                                            | 本次是展示层与只读查询增量，复用现有能力                                                                  |

### 1.5 总体方案

```text
openlibing-repos-web                         openlibing-coderepo
┌──────────────────────────────┐             ┌──────────────────────────────────────────┐
│ BranchUsageTable             │  branch-list│ RepoOperationServiceImpl#branchList      │
│  - value + update time       │────────────>│  - 解析 metrics_snapshot_meta            │
│  - -1 -> 不适用              │<────────────│  - list[].metricUpdateTimes (7 keys)     │
│  - repoUrl -> owner/repo     │             │  - data.serverTime                       │
│ TagUsageTable                │  tag-list   │                                          │
│  - repoUrlLike / sort=repoUrl│────────────>│ RepoOperationTagQueryDTO / Mapper       │
└──────────────────────────────┘             └──────────────────────────────────────────┘
```

- 分支指标：后端从既有 `repo_branch.metrics_snapshot_meta` 取每个指标的 `updateTime`，前端用 `serverTime` 计算相对时间。
- 不适用：后端不改变值；前端共享 `isNotApplicable` 识别 `-1` 与 `not_applicable`。
- 代码仓列：前端 `formatRepoPath(repoUrl, repoName)` 输出 `owner/repo`；链接仍用 `repoUrl`。

### 1.6 发布顺序与兼容性

- **发布顺序**：先 `openlibing-coderepo`，后 `openlibing-repos-web`。
  - coderepo 新增字段 / 参数 / 排序白名单均为向后兼容的增量；旧前端忽略新字段。
  - 新前端读取 `metricUpdateTimes` / `serverTime` 时按可选字段处理；缺失时不展示时间，不阻断列表。
  - Tag 新前端会发送 `repoUrlLike` / `sortField=repoUrl`，因此 coderepo 必须先具备对应支持。
- **回滚顺序**：先回滚 `openlibing-repos-web`，再回滚 `openlibing-coderepo`。
  - 先回滚前端可避免旧后端收到 `sortField=repoUrl` 时触发既有排序白名单校验失败。
- **兼容性**：branch-list 只新增响应字段；tag-list 只新增可选请求参数与排序白名单值；不删除 / 不修改既有字段语义。

## 2. 实现逻辑设计

### 2.1 分支指标更新时间

**后端**

1. `branchList` 已对每行 `metrics_snapshot_meta` 解析为 `Map<String, MetricMeta>`（`BranchMetricsSnapshotMetaUtil.parse`），并传给 `copyBranchVO`。
2. 在 `copyBranchVO` 中按固定 key 集合构建 `metricUpdateTimes`：
   - 7 个 key：`staticAlertCount`、`codeScale`、`avgFunctionLoc`、`avgCyclomaticComplexity`、`totalCodeDuplicationRate`、`totalFileDuplicationRate`、`utLineCoverage`。
   - 仅当 `meta.updateTime` 非空时写入该 key；没有任何时间时返回 null（与 `metricRecordIds` 的空值约定一致）。
   - 复用 `resolveSnapshotMetaRawTime` 语义：`updateTime` 原样透出（`yyyy-MM-dd HH:mm:ss`，GMT+8）。
3. 在 `branchList` 的 data 中新增 `serverTime`：`BranchMetricsSnapshotMetaUtil.formatTime(new Date())`，与 `syncTime` 并列。
4. 不新增 SQL 查询、不修改 `repo_branch` 表；`metricRecordIds` / `utRecordId` 逻辑保持不变。

**前端**

1. `loadList` 读取 `data.serverTime` 存入 `metricServerTime`（缺省时用 `new Date()` 兜底）。
2. 新增纯函数（`views/repoOperation/utils.ts`）：
   - `parseMetricTime(time)`：兼容 `yyyy-MM-dd HH:mm:ss`、`yyyy/MM/dd HH:mm:ss`、秒 / 毫秒时间戳。
   - `formatMetricUpdateTime(time, serverTime)`：`<60s` → `1分钟内`；`<1h` → `N分钟前`；`<1d` → `N小时前`；`<30d` → `N天前`；否则 `yyyy-MM-dd HH:mm`。
   - `metricUpdateTimeClass(time, serverTime)`：`update-time-minute` / `update-time-hour` / `update-time-day` / `update-time-date` 四档。
   - 与 `Branches.vue` 现有规则一致；diff 小于 0 时按 0 处理。
3. 模板：7 个指标列统一用 `.metrics-cell` 包裹「值 / 不适用」与「时钟图标 + 相对时间」；时间文本仅在 `metricUpdateTimes[prop]` 存在且单元格有值时展示。
4. 样式镜像管理页 `Branches.vue`：`.metrics-cell` 横向 flex，`.metrics-update-time` 12px 浅灰，`.metrics-update-time-icon` 按新鲜度着色（分钟绿 / 小时蓝 / 天橙 / 日期灰）。
5. 指标列关闭整格 `show-overflow-tooltip`（管理页同款），时间文本 nowrap + ellipsis；列宽按需适度上调，不改变列顺序与列设置分组。

### 2.2 `-1` 展示为「不适用」

1. 扩展 `src/utils/metricsValue.ts` 的 `isNotApplicable(value)`：
   - 保留现有 `not_applicable` / `not applicable` / `not-applicable` 归一匹配；
   - 新增数值 `-1` 与字符串 `-1`（含 `-1.00`）识别；
   - 非字符串 / 非数值返回 false。
2. `BranchUsageTable.vue` 的指标单元格先判断 `isNotApplicable(row[prop])`：
   - true → 渲染 `<span class="metric-not-applicable">不适用</span>`，不渲染下钻链接；
   - false → 沿用现有 `formatMetricNum` / `formatPercentMetric` 与下钻逻辑。
3. 不修改 `repo_branch` 快照列、不修改 `MetricAbnormalEnum`、不修改运营分支 API 的值语义；`metricUpdateTimes` 仍按 §2.1 展示（不适用指标有来源时间时也展示）。
4. 兼容管理页：`isNotApplicable` 为共享函数，管理页已按 `not_applicable` 使用；新增 `-1` 识别不改变管理页既有展示。

### 2.3 代码仓列短路径

1. 新增 `formatRepoPath(repoUrl, repoName)`（`views/repoOperation/utils.ts`）：
   - 先调用既有 `dealRepoUrl(repoUrl)` 提取 `owner/repo`；
   - 解析失败时回退 `formatText(repoName)`，再失败返回 `--`；
   - **不**回退展示带 host 的完整地址。
2. 仓库视图：`RepoOperationCell.vue` 的 `repoUrl` 分支改为 `formatRepoPath(row.repoUrl, row.repoName)`；`href` 仍为 `row.repoUrl`，`target="_blank"`、`rel="noopener noreferrer"` 不变。
3. 分支视图：`BranchUsageTable.vue` 的 `repoUrl` 列同样改为短路径；`href` / 外链安全校验不变。
4. Tag 视图：`TagUsageTable.vue` 的代码仓列渲染短路径；列定义 `tagColumns.ts` 从 `repoName` 切换为 `repoUrl`，排序映射增加 `repoUrl`。
5. 筛选：仓库 / 分支视图既有 `repoUrlLike` 仍按完整 URL 模糊匹配（短路径是 URL 子串，可命中）；Tag 视图新增 `repoUrlLike` 文本筛选，标签为「代码仓」；原 `repoNameLike` 标签「代码仓别名」保留。
6. 排序：Tag `repoUrl` 排序由服务端执行，展示与排序字段一致；仓库 / 分支视图既有排序不变（分支代码仓列原本无排序）。

### 2.4 Tag 查询后端增量

1. `RepoOperationTagQueryDTO`：
   - 新增 `repoUrlLike`（`String`，`@Size(max = 255)`，与 `repoNameLike` / `tagNameLike` 同分组校验）；
   - `sortField` 的 `@Pattern` 白名单增加 `repoUrl`。
2. `RepoOperationMapper.xml`：
   - `tagFromWhereSql` 增加 `repoUrlLike` 条件：`ri.repo_url LIKE CONCAT('%', #{q.repoUrlLike}, '%') ESCAPE '\\'`（放在 `crossProjectScopeSql` 之后，权限范围不放松）；
   - `queryTagPage` 增加 `repoUrl` 排序分支：`ri.repo_url <asc/desc>, t.repo_id <asc/desc>, t.id <asc/desc>`，保证同 URL 多项目 / 多 Tag 时稳定分页。
3. `RepoOperationServiceImpl#normalizeTagQuery`：对 `repoUrlLike` 调用 `SqlLikeUtil.escape`，与 `repoNameLike` / `tagNameLike` 同口径。
4. 不新增 filter-meta 维度（文本筛选不产生候选计数）。

### 2.5 边界与异常

- `metrics_snapshot_meta` 为空 / 脏数据：沿用 `BranchMetricsSnapshotMetaUtil.parse` 容错返回空 Map；前端不展示时间。
- 指标值为 null：展示 `--`，不展示时间；不触发下钻。
- 指标值为 `-1` 或 `not_applicable`：展示「不适用」，不触发下钻；有来源时间则展示。
- `serverTime` 缺失（旧后端 / 异常）：前端回退本地当前时间，不报错。
- `repoUrl` 无法解析（非 http(s) / 非 git@ 形式）：展示仓库别名或 `--`；不展示完整 URL。
- `repoUrlLike` 为空串：不追加 SQL 条件；超长（>255）：既有校验返回参数错误。
- Tag `sortField` 非法 / 旧后端不支持 `repoUrl`：按既有参数校验错误处理；发布顺序保证先有后端支持。
- 外部链接安全：继续使用 `isSafeHttpLink` 校验 `repoUrl`，仅 http(s) 渲染为链接。
- 列设置：Tag 列 prop 从 `repoName` 切换为 `repoUrl` 后，既有 `readColumnSettings` 会过滤掉 localStorage 中不在当前列定义的旧键，并把新列按「新增列」并入默认勾选；无需迁移脚本。
- 权限：所有查询继续走 `resolveCrossProjectRepoScope` 与既有 `crossProjectScopeSql`；新增筛选不改变数据范围。

### 2.6 测试与验证设计

**后端单测**

- `RepoOperationServiceImplTest`：`branchList` 返回 `metricUpdateTimes`（7 个 key 的取值 / 缺失）、`serverTime` 格式、既有字段不回归。
- `RepoOperationQueryDTOValidationTest`：`repoUrlLike` 长度校验、`sortField=repoUrl` 通过、非法排序字段拒绝。
- `RepoOperationMapperXmlTest`：Tag 查询包含 `repo_url LIKE` 条件与 `repo_url` 排序分支；SQL 仍使用参数化占位符。
- 现有 `RepoOperationControllerTest` / `RepoOperationModelsTest` 全量回归。

**前端单测**

- `repoOperationUtils.test.ts`：`formatRepoPath`（http / https / git@ / .git / 非法 URL / 空值回退）、`formatMetricUpdateTime` 分档、`metricUpdateTimeClass`、Tag 列 prop / 排序映射。
- `metricsValue`（或并入工具单测）：`isNotApplicable('-1')`、`isNotApplicable('-1.00')`、`isNotApplicable(-1)`、`isNotApplicable('not_applicable')`、正常值 / 空值 false。
- 列集快照断言更新：Tag「代码仓」列 prop 为 `repoUrl`，排序白名单包含 `repoUrl`。

**构建 / 质量门禁（开发阶段执行）**

- 后端：`mvn -DskipTests compile` / 相关单测 / 项目既有 checkstyle / spotless。
- 前端：`pnpm type-check`、`pnpm test`、`pnpm lint`（或仓库既有脚本）。
- 增量行覆盖率 ≥ 80%（有行为变化）；pre-commit 全部 Passed；本地预检视收敛。
- 本地联调（BETA / local-env）验证：含 `-1` 的分支、7 个指标时间、三个页签短路径、Tag 排序 / 筛选、既有下钻。

## 3. 类设计

### 3.1 后端（openlibing-coderepo）

| 文件 / 类                                              | 变更                                                                                                                                                                |
| ------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `business/vo/operation/RepoOperationBranchVO.java`     | 新增 `private Map<String, String> metricUpdateTimes;`（key = 指标字段名，value = `yyyy-MM-dd HH:mm:ss`）                                                            |
| `business/service/impl/RepoOperationServiceImpl.java`  | 新增 7 个更新时间 key 常量 / 解析方法；`copyBranchVO` 填充 `metricUpdateTimes`；`branchList` 的 data 增加 `serverTime`；`normalizeTagQuery` 增加 `repoUrlLike` 转义 |
| `business/dto/operation/RepoOperationTagQueryDTO.java` | 新增 `repoUrlLike`（`@Size(max = 255)`）；`sortField` 白名单增加 `repoUrl`                                                                                          |
| `resources/mapper/RepoOperationMapper.xml`             | `tagFromWhereSql` 增加 `repoUrlLike` 条件；`queryTagPage` 增加 `repoUrl` 排序分支                                                                                   |
| 测试                                                   | 见 §2.6                                                                                                                                                             |

后端方法约定：

- `resolveMetricUpdateTimes(Map<String, MetricMeta> snapshotMeta)`：遍历 7 个固定 key，返回有序 `LinkedHashMap`；值为 `meta.getUpdateTime()`；无时间不放入；无任何时间时返回 null。
- `resolveSnapshotUpdateTime(MetricMeta meta)`：`meta == null ? null : meta.getUpdateTime()`。
- `normalizeTagQuery`：`query.setRepoUrlLike(SqlLikeUtil.escape(query.getRepoUrlLike()))`。
- 现有 `resolveMetricRecordIds` / `resolveSnapshotRecordId` 保持不动。

### 3.2 前端（openlibing-repos-web）

| 文件                                                       | 变更                                                                                                                          |
| ---------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| `src/utils/metricsValue.ts`                                | `isNotApplicable` 增加数值 / 字符串 `-1` 识别                                                                                 |
| `src/views/repoOperation/utils.ts`                         | 新增 `formatRepoPath`、`parseMetricTime`、`formatMetricUpdateTime`、`metricUpdateTimeClass`                                   |
| `src/views/repoOperation/components/BranchUsageTable.vue`  | 7 个指标单元格展示更新时间 / 不适用；repoUrl 列展示短路径；`metricServerTime` 读取 `data.serverTime`；引入 `Clock` 图标与样式 |
| `src/views/repoOperation/components/RepoOperationCell.vue` | repoUrl 列展示 `formatRepoPath`，链接不变                                                                                     |
| `src/views/repoOperation/components/TagUsageTable.vue`     | 代码仓列展示 `formatRepoPath`；`repoUrlLike` 筛选模型 / 查询入参 / 搜索分类                                                   |
| `src/views/repoOperation/columns/tagColumns.ts`            | 「代码仓」列 prop 从 `repoName` 改为 `repoUrl`；`TAG_SORT_FIELD_BY_PROP` 增加 `repoUrl`                                       |
| `src/api/repo/operation.ts`                                | `RepoOperationBranchRow.metricUpdateTimes`；`RepoOperationListResult.serverTime`；`RepoOperationTagQueryParams.repoUrlLike`   |
| 测试                                                       | `tests/unit/repoOperationUtils.test.ts` 等更新                                                                                |

前端函数约定：

- `formatRepoPath(repoUrl: string | null | undefined, repoName: string | null | undefined): string`
- `parseMetricTime(time: string | number | null | undefined): Date | null`
- `formatMetricUpdateTime(time: string | null | undefined, serverTime?: string | null): string`
- `metricUpdateTimeClass(time: string | null | undefined, serverTime?: string | null): string`
- `isNotApplicable(value: unknown): boolean`

## 4. 数据模型设计

### 4.1 数据库

不涉及。无新增 / 修改表、字段、索引，无 Liquibase 变更。`repo_branch.metrics_snapshot_meta` 为既有 JSON 列，本次只读。

### 4.2 既有快照元数据

```json
{
  "staticAlertCount": { "updateTime": "2026-12-25 16:50:00" },
  "codeScale": {
    "updateTime": "2026-12-25 16:45:00",
    "recordId": "1937265012345678901"
  },
  "avgFunctionLoc": {
    "updateTime": "2026-12-25 16:45:00",
    "recordId": "1937265012345678901"
  },
  "avgCyclomaticComplexity": {
    "updateTime": "2026-12-25 16:45:00",
    "recordId": "1937265012345678901"
  },
  "totalCodeDuplicationRate": {
    "updateTime": "2026-12-25 16:45:00",
    "recordId": "1937265012345678901"
  },
  "totalFileDuplicationRate": {
    "updateTime": "2026-12-25 16:45:00",
    "recordId": "1937265012345678901"
  },
  "utLineCoverage": {
    "updateTime": "2026-12-25 16:45:00",
    "recordId": "1937265012345678902"
  }
}
```

### 4.3 字段映射

| 页面列          | 列 prop                    | 更新时间 map key           | 快照值字段                                |
| --------------- | -------------------------- | -------------------------- | ----------------------------------------- |
| 代码检查告警数  | `staticAlertCount`         | `staticAlertCount`         | `repo_branch.static_alert_count`          |
| 代码规模（行）  | `codeScale`                | `codeScale`                | `repo_branch.code_scale`                  |
| 平均函数行数    | `avgFunctionLoc`           | `avgFunctionLoc`           | `repo_branch.avg_function_loc`            |
| 平均圈复杂度    | `avgCyclomaticComplexity`  | `avgCyclomaticComplexity`  | `repo_branch.avg_cyclomatic_complexity`   |
| 代码重复率      | `totalCodeDuplicationRate` | `totalCodeDuplicationRate` | `repo_branch.total_code_duplication_rate` |
| 文件重复率      | `totalFileDuplicationRate` | `totalFileDuplicationRate` | `repo_branch.total_file_duplication_rate` |
| UT 代码行覆盖率 | `utLineCoverage`           | `utLineCoverage`           | `repo_branch.ut_line_coverage`            |

- 值仍为运营分支 VO 的平铺字段，不改为嵌套 `metrics` 结构。
- `-1` 快照哨兵语义沿用 `MetricAbnormalEnum`：存储 / API 原值不变，前端展示层归一为「不适用」。
- `metricUpdateTimes` 只承载时间，不重复承载 `recordId`；`metricRecordIds` / `utRecordId` 保持既有用途。

### 4.4 Tag 查询模型

- `RepoOperationTagQueryDTO` 新增 `repoUrlLike` 字符串；`sortField` 可选值增加 `repoUrl`。
- 不新增响应字段；`RepoOperationTagVO.repoUrl` 既有字段继续供前端解析短路径。

## 5. 性能设计

- **无新增数据库查询**：分支指标时间来自 `branchList` 已查询并已解析的 `metrics_snapshot_meta`；每个指标多取一个字符串，单页最多 100 行 × 7 个时间，响应体积增量可忽略。
- **无新增索引 / 表**：本次不修改 DB；`serverTime` 为单个字符串。
- **Tag 筛选 / 排序**：新增 `repoUrlLike`（`ri.repo_url LIKE`）与 `repo_url` 排序，复用既有 `repo_tag` / `repo_info` 查询与分页；与仓库 / 分支页签现有 `repoUrlLike` 查询同模式。`pageSize` 仍受既有上限（100）约束；不新增内存分页 / 全量查询。
- **慢查询评估**：生产 RDS 2026-11-02 基线 CPU 26%、内存 74%、磁盘 72%，较紧；开发阶段在 BETA 对 Tag 查询做 `EXPLAIN` 核对扫描行数与索引命中，若出现异常再单独评估索引，不在本次直接新增索引。
- **并发 / 缓存**：无新增缓存、MQ、定时任务；不改变现有查询并发模型。
- **前端**：相对时间计算为每行 O(7) 纯函数；列表每页最多 100 行，渲染开销可忽略。

## 6. API接口设计

### 6.1 分支列表 `POST /repo-operation/branch-list`

请求体不变（`RepoOperationBranchQueryDTO`）。响应 `data` 新增字段：

| 字段                       | 类型                     | 说明                                                              | 兼容性                   |
| -------------------------- | ------------------------ | ----------------------------------------------------------------- | ------------------------ |
| `serverTime`               | `string`                 | 服务端当前时间，`yyyy-MM-dd HH:mm:ss`（GMT+8）                    | 新增可选字段；旧前端忽略 |
| `list[].metricUpdateTimes` | `Record<string, string>` | 指标字段名 → `updateTime` 原值；最多 7 个 key；无时间的指标不出现 | 新增可选字段；旧前端忽略 |

响应示例（节选）：

```json
{
  "code": 200,
  "msg": "success",
  "data": {
    "requestId": 1735123456789,
    "syncTime": "2026-12-25 10:00:00",
    "serverTime": "2026-12-25 17:00:00",
    "total": 1,
    "list": [
      {
        "branchId": 1001,
        "projectId": 3,
        "projectName": "MindSpeed",
        "repoId": 100037,
        "repoName": "MindSpeed",
        "repoUrl": "https://gitcode.com/Ascend/MindSpeed.git",
        "platform": "gitcode",
        "branchName": "master",
        "isDefault": "1",
        "staticAlertCount": 0,
        "codeScale": "970",
        "avgFunctionLoc": "-1",
        "avgCyclomaticComplexity": "-1",
        "totalCodeDuplicationRate": "0.00",
        "totalFileDuplicationRate": "0.00",
        "utLineCoverage": "0.00",
        "metricUpdateTimes": {
          "staticAlertCount": "2026-12-25 16:50:00",
          "codeScale": "2026-12-25 16:45:00",
          "avgFunctionLoc": "2026-12-25 16:45:00",
          "avgCyclomaticComplexity": "2026-12-25 16:45:00",
          "totalCodeDuplicationRate": "2026-12-25 16:45:00",
          "totalFileDuplicationRate": "2026-12-25 16:45:00",
          "utLineCoverage": "2026-12-25 16:45:00"
        },
        "updateBy": "zhangsan",
        "updateAt": "2026-12-25 10:00:00"
      }
    ]
  }
}
```

> 注：`-1` 仍为快照原值；前端按 §2.2 展示为「不适用」。`metricRecordIds` / `utRecordId` / `utPipelineRunId` 既有字段不变。

### 6.2 Tag 列表 `POST /repo-operation/tag-list`

请求体新增 / 扩展：

| 字段          | 类型     | 必填 | 说明                                                                             |
| ------------- | -------- | ---- | -------------------------------------------------------------------------------- |
| `repoUrlLike` | `string` | 否   | 代码仓 URL 模糊关键字，最长 255；`ri.repo_url LIKE '%关键字%'`，转义后参数化查询 |
| `sortField`   | `string` | 否   | 新增可选值 `repoUrl`；仍支持 `repoName` / `tagName` / `platformCreateTime`       |

响应体不变。

### 6.3 其他接口

- `repo-list`、`repo-filter-meta`、`branch-filter-meta`、`tag-filter-meta`：无变更。
- 错误语义：沿用现有参数校验错误（`repoUrlLike` 超长、`sortField` 非法）；不新增错误码。
- 网关 / 权限：沿用现有 `repo-operation/*` 路由与 `repo_operation` 权限锚点；不新增 URL、不调整菜单。

## 7. 安全设计

- **鉴权**：不新增接口、不调整权限锚点 / 菜单 / 网关；继续复用 `CommonService#resolveCrossProjectRepoScope` 与 `crossProjectScopeSql`。新增 `repoUrlLike` 仍限定在已解析的数据范围内。
- **敏感信息**：不新增敏感字段；`repoUrl` 已为既有响应字段；不返回 token / 凭证。
- **硬编码**：不新增密钥、令牌或环境地址；时间格式常量与展示文案在前端 / 既有工具类中维护。
- **审计日志**：本次全部为只读查询接口（branch-list / tag-list），不涉及写操作，无需接入操作日志。
- **输入校验**：`repoUrlLike` 受 `@Size(max = 255)` 约束，服务层使用 `SqlLikeUtil.escape`，Mapper 使用 `#{}` 参数化；`sortField` 使用白名单正则，禁止任意排序字段。
- **XSS / 外链**：代码仓路径以 Vue 文本插值渲染（自动转义）；链接仍使用 `isSafeHttpLink(row.repoUrl)` 仅放行 http(s)，保留 `rel="noopener noreferrer"`。
- **越权**：不新增资源 ID 入参；Tag 查询新增条件不绕过既有跨项目范围过滤；不改变 `userId` 网关注入方式。
- **数据一致性**：时间与值均来自同一 `metrics_snapshot_meta` 来源；`metricUpdateTimes` 不写库、不引入缓存。

## 8. 发布设计

本次涉及：

- **openlibing-coderepo 服务发布**：branch-list 新增 `metricUpdateTimes` / `serverTime`；Tag 查询新增 `repoUrlLike` / `repoUrl` 排序。
  - 变更原因：补齐指标更新时间、统一代码仓列排序 / 筛选口径。
  - 发布顺序：先发布 coderepo。
- **openlibing-repos-web 前端发布**：三个页签展示短路径、分支指标时间 / 不适用、Tag 排序 / 筛选适配。
  - 变更原因：实现运营页展示优化。
  - 发布顺序：后发布 repos-web。
- **回滚**：先回滚 repos-web，再回滚 coderepo；回滚后旧前端忽略新字段，不影响既有查询。
- **不涉及**：SQL / Liquibase / MongoDB / Nacos / XXL-JOB / 新服务 / CCE / 告警日志 / MQ / Redis / 插件 tag / docs 业务文档 / APIG / gateway 路由 / Nginx / OBS。
- **数据库迁移变更耗时评估**：不适用（无数据库变更）。
- **运行期数据库语句**：不新增 / 修改 DDL / DML；仅只读查询新增可选 WHERE / ORDER BY 条件，不涉及写锁 / 大事务。

## 附录 A：设计自检核对表

| 检查项                     | 结论   | 依据 / 原因                                                                                                                                                                                 |
| -------------------------- | ------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 0.x 架构与跨仓影响面       | 符合   | 已列影响仓清单：repos-web / coderepo 需改动；gateway / framework / common / openlibing-web 不改（未新增接口路径 / 权限 / 公共能力；framework、common 本地未 clone，按现有契约不依赖其改动） |
| 团队维护边界               | 符合   | 用户明确指定 openlibing-repos-web（Issue 与前端）与 openlibing-coderepo（后端配合）为本次范围                                                                                               |
| 筛选 + 排序能力分级        | 符合   | Tag 新增 `repoUrlLike` 文本模糊筛选；`repoUrl` 排序进白名单；未新增枚举筛选                                                                                                                 |
| 服务端分页 + pageSize 上限 | 符合   | 沿用既有服务端分页与 pageSize ≤ 100；无内存分页                                                                                                                                             |
| 二级页面 URL 直达          | 不适用 | 本次不新增详情页 / 分享链接                                                                                                                                                                 |
| 接口精简与复用             | 符合   | 复用 branch-list / tag-list，不新增接口；无新下游                                                                                                                                           |
| 批量操作                   | 不适用 | 纯查询，无批量写                                                                                                                                                                            |
| 网关注入身份参数           | 不适用 | 不新增用户身份参数；既有 userId 网关注入不变                                                                                                                                                |
| 长整型 ID                  | 不适用 | 不新增 ID；既有 recordId 仍为字符串                                                                                                                                                         |
| 表结构与索引               | 不适用 | 无数据库变更                                                                                                                                                                                |
| 新字段存量取值             | 不适用 | 无新增持久化字段；仅读取既有 `metrics_snapshot_meta`                                                                                                                                        |
| 扩展性 / 老数据回退        | 符合   | `metricUpdateTimes` 缺失不展示时间；`serverTime` 缺失回退本地时间；`repoUrl` 解析失败回退别名 / `--`                                                                                        |
| 展示与筛选口径一致         | 符合   | 三个页签短路径展示；Tag 增加路径筛选与 `repoUrl` 排序；原别名筛选保留                                                                                                                       |
| 跨入口一致性               | 符合   | 三个页签共用 `formatRepoPath`；7 个指标共用同一时间格式函数                                                                                                                                 |
| 枚举发布顺序               | 不适用 | 不新增枚举值；`-1` 为既有快照哨兵                                                                                                                                                           |
| 面向用户文档版本           | 符合   | 本次无插件 / 对外文档版本变更；设计评审稿未宣称已发布                                                                                                                                       |
| 资源归属 / 授权校验        | 符合   | 沿用既有权限锚点与跨项目 scope；不新增资源标识入参                                                                                                                                          |
| 敏感数据全链路             | 不适用 | 无新增敏感数据；repoUrl 为既有字段                                                                                                                                                          |
| 外部回调 / 幂等            | 不适用 | 纯查询，无回调 / 写操作                                                                                                                                                                     |
| 资源上限                   | 符合   | `repoUrlLike` ≤ 255；pageSize 沿用 ≤ 100；更新时间 Map 固定 7 个 key                                                                                                                        |
| 内部 / 机机接口鉴权        | 不适用 | 无新增内部 / 机机接口                                                                                                                                                                       |
| 状态字段自愈               | 不适用 | 无状态字段变更                                                                                                                                                                              |
| 对外契约兼容               | 符合   | 仅新增可选响应字段 / 可选请求参数 / 排序白名单值；不删除、不改类型、不收紧既有必填                                                                                                          |
| 写操作操作日志             | 不适用 | 全部为只读查询接口                                                                                                                                                                          |
| 发布设计                   | 符合   | §8 已列发布项、发布顺序、回滚顺序；无 DB / Nacos 等变更                                                                                                                                     |
| 数据库迁移变更耗时评估     | 不适用 | 无数据库变更                                                                                                                                                                                |
| 运行期数据库语句           | 不适用 | 无运行期 DDL / DML；仅查询 SQL 增量                                                                                                                                                         |
| 性能基线                   | 符合   | 不新增查询；单页 ≤100 行；Tag 新条件与既有 repoUrlLike 同模式；BETA EXPLAIN 列入开发验证                                                                                                    |

## 附录 B：待评审确认项

| 编号 | 事项                                                | 当前设计                                                                                           |
| ---- | --------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| R1   | `-1` 是否需要在 API 层也归一为 `not_applicable`     | 本次建议前端展示层归一，保持运营 API 原值；如要求 API 语义对齐管理页，再调整设计并重新评估发布顺序 |
| R2   | Tag 页签「代码仓」列是否新增 `repoUrlLike` 文本筛选 | 当前设计新增，标签「代码仓」；原「代码仓别名」筛选保留                                             |
| R3   | 已有 Issue #13 的期望口径                           | 本需求统一为 `owner/repo` 短路径，覆盖 #13 原「对齐完整 URL」期望                                  |
| R4   | 发布 / 回滚顺序                                     | 先 coderepo 后 repos-web；回滚先 repos-web 后 coderepo                                             |
