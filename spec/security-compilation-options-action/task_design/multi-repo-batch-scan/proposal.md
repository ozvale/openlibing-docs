# proposal：多仓批量并发安全编译选项扫描（multi-repo-batch-scan）

## 需求背景

security-compilation-options-action 当前是「单仓流水线」模式：在目标仓（或 CI 仓）的 workflow 里构建一次、扫一次该仓产物（`artifact-path` 已支持单 job 多产物）。用户要在**统一 CI 仓**配置一条 workflow，通过配置文件圈定多个目标仓，**并发**完成各仓「构建 → 扫描构建产物安全编译选项」并**准确上报**。

缺口只有一个（相比 code-metrics-action 的三个）：

- **归因**：`src/index.js` 中 `gitUrl` 取 `git remote get-url origin`（`cwd=process.cwd()`，即 CI 仓），注释明确写着「多仓构建场景下，产物无法与具体代码仓直接关联，统一使用工作流所在代码仓」——矩阵模式下归因必然错到 CI 仓。payload 无 branch/commit 字段，故只需 gitUrl 归因。

构建与产物上传由各目标仓自己的流水线完成，统一 CI 仓只按清单下载已有产物并扫描上报（2026-12-08 产物模式），插件不感知构建细节。

## 需求定位（2026-12-03 用户确认）

- 该能力**面向用户、可选**：新增「统一 CI 仓多仓批量扫描」配置方式；既有**单仓配置方式完全保留**，两种方式同时支持。
- **openlibing 社区仓保持之前的单仓配置模式**，不因本变更迁移；本需求**不设置生产统一 CI 仓**。
- 交付物 = 插件能力（可选归因输入 `repository`）+ 双平台示例模板（随本变更设计归档交付，见本目录两份 workflow：GitCode 静态 include + GitHub 动态矩阵，每仓只描述「仓库 + OBS 产物」，2026-12-08 产物模式）+ README 与 docs 文档；统一 CI 仓模式在测试仓（GitCode security-scan-test / GitHub openlibing-metrics-test）完成 E2E 验证。

## 需求要点（用户原话摘要，m00915）

- 一条 CI 流水线上批量并发执行**多构建产物**的产物安全编译选项扫描；
- 读取配置文件圈定范围；上报准确区分数据来源仓。

## 验收标准

1. **并发**：统一 CI 仓单次运行对配置清单中全部仓库并发执行扫描；`fail-fast: false`，单仓失败不中断其余仓（2026-12-08 修订：产物由各仓自己的流水线构建上传 OBS，统一 CI 仓只做「下载 → 扫描 → 上报」，不再现场构建）。
2. **归因**：每个仓的上报记录 `gitUrl` 为该目标仓真实地址（非 CI 仓）；后端按目标仓归因展示。
3. **可读**：任一 job 日志可明确识别对应仓库（矩阵值即 job 名；2026-12-07 起不再使用 marker 行）。
4. **兼容**：`repository` 缺省时插件行为与 v1.0.3 完全一致；存量工作流零改动。
5. **多产物保留**：单 job 多产物能力不变（`artifact-path` 多行、逐包独立结果文件、逐 key 累加概览）。
6. **双平台**：GitCode / GitHub 均可用（按平台各用最优形态，2026-12-03 用户确认：GitCode 静态 matrix 直接维护 / GitHub repos.json + setup job + fromJSON 动态）。

## 非目标（本期不做）

- 构建命令标准化/托管：各仓构建命令差异大（maven/cmake/make...），构建由各目标仓自己的流水线负责，统一 CI 仓不读取、不维护构建命令（2026-12-08 产物模式：连 build-cmd 字段都不再需要）。
- 产物暂存自动化：沿用既有 `obs-upload` / `upload-artifact` 模式，由各仓流水线按需接入（`artifact-download-url` 输入不变）。
- ~~动态 matrix + 本地生成器渲染~~：2026-12-03 用户评审否决生成器（多此一举）——GitCode 静态 include 直接人工维护、GitHub 采用平台原生动态矩阵（`fromJSON`，POC 实测全绿）；GitCode 动态不可行（平台无 fromJSON 且 strategy 处 needs 上下文不可用，POC 双实证）。
- 后端（cicd 服务）改动：payload 契约不变。

## 关联

- 姊妹变更（共享资产定义）：`spec/code-metrics-action/task_design/multi-repo-batch-scan/`——GitHub `scan-config/repos.json` 格式（`repository` / `artifact-url` / `artifact-file` 三字段，2026-12-08 产物模式）与度量模板以该 design.md §2.3 + 附录 B/D 为准。**模板权威**：本变更（scoa）的产物模式模板以本目录 `security-compilation-options-action-workflow*.yml` 为唯一权威；姊妹仓 `examples/` 仅权威其度量模板与 `repos.json` 字段格式，两处不互抄实现细节。
- 预调研报告：工作区 `.temp/ci-concurrency-research-report.md`。
