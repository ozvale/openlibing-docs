# feat-basic-metric-sync — 技术设计

## 方案概述

通过 feign 自调用（Nacos 服务发现 `name = "openlibing-ops"`，`contextId = "opsOverviewSelfClient"`）调用 `POST /ops-overview/main` 取数（HTTP 边界天然隔离数据源上下文，服务端请求默认 DORIS），把 `OpsOverviewMainResp` 的 16 个指标字段按 `metric_code` 映射到 `pq_basic_metric` 的项目维度行，通过 `INSERT ... ON DUPLICATE KEY UPDATE` 落库。

## 关键决策

| 决策               | 内容                                                                                                                                                                                                                            | 原因                                                                                                                                                             |
| ------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 取数方式           | feign 自调用 `/ops-overview/main`（`OpsOverviewFeignClient` + 专用响应 DTO `OpsOverviewFeignResult`）                                                                                                                           | 直调 `queryMain` 会因 Controller 级 `@DataSource(MYSQL)` 的 ThreadLocal 切换把 Doris SQL 路由到 MySQL 导致失败；且质量管理后续迁出本项目，feign 预留跨项目切换点 |
| feign 响应承接     | 专用 DTO 而非 `Result`                                                                                                                                                                                                          | `Result` 仅有私有构造器，feign/Jackson 反序列化不可靠                                                                                                            |
| feign 超时         | `opsOverviewSelfClient` connect 3s / read 60s                                                                                                                                                                                   | `queryMain` 多表聚合查询耗时较长                                                                                                                                 |
| ------             | ------                                                                                                                                                                                                                          | ------                                                                                                                                                           |
| 目标表             | `openlibing_quality.pq_basic_metric`                                                                                                                                                                                            | 需求第 2/3/6 条指向该表；`basic` 行为定义源                                                                                                                      |
| 重复策略           | `ON DUPLICATE KEY UPDATE` 仅更新 `project_name/target_value/light_algorithm/actual_value/status`                                                                                                                                | 不 DELETE，上游缺失不误删本地数据；不覆盖指标定义字段，避免冲掉人工编辑                                                                                          |
| status 取值        | 中文 `绿灯`/`黄灯`/`红灯`                                                                                                                                                                                                       | 与点灯算法文案一致                                                                                                                                               |
| actual_value 格式  | 比率类：`85.5%`（0-1 转百分比）；分钟时长类：`12.5min`；`incBuild`（手动配置展示值）原样保留                                                                                                                                    | 与 basic 定义目标值展示风格一致                                                                                                                                  |
| prDurationP90 阈值 | 接口 `targetMinutes` 优先；缺失时从 basic 定义行 `target_value` 解析数字作为默认阈值（basic 未配置则保留 basic 原目标值与点灯文案、状态置空）；`target_value` 存数字字符串（如 `90`）；`light_algorithm` 重写为含实际阈值的文案 | 默认阈值配置化到 basic 数据，改默认值无需改代码                                                                                                                  |
| ttfhw 两指标目标值 | 从 `basic` 行 `target_value` 解析数字（如 `60min`→60），解析失败时 status 置 null 不点灯                                                                                                                                        | 目标值由人工维护                                                                                                                                                 |
| incBuild 点灯      | 解析 `数字+单位(s/min)`，秒为单位×1 换算；解析失败 status 置 null                                                                                                                                                               | 接口返回的是展示字符串                                                                                                                                           |
| 翻页               | 按传入 pageSize（默认 100）循环取数直至覆盖 total                                                                                                                                                                               | 需求"有多少个项目就插入多少条"                                                                                                                                   |
| create_by          | 固定 `system`，create_time `yyyy-MM-dd HH:mm:ss`                                                                                                                                                                                | 表结构 VARCHAR(20)                                                                                                                                               |
| 权限               | 同步为运营任务接口，不做产品质量读写白名单校验                                                                                                                                                                                  | 参照 qualityassessment `/sync` 模式                                                                                                                              |

## 点灯规则（16 条）

