# openlibing-ops AI Memory

本文档保存 `openlibing-ops` 代码仓可长期复用的 AI 开发规则。当前为初始版本，后续从需求 `archive.md` 中提炼。

## 仓库定位

`openlibing-ops` 负责 OpenLibing AI 能力的 Web 侧交互。后续系统级职责、页面边界、接口契约、权限控制和用户体验规范需在 `system_design/` 中逐步补齐。

## 稳定规则

- AI 开发前必须读取当前需求的 `design.md` 和 `task.md`。
- 涉及页面路由、权限、接口字段、用户可见交互时，必须在需求设计中说明影响范围。
- 前端需求完成后，必须在 `archive.md` 记录最终交互、验证方式、AI 错误和人工修正。

## 常见 AI 错误与规避

| 错误模式 | 规避规则 | 来源需求 |
| --- | --- | --- |
| 待补充 | 待补充 | 待补充 |
| **SQL 汇总 CTE 以 `sdi_repo_info` 起表导致 N 倍笛卡尔积**：项目下 N 行仓库，JOIN `sdi_version_pipeline_base_info`（M 行流水线）后 `SUM(可加项)` 不去重被 ×N（项目下仓库数），`COUNT(DISTINCT ...)` 反而正常去重，分子被放大 N 倍；`GROUP BY` 无法消除。MindIE 实测版本可用度 10%→80%+、P0 通过数 118→1062。 | ① 写库 SQL 与汇总接口 mapper 的 CTE 统一以"指标所在细粒度表"起表：版本/P0 都是流水线维度，起表应为 `sdi_version_pipeline_base_info`，**不要**先经 `sdi_repo_info`。② `open_source` 显式写死（如 `lead`）或透传 `#{req.openSource}`，**不要**通过 `JOIN sdi_repo_info` 隐式带出。③ 涉及多项目下"项目维度聚合"指标时，凡起表行数 ≠ 实际指标粒度行数都必须做"项目下推算 N"心算复核。 | feat-pr-dashboard-metrics（#38） |
| **排序白名单漏配导致前端排序无响应**：前端按字段名（如 `avgCheckDuration`）调排序接口，后端 `SORT_FIELD_MAPPING` 未配该字段，接口不报错但结果不排序。 | 新增/修改前端排序字段时必须**同步**检查后端 `*SortField`/`SORT_FIELD_MAPPING`/`ORDER_BY` 白名单；为排序字段新增单测（`testGetSortField_xxx`）作为最便宜的护栏。 | feat-pr-dashboard-metrics（#43） |
| **导入文件表头校验与数据解析各加载一次工作簿**：先用 `WorkbookFactory.create`（POI DOM）校验表头，再用 EasyExcel 全量解析同一文件，同一工作簿被解析两次，大文件时内存与耗时翻倍。 | 表头校验并入 EasyExcel 读取流程（`ReadListener.invokeHead`），一次读取同时完成表头校验与数据解析；POI 非受检异常（加密、非 OOXML、内容损坏）在读取边界统一转业务异常，且先识别并透传自身业务异常，避免被通用异常包装吞掉。 | feat-product-quality-assessment（评审整改） |
| **同步日志失败状态与业务同事务写入**：业务异常回滚时失败状态一并回滚，`qa_sync_log` 长期停留在"同步中"。 | `qa_sync_log` 的开始记录与失败回填使用 `REQUIRES_NEW` 独立事务（事务管理器 `mysqlDataSourceTransactionManager`）先行提交；成功回填随业务事务提交，业务未提交时不落完成状态。 | feat-product-quality-assessment（评审整改） |
