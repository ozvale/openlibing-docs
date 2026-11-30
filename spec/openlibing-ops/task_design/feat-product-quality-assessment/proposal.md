# 质量管理-质量评估模块需求提案

## 1. 需求来源

- 业务仓库：`openlibing/openlibing-ops`
- 业务 Issue：[#378 【蓝区】开源社区质量管理IT建设-质量评估](https://gitcode.com/openlibing/openlibing-ops/issues/378)
- 流程模式：Full
- 需求名称：`feat-product-quality-assessment`
- 当前开发分支：`yanhongbing_fork_01`

## 2. 本轮交付边界

本轮只完成方案设计、安全设计和 MySQL DDL，不实现 Controller、Service、Mapper、领域模型、MyBatis XML、定时任务、单元测试或前端，不执行数据库变更。用户明确要求保留本地变更，不 commit、不 push、不创建 PR。

后续业务代码在各标准分层下新建 `qualityassessment` 子包，与 `productquality` 平级，不新建非标准顶层目录：

```text
api/controller/qualityassessment
api/request/qualityassessment
api/response/qualityassessment
app/service/qualityassessment
domain/mapper/qualityassessment
domain/model/qualityassessment
domain/service/qualityassessment
resources/mapper/qualityassessment
```

## 3. 目标

1. 支持同一里程碑创建多份报告，报告 ID 使用 `QA + yyyyMMdd + 编号` 的 `VARCHAR(16)` 格式，报告名称可修改、可逻辑删除。
2. 使用 `qa_basic_catalog`、`qa_report_catalog` 保存质量评估基础目录和报告原子项目录，使用 `qa_assessment_summary` 统一保存各评估项和全景的结论、描述及两个独立人工修改标识。
3. `qa_report.milestone_id` 作为报告里程碑归属的唯一权威来源，报告子表只保存 `report_id` 并使用普通索引支持查询，不创建业务唯一键。
4. 支持明细结论自动卷积、人工修改及恢复；`conclusion_modify_flag` 和 `description_modify_flag` 分别防止人工结论、人工描述被自动计算或同步覆盖。
5. 通过定时任务和手动同步，从质量策划获取质量目标、质量要求、交付件和度量指标数据，保留人工结论与评价描述。
6. 建立项目内共享遗留问题，支持上阶段查询和来源追溯。
7. 通过统一操作日志保存变更前后数据，保证可追溯性。
8. 同步质量策划三项字段契约：目标达成情况、交付件完成状态和度量指标底线值。

## 4. 范围

### 4.1 本轮包含

- `proposal.md`、`design.md`、`tasks.md`、威胁模型和安全设计。
- `V20261118__quality_assessment.sql`：28 张 `qa_` 表及三项 `pq_` 表结构调整。
- 汇总表精简、字符串报告 ID、里程碑字段、普通索引和同步表命名调整。
- SQL 静态检查、文档一致性和工作区范围检查。

### 4.2 本轮不包含

- 所有 Java、MyBatis XML 和测试代码。
- 定时任务和手动同步接口的代码实现，本轮只给出设计约束。
- API DTO、前端、导入导出和外部 ISSUE 平台集成。
- 真实 MySQL 执行、数据迁移、性能压测和 beta/生产发布。
- 代码提交、推送、PR 和最终归档。

## 5. 关键业务决策

1. 每个评估项使用独立强类型表，表前缀为 `qa_`，不采用共享明细表加 JSON 的通用模型。
2. `qa_report_item` 改为 `qa_assessment_summary`（表注释“评估结论和描述汇总表-质量评估全景”），在 `item_code/conclusion/conclusion_modify_flag/description_html/description_modify_flag` 基础上增加 `item_name/category_code/category_name` 三个展示字段，及必要归属、审计和删除字段。
3. 报告主键与报告外键统一为 `VARCHAR(16)`；23 张报告子表不冗余保存 `milestone_id`，通过有效报告取得项目和里程碑归属。共享遗留问题及操作日志按业务与审计需要保留该字段。
4. 所有业务表不创建唯一键。报告名称、固定汇总项、同步来源和单记录资源的唯一性由应用事务及行锁保证。
5. 明细结论使用 `Go / Go With Risk / Redirect / Reset`，汇总结论同样使用 `Go / Go With Risk / Redirect / Reset`。
6. 自动卷积优先级为 Redirect、Go With Risk、Go、Reset；空列表和全 `Reset` 为 Reset，Go 与 Reset 并存为 Go。
7. 所有包含评估结论的业务表记录 `conclusion_modify_flag`，包含评价描述的业务表记录 `description_modify_flag`。修改和恢复均按字段独立处理；版本 ISSUE 分析和措施闭环结论默认 Reset。
8. 四张策划同步表只保留 `conclusion` 一个结论字段：未人工修改时按来源推导默认值，人工修改（标识为 1）时保留人工结论；来源消失时直接物理删除，不使用 `deleted` 软删除。
9. 四张策划数据表命名为 `qa_quality_objective/qa_quality_requirement/qa_deliverable/qa_metric`，使用 `sync_time`，支持定时和手动同步。
10. 遗留问题在项目内共享，记录提出阶段里程碑；来源固定为手工录入，不记录来源报告与评估项。
11. 默认报告名为 `项目名称-里程碑名称-质量评估报告-yyyyMMddHHmmss`；目录展示统一为“周边评估意见”。

## 6. 本轮验收标准

- [x] 设计覆盖 Issue #378 及后续确认的结构调整。
- [x] DDL 恰好新增 28 张 `qa_` 表（含基础目录和里程碑原子项目录），无业务唯一键，包含必要主键、普通索引、逻辑删除（四张策划同步表除外）和中文注释；仅报告主表、目录表、共享遗留问题和操作日志保留 `milestone_id`。
- [x] `qa_assessment_summary` 字段精简并包含结论、描述两个独立人工修改标识，所有报告引用为 `VARCHAR(16)`。
- [x] 14 张涉及评估结论或评价描述的表均配置对应标识；四张同步表只保留 `conclusion`，不保留 `auto_conclusion`，且不使用 `deleted` 软删除。
- [x] 四张策划数据表无 `_snapshot` 命名，使用 `sync_time`，设计包含定时和手动同步。
- [x] DDL 包含三项质量策划字段调整，未新增或修改 Java/MyBatis 代码。
- [x] 静态检查通过，未声称已在真实 MySQL 执行；所有修改未 commit、push 或创建 PR。
