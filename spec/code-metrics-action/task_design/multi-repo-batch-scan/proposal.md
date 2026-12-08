# proposal：多仓批量并发代码度量扫描（multi-repo-batch-scan）

## 需求背景

code-metrics-action 当前只支持「在目标仓自己配置 workflow、扫描该仓」的模式。用户要在**统一 CI 仓**配置一条统一 workflow，通过配置文件圈定一批目标仓，**并发**完成多仓代码度量扫描并**准确上报**。现状两个缺口：

1. **扫描根**：`src/main.ts:111` 将源码目录硬编码为 `./`（workflow 所在仓工作区根）。多 checkout 模式下目标仓只能落在子目录，插件扫不到。
2. **归因**：上报 payload 的 `gitUrl/branchName/commitId` 取自 workflow 所在仓的 git remote / 平台上下文（`ATOMGIT_*`/`GITHUB_*`）。矩阵模式下这些字段指向 CI 仓，后端无法区分数据来源仓。

并发能力已在预调研中实测确认（见 `design.md` 附录 A 平台能力基线），不存在平台层阻塞。

## 需求定位（2026-12-03 用户确认）

- 该能力**面向用户、可选**：新增「统一 CI 仓多仓批量扫描」配置方式；既有**单仓配置方式完全保留**，两种方式同时支持。
- **openlibing 社区仓保持之前的单仓配置模式**，不因本变更迁移；本需求**不设置生产统一 CI 仓**。
- 交付物 = 插件能力（可选归因输入）+ 双平台示例模板（`examples/`：GitCode 静态 include 模板 + GitHub 动态矩阵模板 + repos.json 样例）+ README 与 docs 文档；统一 CI 仓模式在测试仓（GitCode security-scan-test / GitHub openlibing-metrics-test）完成 E2E 验证。

## 需求要点（用户原话摘要，m00915）

- 一条 CI 流水线上批量并发执行多仓代码度量扫描；
- 读取配置文件圈定扫描范围；
- 上报准确区分数据来源仓。

## 验收标准

1. **并发**：统一 CI 仓单次运行可并发扫描配置清单中的全部仓库（100 仓量级不串行）；`fail-fast: false`，单仓失败不中断其余仓。
2. **归因**：每个仓的上报记录中 `gitUrl`/`branchName`/`commitId` 均为该目标仓的真实值（非 CI 仓）；后端详情链接按目标仓拼接。
3. **可读**：任一 job 的日志可明确识别对应仓库（GitHub job 名 `scan-<仓名>`；GitCode 网页 job 名拼矩阵值——`matrix.include` 直存完整 `.git` URL，job 名会带出 URL，2026-12-07 用户已确认接受；两平台均不设 marker 步骤）。
4. **兼容**：三个新增输入全部缺省时，插件行为与 v1.0.6 完全一致；存量单仓工作流零改动可用。
5. **双平台**：GitCode Actions 与 GitHub Actions 均可用（按平台各用最优形态，2026-12-03 用户确认：GitCode 静态 matrix 直接维护 / GitHub repos.json + setup job + fromJSON 动态 matrix）。

## 非目标（本期不做）

- ~~本地生成器渲染（JSON → 本地命令 → 提交产物）~~：2026-12-03 用户评审否决（多此一举）——GitCode 静态 include 直接人工维护（YAML 即唯一真源），GitHub 采用平台原生动态 matrix（`fromJSON(needs.setup.outputs.matrix)`，POC 实测 101 job 全绿）。
- GitCode 动态 matrix：平台不支持（预调研双实证：表达式函数表无 fromJSON 且 strategy 处 needs 上下文不可用，workflow 解析期硬失败），非本变更可交付范围。
- 跨仓聚合报告：数据逐仓独立上报（与各仓自建流水线同口径），聚合展示由后端服务负责。
- 后端（coderepo 服务）改动：payload 契约不变，`gitUrl` 本就是数据字段，按值归因；仅做验证不改服务。

## 关联

- 预调研报告：[appendix-ci-concurrency-research.md](./appendix-ci-concurrency-research.md)（双平台并发实测数据与 API 速查，随本 PR 归档）。
- 姊妹变更：security-compilation-options-action 同名变更（多仓构建产物的安全编译选项扫描），统一 CI 仓 workflow 与配置文件格式由本变更定义、两边共用。
