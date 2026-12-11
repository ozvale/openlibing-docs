# clean-redundant-log 归档

> 关联 Issue：https://gitcode.com/openlibing/openlibing-cicd/issues/573
> 业务 PR：https://gitcode.com/openlibing/openlibing-cicd/merge_requests/727（重建 PR；截至 2026-12-10 21:24 快照 head a9ac393b，21 commit；原 PR 725 已关闭）
> 分支：clean-redundant-log-573（基线 master 0d14df3）

## 交付总结

两类冗余清理，一套判定哲学（删除前证明信息/功能无损，证据不足则保留）：

- **日志（5f4693c3 + 评审修复 8cededcb）**：17 处冗余日志删除 + 2 处全局处理器合并，10 个主文件 + 6 个以上测试文件。判定链路（静态扫描 → 范围闸门 → 追异常传播终点 → 信息无损校验）与决策记录见 design-review.html；评审复核发现 4 处被删日志的独有排障字段（pipelineId、cost、imageIds）无法从终点恢复，已并入异常消息并有用例锁定。
- **接口（16392f9c + 39ca2caf + e9bd08b5）**：删除 `POST /build/v1/job/status` 零引用死链（连带 BuildService/BuildServiceImpl/BuildTaskStatusVO 与 9 个测试用例）；`POST /project/recordPipelineInfo` 旧路径经「删除 → CCE 3 个月窗口发现 3 条真实流量 → 证据回退 → 调用方 YangPan 终审确认 → 恢复删除」闭环。判定五步法与证据强度分级见 design.md 第 6 章。

## 验证

- 全量单测 2201/2201 通过；增量行覆盖率报告口径 12/12 可测行全覆盖（incremental_coverage.py，--ignore-absent）；另 2 处 rethrow cause 包装行（SecOptionScanServiceImpl / SSLCipherSuiteUtil）未覆盖，正确性由 JDK 标准构造器保证（见 design.md 自检表）
- pre-commit 全过（gitleaks / spotless / checkstyle / spotbugs / pmd）
- Issue #573 描述两轮修正：79 处未传异常对象定性为含刻意脱敏、移出范围；接口决策证据闭环

## 归档物

| 文件               | 内容                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| ------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| proposal.md        | 需求背景、交付范围、接口清理决策与证据闭环（含 CCE 搜证结论表）                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| design.md          | 方案设计、两类判定标准、实现逻辑、接口下线五步法                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| tasks.md           | 16 项任务完成记录（日志 13 + 接口 2 + 评审修复 1）+ 本地预检视修复与三轮收敛记录                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| design-review.html | 设计串讲：判定链路、决策点、前后对比                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| self-test.md       | 《需求开发自验证》文档：功能点自验范围（单测证据）、联调降级依据、人工回归移交（R1-R8 见 issue #573 收口评论）、APM/LTS 复测口径与遗留风险                                                                                                                                                                                                                                                                                                                                                                       |
| analysis/          | 本地分析明细：141 端点矩阵（endpoint-matrix.csv）、日志点位清单（log-sites.csv，含 rule 分类与 verdict 处置）、候选清单报告（cicd-redundancy-report.md）、非冗余异常健康度基线（exception-health-baseline.md + 30 天 APM rank 原始数据 apm-exception-rank-30d-20261208.csv）、处置待办与逐条讨论记录（exception-remediation-todo.md）、整改效果跟踪表（exception-remediation-effect.xlsx：基线次数 / 修改方案 / 清理日期 / 改后复测）、本地预检视台账（local-pre-review-ledger.md：R1/R2/R3 轮次记录与逐条处置） |

## 非冗余异常健康度基线（2026-12-08 扩展分析）

需求评审扩展议题「清理冗余之外，非冗余的异常是否正常」，基于 APM 近 30 天异常 rank（91 序列、918,947 次）与 24h 仪表盘导出完成判定：**top 4 序列占总量 82%，根因全部可定位**——SecurityUtil.encrypt 空输入噪音缺陷（框架仓，31.9%）、GitCode 残留 webhook 投递不存在流水线（25.2%）、流水线 219...514c webhook 校验持续失败（12.4%）、kunpeng-ci-bot 拉邀请列表 403（12.0%）；程序缺陷候选集中在长尾（不足 1%）。与 PR #727 的关系（原 PR #725 已关闭并重建为 #727）：去重量效应不足 0.2%，价值在可读性与排障定位；本数据同时作为合入后基线对比依据。完整判定表、黄蓝协同划块（指派 cuishiying）与处置建议见 analysis/exception-health-baseline.md。

## 遗留事项

- 黄蓝协同板块（指派 cuishiying）：PR 域 2 候选（get-pr-pipeline、pr/issues/all）+ 机机/外部通道 15 端点，按五步法继续核对；异常健康度基线新增 3 项（同坐标 autoTrigger 分歧 16,111 次 + cross-region 端点异常 2 项，见 analysis/exception-health-baseline.md 第 4 节）
- 非冗余异常 top 4 根因处置（残留 webhook 删除 / kunpeng-ci-bot 凭证 / 流水线 219...514c webhook 配置 / SecurityUtil.encrypt 框架整改）：见 analysis/exception-health-baseline.md 第 7 节，未执行
- 79 处 log.error 未传异常对象：待逐条甄别「刻意脱敏 vs 真丢堆栈」后另行处理
- 华为云流水线 webhook 体系（gitee APIG 入口 + webhookEvent 直连 ×2）：等彻底切换 gitcode 代码化后统一下线
- recordPipelineInfo 旧路径删除后的观察项：确认监控侧流量全部走 `/apig/v1` 新路径（YangPan 已确认旧路径流量来源的流水线将禁用）

## 经验沉淀

已同步 `spec/openlibing-cicd/ai_memory.md`：冗余日志判定链路、接口下线五步法（含 3 个月窗口教训）。
