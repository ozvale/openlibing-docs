# 仓库级指标屏蔽（metric-skip）— 展示与计分口径设计

| 项         | 内容                                                                                |
| ---------- | ----------------------------------------------------------------------------------- |
| 日期       | 2026-12-12                                                                          |
| 状态       | 已实现（表已创建，DS 任务已执行成功；页面 E2E 待验证）                              |
| 影响仓     | `openlibing-ops`、`openlibing-ops-web`、`DolphinScheduler`、Doris（新增 3 张表）    |
| 结果表字段 | 5 个：`repo_url`、`metric_code`、`source_url`、`reason`、`etl_time`                 |
| 不涉及     | dwi/dm 分数计算、扫描任务、`dm_rd_efc_security_metric_conf` 现有链路                |
| 配置示例   | `https://gitcode.com/caoxiaolin/License/blob/test/secscore-metric-skip-config.yaml` |

## 0. 结论

业务在 GitCode 维护 YAML；**DolphinScheduler 直接运行一个 Python 任务**，在一个进程内完成：

1. 用 `pymysql` 查 `dim_rd_efc_security_metric_skip_conf(status=1)`；
2. 逐个 URL 归一化 GitCode blob/raw 链接并 HTTP 拉取 YAML；
3. 拉取成功写 `raw_security_metric_skip_file`；
4. `yaml.safe_load` + 校验 + 配置仓库解析为 `sdi_repo_info.repo_url`（白名单由看板读路径过滤）；
5. 解析成功按 `source_url` 替换 `dim_rd_efc_security_metric_skip` 当前条目；
6. 清理停用来源的结果行。

不再拆「SQL 任务 → ST 采集 → Python 启动器 → Python 解析」多个节点，减少任务交互。Python 脚本参考 `安全许可证扫描.py` 的 DS 占位符、`pymysql`、`argparse`、`decrypt-tool.jar`、重试、日志写法。

看板（ops）只读结果表，在读路径统一生效：

- 命中指标：状态 `已屏蔽`，得分 `NA`，展示屏蔽原因；
- 计分：从仓库、项目、社区的有效分与亮灯中剔除；
- 扫描照跑、dwi/dm 分数不改、不写 `dm_rd_efc_security_metric_conf`；
- 多配置文件：conf 表多行，raw 表留原始 YAML，result 表按来源保留有效条目。

### 决策摘要

| #   | 决策点   | 结论                                                                                           | 理由                                          |
| --- | -------- | ---------------------------------------------------------------------------------------------- | --------------------------------------------- |
| D1  | 生效层   | **展示层**：ops 读路径重算；扫描与 dm 分数不变                                                 | 需求明确「只在页面展示时」；回滚成本最低      |
| D2  | 表设计   | 3 张表：`dim_..._skip_conf`（配置源）、`raw_..._file`（原始 YAML）、`dim_..._skip`（解析结果） | raw 留档/可重放；result 只保留有效条目        |
| D3  | 采集     | **单个 DS Python 任务**：pymysql 查 conf → urllib 拉 YAML → 写 raw                             | 减少任务交互；与现有 `安全许可证扫描.py` 同构 |
| D4  | 解析     | **同一个 Python 任务**：`yaml.safe_load` + 校验 → 写 result                                    | 无需 raw→ST→Python 多跳                       |
| D5  | 配置变更 | **仅 SQL**：对 `dim_..._skip_conf` 增删改，不提供接口/页面                                     | 配置变更低频，SQL 即审批与审计载体            |
| D6  | 多来源   | result 按 `source_url` 保留；看板按 `etl_time`（入库时间）最新取一条                           | 无 priority；后入库来源优先，停用来源自动回退 |
| D7  | 单源失败 | 拉取失败不覆盖 raw；解析失败不覆盖 result；失败看 Python 日志                                  | 一个链接挂了不影响其他来源                    |
| D8  | 状态模型 | 新增 `skipped`；优先级 `skipped > deferred > na > scored`                                      | 与「不适用」「暂缓」区分                      |
| D9  | 分数表现 | `score=null`，页面 `NA`；不计入 rule / all 两套分                                              | 满足「不参与分数计算」                        |
| D10 | 聚合口径 | 仓库分、项目分、社区分、节点逐指标均值全部剔除                                                 | 只改仓库层会出现「分项之和 ≠ 总分」           |
| D11 | 历史快照 | 当前配置对**所有快照日**生效                                                                   | 屏蔽是「指标对该仓无意义」，与日期无关        |
| D12 | 看板缓存 | ops 快照缓存 60s；调度由 DS 平台决定，不在本文约束                                             | 减少重复查询                                  |
| D13 | 治理     | `reason` 必填、不支持 `"*"`、无管理后台                                                        | 配置文件 + Git 评审 + SQL 变更记录            |

## 1. 需求语义

### 1.1 边界

| 原文                                 | 落点                                                                    |
| ------------------------------------ | ----------------------------------------------------------------------- |
| 支持仓库部分指标不扫描能力           | 看板把「仓库 × 指标」视为不采集：不参与计分，明细页仍可查看原始检查数据 |
| 业务提供配置文件链接                 | `dim_..._skip_conf.fileurl`，可配多行                                   |
| 解析哪些仓库哪个指标不需要扫描、理由 | Python 任务解析为 `repo_url × metric_code × reason`                     |
| 只在页面展示时进行展示               | 解析结果只作为配置数据落 dim 表；扫描与 dm 分数不变                     |
| 屏蔽指标分数展示 NA                  | `score=null`，页面 `NA`                                                 |
| 不参与分数计算                       | 从仓库/项目/社区加权分与亮灯的分母中剔除                                |
| 指标状态展示已屏蔽，并展示原因       | `status=skipped` + `skipReason`                                         |

### 1.2 与 NA、暂缓、0 分的区别

| 状态                 | 由谁决定                      | 得分              | 明细页                      | 计分分母 | 页面文案 |
| -------------------- | ----------------------------- | ----------------- | --------------------------- | -------- | -------- |
| **已屏蔽 `skipped`** | 本配置（人工）                | `null`（显示 NA） | 展示原始检查数据 + 屏蔽原因 | **剔除** | 已屏蔽   |
| **不适用 `na`**      | 上游扫描 / 数据判定           | `null`            | 展示 NA 说明                | 剔除     | 不适用   |
| **暂缓 `deferred`**  | `metric_conf.status` 全局配置 | `null`            | 不展示                      | 剔除     | 暂缓     |
| **0 分 `scored`**    | 扫描判定不满足                | `0`               | 正常展示                    | 保留     | 不满足   |

> 本设计取代此前「只隐藏明细、分数不变」的 display-only 语义：命中指标要显示 NA 并从展示分中剔除。

## 2. 现状与约束

### 2.1 分数在 dm 预计算

`DolphinScheduler/.../[dm]dm_rd_efc_security_scan_score.sql`：

- 每仓最新批次落 `dm_rd_efc_security_scan_score`，含 18 个 `score_*` 原始分；
- `score_rule_weighted` = 规则项 `Σ(score×weight)/Σweight`（NA 的分子分母同剔）；
- `score_all_weighted` = 全部指标同口径；
- `rule_weight_sum` / `all_weight_sum` 是本批次实际分母快照；
- `rule_light` 按规则项得分率 8/5 阈值取 1/2/3。

### 2.2 看板读路径

