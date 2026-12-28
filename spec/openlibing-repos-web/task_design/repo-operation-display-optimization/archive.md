# 交付归档 — 代码仓运营指标与代码仓展示优化

> Phase 5 交付归档记录。需求设计基线见同目录 [design.md](./design.md)（docs PR #1642 设计归档）、实现步骤见 [tasks.md](./tasks.md)、自验证执行留证见 [self-test.md](./self-test.md)。

## 1. 交付概览

| 字段        | 内容                                                                                                                                                                                                             |
| ----------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| FE 需求名称 | 代码仓运营指标与代码仓展示优化                                                                                                                                                                                   |
| 业务 Issue  | [openlibing/openlibing-repos-web#14](https://gitcode.com/openlibing/openlibing-repos-web/issues/14)（负责人 qq_25027825）                                                                                        |
| 关联需求    | 运营模块原始需求 [openlibing-coderepo#332](https://gitcode.com/openlibing/openlibing-coderepo/issues/332)；指标时间参考 [openlibing-coderepo#330](https://gitcode.com/openlibing/openlibing-coderepo/issues/330) |
| 交付模式    | Standard（跨仓：openlibing-coderepo + openlibing-repos-web，spec 统一归档在 openlibing-repos-web 名下）                                                                                                          |
| 交付状态    | **已完成**（两业务 PR 均已合入主干，2026-12-28）                                                                                                                                                                 |

## 2. 业务 PR 与合入记录

| 仓库                 | PR                                                                            | 分支                                                                                 | 合入时间            | 合入验证                                                            |
| -------------------- | ----------------------------------------------------------------------------- | ------------------------------------------------------------------------------------ | ------------------- | ------------------------------------------------------------------- |
| openlibing-coderepo  | [!429](https://gitcode.com/openlibing/openlibing-coderepo/merge_requests/429) | `feat-repo-operation-display-opt`（c939a571 → 012021a6，2 commits）                  | 2026-12-26 16:06:41 | `upstream/master` 含 012021a6（c3f64614 → 17938c86），CI 全绿后合入 |
| openlibing-repos-web | [!76](https://gitcode.com/openlibing/openlibing-repos-web/merge_requests/76)  | `feat-repo-operation-display-opt`（bc9e33a → 31a4fad，4 commits，rebase 至 ecdc223） | 2026-12-28 09:36:38 | `upstream/main` 含 31a4fad（ecdc223 → b4ffda0）                     |

两 PR 均带 `ai-assisted` 标签、AI commit trailer（`Co-authored-by` + `Generated-by`）、描述经 `pr_publish.py` 双闸门（secret_scan + body_ref_guard）。

## 3. 验证结论（Phase 3.5 五步闸门 + 联调）

| 检查项            | 后端（coderepo）                            | 前端（repos-web）                                                                  |
| ----------------- | ------------------------------------------- | ---------------------------------------------------------------------------------- |
| ① 增量行覆盖率    | 100%（15/15 可执行行）                      | 100%（101/101，rebase 后重测）                                                     |
| ② pre-commit      | 13 钩子全 Passed                            | 15 钩子全 Passed                                                                   |
| ③ 本地预检视收敛  | 2 轮（R1 建议 4 全修 → R2 零新增）          | 4 轮（R1 重要 1 + 建议 6 → R2 建议 3 → R3 建议 1 → R4 零新增）                     |
| ④ SPEC 设计覆盖度 | 37 设计点全覆盖、无降级                     | 同左（同一份 design.md 逐条比对）                                                  |
| ⑤ 本地多服务联调  | A 部分 8/8 PASS（本机 8076 直连，响应留证） | A 部分同源复用 + B 部分页面 6 条通过（dev server 页面验证，PR !76 合入为验收结论） |

- 单元测试：后端 RepoOperation* 全量 0 失败 + 既有全量回归通过；前端 vitest 276 用例 0 失败
- 自验证执行留证：见 [self-test.md](./self-test.md)（A 部分逐条接口证据 + 环境留痕）

## 4. 设计偏差

**无方案级偏差**。执行期间的局部调整（均已在预检视轮次内闭环，不构成方案变更）：

1. 指标更新时间与 `metricRecordIds` 采用并列两套 resolve 方法（结构镜像既有代码），未抽通用 helper——属实现形态选择，接口契约与 design.md 一致
2. Tag 排序映射中 `repoName` 键保留留痕（运行时经 readColumnSettings 过滤不可达）——按 design.md D4 口径执行
3. 前端 4 commits 中 3 轮预检视修复 commit 为过程产物，最终合入内容与 design.md/tasks.md 一致

## 5. 发布与回滚

- **发布顺序**：先 coderepo（已合入 master，随服务版本发布）后 repos-web（已合入 main，随前端版本发布）；BETA 部署后由测试人员按 self-test.md §5.2.2 复验页面
- **回滚顺序**：先 repos-web 后 coderepo（新前端可独立降级：旧后端缺新字段时时间不展示但不阻断列表）
- **数据库**：无 DDL/DML/Liquibase 变更（`metrics_snapshot_meta` 既有 JSON 列只读）

## 6. 经验沉淀（候选池）

- 覆盖率未采集行的结构性披露启发式已记入自进化候选池（覆盖率口径：cobertura 未采集 ≠ 未覆盖，需逐行核实披露）
- 本机联调环境兜底配置（coderepo `config-local.properties` 三处：ssl/nacos discovery/rabbit exclude）已留痕 self-test.md 环境节，仅作本机联调故障定位参考：仅限本机 profile 使用，禁止提交到仓库配置或用于 BETA/生产/共享联调环境，详见 `openlibing-local-env` skill