| metric_code                    | 字段                           | 规则（阈值单位随指标）                         |
| ------------------------------ | ------------------------------ | ---------------------------------------------- |
| ttfhwDurationMin               | ttfhwDurationMin               | <= 目标值(basic) 绿                            |
| ttfhwPassRate                  | ttfhwPassRate                  | >= 目标值(basic) 绿，否则红                    |
| envPrepare                     | envPrepare                     | <=30min 绿；<=36min 黄；>36min 红              |
| styleVisibleRate               | styleVisibleRate               | =100% 绿；>=50% 黄；<50% 红                    |
| precommitRate                  | precommitRate                  | 同上                                           |
| incBuild                       | incBuild                       | <=30s 绿；<=36s 黄；>36s 红                    |
| fullBuild                      | fullBuild                      | <=30min 绿；<=36min 黄；>36min 红              |
| fullUtExecP90                  | fullUtExecP90                  | <=10min 绿；<=12min 黄；>12min 红              |
| autoFixRate                    | autoFixRate                    | 同 styleVisibleRate                            |
| exceptionReviewRate            | exceptionReviewRate            | 同上                                           |
| prDurationP90                  | prDurationP90                  | <=N 绿；<=N*1.2 黄；>N*1.2 红（N=targetMinutes |     | 60） |
| buildQueueP90                  | buildQueueP90                  | <=5min 绿；<=15min 黄；>15min 红               |
| dtQueueP90                     | dtQueueP90                     | 同上                                           |
| npuAssignedRate                | npuAssignedRate                | >=30% 绿；>=15% 黄；<15% 红                    |
| nightlyBuildSuccessRate        | nightlyBuildSuccessRate        | =100% 绿；>=95% 黄；<95% 红                    |
| nightlyVersionAvailabilityRate | nightlyVersionAvailabilityRate | >=90% 绿；>=80% 黄；<80% 红                    |

## 涉及文件

| 文件                                                                                 | 操作                           | 说明                                                                                                                        |
| ------------------------------------------------------------------------------------ | ------------------------------ | --------------------------------------------------------------------------------------------------------------------------- |
| `api/request/productquality/BasicMetricSyncReq.java`                                 | 新增                           | startDate/endDate（默认昨天）+ page/pageSize                                                                                |
| `api/controller/qualityschedule/QualityPlanningTaskController.java`                  | 重命名并迁入                   | `POST /projects/product-quality/basic-metrics/sync`（归入质量管理定时任务包统一管理，可由 DolphinScheduler 编排或人工触发） |
| `app/service/productquality/ProductQualityBasicMetricSyncService.java`               | 新增                           | 翻页取数 + 映射 + 点灯 + 落库                                                                                               |
| `domain/model/productquality/PqBasicMetric.java`                                     | 新增                           | 实体                                                                                                                        |
| `domain/mapper/productquality/PqBasicMetricMapper.java`                              | 新增                           | selectBasicDefinitions / batchInsertOrUpdate                                                                                |
| `resources/mapper/productquality/PqBasicMetricMapper.xml`                            | 新增                           | SQL（表名带 `openlibing_quality.` 前缀，显式 MyBatis 结构）                                                                 |
| `domain/model/productquality/PqSyncLog.java` + Mapper/XML + `PqSyncLogDomainService` | 新增（feat-planning-sync-log） | 同步日志表 `pq_sync_log`（DDL 并入 V20261203__quality_basic.sql），sync() 开始写"同步中"、完成回填耗时、失败独立事务回填    |
| `src/test/java/.../ProductQualityBasicMetricSyncServiceTest.java`                    | 新增                           | 点灯规则与格式化单测                                                                                                        |

## 风险 & 缓解

- `basic` 行 `target_value` 格式不受控 → 解析失败时该指标 status 置 null，不阻断整体同步。
- 项目量大时单批插入行数多 → 按项目分批 insert（每批 ≤ 500 行）。
- > 2026-12-17 增量：单批行数上限调整为 2000（2026-12-17 增量记录，见下）；安全看板接口失败（result 为空/非成功/data 为 null）抛业务异常并由 `finishFailed` 落失败日志，与效率通道一致。
- > 2026-12-17 检视修复增量：远程取数移出事务（`sync()` 去除 `@Transactional`，取数完成后由 `writeRows()` 经 `TransactionTemplate` 短事务分批落库），避免事务持有时长随社区规模线性增长、空闲占用数据库连接；社区汇总查询关闭 includeMetrics。详见增量记录末条。