| 关注点           | 入口                                                        |
| ---------------- | ----------------------------------------------------------- |
| 社区汇总         | `selectCommunitySummary` + `whitelistProjectAggJoin`        |
| 项目清单         | `selectProjectList` + `whitelistProjectAggJoin`             |
| 仓库清单         | `selectRepoList` / `countRepoList` + `repoListFrom`         |
| 仓库汇总         | `selectRepoScore`                                           |
| 仓库 × 指标矩阵  | `selectRepoMatrixRows` / `countRepoMatrix` + `repoListFrom` |
| 仓库 18 指标行   | `selectRepoMetricList`                                      |
| 单指标明细       | `selectRepoMetricOne` + `MetricDetailConfigEngine`          |
| 节点逐指标单元格 | `selectNodeMetricRows` + `SecurityMetricCellService`        |
| 雷达             | `SecurityCompareRadarService` 复用上表                      |

结论：分数来自后端聚合，必须在 ops 读路径重算，且覆盖上表全部入口；漏一处会出现「仓库页已剔除、项目页仍计入」。

### 2.3 前端三态

`openlibing-ops-web/src/types/engineering-security.ts`：

- `SecurityMetricStatus = 'scored' | 'na' | 'deferred'`；
- 矩阵 `getSecurityMatrixCellMeta` 把 `na` 显示为 `NA`、`deferred` 显示为「暂缓」；
- 仓库详情指标表 `indicator-table.vue` 展示指标名/权重/得分，无状态列；
- 明细抽屉 `metric-detail-drawer.vue` 按 `scoreStatus` 渲染 PASS/FAIL/NA/DEFERRED。

新增 `skipped` 需同步改类型、单元格映射、指标表、明细抽屉。

### 2.4 最新 main 复核（2026-12-12）

| 仓库                 | main 基线  | 新增内容                                                                                                     | 对本设计影响                                          |
| -------------------- | ---------- | ------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------- |
| `openlibing-ops`     | `86bd9e54` | 74 个文件，集中在 pipeline / resource-operation / productquality；安全模块文件无改动；`DateUtil` 增加 4 行   | 无契约变化；已 rebase，安全模块 78 个单测通过         |
| `openlibing-ops-web` | `438c1e98` | 29 个文件，集中在 open-source-project / npu-resource / quality-assessment；`engineering-security` 文件无改动 | 无契约变化；已 rebase，ESLint + 17 个相关 Vitest 通过 |

结论：新 main 未改动安全看板后端/前端的本次接入点，现有设计假设仍成立；仅需更新代码基线。

## 3. 字段设计与分析

### 3.1 配置源表 4 个字段

`dim_rd_efc_security_metric_skip_conf`：`fileurl`、`project_name`、`status`、`create_time`。

- `fileurl` 唯一标识一份配置；
- `project_name` 存**社区名称**，标记 URL 来源；
- 无 `priority`：多来源冲突改为「结果表 `etl_time`（入库时间）最新优先」；
- 无 `conf_name`/`description`：说明写在 Git 仓/文件注释里；
- SQL 维护，无接口。

### 3.2 结果表 5 个字段

`dim_rd_efc_security_metric_skip`：`repo_url`、`metric_code`、`source_url`、`reason`、`etl_time`。

- `repo_url` 使用 `sdi_repo_info.repo_url` 原值，直接等值关联，避免 owner/repo 拆分和大小写差异；
- 只保留**有效条目**；未知仓库/未知指标/缺原因不写；
- 无 `batch_id`/`valid`/`error_code`/`priority`；
- `source_url` 保留来源，支持多文件、停用回退；
- `etl_time` 为数据**入库时间**，多来源冲突取最新。

### 3.3 raw 表 3 个字段

`raw_security_metric_skip_file`：`source_url`、`raw_content`、`etl_time`。

- 每个 URL 一行，只保留最近一次成功拉取的原文；
- 采集失败不覆盖，保留上一成功原文；
- raw 用于审计/重放：解析规则升级后可直接用 raw 重跑，无需重新访问 GitCode；
- 不保留批次/状态；失败看 Python 日志。

### 3.4 取舍

| 取舍                    | 影响                                | 缓解                                      |
| ----------------------- | ----------------------------------- | ----------------------------------------- |
| 无 `priority`           | 多来源重复配置按 `etl_time` 最新    | 业务避免重复；`source_url` 可追溯         |
| raw/result 只留最新一份 | 无历史批次                          | 配置原文在 Git 可追溯；失败保留上一次成功 |
| 无 `valid`/错误码       | result 只有有效条目；失败诊断看日志 | Python 日志 + DS 告警                     |
| `source_url` 较长       | result 唯一键较大                   | 限制 URL ≤512；超长调整键/短链            |
| 写新行+删旧行非事务     | 写入中途失败可能缺行                | 先写新行再删旧行；单条 SQL/重试           |

## 4. 数据模型（3 张表）

> 三张表都只保留**最新当前状态**：conf 是当前配置行；raw 每个 URL 一行；result 每个来源的当前条目。不保留历史批次。

### 4.1 配置源表

```sql
CREATE TABLE IF NOT EXISTS dim_rd_efc_security_metric_skip_conf (
    `fileurl`     VARCHAR(512) NOT NULL COMMENT "配置文件链接，GitCode blob/raw 均可",
    `project_name` VARCHAR(128) NOT NULL COMMENT "社区名称，标记配置 URL 来源",
    `status`      TINYINT      NOT NULL DEFAULT "1" COMMENT "1=启用 0=停用",
    `create_time` DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT "创建时间"
)
UNIQUE KEY(`fileurl`)
COMMENT "安全看板-仓库指标屏蔽配置源（可配置多个文件链接，SQL 维护）"
DISTRIBUTED BY HASH(`fileurl`) BUCKETS 1
PROPERTIES ("replication_num" = "3");
```

### 4.2 原始文件表

```sql
CREATE TABLE IF NOT EXISTS raw_security_metric_skip_file (
    `source_url`  VARCHAR(512) NOT NULL COMMENT "配置链接（与 conf.fileurl 对应）",
    `raw_content` STRING       NULL COMMENT "原始 YAML 全文（最近一次成功拉取）",
    `etl_time`    DATETIME     NOT NULL COMMENT "入库时间"
)
UNIQUE KEY(`source_url`)
COMMENT "安全看板-仓库指标屏蔽原始 YAML（每个链接只保留最新一份）"
DISTRIBUTED BY HASH(`source_url`) BUCKETS 1
PROPERTIES ("replication_num" = "3");
```

### 4.3 解析结果表

```sql
CREATE TABLE IF NOT EXISTS dim_rd_efc_security_metric_skip (
    `repo_url`    VARCHAR(512) NOT NULL COMMENT "仓库地址（与 sdi_repo_info.repo_url 对齐）",
    `metric_code` VARCHAR(64)  NOT NULL COMMENT "18 指标码之一",
    `source_url`  VARCHAR(512) NOT NULL COMMENT "来源链接（与 conf.fileurl 对应）",
    `reason`      VARCHAR(512) NOT NULL COMMENT "屏蔽原因",
    `etl_time`    DATETIME     NOT NULL COMMENT "入库时间（多来源取最新）"
)
UNIQUE KEY(`repo_url`, `metric_code`, `source_url`)
COMMENT "安全看板-仓库指标屏蔽解析结果（仅有效条目，按来源保留）"
DISTRIBUTED BY HASH(`repo_url`) BUCKETS 1
PROPERTIES ("replication_num" = "3");
```

