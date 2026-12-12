# openlibing-ops 质量门禁报告 · main 分支

> 仓库：[openlibing/openlibing-ops](https://gitcode.com/openlibing/openlibing-ops)（main 分支）
> 检查基线：`86bd9e54`（!393 merge code_check_1212 into main，2026-12-12 20:07:59 +0800，含 G.TYP.05 修复）
> 执行环境：本地 Windows（JDK 21 / Maven），执行时间：2026-12-12
> 检查范围：1415 个主源码 Java 文件 / 289 个测试类 / 478 个覆盖率统计类

---

## 门禁总览

| 门禁项                        | 状态    | 关键结果                                   |
| ----------------------------- | ------- | ------------------------------------------ |
| 构建验证（mvn test 前置编译） | ✅ 通过 | exit=0，无错误                             |
| 全量单元测试（mvn test）      | ✅ 通过 | 2552 例全过，0 失败/0 错误/0 跳过，69s     |
| 覆盖率（JaCoCo）              | ✅ 通过 | 行 77.12%（阈值 20%）                      |
| 代码格式化（spotless:check）  | ✅ 通过 | 无未格式化文件                             |
| Checkstyle                    | ✅ 通过 | 0 violations                               |
| PMD                           | ✅ 通过 | 0 违规                                     |
| SpotBugs                      | ✅ 通过 | Error size = 0                             |
| Pre-commit 全仓               | ✅ 通过 | 15 个 hooks 全过（含 gitleaks / 私钥检测） |

## 最终判定

**✅ 全部通过 — main 分支当前代码满足本地质量门禁，可正常接受 MR 合入。**

---

## 各项明细

### 1. 构建验证

- 状态：✅ 通过（`mvn test` 前置编译，含于 69s）

### 2. 全量单元测试

- 状态：✅ 通过
- 命令：`mvn test`
- 结果：**Tests run: 2552, Failures: 0, Errors: 0, Skipped: 0**
- 耗时：69s
- 覆盖模块：controller / service / domain mapper / infrastructure 全栈，含 productquality、qualityassessment、filing、security、precision、pipeline 等全部业务域

### 3. 覆盖率（JaCoCo，排除 config/entity/dto/model/exception/request 等包）

| 指标                    | 数值                                      |
| ----------------------- | ----------------------------------------- |
| 行覆盖率                | **77.12%**（covered 18350 / missed 5445） |
| 指令覆盖率              | 71.51%                                    |
| 分支覆盖率              | 52.10%                                    |
| 统计类数                | 478                                       |
| 门禁阈值（BUNDLE LINE） | ≥ 20% ✅ 远超                             |

### 4. 代码格式化

- 状态：✅ 通过（spotless 3.6.0 / Google Java Format，无未格式化文件）

### 5. 静态分析

| 工具       | 版本    | 结果                   |
| ---------- | ------- | ---------------------- |
| Checkstyle | 3.6.0   | 0 violations           |
| PMD        | 3.26.0  | 0 违规                 |
| SpotBugs   | 4.9.8.3 | Error size = 0，无告警 |

静态分析耗时：57s

### 6. Pre-commit（全仓 `pre-commit run --all-files`）

15 个 hooks 全部通过：trailing whitespace / end of files / yaml / json / xml / merge conflicts / large files / private key / **Gitleaks** / ruff format / ruff check / **Spotless** / **Checkstyle** / **SpotBugs** / **PMD**

---

## 遗留事项与说明

1. **华为云 CodeCheck 严重问题已清零**：G.TYP.05 浮点相等判断（`NpuCaliberSerializer.serialize` 中 `value == 0.0`）已通过 PR [#393](https://gitcode.com/openlibing/openlibing-ops/merge_requests/393) 于 2026-12-12 20:08 合入 main（本报告基线 `86bd9e54` 即包含该修复）。该规则为 CodeCheck 专属，本地 spotbugs/pmd/checkstyle 不检测此类问题；后续 CodeCheck 扫描如仍显示该问题为缓存延迟，属平台侧待同步。
2. **已知无害告警**：`spotless:check` 的 `expandWildcardImports` 辅助 goal 报 `openlibing-common:1.0.21.7` 依赖解析 WARNING（该 goal 隔离 classpath 解析不到本地仓 jar），不影响主构建与门禁结果（BUILD SUCCESS）。
3. 本地 `main` 已同步至 `86bd9e54`（58b644bd → 86bd9e54 仅含 !393 一个变更：`NpuCaliberSerializer.java` +3/-2）。工作区存在 1 个未跟踪文件 `docs/issue/397/dwi_rd_efc_pr_workflow_run_fixed.sql`，不影响门禁与构建。

---

_报告生成：Trae（gitcode-dev-quality 流程）· 2026-12-12_
