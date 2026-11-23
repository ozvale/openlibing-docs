# 质量管理-质量评估模块实施计划

> 当前轮次仅交付设计和 SQL。用户明确要求不提交代码，因此不执行 commit、push、PR 或归档。后续编码按 Full 模式和 TDD 实施，开始前需再次确认实现范围。

**目标：** 建立质量评估的强类型数据模型、评估汇总和策划同步契约，为后续 `qualityassessment` 分层代码提供可验证基线。

**架构：** 字符串报告主键关联各原子项；`qa_assessment_summary` 统一保存结论和描述；定时任务与手动同步共用事务化 Domain 同步服务；业务表仅使用主键和普通索引。

**技术栈：** MySQL 8.0；后续使用 Java 21、Spring Boot、MyBatis、JUnit 5、Mockito、AssertJ 和 standalone MockMvc。

## 当前轮次：方案与 SQL

### Task 1：需求、边界和安全设计

- [x] 读取 Issue #378、质量策划 SQL/设计和当前分支。
- [x] 确认 Full 模式、独立表建模、包名、表前缀和本轮不编码。
- [x] 确认汇总表精简、结论/描述独立人工修改标识、字符串报告 ID、报告子表去除冗余里程碑字段、无业务唯一键及定时/手动同步。
- [x] 更新 proposal、design、threat-model 和 security-design。

### Task 2：DDL 重构

- [x] 将 `qa_report_item` 重构为 `qa_assessment_summary`，删除多余目录、自动/人工灯和全景字段。
- [x] 为所有结论/评价描述字段配置独立人工修改标识；四张同步表只保留 `conclusion` 与人工修改标识，不保留 `auto_conclusion` 和 `deleted`。
- [x] 报告主键及报告引用统一为 `VARCHAR(16)`；23 张报告子表不保存 `milestone_id`，仅报告主表、共享遗留问题和操作日志保留。
- [x] 删除所有业务唯一键（仅保留同步逐行表 `(report_id, source_id)` 唯一键），报告子表建立 `(report_id, deleted, id)` 等普通索引，四张同步表为 `(report_id, id)`。
- [x] 四张同步表去除 `_snapshot`，将 `snapshot_time` 改为 `sync_time`。
- [x] 保留三项质量策划字段调整及完整中文注释。

### Task 3：静态验证与交付

- [x] 校验 28 张表、必需字段、字符串报告 ID、里程碑、无业务唯一键和三项 ALTER。
- [x] 参考质量策划新增 `qa_basic_catalog`、`qa_report_catalog` 两张目录表。
- [x] 校验 14 张表的结论标识、11 张表的描述标识，以及四张同步表的 `conclusion` 单字段结构与人工修改标识。
- [x] 检查旧表名、旧字段和旧同步命名无残留，执行格式与工作区范围检查。
- [x] 汇总未实现代码和未执行真实 MySQL 的验证边界；不 commit、不 push。

## 后续轮次：代码实现（本轮不执行）

### Task 4：报告核心与固定目录

**文件：** `api/controller/qualityassessment`、`app/service/qualityassessment`、`domain/{model,mapper,service}/qualityassessment`、`resources/mapper/qualityassessment`。

- [ ] RED：覆盖报告 ID 格式和并发生成、默认名称、同里程碑应用层唯一、16 项初始化、逻辑删除和跨项目归属。
- [ ] GREEN：实现报告模型、Mapper、Domain/App Service 和 Controller。
- [ ] 验证里程碑行锁下的报告创建/改名，以及报告锁下的防重复初始化。
- [ ] 验证 `qa_basic_catalog` 初始化到 `qa_report_catalog` 的幂等复制，目录唯一性由应用层保证。

### Task 5：评估汇总与统一日志

- [ ] RED：覆盖 Go/Go With Risk/Redirect/Reset 卷积、空/全 Reset、Go 与 Reset 并存，以及结论和描述标识的独立人工修改、防覆盖和恢复。
- [ ] GREEN：实现 `qa_assessment_summary` 的结论/描述保存和卷积领域服务，分别依据 `conclusion_modify_flag`、`description_modify_flag` 处理。
- [ ] 验证修改或恢复其中一个字段不影响另一个字段；版本分析/措施结论恢复后为 Reset，里程碑灯与全景一致。

### Task 6：原子项明细

- [ ] RED：为每个独立表编写 Mapper 契约和 CRUD 测试，覆盖必填字段、分页、批量、`report_id + id` 记录定位、有效报告归属及结论/描述对应人工修改标识。
- [ ] GREEN：实现测试执行、遗留 ISSUE、关键需求、五类 DFX/资料、版本分析、措施和周边意见。
- [ ] 验证多行明细在无业务唯一键下正常写入，不开放任意表名或排序 SQL。

### Task 7：共享遗留问题

- [ ] RED：覆盖全局新增必填、评估项内三项必填、来源/提出阶段不可改、关联里程碑和上阶段顺序。
- [ ] GREEN：实现项目级 CRUD 与上阶段查询视图。
- [ ] 验证字符串 `source_report_id`、项目隔离及报告删除后的共享数据保留。

### Task 8：策划数据同步

- [ ] RED：覆盖四类来源统计、完成率边界、自动结论、有效 `conclusion`、来源新增/更新/消失/重现，以及结论和描述的独立人工字段保留。
- [ ] GREEN：实现统一 Domain 同步服务、定时任务和手动同步入口。
- [ ] 验证定时与手动同步在报告锁下串行，无唯一键时不产生重复来源或重复汇总行。
- [ ] 验证 `sync_time`、系统身份日志、同步失败回滚，以及两个修改标识互不影响；结论标识为 0 时按来源重新推导默认结论，为 1 时保留人工结论。

### Task 9：安全与完整回归

- [ ] 落实 SEC-1～SEC-10，覆盖匿名、伪造身份、IDOR、XSS、注入、分页/批量上限、定时任务权限和日志敏感字段。
- [ ] 运行定向测试、productquality/qualityassessment 回归、格式化、checkstyle、SpotBugs、PMD 和全量测试。
- [ ] 在真实 MySQL 测试环境执行 DDL 和事务集成验证，记录证据。

### Task 10：用户验收后交付

- [ ] 用户自测并明确确认完成后，才确认 PR 参数、关联 Issue 和 fork 源分支。
- [ ] 创建带 `ai-assisted` 标签的业务 PR；spec 不进入业务仓 PR。
- [ ] 业务 PR 完成或合入后，仅在用户明确触发时执行 Phase 5 归档。