### 4.4 表关系

```
dim_..._skip_conf (fileurl, project_name, status, create_time)
        │ 1
        │ N
raw_..._file (source_url, raw_content, etl_time)
        │ 同一 Python 任务解析
        ▼
dim_..._skip (repo_url, metric_code, source_url, reason, etl_time)
```

## 5. 采集与解析（DS Python 单任务）

### 5.1 任务结构

```
DS Python 任务 metric_skip_sync.py
   │
   ├─ 1. pymysql 连 Doris，查 conf(status=1)
   ├─ 2. 逐个 fileurl：
   │     a. 归一化 blob→raw
   │     b. urllib HTTP GET（超时/大小/host 白名单/UTF-8）
   │     c. 成功 → upsert raw(source_url, raw_content, etl_time)
   │     d. yaml.safe_load + 校验 + 配置仓库映射到 sdi_repo_info.repo_url
   │     e. 成功 → 按 source_url 替换 result；失败 → 保留旧 result
   ├─ 3. 清理停用来源的 result 行
   └─ 4. 汇总成功/失败，失败返回非 0
```

- 一个 DS Python 任务，无 SQL 任务/ST/启动器/第二个解析任务；
- raw 仍是原始 YAML 留档；result 仍是最终有效条目；
- 配置变更仍只改 conf 表。

### 5.2 配置查询

```sql
SELECT fileurl, project_name
FROM dim_rd_efc_security_metric_skip_conf
WHERE status = 1
ORDER BY create_time, fileurl;
```

用 `pymysql`（`DictCursor`）执行；空结果直接成功退出，并跳过全局清理，避免误删整张 result 表。

### 5.3 URL 归一化

| 输入                                         | 拉取地址                                     |
| -------------------------------------------- | -------------------------------------------- |
| `https://gitcode.com/{o}/{r}/blob/{rest}`    | `https://raw.gitcode.com/{o}/{r}/raw/{rest}` |
| `https://gitcode.com/{o}/{r}/raw/{rest}`     | `https://raw.gitcode.com/{o}/{r}/raw/{rest}` |
| `https://raw.gitcode.com/{o}/{r}/raw/{rest}` | 原样                                         |

Python 函数 `normalize_gitcode_url(fileurl)`：

- 只允许 `gitcode.com` / `raw.gitcode.com`，HTTPS；
- 其他 host 抛错，该源计 failed（退出码 1，DS 告警）；
- `source_url` 始终保留 conf 原文，`fetch_url` 只用于请求。

### 5.4 HTTP 拉取

用 `urllib.request`（与参考脚本一致，不额外依赖 `requests`）：

- `Request` 带 `User-Agent`、`Accept-Encoding: identity`，`GET`；
- 连接/读取超时 5s；
- 最多读取 `1 MB + 1`，超限视为失败；
- 响应非 2xx 视为失败（3xx/4xx 不重试，5xx 重试）；
- 网络异常/超时重试 3 次，退避 1s/2s；
- 解码 UTF-8（`errors='replace'`）；空内容视为空配置，按 `rows=[]` 清空该来源；
- **只允许 GitCode 域名内的 HTTPS 重定向**：跨 host / 降级 / 带 userinfo 的跳转一律拒绝；最多 3 跳；防止 SSRF；
- URL 长度 ≤512，拒绝带 userinfo 的 URL；
- 失败只记日志，不写 raw，旧 raw 保留。

### 5.5 raw 写入

拉取成功后立即写 raw（在解析之前）：

```sql
INSERT INTO raw_security_metric_skip_file (source_url, raw_content, etl_time)
VALUES (%s, %s, NOW())
```

Doris UNIQUE KEY(`source_url`) 覆盖旧值；每个 URL 只保留最新成功原文。写 raw 失败视为该源失败，不继续解析。

### 5.6 YAML 解析与校验

`yaml.safe_load(raw_content)` 后：

| 级别   | 码   | 条件                                         | 处理                |
| ------ | ---- | -------------------------------------------- | ------------------- |
| 文件级 | F001 | `repos` 非列表 / 顶层结构非法                | 该源解析失败，日志  |
| 文件级 | F002 | `version` 缺失/≠1                            | 同上                |
| 文件级 | F003 | YAML 解析失败                                | 同上                |
| 条目级 | W001 | 同仓库多个条目                               | 合并 + 日志         |
| 条目级 | W002 | 同仓库同指标重复                             | 保留第一条 + 日志   |
| 条目级 | W003 | 仓库名归一化                                 | 采用归一化值 + 日志 |
| 条目级 | W004 | 仓库不在 `sdi_repo_info(platform='gitcode')` | 跳过 + 日志         |
| 条目级 | E009 | 指标码未知/`"*"`                             | 跳过 + 日志         |
| 条目级 | E010 | `reason` 缺失/空白/>200 字                   | 跳过 + 日志         |

- 文件级失败：不写 result，旧 result 保留；raw 已更新（用于下次重试/排查）；
- 条目级失败：只跳过该条，同文件有效条目仍入库；
- **白名单不在解析阶段过滤**：result 可以保留非白名单仓库的条目，看板读路径 join `dm_rd_efc_security_repo_whitelist` 后自然忽略；
- 指标码闭集 18 项，脚本内置常量集（与 `SecurityScoreMapper.xml` 的 18 个 `CASE` 一致）；
- 配置 `repo` 归一化为 `owner/repo`，在 `sdi_repo_info` 映射中查出对应 `repo_url`；result 写入该 `repo_url`；不带 `/` 的跳过并日志；
- **`sdi_repo_info` 与白名单是两件事**：不在 `sdi_repo_info` → 不写 result；在 `sdi_repo_info` 但不在白名单 → 仍写 result，看板读路径过滤；
- 实测 2026-12-12：`openlibing-examples` 不在 `sdi_repo_info`，日志 `WARN repo not found in sdi_repo_info`，未写 result；这是无效配置，不是写入失败。
- 未知顶层/条目字段忽略（向前兼容），不阻断；
- `yaml.safe_load` 只解析数据，不执行标签；raw 已限制 1 MB。

### 5.7 result 写入与清理

对每个 source：

1. 先解析完全部条目，得到 `rows`；
2. `ts` 取数据库 `SELECT NOW()`，避免 DS Worker 时钟漂移；
3. 单条批量 `INSERT` 新行（`etl_time=ts`；UNIQUE KEY 覆盖同键）；
4. `DELETE FROM dim_..._skip WHERE source_url=%s AND etl_time < %s`；
5. 空文件（`repos: []` 或 0 字节）→ `rows=[]` → 删除该 source 全部旧行；
6. 解析失败 → 不执行 3/4，旧 result 保留；
7. 全部 source 处理完后：
   ```sql
   DELETE FROM dim_rd_efc_security_metric_skip
   WHERE source_url NOT IN (
     SELECT fileurl FROM dim_rd_efc_security_metric_skip_conf WHERE status = 1
   );
   ```

写入约定：

- `raw` 写成功后立即 `commit`（raw 是拉取留档，不因解析失败回滚）；
- `result` 是「单条批量 INSERT + 单条 DELETE」，两条语句各自原子，但 **Doris 不提供跨语句事务**，整体非原子；
- 不再承诺 `rollback` 能撤销已写入的批次；中途失败靠下一次重跑修正；
- 无启用配置源时跳过全局清理，避免误删整张 result 表；
- 同秒边界：若旧行 `etl_time` 与本次 `ts` 相同，`< ts` 不会删除；概率低，重跑可修正。

