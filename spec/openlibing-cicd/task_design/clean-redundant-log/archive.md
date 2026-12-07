# clean-redundant-log 归档

> 关联 Issue：https://gitcode.com/openlibing/openlibing-cicd/issues/573
> 业务 PR：https://gitcode.com/openlibing/openlibing-cicd/merge_requests/725（5 commit：5f4693c3 / 16392f9c / 39ca2caf / e9bd08b5 / 8cededcb）
> 分支：clean-redundant-log-573（基线 master 0d14df3）

## 交付总结

两类冗余清理，一套判定哲学（删除前证明信息/功能无损，证据不足则保留）：

- **日志（5f4693c3 + 评审修复 8cededcb）**：17 处冗余日志删除 + 2 处全局处理器合并，10 个主文件 + 6 个以上测试文件。判定链路（静态扫描 → 范围闸门 → 追异常传播终点 → 信息无损校验）与决策记录见 design-review.html；评审复核发现 4 处被删日志的独有排障字段（pipelineId、cost、imageIds）无法从终点恢复，已并入异常消息并有用例锁定。
- **接口（16392f9c + 39ca2caf + e9bd08b5）**：删除 `POST /build/v1/job/status` 零引用死链（连带 BuildService/BuildServiceImpl/BuildTaskStatusVO 与 9 个测试用例）；`POST /project/recordPipelineInfo` 旧路径经「删除 → CCE 3 个月窗口发现 3 条真实流量 → 证据回退 → 调用方 YangPan 终审确认 → 恢复删除」闭环。判定五步法与证据强度分级见 design.md 第 6 章。

## 验证

- 全量单测 2201/2201 通过；增量行覆盖率 100%（incremental_coverage.py 实测，--ignore-absent 口径）
- pre-commit 全过（gitleaks / spotless / checkstyle / spotbugs / pmd）
- Issue #573 描述两轮修正：79 处未传异常对象定性为含刻意脱敏、移出范围；接口决策证据闭环

## 归档物

| 文件               | 内容                                                                                                                                                     |
| ------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| proposal.md        | 需求背景、交付范围、接口清理决策与证据闭环（含 CCE 搜证结论表）                                                                                          |
| design.md          | 方案设计、两类判定标准、实现逻辑、接口下线五步法                                                                                                         |
| tasks.md           | 15 项任务完成记录（日志 13 + 接口 2）                                                                                                                    |
| design-review.html | 设计串讲：判定链路、决策点、前后对比                                                                                                                     |
| analysis/          | 本地分析明细：141 端点矩阵（endpoint-matrix.csv）、日志点位清单（log-sites.csv，含 rule 分类与 verdict 处置）、候选清单报告（cicd-redundancy-report.md） |

## 遗留事项

- 黄蓝协同板块（指派 cuishiying）：PR 域 2 候选（get-pr-pipeline、pr/issues/all）+ 机机/外部通道 15 端点，按五步法继续核对
- 79 处 log.error 未传异常对象：待逐条甄别「刻意脱敏 vs 真丢堆栈」后另行处理
- 华为云流水线 webhook 体系（gitee APIG 入口 + webhookEvent 直连 ×2）：等彻底切换 gitcode 代码化后统一下线
- recordPipelineInfo 旧路径删除后的观察项：确认监控侧流量全部走 `/apig/v1` 新路径（YangPan 已确认旧路径流量来源的流水线将禁用）

## 经验沉淀

已同步 `spec/openlibing-cicd/ai_memory.md`：冗余日志判定链路、接口下线五步法（含 3 个月窗口教训）。
