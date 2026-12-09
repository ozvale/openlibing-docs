# 需求开发自验证 — issue_89_【openLiBing】openlibing插件支持CI仓配置运行

> 团队：openLiBing | 月度：202612 | issue 编号：89 | issue 标题：【openLiBing】openlibing插件支持CI仓配置运行
> 本次自验证对应变更：`ref` 只支持分支名——tag / commitId / 未知 / 非法一律「扫描照常、跳过上报」（design.md，change-name `ref-branch-attribution`；详见 §5.4 v2）。

---

> **文档状态（2026-12-09 v2 修正）**：§5.1–§5.3 为 **v1 历史记录**（当时 `ref` 为 tag / commitId 会推断所属分支并上报），已作废，仅作追溯留存；
> 当前交付与验证以 **§5.4 v2 修正验证**为准——`ref` 只支持分支名，tag / commitId / 未知 / 非法一律「扫描照常、跳过上报」。

---

## 5. 需求开发自验证

> **v1 方案记录（2026-12-08，已废弃）**：以下 5.1–5.3 为「tag/commitId 解析所属分支」方案的当时记录；v2（2026-12-09）已改为只接受分支名、非分支 ref 只扫描不上报，现行结论以 §5.4 为准。

| 字段       | 内容                                                                                                                                                    |
| ---------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 自验证日期 | 2026-12-08                                                                                                                                              |
| 开发人员   | yanzhaohong                                                                                                                                             |
| 验证环境   | GitCode Actions 托管 runner（`openlibing-test/security-scan-test`）+ 本地 Windows 环境直接运行 `dist/index.js`；目标仓 `openlibing/code-metrics-action` |
| 代码分支   | `feat-multi-repo-scan` @ `fc91d54`（已合入 `master`，merge commit `ad805b8`，PR #61）                                                                   |

### 5.1 自验证范围

| 需求功能点                                                   | 自验证结果   | 说明                                                                                                                                              |
| ------------------------------------------------------------ | ------------ | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1. `ref` 为分支名时原样上报，零网络调用                      | 通过         | E2E `ref=master` 用例（原矩阵项）：日志 `[branch] ref=master 为分支名，直接上报`，`branchName=master`，无 `ls-remote` 调用                        |
| 2. `ref` 为 tag 时解析所属分支                               | 通过         | E2E `ref=v1.0.6`：日志 `[branch] ref=v1.0.6 不是分支，已解析为 master`（候选 `master, release_security_202611`），recordId `2130133658497208322`  |
| 3. `ref` 为 commitId（40 位 / 短 sha）时解析所属分支         | 通过         | E2E `ref=47730efd5742287fdc25d9d3b0a1839cb6951f07`：解析为 `master`，recordId `2130133697177079810`；本地 dist 手测短 sha 同样命中                |
| 4. 未显式传 `ref`、单仓检出 tag 时解析                       | 通过         | 单测 `test/branchResolver.test.ts` 覆盖推断链产出 tag 的接线路径；本地 dist 手测 tag 检出场景日志出现 `[branch]` 解析行                           |
| 5. 多仓矩阵：每个 job 独立归因                               | 通过         | E2E 4 个 scan job + 聚合 job 全绿，每个 job 的 `branchName` 与各自目标仓一致                                                                      |
| 6. PR 事件不解析，回落平台目标分支                           | 通过         | 回归用例：PR 事件下 `branchName` 与 v1.0.7 现状一致（不进入解析分支）                                                                             |
| 7. 浅克隆（无分支历史）自动 `fetch --unshallow` 补历史       | 通过（单测） | 单测覆盖「补历史成功后重查命中」「补历史失败降级 + degraded」两条路径；E2E 未单独构造浅克隆仓（平台默认全量克隆），已在 archive.md 记为遗留验证项 |
| 8. 非法 `ref` 不进入 git argv，告警后跳过解析                | 通过         | 单测 `isSafeRef` 全分支；本地 dist 手测 `ref=--upload-pack=evil` 走告警分支，payload 中为净化后的原值                                             |
| 9. 解析失败回落默认分支并告警；默认分支不可得时保留原值      | 通过         | 单测 `fallback-default` / `unresolvable`；日志文案见 design.md §2.4                                                                               |
| 10. 浅克隆补历史未成功时 `degraded` 告警（候选集可能不完整） | 通过         | 单测断言 warning 文案与 `degraded` 标志                                                                                                           |
| 11. 同源自检：解析提交与扫描根 HEAD 不一致时告警             | 通过         | 单测覆盖；`commitId` 始终以扫描根为准                                                                                                             |

### 5.2 自验证执行情况