### 5.8 失败与重跑

| 场景                    | 行为                                                              |
| ----------------------- | ----------------------------------------------------------------- |
| 单 URL 404/超时/超 1 MB | 不写 raw，旧 raw 保留；记日志；其他 URL 继续                      |
| raw 写失败              | 该源失败，不解析；旧 raw/result 保留                              |
| YAML 解析/校验失败      | raw 已更新；result 不动；记日志                                   |
| result 写入失败         | 记录错误，继续其他 source；旧 result 可能部分被覆盖，下次重跑修正 |
| 无启用配置源            | 跳过全局清理，避免误删整张 result 表                              |
| 配置停用                | 不查/不拉；result 清理删除该源行                                  |
| 全部成功                | 退出 0                                                            |
| 有源失败                | 退出非 0，DS 告警                                                 |

### 5.9 与 SeaTunnel 的关系

按最新要求，SeaTunnel **不再作为主链路**，避免 SQL 任务、ST 作业、启动器、解析任务多节点交互。

如果平台强制要求使用 ST，可回退到上一版方案：SQL 任务输出 LIST → Python 启动器 → 每 URL 一个官方 `Http` source 作业；但该方案交互多、失败隔离靠多作业，本版不采用。

## 6. Python 脚本实现（参考 `安全许可证扫描.py`）

### 6.1 脚本骨架

参考脚本的写法：

- shebang `#!/usr/bin/env python3`、`# -*- coding: utf-8 -*-`；
- `sys.stdout/stderr.reconfigure(encoding='utf-8')`；
- `pymysql` + `pymysql.cursors.DictCursor`；
- `yaml.safe_load`；
- `urllib.request`；
- `argparse` 本地调试；
- `print(..., flush=True)` 日志；
- DS 占位符 + `decrypt-tool.jar`。

### 6.2 凭证与参数

```python
SALT = '${salt}'
DECRYPT_JAR = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'utils', 'decrypt-tool.jar')

def get_dolphinscheduler_params():
    return (
        '${openlibing_doris_url}',
        decrypt_credential('${openlibing_doris_username_crypto}', 'openlibing_doris_username'),
        decrypt_credential('${openlibing_doris_password_crypto}', 'openlibing_doris_password'),
    )
```

- DS 运行时由占位符注入；本地裸跑回退 `--doris-url/--doris-username/--doris-password`；
- 凭证不落脚本、不打印；
- `parse_arguments()` 提供本地调试参数，DS 运行时可不传。

### 6.3 函数结构

| 函数                                        | 职责                                                         |
| ------------------------------------------- | ------------------------------------------------------------ |
| `parse_arguments()`                         | 本地调试参数                                                 |
| `get_dolphinscheduler_params()`             | DS 占位符 + 解密                                             |
| `parse_doris_url()` / `get_db_connection()` | `jdbc:mysql://` → pymysql；`DictCursor`                      |
| `load_conf(conn)`                           | 查 `conf(status=1)`                                          |
| `normalize_gitcode_url(fileurl)`            | blob/raw 归一化 + host 白名单                                |
| `http_get(url)`                             | urllib GET、超时、1 MB、重试 3、UTF-8                        |
| `upsert_raw(conn, source_url, content)`     | 写 raw                                                       |
| `parse_config(text, repo_map)`              | `yaml.safe_load` + 结构/指标码/原因校验 + repo_url 映射      |
| `normalize_repo_name(value)`                | 配置 `repo` 归一化为 `owner/repo`                            |
| `load_repo_map(conn)`                       | `sdi_repo_info(platform='gitcode')` 仓库映射；不做白名单过滤 |
| `replace_result(conn, source_url, rows)`    | 单条批量 INSERT + 单条 DELETE                                |
| `cleanup_disabled(conn, confs)`             | 删除停用来源 result；无 conf 时跳过                          |
| `main()`                                    | 循环 conf、调用上述函数、汇总退出码                          |

### 6.4 核心 SQL

```sql
-- conf
SELECT fileurl, project_name
FROM dim_rd_efc_security_metric_skip_conf
WHERE status = 1
ORDER BY create_time, fileurl;

-- raw upsert
INSERT INTO raw_security_metric_skip_file (source_url, raw_content, etl_time)
VALUES (%s, %s, NOW());

-- result insert
INSERT INTO dim_rd_efc_security_metric_skip
  (repo_url, metric_code, source_url, reason, etl_time)
VALUES (%s, %s, %s, %s, %s);

-- result delete old
DELETE FROM dim_rd_efc_security_metric_skip
WHERE source_url = %s AND etl_time < %s;

-- cleanup disabled
DELETE FROM dim_rd_efc_security_metric_skip
WHERE source_url NOT IN (
  SELECT fileurl FROM dim_rd_efc_security_metric_skip_conf WHERE status = 1
);
```

### 6.5 退出码与日志

- 每个 URL 打印 `[i/N] source_url`、成功/失败、raw/result 写入情况；
- 单源失败继续处理其他源；
- 汇总 `success/fail/skipped`；
- 有失败返回 1，DS 告警；全部成功返回 0；
- 不打印凭证、不打印完整 YAML（只打印长度/hash）。

### 6.6 依赖

- Python 3（DS Python 任务环境）；
- `pymysql`、`PyYAML`；
- `utils/decrypt-tool.jar`（与 `安全许可证扫描.py` 同目录约定）；
- 出网：`gitcode.com` / `raw.gitcode.com`。

## 7. 看板展示与计分

### 7.1 状态机

```
skipped  ── 配置命中（最高优先级）
deferred ── metric_conf.status = 'deferred'
na       ── score = null 且无更具体状态
scored   ── score != null
```

- 命中屏蔽时，无论原始分是否有值、是否 NA、是否暂缓，一律 `skipped`；
- `skipped` 时 `score` 强制为 `null`；
- `skipReason` 按纯文本渲染。

### 7.2 接口变化

| 接口                           | 变化                                                                                                                                                                                    |
| ------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `/security/repo-summary`       | 字段不变；`scoreRule` / `scoreAll` / `light` 为剔除后值；全屏蔽时为 `null`                                                                                                              |
| `/security/repo-metric-detail` | `status` 新增 `skipped`；`score=null`；新增 `skipReason`                                                                                                                                |
| `/security/metric-detail`      | `indicator.status=skipped`、`statusText=已屏蔽`、`scoreStatus=SKIPPED`、`score=null`、新增 `skipReason`；仍返回 raw/engine 渲染的 summary/failItems/groups/blocks，用于展示原始问题数据 |
| `/security/repo-matrix`        | 单元格 `status=skipped`、`score=null`、`light=null`、新增 `skipReason`；行级分数为剔除后值                                                                                              |
| `/security/metric-conf`        | 不变                                                                                                                                                                                    |
| `/common/detail` 社区/项目     | 行级分数为剔除后值；节点单元格按 §7.6；单元格新增 `skipReason`、`skippedRepoCount`                                                                                                      |
| `/security/industry-data`      | 不变（业界对标不参与屏蔽）                                                                                                                                                              |
| `/security/compare-radar`      | 项目均值来自节点单元格，自动排除；baseline 不变                                                                                                                                         |

> 不新增配置/解析结果接口：配置变更走 SQL，采集/解析失败查 Python 日志。

