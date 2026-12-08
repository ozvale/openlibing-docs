# 质量管理-质量评估模块技术设计

## 0. 本轮结构调整（2026-11-18）

按最新确认意见，在 Issue #378 基础上执行以下结构调整：

1. 评估结论和描述汇总表定名为 `qa_assessment_summary`（表注释“评估结论和描述汇总表-质量评估全景”），在结论、描述、两个独立人工修改标识和必要归属/审计字段基础上，补充 `item_name`、`category_code`、`category_name` 三个展示字段。
2. 报告主键及所有报告外键统一为 `VARCHAR(16)`，格式为 `QA + yyyyMMdd + 编号`，例如 `QA20261118000001`。
3. `qa_report.milestone_id` 作为报告关联质量策划里程碑的唯一权威来源，23 张报告子表不再冗余保存该字段；里程碑原子项目录、共享遗留问题和操作日志按独立归属及审计需要保留。除同步逐行表 `qa_quality_objective`、`qa_metric` 的 `(report_id, source_id)` 唯一键外，业务表不创建其他唯一键，仅保留主键和普通索引。
4. 四张策划数据表去掉 `_snapshot` 命名和“快照”语义，改为定时任务与手动同步共用的数据同步模型，`sync_time` 记录最近同步时间。
5. 评估结论与评价描述分别使用 `conclusion_modify_flag`、`description_modify_flag` 记录人工修改状态。四张同步表只保留 `conclusion` 一个结论字段：未人工修改时按来源推导默认值，人工修改后保留人工值；四张同步表不使用 `deleted` 逻辑删除，来源已删除时直接物理删除目标记录。
6. 本轮仍只修改设计和 SQL，不实现 Java/MyBatis 代码，不提交。

### 0.1 2026-11-24 增量调整

1. `qa_assessment_summary` 新增排序字段 `sort_no`，查询统一按 `report_id + sort_no + id` 升序，保证同一报告内评估项展示顺序稳定。
2. 排序号由 `QaItemCodeConstants.SORT_NO` 维护并随汇总写入落库，15 个原子评估项依次为 1～15，目录级编码默认 0；存量环境需由 DBA 执行增量 DDL 新增列并按 `item_code` 回填。

### 0.2 2026-12-08 增量调整

1. 参照 `pq_metric_plan.custom_flag`，14 张指标/评估项业务表统一增加 `custom_flag TINYINT NOT NULL DEFAULT 1`（是否自定义：0-否（同步或初始化维护），1-是（默认值），实体字段 `customFlag`），评估侧覆盖 `qa_metric`、`qa_quality_objective`、`qa_test_execution_metric`、`qa_residual_issue_metric`、`qa_key_requirement_assessment`、`qa_assessment_summary` 及 5 张 DFX/资料评估表，策划侧覆盖 `pq_basic_metric`、`pq_quality_objective`、`pq_feature_plan`；SQL 追加于 `V20261203__quality_basic.sql`。
2. 字段语义：同步或初始化产出的行写 `0`（含 `QaAssessmentItemInitService` 初始化、`QaConclusionConvolutionService` 卷积产出的 summary），人工新增写 `1`，更新保留原值（前端不传该字段，服务端维护）；各 `Resp` 暂未透出 `customFlag`。

## 1. 设计依据与现状约束

