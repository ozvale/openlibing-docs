# 仓库级指标屏蔽（metric-skip）

## 需求背景

安全合规看板 18 个指标对所有仓库统一扫描、统一计分。部分仓库天然不具备某些指标的对象（文档仓无二进制制品、纯前端仓无 fuzz 目标等），这些指标会产生无意义分数，影响看板可读性与总分公平性。

业务希望用 GitCode 上的 YAML 声明「哪些仓库的哪些指标不需要扫描/计分」，页面展示「已屏蔽」与原因，且这些指标不参与分数计算。

## 功能描述

**做什么：**

- 新增 3 张 Doris 表：配置源、原始 YAML、解析结果，均只保留当前状态；
- 解析结果固定 5 字段：`repo_url`、`metric_code`、`source_url`、`reason`、`etl_time`；`repo_url` 取 `sdi_repo_info.repo_url` 原值；
- 新增 1 个 DS Python 任务：查配置表 → 拉取 YAML → 写 raw → 解析校验 → 写结果表；
- 解析阶段只校验仓库存在于 `sdi_repo_info`，**不校验仓库白名单**；不在白名单的仓库仍写 result，由看板读路径 join 白名单过滤；
- 看板读路径把命中指标显示为 `skipped` / `NA` / 原因，并从仓库、项目、社区、节点单元格计分中剔除；
- 配置变更仅通过 SQL 维护，不提供接口/页面。

**不做什么：**

- 不真正停止扫描，不改 dwi/dm 分数，不改 `dm_rd_efc_security_metric_conf`；
- 不保留历史解析批次；
- 不提供配置管理后台；
- 不再以 SeaTunnel 为主链路。

## 验收标准

- [x] 3 张表 DDL 可执行，配置源可增删改；
- [x] 单 Python 任务完成查配置、拉取、raw、解析、result；
- [ ] 单 URL 失败不影响其他来源，解析失败保留旧结果；
- [ ] 仓库详情显示「已屏蔽 + 原因 + NA」；矩阵 tooltip；抽屉展示原因与原始问题数据；
- [ ] 仓库/项目/社区/节点单元格分数剔除，全屏蔽显示已屏蔽；
- [ ] 历史日期用该日期前批次；
- [ ] 结果表为空时接口逐字段零回归；
- [x] 未修改 dwi/dm/扫描/metric_conf。

## 当前状态（2026-12-12）

- 3 张表已创建，使用 `V20261209__security_metric_skip.sql`（新建表，**未执行** `V20261212` 旧表迁移）；
- DS Python 单任务已执行成功；
- `dim_rd_efc_security_metric_skip` 已按新结构（`repo_url`）产出有效记录；
- `openlibing-examples` 不是有效仓库，未进入 `sdi_repo_info`，脚本按设计跳过；
- 页面端到端和结果为空零回归仍待验证。
- 2026-12-14 服务验证（`https://127.0.0.1:8098`）：`metric-conf`、`repo-matrix`、`repo-summary`、`repo-metric-detail`、`metric-detail`、`common/detail` 均返回 200；但 result 的 `repo_url`（`openlibing-docs.git`、`vulnerability-manager-platform-website.git`）与看板白名单仓库（`openlibing/docs.git` 等）不一致，导致 skip 当前未生效，需修正 YAML 仓库名/白名单。

## 影响范围

| 仓/系统              | 影响                                                |
| -------------------- | --------------------------------------------------- |
| `openlibing-ops`     | 新增 skip 模块、Mapper/XML 覆盖值、Service/Response |
| `openlibing-ops-web` | `skipped` 类型、单元格/指标表/抽屉展示              |
| `DolphinScheduler`   | 新增单 Python 任务                                  |
| Doris                | 新增 3 张表                                         |
| `openlibing-docs`    | proposal/design/tasks + 部署脚本归档                |