`SecurityMetricDetailService` 命中屏蔽时仍查询 raw/engine，仅覆盖 indicator 状态/分数/原因：

- `indicator.status=skipped`、`scoreStatus=SKIPPED`、`statusText=已屏蔽`、`level=na`、`score=null`、`skipReason`；
- `summary/failItems/groups/blocks` 返回空列表，`failNote/failEmptyText/dataNote/emptyHint` 返回空串，`definition/rule/raw` 为 null。

### 7.3 页面行为

| 位置                | 表现                                                                                  |
| ------------------- | ------------------------------------------------------------------------------------- |
| 仓库详情 · 指标清单 | 指标名下方小字「已屏蔽：{reason}」，超出省略 + tooltip；得分列 `NA`；仍可点击打开抽屉 |
| 仓库详情 · 明细抽屉 | 顶部「已屏蔽」徽标 + 原因提示条 + 原始检查数据；分数 `NA`                             |
| 仓库 × 指标矩阵     | 单元格 `NA`（灰色），hover tooltip「已屏蔽：{reason}」                                |
| 仓库列表 / 详情头部 | 直接取后端剔除后值，不额外处理                                                        |
| 社区/项目矩阵       | 全仓屏蔽 → 单元格「已屏蔽」；部分屏蔽 → 均值 + tooltip「N 个仓库已屏蔽」              |

### 7.4 仓库有效分

对仓库 `r`，`M_rule` 为 `metric_type='rule'` 且 `status='active'` 的指标，`M_all` 为全部 `active` 指标，`skip(r,m)` 为配置命中：

```
ruleNum = Σ_{m∈M_rule, score_m≠null, ¬skip(r,m)} score_m × w_m
ruleDen = Σ_{m∈M_rule, score_m≠null, ¬skip(r,m)} w_m
scoreRule(r) = ruleDen == 0 ? null : ROUND(ruleNum / ruleDen, 2)

allNum / allDen 同理（M_all）
scoreAll(r) = allDen == 0 ? null : ROUND(allNum / allDen, 2)

ratio = ruleNum / ruleDen
light(r) = ruleDen == 0 ? null : ratio >= 8 ? 1 : ratio >= 5 ? 2 : 3
```

- 只对「配置命中的仓库」重算；未命中仓库继续用 dm 的 `score_rule_weighted` / `score_all_weighted` / `rule_light`，保证零回归；
- `light` 用未四舍五入的 ratio 判定；
- `scoreAll` 包含建议项，`scoreRule` 只含规则项；
- 被屏蔽指标即使原始分是 `10`，也从分子分母同时剔除；原始分是 `null` 时本来就不在分母，剔除无副作用。

### 7.5 项目与社区

项目 `p`：

```
scoreRule(p) = AVG{ scoreRule(r) | r∈p, scoreRule(r)≠null }
scoreAll(p)  = AVG{ scoreAll(r)  | r∈p, scoreAll(r)≠null }
light(p)     = MAX{ light(r) | r∈p, light(r)≠null }
repoCount(p) = 白名单内 gitcode 仓数（不变）
nullRepoCount(p) = count{ r∈p | scoreRule(r)=null }
```

社区 `c`（与现有 `whitelistProjectAggJoin` 的加权口径一致）：

```
scoreRule(c) = Σ_p scoreRule(p)×(repoCount(p)-nullRepoCount(p))
             / Σ_p (repoCount(p)-nullRepoCount(p))
light(c)     = MAX{ light(p) }
```

### 7.6 节点逐指标单元格

```
cell(node,m) = AVG{ score_m(r) | r∈node, ¬skip(r,m), score_m(r)≠null }
```

- 被屏蔽仓库在该指标上不贡献样本，也不进分母；
- 节点下所有有效仓库都屏蔽该指标 → `status=skipped`、`score=null`、`skipReason` 取第一条；部分屏蔽 → `scored`/`na` + `skippedRepoCount` 供 tooltip；
- `SecurityCompareRadarService.averageSeries` 复用节点 cell：若某指标所有有数据的 cell 都是 `skipped`，雷达 series 该格也置 `skipped`，否则按有分 cell 求均值。

### 7.7 边界

| 场景                | 结果                                                              |
| ------------------- | ----------------------------------------------------------------- |
| 跳过指标原始分非空  | 剔除分子+分母；仓库分可能升高、降低或不变                         |
| 跳过指标原始分为 NA | 无变化（本来不在分母），仅展示状态变化                            |
| 全部规则项被屏蔽    | `scoreRule=null`、`light=null`，页面 `NA`                         |
| 全部指标被屏蔽      | `scoreRule/scoreAll/light` 均为 `null`                            |
| 仓库无扫描记录      | 不参与重算；展示按现有「无数据」逻辑                              |
| 配置仓库不在白名单  | 结果表可以有条目；看板读路径 join 白名单后忽略                    |
| 历史日期            | 按该日期**之前最近批次** + 当前配置重算，不取全局最新             |
| 权重在批次后被调整  | 重算用当前 `metric_conf.weight`；未命中仓库仍用 dm 快照（见 §12） |

### 7.8 时间点口径与数据可见性

**页面查询 = 所选快照日的实际数据 + 当前仓库指标屏蔽配置。**

- 仓库/项目/社区的分数，一律取 `startDate` 之前最近批次；未传 `startDate` 时取全局最新；覆盖值用同一日期条件查询，不读全局最新；
- `SecurityEffectiveScoreService` 缓存键 `(startDate, snapshotVersion)`；
- 节点单元格沿用 `selectNodeMetricRows` 现有批次，只把被屏蔽仓库的该指标置空；
- 被屏蔽指标原始分只用于剔除权重，不进入接口/页面。

| 数据                    | 用途               | 是否对外可见 |
| ----------------------- | ------------------ | ------------ |
| 命中指标原始分          | 仅用于计算时剔除   | ❌           |
| 接口 `score`            | 强制 null          | ✅ 显示 `NA` |
| `status` / `skipReason` | 展示屏蔽状态与原因 | ✅           |
| 重算后的分数/亮灯       | 展示剔除后值       | ✅           |

## 8. 看板读路径实现

### 8.1 组件

| 组件                            | 职责                                                                      |
| ------------------------------- | ------------------------------------------------------------------------- |
| `SecurityMetricSkipMapper`      | 读结果表 + 配置源 + `sdi_repo_info`，按 `etl_time` 取最新                 |
| `SecurityMetricSkipService`     | 构建不可变 `SkipSnapshot`（repoId → metric → reason），60s TTL 缓存       |
| `SecurityEffectiveScoreService` | 按快照日计算命中仓库的 `scoreRule/scoreAll/light` 覆盖值                  |
| `SecuritySkipQueryContext`      | 一次请求内复用：`overrides`、`skipPairs`、`repoReason`、`snapshotVersion` |

读取链路：

```
请求 → SecurityMetricSkipService.snapshot()（60s 缓存）
     → SecuritySkipQueryContext（按 startDate 计算 overrides + skipPairs）
     → Mapper 带 overrides / skipPairs
     → Service 叠加状态与原因
```

### 8.2 读取有效条目