- 自验用例：11 条（通过 11；其中第 7 条仅单测覆盖，E2E 未构造浅克隆仓）
- 单元测试：15 suites / **195 tests 全通过**；改动模块行覆盖率 `branchResolver.ts` 100%、`multiRepo.ts` 100%、`sanitize.ts` 100%；增量改动行 351/351 = **100%**（Action 插件仓门槛 100%）
- 接口自测：不涉及（插件为 CI Action，无自建服务端；上报接口仅 `branchName` 取值变化，字段与结构不变）

#### 5.2.1 A 部分：插件端到端验证（GitCode Actions，替代后端服务面联调）

**前置条件**：测试仓 `openlibing-test/security-scan-test` 的 `multi-repo-metrics-scan.yml` 引用本插件分支；本轮 run 的矩阵共 4 个项——2 个分支原矩阵项 + 1 个 tag 项 + 1 个 40 位 commitId 项；平台默认全量克隆（不设 `fetch-depth`）。

| 编号 | 场景           | 入参要点                                                        | 期望                                       | 实际结果                                                                                                                                                | 结论 |
| ---- | -------------- | --------------------------------------------------------------- | ------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------- | ---- |
| A1   | 分支形态       | `ref: master`                                                   | `branchName=master`，无网络调用            | 日志 `[branch] ref=master 为分支名，直接上报`；上报成功                                                                                                 | 通过 |
| A2   | tag 形态       | `ref: v1.0.6`                                                   | 解析为所属分支并上报                       | 日志 `[branch] ref=v1.0.6 不是分支，已解析为 master（依据：默认分支包含该提交；候选：master, release_security_202611）`；recordId `2130133658497208322` | 通过 |
| A3   | commit 形态    | `ref: 47730efd…f07`                                             | 解析为所属分支并上报                       | 解析为 `master`；recordId `2130133697177079810`                                                                                                         | 通过 |
| A4   | 矩阵并发       | 4 个矩阵项（2 个分支原矩阵项 + 1 tag + 1 commitId）             | 各 job 独立归因，聚合 job 收齐             | 4 个 scan job + 聚合 job 全部 COMPLETED                                                                                                                 | 通过 |
| A5   | 分支回归       | `ref=master`（v1.0.7 既有形态）                                 | `branchName` 与 v1.0.7 一致                | 一致；`commitId` 仍为扫描根 HEAD                                                                                                                        | 通过 |
| A6   | PR 事件回归    | PR 触发                                                         | 不解析，回落平台目标分支                   | 与 v1.0.7 一致                                                                                                                                          | 通过 |
| A7   | 本地 dist 手测 | `node dist/index.js` + 构造仓（分支 / tag / 短 sha / 非法 ref） | 四类输入均按预期归类并输出 `[branch]` 日志 | 四类均符合预期                                                                                                                                          | 通过 |

**证据位置**：E2E run 见 GitCode `openlibing-test/security-scan-test` Actions 历史（2026-12-08，`multi-repo-metrics-scan` run 3 及后续重跑）；recordId 可在平台度量报表按分支检索到对应记录。

#### 5.2.2 B 部分：前端页面验证

本次不涉及：插件无页面；上报 payload 的 `branchName` 仅取值来源变化（不含新字段），服务端页面与接口契约均未改动（design.md §4 / §6）。

### 5.3 自验证结论

**提测结论**：达到提测标准。归因逻辑、降级路径与分支 / tag / commit 三类输入均经单测与 GitCode E2E 验证；遗留验证项（GitHub 侧 E2E、浅克隆 E2E）与版本发布收尾（v1.0.7 tag）见 `archive.md`。

### 5.4 v2 修正验证（2026-12-09）

| 验收点                               | 方式                                      | 结果                                                                                                                                                                                   |
| ------------------------------------ | ----------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ref 为分支名 → 正常上报              | E2E run `4455a0c1` job master             | recordId `2130589654411661313`，链接可打开                                                                                                                                             |
| ref 为 tag → 扫描完成、跳过上报      | 同上 run 的 tag 条目                      | warning「检出引用 v1.0.6 指向 tag。…跳过上报」；摘要「本次未上报：…」；无 recordId；度量指标照常输出（矩阵把 ref 只传 checkout、插件 ref 留空；显式 ref 的「ref=v1.0.6 …」由单测覆盖） |
| ref 为 commitId → 扫描完成、跳过上报 | 同上 run 的 commit 条目                   | warning「检出引用 47730ef 为 commitId。…」；无 recordId；依赖图正常打印                                                                                                                |
| 不影响同流水线其他 job               | 同流水线 scoa@master                      | recordId `2130589681896935426`，证明跳过只作用于非分支 ref                                                                                                                             |
| 非法 / 未知 ref                      | 单测 `classifyRef` / `planRefAttribution` | 分别返回 illegal / unknown 并给出跳过原因                                                                                                                                              |
| 单元与覆盖率                         | jest + `incremental_coverage.py`          | 148 tests 全绿；127/127 = 100%                                                                                                                                                         |