- 需求：Issue [#378](https://gitcode.com/openlibing/openlibing-ops/issues/378)及本轮用户确认的结构调整。
- 技术基线：Java 21、Spring Boot、MyBatis、MySQL 8.0，复用 `Result<T>`、`PageResult<T>` 和质量管理既有 token-only 身份与权限链路。
- 持久化沿用质量策划风格：`project_id INT`、`milestone_id BIGINT UNSIGNED`、审计时间 `VARCHAR(20)`、InnoDB、utf8mb4、逻辑删除（四张策划同步表除外），不新增外键。
- 后续代码严格落在既有四层的 `qualityassessment` 子包，与 `productquality` 平级。
- Mapper 显式使用 `openlibing_quality` 库名前缀和参数绑定；报告子表按 `report_id + id` 定位记录（含 `deleted` 字段的表附加 `deleted=0`），并通过有效 `qa_report` 确认项目、里程碑归属和未删除状态。

## 2. 总体模型

采用“评估目录 + 报告主表 + 评估结论和描述汇总 + 独立强类型明细 + 策划同步数据 + 项目级遗留问题 + 统一操作日志”。28 张表不使用共享明细表或 JSON 承载 Issue 已明确的结构化字段；除同步逐行表用于批量幂等写入的 `(report_id, source_id)` 唯一键外，不设置其他业务唯一键。

### 2.1 评估目录与汇总表

评估目录参考质量策划的 `pq_basic_catalog`/`pq_milestone_catalog` 建模：

- `qa_basic_catalog` 保存质量评估基础目录，`catalog_en_name` 与固定评估项编码 `item_code` 一致，`catalog_level=0` 为左侧大类目录，`1～3` 为右侧评估项目录。固定编码统一由后端枚举 `QaItemCodeConstants` 维护：每个枚举项同时包含 ITEM_CODE（`getItemCode()`）、MODULE_NAME（`getModuleName()`）和排序号 SORT_NO（`getSortNo()`），编码、名称与排序成对查阅，前端不再传入。
- `qa_report_catalog` 保存质量评估报告对应的原子项目录，冗余 `catalog_id`、`parent_id`、中英文名称、层级和排序，`catalog_level` 从 1 开始，0 级左侧目录不落库。
- 两张目录表不创建唯一键，目录唯一性和初始化幂等由应用事务在里程碑行锁内保证。

报告创建时初始化 16 条 `qa_assessment_summary`（15 个原子评估项 + 评估全景自身），结论统一为 `Reset`，已存在的评估项不重复写入。`item_code` 取自 `qa_report_catalog.catalog_en_name`；汇总表冗余保存 `item_name`（固定评估项名称）、所属大类 `category_code`/`category_name` 和排序号 `sort_no`，供“评估结论和描述汇总表-质量评估全景”直接按大类展示，不再重复保存层级。`sort_no` 由 `QaItemCodeConstants.getSortNo()` 在写入汇总时落库，查询统一按 `report_id + sort_no + id` 升序，保证同一报告内评估项展示顺序稳定。大类与评估项对应关系由 `QaItemCodeConstants` 维护：测试执行完成、遗留ISSUE问题归属关键质量目标；关键需求评估、DFX-可靠性/性能/网络安全/兼容性、资料归属产品包结果质量；版本ISSUE分析归属关键过程控制；质量目标达成情况、质量要求通过情况、交付件完成情况、度量指标达成情况、措施闭环情况归属策划任务闭环；周边评估意见归属周边评估意见。各业务模块读写汇总时统一引用 `QaItemCodeConstants` 枚举项，不从请求参数获取。

| sort_no | item_code                           | 大类           | 评估项                     |
| ------- | ----------------------------------- | -------------- | -------------------------- |
| 0       | assessment_panorama_item            | 评估全景       | 评估全景（不纳入固定排序） |
| 1       | test_execution_completed            | 关键质量目标   | 测试执行完成               |
| 2       | outstanding_issue_problem           | 关键质量目标   | 遗留ISSUE问题              |
| 3       | key_req_assessment                  | 产品包结果质量 | 关键需求评估               |
| 4       | dfx_reliability                     | 产品包结果质量 | DFX-可靠性                 |
| 5       | dfx_performance                     | 产品包结果质量 | DFX-性能                   |
| 6       | dfx_network_security                | 产品包结果质量 | DFX-网络安全               |
| 7       | dfx_compatibility                   | 产品包结果质量 | DFX-兼容性                 |
| 8       | material                            | 产品包结果质量 | 资料                       |
| 9       | version_issue_analysis              | 关键过程控制   | 版本ISSUE分析              |
| 10      | quality_target_achieved_status      | 策划任务闭环   | 质量目标达成情况           |
| 11      | quality_req_pass_status             | 策划任务闭环   | 质量要求通过情况           |
| 12      | deliverable_completed_status        | 策划任务闭环   | 交付件完成情况             |
| 13      | metric_target_achieved_status       | 策划任务闭环   | 度量指标达成情况           |
| 14      | measure_close_status                | 策划任务闭环   | 措施闭环情况               |
| 15      | surrounding_assessment_opinion_item | 周边评估意见   | 周边评估意见               |

“上阶段遗留问题”是项目共享数据的查询视图，不初始化为汇总项。里程碑展示的灯取当前报告评估全景（`assessment_panorama_item`）的 `conclusion`，该结论自动卷积时与 `qa_report.conclusion` 保持同步。

### 2.2 表清单

| 分类       | 表                                                          | 用途                                                           |
| ---------- | ----------------------------------------------------------- | -------------------------------------------------------------- |
| 目录       | qa_basic_catalog                                            | 质量评估基础目录（左大类、右评估项）                           |
| 目录       | qa_report_catalog                                           | 报告对应的原子项目录                                           |
| 核心       | qa_report                                                   | 报告归属、名称和逻辑删除                                       |
| 核心       | qa_assessment_summary                                       | 各评估项及全景的结论、描述和人工修改标识                       |
| 核心       | qa_residual_issue                                           | 项目内共享遗留问题                                             |
| 核心       | qa_operation_log                                            | 所有业务资源的统一变更日志                                     |
| 核心       | qa_sync_log                                                 | 各模块同步执行日志（模块、报告、起止时间、耗时、状态、同步人） |
| 测试       | qa_test_execution_metric / qa_test_execution_case           | 指标及未执行/未通过用例                                        |
| 遗留 ISSUE | qa_residual_issue_metric / qa_residual_issue_impact         | 指标及影响评估                                                 |
| 关键需求   | qa_key_requirement_assessment                               | 关键需求质量评估                                               |
| 可靠性     | qa_reliability_assessment / qa_reliability_issue_impact     | 评估项及 ISSUE 影响                                            |
| 性能       | qa_performance_assessment / qa_performance_issue_impact     | 评估项及 ISSUE 影响                                            |
| 安全       | qa_security_assessment / qa_security_issue_impact           | 评估项及 ISSUE 影响                                            |
| 兼容性     | qa_compatibility_assessment / qa_compatibility_issue_impact | 评估项及 ISSUE 影响                                            |
| 资料       | qa_documentation_assessment / qa_documentation_issue_impact | 评估项及 ISSUE 影响                                            |
| 版本分析   | qa_version_issue_analysis                                   | 富文本分析详情                                                 |
| 策划同步   | qa_quality_objective                                        | 质量目标逐行数据                                               |
| 策划同步   | qa_quality_requirement                                      | 质量要求汇总数据                                               |
| 策划同步   | qa_deliverable                                              | 交付件汇总数据                                                 |
| 策划同步   | qa_metric                                                   | 度量指标逐行数据                                               |
| 措施       | qa_action_closure                                           | 措施闭环列表                                                   |
| 意见       | qa_stakeholder_opinion                                      | 周边评估意见列表                                               |

## 3. 通用主键、归属和索引

### 3.1 报告 ID

- `qa_report.report_id` 为字符串主键，所有子表的 `report_id` 和日志 `report_id` 均为 `VARCHAR(16)`。
- 格式为 `QA` + 8 位日期 + 1～6 位编号，完整示例 `QA20261118000001`。应用层按 `^QA[0-9]{8}[0-9]{1,6}$` 校验，客户端不能自行指定。
- 编号生成必须保证并发安全，主键冲突时重新生成，不能通过格式化日期猜测访问权限。
- `qa_operation_log.resource_id` 使用 `VARCHAR(64)`，兼容字符串报告 ID 和数值原子项 ID。

### 3.2 里程碑与逻辑删除

- `qa_report.milestone_id` 是报告与质量策划里程碑对应关系的唯一权威来源，创建后不可修改；客户端不能通过子表请求改变该归属。
- 23 张报告子表只保存 `report_id`，不重复保存 `milestone_id`。读写时通过报告主键取得项目、里程碑和有效状态，避免子表与报告的里程碑不一致。
- 共享遗留问题同时保存关联 `milestone_id` 与不可变的 `proposed_milestone_id`；前者用于独立业务关联，后者用于上阶段查询。操作日志保留操作发生时的 `milestone_id` 作为审计上下文。
- 除日志和四张策划同步表外，业务表统一使用 `deleted` 逻辑删除。报告删除时在同一事务内清理该报告下全部原子项数据：报告主表与含 `deleted` 字段的业务表执行逻辑删除，无 `deleted` 字段的原子项目录 `qa_report_catalog` 和四张策划同步表执行物理删除；操作日志与项目级共享遗留问题保留。四张策划同步表数据完全由质量策划同步维护，来源消失时直接物理删除，不保留软删除记录。
- 报告子表普通索引以 `(report_id, deleted, id)` 为主，四张策划同步表为 `(report_id, id)`；同步逐行表 `qa_quality_objective`、`qa_metric` 在 `(report_id, source_id)` 上建立唯一键，用于批量 upsert 去重。按里程碑查询子表时先确定报告集合或关联报告主表。

### 3.3 唯一键与并发约束

DDL 保留主键；仅同步逐行表 `qa_quality_objective`、`qa_metric` 创建 `(report_id, source_id)` 唯一键，用于批量 upsert 幂等写入。其他唯一性约束由应用事务保证：

1. 报告名称在里程碑内对有效报告唯一：创建/改名时锁定里程碑，再检查同名有效报告。
2. 每个报告初始化 16 个固定 `item_code`：锁定报告后初始化和校验，防止重复初始化。
3. 逐行同步数据按 `(report_id, source_id)` 唯一键批量 upsert，重复同步不会产生重复记录；汇总数据每个报告一条有效记录：同步时锁定报告，避免定时任务和手动同步并发插入。
4. 版本分析每报告一条有效记录，由应用在同一报告锁内维护。

唯一键只覆盖同步来源匹配；其他普通索引只用于查询，不被描述为数据库唯一性保证。

## 4. 报告与评估汇总

### 4.1 报告生命周期

1. 创建前校验里程碑存在；无里程碑时提示先前往质量策划维护。
2. 默认报告名为 `项目名称-里程碑名称-质量评估报告-yyyyMMddHHmmss`，也支持只填名称；服务端从里程碑绑定项目、里程碑和审计字段。
3. 创建报告与初始化 16 条 `qa_assessment_summary` 在同一事务；报告删除时在同一事务内清理该报告下全部原子项数据（含 `deleted` 字段的表逻辑删除，目录与策划同步表物理删除），操作日志与项目级共享遗留问题保留。
4. 列表返回报告名称、创建人、创建时间，按创建时间和 `report_id` 稳定排序分页。

### 4.2 汇总字段与独立人工修改标识

`qa_assessment_summary` 保存：`id/report_id/item_code/item_name/category_code/category_name/sort_no/conclusion/conclusion_modify_flag/description_html/description_modify_flag`、创建/更新审计字段和 `deleted`。

- `sort_no` 为评估项排序号，取值 1～15（见 2.1 映射表），目录级编码默认 0；汇总查询按 `report_id + sort_no + id` 升序。已有环境需由 DBA 执行增量 DDL 新增列、调整 `(report_id, deleted, sort_no, id)` 索引并按 `item_code` 回填排序号。
- `conclusion` 为 `Go/Go With Risk/Redirect/Reset`，`description_html` 为评估项整体描述，同时供评估全景展示，不再保存独立全景覆盖字段。
- `conclusion_modify_flag=0` 时，系统可根据明细卷积或同步结果更新结论；为 `1` 时，自动计算和同步不得覆盖结论。
- `description_modify_flag=0` 时，系统可按业务模板维护描述；为 `1` 时，自动计算和同步不得覆盖描述。
- 人工修改哪个字段就只将对应标识置为 `1`，另一个字段及其标识保持不变，不能因结论人工修改而停止描述同步，反之亦然。
- 恢复结论时仅将 `conclusion_modify_flag` 置为 `0` 并在同一事务内重新计算结论；恢复描述时仅将 `description_modify_flag` 置为 `0` 并恢复系统默认描述或空值。两种恢复互不影响，均不恢复已删除的人工文本。
- 版本 ISSUE 分析和措施闭环的结论默认 Reset，只能由人工修改；恢复结论后回到 Reset。
- `OVERVIEW` 在其他汇总项上卷积。`OVERVIEW.conclusion_modify_flag=1` 时不自动卷积结论，恢复为 0 后重新计算；描述是否自动维护由 `description_modify_flag` 独立决定。

### 4.3 卷积规则

| 输入                                   | 自动结论               |
| -------------------------------------- | ---------------------- |
| 任一有效明细为 Redirect                | Redirect               |
| 无 Redirect，任一 Go With Risk         | Go With Risk           |
| 无 Redirect/Go With Risk，至少一个 Go  | Go（允许同时有 Reset） |
| 无数据、全部 Reset、全部未评估或全部灰 | Reset                  |

普通明细的可空结论表示未评估；`Reset` 表示未评估或无需评估，不参与风险卷积。

### 4.4 报告整体评估结论

1. `qa_report.conclusion` 记录整个报告的点灯情况，取值同为 `Go/Go With Risk/Redirect/Reset`，默认 `Reset`，由服务端自动维护，不提供人工修改入口。
2. 计算方式：按 `report_id` 查询 `qa_assessment_summary` 中**除评估全景（`assessment_panorama_item`）自身外**的全部有效记录的 `conclusion`，复用 4.3 的卷积规则得到报告整体结论，并写回 `qa_report.conclusion`；同时把该结论同步写入评估全景（`assessment_panorama_item`）汇总记录（不存在时自动创建，人工修改过的保持人工结论），保证 `qa_report` 与 `qa_assessment_summary` 两张表点灯一致。
3. 触发时机：
   - 新增报告：报告入库后先初始化全部评估项汇总，再同步质量策划四张表并刷新对应评估项灯色，最后汇总已落库的评估项结论卷积一次。
   - 各模块结果录入、修改、删除及手动同步：评估项结论卷积完成后立即联动刷新报告整体结论。
   - 人工修改评估项结论/描述：更新汇总后立即重新卷积报告整体结论。
   - 定时任务同步：以系统身份（`SYSTEM`）执行时，各模块只卷积评估项结论，不逐模块刷新报告结论；待该报告下全部模块同步完成后，由定时任务统一调用报告卷积一次。
4. 判定依据是入参 `operator` 是否为系统身份，避免定时任务在多模块执行过程中产生中间态报告结论。

## 5. 原子项明细

- 测试执行和遗留 ISSUE 均包含指标表，字段为指标/数据名称、目标值、实际值、评估结论、原因说明及备案信息；指标名称必填。
- 测试执行用例表字段为用例编号、名称、类型、级别、执行结果、备注，用例编号必填。
- 遗留 ISSUE 影响表字段为 ISSUE、问题描述、优先级、状态、是否遗留、CCB 意见、影响评估、措施及计划，ISSUE 必填。
- 关键需求表对应类别、需求描述、质量评估、规划指标、达成指标、落地情况、评估结论、评价描述。
- 五类 DFX/资料评估表均包含评估项、评估内容、评估结论、评价描述与应用场景。对应 ISSUE 影响表包含 ISSUE、问题描述、优先级、状态、结果影响、原因分析。
- 措施闭环包含措施描述、状态、问题/风险描述、影响、措施及计划、责任人，措施描述必填，不参与自动卷积。
- 周边评估意见包含社区角色、内部对应角色、代表、评估结论、评估意见，社区角色必填。

上述 9 张包含 `conclusion` 的普通明细表均增加 `conclusion_modify_flag`。关键需求及五类 DFX/资料评估表还包含 `evaluation_description`，同时增加 `description_modify_flag`；测试/遗留 ISSUE 指标的 `reason_record` 和周边评估意见的 `evaluation_opinion` 不属于评价描述字段，不增加描述标识。人工修改结论或评价描述时，仅设置对应标识。

所有列表使用独立表和 Mapper，新增、修改、删除均按 `report_id + id` 定位记录（含 `deleted` 字段的表附加 `deleted=0`），并校验有效报告的项目和里程碑归属；分页最大 200，固定 `id DESC`。子表写入不接收客户端提交的 `milestone_id`。

## 6. 策划数据同步

### 6.1 同步来源

| 目标表                 | 来源                                             | 主要数据                                                   |
| ---------------------- | ------------------------------------------------ | ---------------------------------------------------------- |
| qa_quality_objective   | `pq_quality_objective`，同项目同里程碑且未删除   | 质量目标、验收标准、关联指标、目标值、实际值、目标达成情况 |
| qa_quality_requirement | `pq_quality_requirement`，同项目同里程碑且未删除 | 总数及各完成状态数量、完成率                               |
| qa_deliverable         | `pq_deliverable_plan`，同项目同里程碑且未删除    | 总数、已完成、未完成、完成率                               |
| qa_metric              | `pq_metric_plan`，同项目同里程碑且未删除         | 指标、目标值、底线值、实际值、状态                         |

完成率按百分比保存 `DECIMAL(5,2)`，四舍五入保留两位；总数为 0 时完成率为 `NULL`，默认结论为灰。

### 6.2 定时与手动同步

1. 后续设计并实现定时任务和用户手动同步入口，两者调用同一个 Domain 同步服务。当前轮次不实现任务代码。
2. 同步事务先锁定有效报告，再读取同项目同里程碑来源，防止定时与手动同步并发重复插入。
3. 逐行数据以 `(report_id, source_id)` 唯一键匹配：同步前先批量查询本报告已有记录，在 Java 中按 `conclusion_modify_flag`、`description_modify_flag` 判断：标识为 `1`（人工修改）时保留原 `conclusion` / `evaluation_description` 与标识；标识为 `0` 时 `conclusion` 按最新来源重新推导默认值、`evaluation_description` 置空。来源字段、来源更新时间和 `sync_time` 每次覆盖，创建审计字段不变。
4. 全部来源数据一次性批量 upsert（`insert ... on duplicate key update`）：来源不存在则新增，已存在则更新；duplicate 分支直接写入 Java 已计算好的 `conclusion`、`evaluation_description`，不再使用 `if` 条件判断，且不覆盖两个修改标识。同步与人工修改都先锁定同一报告行，串行执行，避免人工修改被同步覆盖。质量策划中已删除的来源，先在 Java 端比对已有记录与本次来源，得到需要删除的记录 ID，再按 `report_id + id in (...)` 一次物理删除，不使用 `not in` 子查询；没有需要删除的记录时不执行删除 SQL。同步不记录逐条新旧数据日志，避免定时任务产生大量日志。
5. 四张同步表只保留 `conclusion` 一个结论字段，默认值由应用按来源推导；`qa_assessment_summary` 按 `conclusion_modify_flag` 决定是否更新有效 `conclusion`，按 `description_modify_flag` 决定是否维护评价描述。
6. 同步完成后，分别处理汇总行的两个标识：仅重算 `conclusion_modify_flag=0` 的结论，仅维护 `description_modify_flag=0` 的描述，不能因其中一个字段为人工修改而跳过另一个字段。
7. 来源读取或目标写入任一步失败，整次同步回滚。每次同步写入一条 `qa_sync_log`（状态 0-同步中 / 1-同步完成 / 2-失败），同步日志使用 MySQL 独立事务（`REQUIRES_NEW`，事务管理器 `mysqlDataSourceTransactionManager`）：开始记录与失败回填各自先行提交，业务回滚时失败状态仍可落库；成功回填跟随业务事务提交。`item_code`、`module_name` 统一取自 `QaItemCodeConstants` 枚举项的 `getItemCode()`、`getModuleName()`。定时任务使用服务端系统身份，手动同步使用当前 token 用户。
8. 每次同步固定执行 1 条批量查询 + 1 条批量 upsert，仅当存在来源已删除的记录时再执行 1 条按 ID 批量物理删除 SQL，数据库交互次数与来源数量无关。

### 6.3 默认结论规则

未人工修改评估结论时，按来源推导默认结论：

- 质量目标：正常→Go，中风险→Go With Risk，高风险→Redirect，其他→Reset。
- 质量要求：总数为 0→Reset。完成率 100% 时，存在不通过→Redirect，否则存在风险通过→Go With Risk，否则→Go；完成率 `[80%,100%)` 时，存在不通过→Redirect，否则→Go With Risk；低于 80%→Redirect。
- 交付件：总数为 0→Reset；100%→Go；`[90%,100%)`→Go With Risk；低于 90%→Redirect。
- 度量指标：绿灯→Go，黄灯→Go With Risk，红灯→Redirect，灰灯或其他→Reset。

## 7. 遗留问题共享模型

`qa_residual_issue` 以 `project_id` 为共享边界，不直接依附单一报告或评估项。`source_type` / `source_name` 由前端传入（为空时兜底为 `MANUAL` / `手工录入`），`proposed_milestone_id` 为提出阶段里程碑，创建后不可修改。

- 全局入口新增时，除进展说明外的 Issue 必填字段均校验。
- 新增时提出人、提出阶段里程碑与来源信息由前端传入，来源类型仅允许 `MANUAL` / `QUALITY_EVALUATION`，状态默认打开。
- 上阶段查询当前项目内提出阶段早于当前报告里程碑的所有未删除记录。里程碑顺序按 `(planned_time, id)`，无法比较时返回明确错误。
- 报告删除不删除共享遗留问题。

## 8. 操作日志与后续实现约束

`qa_operation_log` 保存 `project_id/report_id/milestone_id/resource_type/resource_id/operation_type/old_data/new_data/update_by/update_time`。人工修改仍写入模块日志表（如质量目标的 `qa_quality_objective_log`）；同步不逐条记录新旧数据，统一记录到 `qa_sync_log`（`item_code`、`module_name`、`report_id`、`sync_start_time`、`sync_end_time`、`duration_seconds`、`sync_status`、`sync_by`）。业务写入与其日志写入同一事务；`qa_sync_log` 的开始记录与失败回填使用独立事务（`REQUIRES_NEW`）先行提交，保证业务事务回滚时失败状态仍可落库，成功回填随业务事务提交。日志不记录 token、Cookie、完整 HTTP 报文或数据库凭证。

1. Controller 使用强类型 DTO，评估项编码 `itemCode` 由后端枚举 `QaItemCodeConstants` 统一维护（`getItemCode()`）。模块内专有接口（如测试执行完成指标接口）由后端固定编码，前端不传入；面向所有原子项共用的整体评估结论和评价描述接口（`QaAssessmentSummaryController`）例外，必须由前端传入 `itemCode` 区分原子项，后端校验其属于 `QaItemCodeConstants` 后才使用。不接收表名、排序 SQL、可信归属字段或客户端生成的报告 ID。
2. App Service 负责 token 用户、权限、报告归属和事务；Domain Service 负责卷积、同步、CRUD 和统一日志。
3. 定时任务复用同一 Domain 同步服务，不能绕过归属校验、报告锁和同步日志。
4. 后续 TDD 覆盖报告 ID 格式、唯一键下的批量幂等同步、结论与描述标识的独立防覆盖和恢复、同步表有效结论、报告里程碑不可变、子表归属校验、跨项目 IDOR 和同步事务。
5. 本轮不创建上述类或 XML；详细任务见 `tasks.md`。
6. 评估结论常量 `Go`/`Go With Risk`/`Redirect`/`Reset` 统一定义在 `infrastructure/constants/QaConclusionConstants`，各 Domain Service 通过静态导入引用，避免多文件重复定义；模块级默认结论为 `Reset`。
7. 质量目标、质量要求、交付件、度量指标四类模块均提供「恢复默认点灯」接口（`POST .../reset-conclusion?reportId=...&id=...`）：按 `reportId + id` 定位单条记录，仅在该记录 `conclusion_modify_flag=1` 时，按来源数据（达成情况/完成情况/来源灯色）重新推导自动结论并清除人工标记，评价描述保持不变，仅影响该条记录并记录模块日志、刷新评估项灯色；记录不存在或未人工修改时返回 0。
8. 面向全部原子项的整体评估结论和评价描述接口（`QaAssessmentSummaryController`）统一提供查询（`GET /summaries/detail`）、人工修改（`POST /summaries/update`）与回退（`POST /summaries/revert`）。回退仅在该原子项 `conclusion_modify_flag=1` 时执行：按该评估项明细结论重新卷积整体结论并清除人工修改标识，保留人工评价描述，写入 `qa_operation_log`；未人工修改或并发冲突时返回参数错误。回退后同步刷新 `qa_report.conclusion`。无明细来源的评估项（版本ISSUE分析、措施闭环情况等）回退结果为 `Reset`。