```sql
WITH latest AS (
  SELECT s.repo_url, s.metric_code, s.reason, s.source_url, s.etl_time,
         ROW_NUMBER() OVER (
           PARTITION BY s.repo_url, s.metric_code
           ORDER BY s.etl_time DESC, s.source_url DESC
         ) AS rn
  FROM   dim_rd_efc_security_metric_skip s
  JOIN   dim_rd_efc_security_metric_skip_conf c
         ON c.fileurl = s.source_url AND c.status = 1
)
SELECT i.repo_id, l.metric_code, l.reason
FROM   latest l
JOIN   sdi_repo_info i
       ON i.platform = 'gitcode'
      AND i.repo_url = l.repo_url
JOIN   dm_rd_efc_security_repo_whitelist w
       ON w.repo_id = i.repo_id AND w.status = 1
WHERE  l.rn = 1;
```

- 同一 `repo_url/metric_code` 多来源取 `etl_time` 最新；同时间按 `source_url` 字典序；
- 停用来源 join 时被过滤，自动回退其他启用来源；
- 缓存 60s；查询失败沿用旧快照；多实例读同一张表，天然一致。

### 8.3 覆盖值下推

```xml
<sql id="repoScoreOverrideJoin">
  LEFT JOIN (
    <choose>
      <when test="overrides != null and overrides.size() > 0">
        <foreach collection="overrides" item="o" separator=" UNION ALL ">
          SELECT #{o.repoId} AS repo_id,
                 CAST(#{o.scoreRule} AS DECIMAL(10,2)) AS score_rule,
                 CAST(#{o.scoreAll}  AS DECIMAL(10,2)) AS score_all,
                 CAST(#{o.light}     AS INT)            AS rule_light
        </foreach>
      </when>
      <otherwise>
        SELECT CAST(-1 AS INT) AS repo_id,
               CAST(NULL AS DECIMAL(10,2)) AS score_rule,
               CAST(NULL AS DECIMAL(10,2)) AS score_all,
               CAST(NULL AS INT) AS rule_light
      </otherwise>
    </choose>
  ) ov ON ov.repo_id = ${alias}.repo_id
</sql>
```

> 空 overrides 用一行 `repo_id=-1` 的占位行，保证 `ov` 别名始终存在；这样 `countRepoList`/`countRepoMatrix` 复用 `repoListFrom` 时也不会因缺少 `ov` 引用报错。

取覆盖值时用 `CASE` 而不是 `COALESCE`，区分「覆盖为 null（全屏蔽）」与「无覆盖」：

```xml
CASE WHEN ov.repo_id IS NOT NULL THEN ov.score_rule ELSE s.score_rule_weighted END
```

节点单元格用另一张派生表把命中仓库的得分置空；空 `skipPairs` 同样用 `metric_code=''`、`repo_id=-1` 的占位行：

```xml
LEFT JOIN (
  <choose>
    <when test="skipPairs != null and skipPairs.size() > 0">
      <foreach collection="skipPairs" item="p" separator=" UNION ALL ">
        SELECT #{p.repoId} AS repo_id, #{p.metricCode} AS metric_code, #{p.reason} AS reason
      </foreach>
    </when>
    <otherwise>
      SELECT CAST(-1 AS INT) AS repo_id,
             CAST('' AS STRING) AS metric_code,
             CAST('' AS STRING) AS reason
    </otherwise>
  </choose>
) sk ON sk.repo_id = lr.repo_id AND sk.metric_code = m.metric_code
```

### 8.4 查询改造清单

| 查询                                | 改造                                                                                                          |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------- |
| `selectCommunitySummary`            | 透传 `overrides`；`whitelistProjectAggJoin` 内套覆盖值再 AVG/MAX；`null_repo_count` 按覆盖后 `scoreRule` 重算 |
| `selectProjectList`                 | 同上                                                                                                          |
| `selectRepoList`                    | `repoListFrom` 内 LEFT JOIN 覆盖；行级分数/亮灯取覆盖                                                         |
| `selectRepoScore`                   | 同上（单仓）                                                                                                  |
| `countRepoList` / `countRepoMatrix` | 增加 `overrides` 参数并传 `null`；`repoScoreOverrideJoin` 的占位行保证 SQL 合法                               |
| `selectRepoMatrixRows`              | `repoListFrom` 已覆盖；Service 叠加单元格 `skipped` + 原因；仅当 `scanTime != null` 才叠加                    |
| `selectRepoMetricList`              | SQL 不变；Service 叠加 `status=skipped`、`score=null`、`skipReason`                                           |
| `selectRepoMetricOne`               | SQL 不变；Service 在明细接口前置判断                                                                          |
| `selectNodeMetricRows`              | 透传 `skipPairs`；被屏蔽单元格置 NULL；返回屏蔽计数                                                           |
| `SecurityCompareRadarService`       | 传 ctx；`averageSeries` 对全 skipped 指标保留 `status=skipped`，不降级为 `na`                                 |

新增查询：命中仓库在**所选快照日之前**的最近批次 18 指标行（不是全局最新）：

```sql
SELECT t.repo_id, m.metric_code, m.metric_type, m.weight, m.status,
       <18 列 CASE> AS score, t.scan_time
FROM (
  SELECT repo_id, ..., ROW_NUMBER() OVER (PARTITION BY repo_id ORDER BY scan_time DESC) rn
  FROM dm_rd_efc_security_scan_score
  WHERE repo_id IN (...) AND scan_time &lt; DATE_ADD(#{startDate}, INTERVAL 1 DAY)
) t
CROSS JOIN dm_rd_efc_security_metric_conf m
WHERE t.rn = 1
```

命中仓库通常几十个，单次查询几百行；按 `(startDate, snapshotVersion)` 做 30s 短缓存。传 `startDate` 时必须带日期过滤，禁止无条件取全局最新。

### 8.5 前端改造

| 文件                                  | 变化                                                                                                                                                                                 |
| ------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `types/engineering-security.ts`       | `SecurityMetricStatus` 加 `'skipped'`；`MetricScoreStatus` 加 `'SKIPPED'`；`SecurityMatrixMetric`/`SecurityMetricItem`/`MetricDetailIndicator` 加 `skipReason?`、`skippedRepoCount?` |
| `config/light-status.ts`              | `skipped` → 文本 `NA`、灰色                                                                                                                                                          |
| `components/metric-cell.vue`          | `status=skipped` 时 `el-tooltip` 显示原因                                                                                                                                            |
| `components/indicator-table.vue`      | 指标名下方小字「已屏蔽：{reason}」+ tooltip；得分 `NA`；`onMetricClick` 放行 `skipped`                                                                                               |
| `components/metric-detail-drawer.vue` | `scoreStatus=SKIPPED` 时展示原因提示条 + 原始检查数据（definition/rule/summary/blocks/fail/scan）；不隐藏问题数据                                                                    |
| `components/repo-detail.vue`          | 无需改                                                                                                                                                                               |
| `config/columns.ts`                   | 无需改                                                                                                                                                                               |

### 8.6 性能与安全

| 项          | 措施                                                             |
| ----------- | ---------------------------------------------------------------- |
| dim 表查询  | 60s TTL；小表；失败沿用旧快照                                    |
| 覆盖值计算  | 30s 缓存；命中仓库数上限告警（>500）                             |
| 覆盖派生表  | EXPLAIN 验证；必要时升级为 Doris 覆盖表                          |
| ops 安全    | 只读 dim 表；原因纯文本渲染（`v-html` 必须 `getCleanHtml`）      |
| Python 安全 | host 白名单、HTTPS、1 MB、超时、`yaml.safe_load`、不执行配置内容 |