## 跨仓影响

无（安全看板取数经本项目 `/common/detail` feign 自调用，不涉及外部仓）。

## 增量记录

> 2026-12-10 增量：`V20261203__quality_basic.sql` 追加 `pq_basic_metric` 两列：`update_by VARCHAR(64) DEFAULT NULL`、`update_time VARCHAR(20) DEFAULT NULL`（记录同步或人工维护该指标行的最后更新人与更新时间）。同步适配：`PqBasicMetric` 实体新增 `updateBy`/`updateTime` 字段，`buildRow` 写入 `system` 与当前时间，`batchInsertOrUpdate` 插入列包含两字段，且 `ON DUPLICATE KEY UPDATE` 追加 `update_by = values(update_by)`、`update_time = values(update_time)`，每次同步刷新最后更新人与更新时间。
>
> 请求日期行为补充说明：项目实际 HTTP 栈为 Spring Boot 4.1.3 + Jackson 3（`tools.jackson`，内置 java.time 支持）。JSON 中 `startDate`/`endDate` 传空字符串或纯空白字符串时，按 Jackson 3 默认空字符串 coercion 为 `null` 处理，等同缺省，服务端兜底取昨天；非 ISO-8601 格式（如 `12/01/2026`）会反序列化失败返回 400。
>
> 2026-12-17 增量：新增**工程安全运营看板** 12 个安全指标（LICENSE/COPYRIGHT/BRANCH_PROTECTION/CODE_REVIEW/BINARY_ARTIFACTS/WEBHOOKS/TOKEN_PERM/DANGEROUS_WF/CI_TESTS/PACKAGING/SECURITY_POLICY/VULNS，`project_id='basic'` 人工录入）的同步能力，并重构拆分方法。
>
> **取数通道**：新增 `infrastructure/client/ops/CommonDetailFeignClient`（`@FeignClient(name="openlibing-ops", contextId="commonDetailSelfClient")`，与效率通道同模式），两个方法均 `POST /common/detail`：① `querySecurityCommunitySummary`（category=security-community-summary）分页取全部社区 ID（includeMetrics=true）；② `querySecurityProjectList`（category=security-project-list，communityId 动态入参）逐社区分页取项目清单。startDate 动态入参、缺省当天（2026-12-18 调整，与效率通道缺省昨天的逻辑不同；仅设 startDate，与效率通道 endDate 逻辑独立）。分页大小固定 100（DetailReq pageSize 上限）。
>
> **Service 拆分**：`sync()` 只做编排——按指标编码集合 `EFFICIENCY_METRIC_CODES`（16 个）把 basic 定义拆为 `efficiencyDefs`/`securityDefs` 两类，分别调 `fetchEfficiencyRows()`（原 queryMain 翻页循环）与 `fetchSecurityRows()`（内部再拆 `fetchSecurityCommunityIds()`、`fetchSecurityProjectRows()`）；定义字段复制抽为 `copyDefinitionFields()` 供 `buildRow`/`buildSecurityRow` 复用。
>
> **安全指标行规则（buildSecurityRow）**：按项目行 `metrics[].metricCode` 匹配 securityDefs（未知编码记 warn 跳过）；`actual_value` 直接取 `score`（NA/暂缓/未扫描得分为空则不回填，去尾零）；`status` 直接映射 `light` 值（1 绿灯/2 黄灯/3 红灯/其他含 null 灰灯，**不重算**）；项目维度 `project_id=String.valueOf(projectId)`。
>
> **落库批次**：`BATCH_SIZE` 500 → 2000（单批 2000 行 × 18 列 ≈ 3.6 万占位符，低于 MySQL 65535 上限；报文约 1~2MB 低于默认 max_allowed_packet；落库往返减少 75%）。
>
> **recalculateStatus 安全指标规则**：人工恢复状态时不再返回 null——`>= 目标值 → 绿灯`、`< 目标值 → 红灯`（分支保护目标值 8 同样适用）；实际值缺失或无法解析 → 灰灯；目标值缺失 → 不点灯。新增 `SECURITY_METRIC_CODES` 集合承载 12 个编码。
>
> **涉及文件增补**：新增 `infrastructure/client/ops/CommonDetailFeignClient.java`、`src/test/java/.../ProductQualityBasicMetricSecuritySyncTest.java`（light 映射、安全行构建、效率+安全混合同步编排、安全指标重算规则 4 类用例）；`ProductQualityBasicMetricSyncLogTest` 构造器补 `CommonDetailFeignClient` mock。
>
> 2026-12-17 检视修复增量（代码评审两条意见落地，本文上文与 proposal.md 中 includeMetrics=true、"其余走 securityDefs 兜底"的描述以此为准）：
>
> **指标定义分流改为双集合显式判定**：原实现为 `EFFICIENCY_METRIC_CODES.contains(...) else securityDefs` 反向兜底，`SECURITY_METRIC_CODES` 声明后主代码与测试均无引用；当 basic 定义行出现 28 个既定编码之外的编码（录入拼错、未来新增编码未登记）时会被静默归入安全桶，随后在 `securityDefMap.get(metricCode)` 中永远匹配不到单元格，产生 0 行数据且无日志的漏同步（改造前旧逻辑 default 分支至少输出 warn）。现改为：效率集合命中 → `efficiencyDefs`；安全集合命中 → `securityDefs`；两集合之外 → 记 `Unrecognized basic metric code=..., skip metric sync` warn 并跳过，使失败从"完全静默"恢复为"有告警"。
>
> **事务边界收缩**：原 `sync()` 整体 `@Transactional`，安全通道取数为 `1 + 社区汇总分页数 + Σ(逐社区项目分页数)` 次串行 Feign 自调用，随社区数量线性增长，全程空闲持有数据库连接；叠加并发同步（定时任务 + 手动触发）时存在连接池与 Tomcat 工作线程被占满、其他请求超时的风险。现移除 `@Transactional`，全部远程取数在事务外执行；批量落库抽为 `writeRows(rows)`，经注入的 `TransactionTemplate`（与原 `@Transactional` 默认事务管理器一致，回滚语义不变）开启短事务分批执行 `batchInsertOrUpdate`；`finish()` 在落库短事务提交后独立提交，失败路径仍走 `finishFailed`（REQUIRES_NEW）。
>
> **社区汇总查询减负**：`fetchSecurityCommunityIds` 的 `includeMetrics` true → false，仅需 communityId 不再拉取未使用的指标单元格，减少无效载荷。
>
> **测试增补**：`ProductQualityBasicMetricSyncLogTest` 构造器补 `TransactionTemplate`（测试内以 mock `PlatformTransactionManager` 构建），新增 2 用例——① 未知编码定义被跳过且不触发安全看板取数（写入行仅含效率指标）；② LICENSE 定义正确分流到安全看板，且断言社区汇总请求 includeMetrics 非 true；`ProductQualityBasicMetricSecuritySyncTest` 构造器同步补 `TransactionTemplate`。验证：相关 4 个测试类 47 用例通过，spotless/checkstyle/spotbugs/pmd 全部通过。
>
> 2026-12-18 增量：**安全看板 startDate 缺省值调整为当天**。`sync()` 中安全通道不再复用效率通道的 `startDate`（缺省昨天），改为独立计算 `securityStartDate = req.getStartDate() != null ? req.getStartDate() : LocalDate.now()` 并传入 `fetchSecurityRows()`（内部社区汇总/项目清单查询沿用该值）；入参显式传入时两条通道均使用入参值。效率通道（`fetchEfficiencyRows`）缺省取昨天的逻辑保持不变。`fetchSecurityRows` Javadoc 中 startDate 参数说明同步更新为"缺省取当天"。