## 9. 配置变更（仅 SQL）

```sql
-- 新增
INSERT INTO dim_rd_efc_security_metric_skip_conf
  (project_name, fileurl, status)
VALUES
  ('openlibing',
   'https://gitcode.com/caoxiaolin/License/blob/test/secscore-metric-skip-config.yaml', 1);

-- 停用
UPDATE dim_rd_efc_security_metric_skip_conf
SET status = 0
WHERE fileurl = 'https://gitcode.com/caoxiaolin/License/blob/test/secscore-metric-skip-config.yaml';

-- 删除
DELETE FROM dim_rd_efc_security_metric_skip_conf
WHERE fileurl = 'https://gitcode.com/caoxiaolin/License/blob/test/secscore-metric-skip-config.yaml';
```

- 变更后下一次 DS 任务生效；
- 停用来源在下一个缓存周期（≤60s）内对看板不生效；
- 变更记录由 SQL 执行审计/DBA 工单承载。

## 10. 影响范围

### 10.1 DolphinScheduler / Doris

| 项                                                             | 操作                                                             |
| -------------------------------------------------------------- | ---------------------------------------------------------------- |
| `dim_rd_efc_security_metric_skip_conf`                         | 新增 DDL + 初始化（DBA）                                         |
| `raw_security_metric_skip_file`                                | 新增 DDL                                                         |
| `dim_rd_efc_security_metric_skip`                              | 新增 DDL（5 字段，repo_url）                                     |
| 旧 owner/repo 结果表迁移                                       | `V20261212__security_metric_skip_repo_url.sql`（已建旧表时使用） |
| DS Python 任务 `[workflow][dim][security]指标屏蔽配置采集解析` | 新增：`metric_skip_sync.py`，一个任务完成查询/拉取/解析/落库     |
| DS 告警                                                        | 任务失败告警                                                     |

### 10.2 `openlibing-ops`

| 文件                                                               | 操作                                                                                         |
| ------------------------------------------------------------------ | -------------------------------------------------------------------------------------------- |
| `domain/mapper/security/SecurityMetricSkipMapper.java`             | 新增：读结果表/配置源                                                                        |
| `domain/model/security/aggregate/SecurityMetricSkipAggregate.java` | 新增                                                                                         |
| `domain/model/security/aggregate/SecurityRepoScoreOverride.java`   | 新增                                                                                         |
| `domain/model/security/aggregate/SecurityRepoMetricSkip.java`      | 新增                                                                                         |
| `domain/model/security/aggregate/SecurityRepoLatestMetricRow.java` | 新增                                                                                         |
| `app/service/security/SecurityMetricSkipService.java`              | 新增：快照 + 60s 缓存                                                                        |
| `app/service/security/SecurityEffectiveScoreService.java`          | 新增：覆盖值计算 + context                                                                   |
| `app/service/security/SecuritySkipQueryContext.java`               | 新增                                                                                         |
| `SecurityScoreMapper.java`                                         | 修改：7 个查询增加 `overrides`、1 个增加 `skipPairs`，新增 1 个 `selectRepoLatestMetricRows` |
| `SecurityScoreMapper.xml`                                          | 修改：`repoListFrom`、`whitelistProjectAggJoin`、`selectNodeMetricRows`；新增覆盖片段        |
| `SecurityCommunitySummaryService` / `SecurityProjectListService`   | 修改：透传                                                                                   |
| `SecurityRepoListService` / `SecurityRepoSummaryService`           | 修改：透传                                                                                   |
| `SecurityRepoMatrixService`                                        | 修改：透传 + 单元格叠加                                                                      |
| `SecurityRepoMetricDetailService`                                  | 修改：状态/原因叠加                                                                          |
| `SecurityMetricDetailService`                                      | 修改：屏蔽时仍查 raw/engine，仅覆盖 indicator 状态/分数/原因                                 |
| `SecurityMetricCellService` / `SecurityCompareRadarService`        | 修改：透传 skipPairs                                                                         |
| `api/response/security/*`                                          | 修改：新增 `skipReason`、`skippedRepoCount`                                                  |
| 测试                                                               | 新增/修改（见 §11）                                                                          |

### 10.3 `openlibing-ops-web`

见 §8.5。

### 10.4 不修改

- `dm_rd_efc_security_scan_score.sql` / `dm_rd_efc_security_project_score.sql`；
- `dm_rd_efc_security_metric_conf` 现有指标元数据链路；
- 扫描任务、dwi 产出；
- 现有 `dm_` 表结构与数据。

## 11. 测试策略

| 层          | 用例                                                                                                                    |
| ----------- | ----------------------------------------------------------------------------------------------------------------------- |
| Python URL  | blob/raw/非法 host/非 yaml/超长 URL                                                                                     |
| Python HTTP | 200、404、超时、超过 1 MB、UTF-8 中文、重试、跨 host 重定向被拒                                                         |
| Python 解析 | 合法示例；`version` 错；`repos` 非列表；未知指标；`"*"`；缺 reason；重复仓库/指标；空文件；配置仓库归一化；未知字段忽略 |
| Python 写库 | raw upsert；result 先写后删；解析失败不动旧值；空文件清空；停用来源清理                                                 |
| 看板查询    | 最新 `etl_time` 选择；停用来源回退；`SecurityScoreMapperXmlTest` 补 overrides/skip join/日期过滤                        |
| 看板边界    | countRepoList/countRepoMatrix 传 null overrides；矩阵仅 scanTime 非空叠加 skipped；雷达全 skipped 保留 skipped          |
| 时间点      | 旧日期用该日期前批次；更新最新批次后历史分数不变                                                                        |
| 服务        | 社区/项目/仓库/矩阵/明细：命中仓库分数/状态/原因；未命中仓库零回归                                                      |
| 前端        | `skipped` 映射；指标名下方原因 + tooltip；抽屉 `SKIPPED` 空列表不报错；tooltip 转义                                     |
| 端到端      | 配 1 仓 1 指标 → 仓库页 NA/已屏蔽/原因、总分变化、项目分变化；停用 → 恢复                                               |

关键回归断言：**结果表为空时，所有接口响应与改造前逐字段一致**。

## 12. 风险与缓解

| 风险                   | 影响                                 | 缓解                                           |
| ---------------------- | ------------------------------------ | ---------------------------------------------- |
| Python HTTP 失败/超时  | 该源 raw 不更新                      | 重试 3 次、超时、日志；旧 raw/result 保留      |
| 跨 host 重定向/SSRF    | 拉取到非 GitCode 地址                | 拒绝重定向或逐跳校验 host；只允许 GitCode 域名 |
| 中文编码               | reason 乱码                          | `decode('utf-8', errors='replace')`；日志校验  |
| result 写新+删旧非事务 | 中途失败可能缺行                     | 先解析完再写；先 INSERT 后 DELETE；失败重跑    |
| 无 priority            | 多来源重复配置按 `etl_time` 最新     | 业务避免重复；`source_url` 可追溯；停用回退    |
| 无历史批次             | 无法回看旧解析结果                   | 配置原文在 Git；raw 最新一份；需要历史另立需求 |
| dim 表查询/覆盖值      | 读路径开销                           | 60s/30s 缓存；命中仓库数上限告警               |
| 动态派生表性能         | 聚合查询变慢                         | EXPLAIN；必要时升级为 Doris 覆盖表             |
| 权重快照差             | 命中仓库用当前权重、未命中用批次权重 | 文档标注；权重变更走「下批生效」               |
| 配置 SQL 写错          | 拉取/解析失败或条目无效              | Python 日志；SQL 审计                          |
| 历史口径回溯           | 同一仓历史分数与旧报表不一致         | 文档说明；如要求不回溯，再加 `effective_from`  |
| 原因 XSS               | 前端注入                             | 纯文本渲染 / `getCleanHtml`                    |

## 13. 分期

| 阶段           | 内容                                 | 产出                                          |
| -------------- | ------------------------------------ | --------------------------------------------- |
| **P0**         | 3 张表 DDL + 配置源初始化            | DBA 执行；conf 至少 1 行                      |
| **P1**         | DS Python 单任务                     | 查 conf → 拉取 → raw → result；失败 last-good |
| **P2**         | ops 读结果表 + 覆盖值 + 查询改造     | 仓库/项目/社区分口径一致                      |
| **P3**         | 前端 `skipped` 展示 + 原因 + tooltip | 页面可见                                      |
| **P4（可选）** | 真停扫 / dm 汇聚排除                 | 另立需求                                      |

> P2 必须一次性覆盖「仓库 + 项目 + 社区 + 节点单元格」，不允许先上仓库层、后补聚合层。

## 14. 待确认问题

| #   | 问题                                                                   | 推荐                                |
| --- | ---------------------------------------------------------------------- | ----------------------------------- |
| Q-1 | 多来源冲突按 `etl_time`（入库时间）最新，是否可接受？                  | 可接受；业务避免重复配置            |
| Q-2 | DS Python 任务运行环境是否有 `pymysql`、`PyYAML`、`decrypt-tool.jar`？ | 按 `安全许可证扫描.py` 同款环境准备 |
| Q-3 | Python 任务出网 GitCode 是否放通？                                     | 需要；否则无法拉取                  |
| Q-4 | 结果表 `source_url` 长度限制 512 是否够用？                            | 够用；超长调整键                    |
| Q-5 | 同秒新旧 `etl_time` 边界是否接受重跑修正？                             | 可接受；概率低                      |

## 15. 附录

### 15.1 配置示例

```yaml
version: 1

repos:
  - repo: openlibing/openlibing-docs
    skip_metrics:
      - code: BINARY_ARTIFACTS
        reason: 文档仓库，无二进制制品
      - code: FUZZING
        reason: 文档仓库，无模糊测试目标

  - repo: openlibing/vulnerability-manager-platform-website
    skip_metrics:
      - code: FUZZING
        reason: 纯前端站点，无 fuzz 目标
```

### 15.2 Python 任务骨架

```python
def main():
    args = parse_arguments()
    if args.doris_url:
        url, user, pwd = args.doris_url, args.doris_username, args.doris_password
    else:
        url, user, pwd = get_dolphinscheduler_params()
    conn = get_db_connection(url, user, pwd)
    try:
        confs = load_conf(conn)
        repo_map = load_repo_map(conn)
        for fileurl, project_name in confs:
            fetch_url = normalize_gitcode_url(fileurl)
            content = http_get(fetch_url)
            if content is None:
                continue
            upsert_raw(conn, fileurl, content)
            try:
                rows = parse_config(content, repo_map)
                replace_result(conn, fileurl, rows)
            except Exception as e:
                print(f"WARN parse {fileurl}: {e}")
        cleanup_disabled(conn)
    finally:
        conn.close()
```

### 15.3 页面文案

| 位置         | 文案                                          |
| ------------ | --------------------------------------------- |
| 状态标签     | `已屏蔽`                                      |
| 得分         | `NA`                                          |
| 原因小字     | `已屏蔽：{reason}`                            |
| 抽屉提示     | `该指标已屏蔽，不参与计分：{reason}`          |
| 矩阵 tooltip | `已屏蔽：{reason}`                            |
| 节点部分屏蔽 | tooltip `N 个仓库已屏蔽`                      |
| 节点全屏蔽   | 单元格 `已屏蔽`；tooltip `已屏蔽（N 个仓库）` |

## 16. 需求对照与节点验收

### 16.1 需求对照

| #   | 要求                               | 设计落点                           | 结论         |
| --- | ---------------------------------- | ---------------------------------- | ------------ |
| R1  | 展示层屏蔽，扫描照跑               | D1 / §1.2 / §7                     | 满足         |
| R2  | 当前配置对所有快照日生效           | D11 / §7.7                         | 满足         |
| R3  | 未知仓库忽略 + WARN 日志           | §5.6 W004 / 日志（不触发 DS 告警） | 满足         |
| R4  | 节点下所有仓库屏蔽时显示「已屏蔽」 | §7.6                               | 满足         |
| R5  | 原因放指标名下方小字 + tooltip     | §7.3 / §8.5                        | 满足         |
| R6  | conf 仅 4 字段                     | §4.1                               | 满足         |
| R7  | result 仅 5 字段                   | §4.3                               | 满足         |
| R8  | raw 仅 3 字段                      | §4.2                               | 满足         |
| R9  | conf/raw/result 只保留最新当前状态 | §4 / §5.7                          | 满足         |
| R10 | DS 单 Python 任务完成采集+解析     | §5.1                               | 满足         |
| R11 | Python 解析 raw → result           | §5.6 / §5.7                        | 满足         |
| R12 | 配置变更仅 SQL，无接口             | §9                                 | 满足         |
| R13 | 频率由 DS 平台决定                 | D12                                | 不在本文约束 |
| R14 | `etl_time` 为入库时间              | §4.2 / §4.3                        | 满足         |
| R15 | 不改 dwi/dm 分数与扫描             | D1 / §10.4                         | 满足         |
| R16 | 页面按时间点实际数据 + 当前配置    | §7.8 / §8.4                        | 满足         |

### 16.2 节点验收

| 节点           | 职责                                            | 验收点                                              |
| -------------- | ----------------------------------------------- | --------------------------------------------------- |
| DS Python 任务 | 查 conf、归一化 URL、HTTP 拉取、写 raw          | 合法 URL 拉取成功；失败不覆盖旧 raw；raw 只留最新   |
| 解析           | `yaml.safe_load`、校验、配置仓库映射为 repo_url | 有效条目写 result；不在白名单也写，由看板过滤       |
| result 写入    | 单条批量 INSERT + 单条 DELETE；清理停用来源     | result 只含当前启用来源；失败可能部分覆盖，重跑修正 |
| ops 读取/计分  | 60s 快照；skipped/NA/reason；聚合剔除           | 结果表为空零回归；历史日期用该日期前批次            |

### 16.3 仍需现场验证

| #   | 验证项                                                                | 兜底                                           |
| --- | --------------------------------------------------------------------- | ---------------------------------------------- |
| V1  | DS Python 任务环境：Python 3、`pymysql`、`PyYAML`、`decrypt-tool.jar` | 2026-12-12 已验证（任务执行成功）              |
| V2  | GitCode 出网/代理                                                     | 2026-12-12 已验证出网成功；失败日志            |
| V3  | Doris 对 result 先 INSERT 后 DELETE 的并发行为                        | Doris 无跨语句事务；两条语句各自原子，失败重跑 |
| V4  | 同秒 `etl_time` 边界                                                  | 重跑修正                                       |
| V5  | Doris 派生表 `UNION ALL`                                              | 改用覆盖表/拆两步                              |
