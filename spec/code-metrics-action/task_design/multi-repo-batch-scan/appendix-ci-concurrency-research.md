# GitCode / GitHub Job 并发能力调研报告

> 需求背景：code-metrics-action 当前只能在各业务仓各自配置 workflow 扫描本仓度量数据；目标是改造为**统一 CI 仓 + 统一 workflow + 配置文件驱动**，对指定范围（如 100 个仓）的仓库**并发扫描、准确上报、日志可读**。本报告为该改造的第一步：实测确认 GitCode 与 GitHub 两个平台的 job 并发能力。
>
> 调研模式：Light（POC 验证 + 调研报告，不动插件代码）。测试时间：2026-12-01。所有结论均有运行记录或 API 响应佐证，原始数据落盘 `.temp/`（清单见附录）。

## 一、结论速览（TL;DR）

| 维度                        | GitHub（openlibing-test，Free 计划）               | GitCode（openlibing-test，codearts-hosted）                         |
| --------------------------- | -------------------------------------------------- | ------------------------------------------------------------------- |
| 100 job 是否并发执行        | ✅ 并发，峰值 20（Free 计划标准 runner 上限）      | ✅ 并发，实测峰值执行 12–13，含排队调度窗口 19                      |
| 100 jobs × sleep 20s 总墙钟 | **160s**（2m40s，含排队）                          | **236s**（约 4 分钟，含平台分波调度）                               |
| 串行风险                    | 无（串行需 33+ 分钟，实测快 12 倍）                | 无（串行需 38+ 分钟，实测快 10 倍）                                 |
| 静态矩阵 100 项             | ✅ 官方上限 256 jobs/run                           | ✅ 实测 100 项正常展开                                              |
| 动态矩阵（读配置文件展开）  | ✅ `fromJSON(needs.setup.outputs.matrix)` 实测可用 | ❌ **不支持**（fromJSON 不在表达式函数表，解析期硬失败）            |
| job name 携带仓库名         | ✅ `scan-repo-001`（表达式展开进 job 名）          | ❌ **job name 与 step name 均禁表达式**，100 个 job 全部显示 `scan` |
| `strategy.job-index` 语义   | 0 起始整数（`idx=0`）                              | **矩阵值本身**（`idx=repo-001`），非整数                            |
| 非默认分支上的 workflow     | ✅ push 即触发、可 dispatch                        | ❌ **只在默认分支注册**；新分支推 workflow 不注册不触发             |
| job 级 API 数据             | REST 标准端点（started_at/completed_at）           | v8 `GET /actions/runs/{rid}/jobs`（apply_time/start_time/end_time） |
| 日志 API                    | `jobs/{id}/logs` 302 预签名                        | `POST /actions/runs/{rid}/jobs/{jid}/logs`（body 指定 step_id）     |

**对统一 CI 仓方案的核心影响**：

1. 两平台都能并发跑 100 仓规模，方案可行；GitCode 吞吐约为 GitHub 的 60–70%（同一 workload 236s vs 160s）。
2. GitHub 用**动态矩阵**（配置文件 → fromJSON）即可实现「读配置文件扫描指定范围仓」；**GitCode 上此路不通**，仓列表必须静态出现在 workflow 文本中（或由生成器维护）。
3. GitCode 的日志可读性必须靠 **job 内日志首行标记**（如 `=== scanning repo-001 ===`）承载，job/step 名都放不进矩阵值；GitHub 天然靠 job 名区分。
4. 跨平台 workflow 代码**不要用 `strategy.job-index` 做数值运算**（两平台语义不同）。

## 二、测试方法

- 测试仓：GitCode `openlibing-test/security-scan-test`（分支 `test-matrix-concurrency`，最终合入 `main` 触发）；GitHub `openlibing-test/openlibing-metrics-test`（分支 `test-matrix-concurrency`）。
- 静态并发测试 `matrix-concurrency-test.yml`：单维矩阵 `repo: [repo-001 … repo-100]`，每 job `echo JOB_START`（含 UTC 时间戳与矩阵值）→ `sleep 20` → `echo JOB_END`；不设 `max-parallel`（测自然上限）；`fail-fast: false`。
- 动态矩阵测试 `matrix-dynamic-test.yml`：`setup` job 读 `test-config/repos.json`（100 项）→ 拼矩阵 JSON 写 job output → `scan` job `matrix: ${{ fromJSON(needs.setup.outputs.matrix) }}`。
- 日志可读性测试 `matrix-logreadability-test.yml`（仅 GitCode）：job name / step name 尝试 `scan-${{ matrix.repo }}`。
- 采集：GitHub 匿名 REST（`actions/runs`、`actions/runs/{id}/jobs?per_page=100`、`jobs/{id}/logs`）；GitCode v8 API（`GET/POST /repos/{owner}/{repo}/actions/...`，Bearer 令牌）。并发口径 = job `start_time`/`end_time` 区间的最大重叠数（扫描线）。

## 三、GitHub 实测

### 3.1 静态矩阵并发（run 46573063946，100 jobs × sleep 20）

- 100/100 job 全部 success；run 墙钟 **2m40s**（04:04:12Z 创建 → 04:06:52Z 完成）。
- **峰值并发 20**（04:04:30Z），与 Free 计划标准 runner 并发上限一致；首批 19 个 job 3 秒内起跑，此后槽位释放即补位。
- 单 job 执行 22–25s；排队等待（job 创建→开始）p50=64s / p90=125s / max=137s——100 job 共享 20 槽位，超出部分自动排队，无需干预。
- 佐证：同仓同时触发的两个 run（静态 + 动态，合计 201 job）合并峰值仍为 20，说明并发上限是**账户/计划级**而非 run 级，多个 run 共享同一个池子。

### 3.2 动态矩阵（run 46573063944）

- `setup` job 用 Node 读 `repos.json` 生成矩阵 JSON 写入 `$GITHUB_OUTPUT`；`scan` job 用 `fromJSON(needs.setup.outputs.matrix)` 展开，**实测成功**：1 setup + 100 scan 共 101 job 全部 success。
- scan job 单个 2–12s；`fromJSON` 展开的 job 名自动带矩阵值（`scan (repo-NNN)` 形态）。
- **意义**：在 GitHub 上，「配置文件驱动 + 100 仓并发 + 天然区分数据来源」已经是平台原生能力，统一 CI 仓方案在 GitHub 侧无技术障碍。

### 3.3 平台限制（官方文档 + 实测一致）

- 矩阵上限 256 jobs/run；标准 runner 并发 Free 20 / Pro 40 / Team 60 / Enterprise 500（Linux）；超发自动排队。
- 单 job 6h、run 35 天、workflow 文件 500KB——对度量扫描场景均不构成约束。

## 四、GitCode 实测

### 4.1 触发链路（POC 踩坑记录，对统一 CI 仓开发流程有直接影响）

1. **workflow 只在默认分支注册**：推送到 `test-matrix-concurrency` 新分支的两个测试 workflow 既不出现在 `GET /actions/workflows` 列表，也不触发任何 run；合入 `main` 后立即注册成功。
2. 合入 main 后，push 触发的首次 run 对两个 workflow 均在**解析期失败**（FAILED、0 个 job）：静态因 job name 表达式、动态因 fromJSON——与 dispatch 的 400 诊断互为佐证。
3. **job name / step name 均禁止表达式**：dispatch 400 诊断均为同一条 lint 规则 `Enter only letters, digits, spaces, and the following special characters: '-', '_', ',', ';', ':', '.', '/', '(', ')'. Max.: 128 characters.`（前者命中 `jobs[scan].name`，后者命中 `jobs[scan].steps[0].name`）。GitHub 则允许并展开（实测 `scan-repo-001`）。
4. **fromJSON 不支持**：表达式函数表仅 `always/contains/startsWith/endsWith/format/substring/replace`（文档），实测 dispatch 400「手动触发参数错误」。
5. 手动触发：`POST /api/v8/repos/{owner}/{repo}/actions/workflows/{file|id}/dispatches` body `{"ref":"main"}` → 201 返回 `workflow_run_id`。

### 4.2 静态矩阵并发（dispatch run 1 `b808defe` / run 2 `06640ef5`，100 jobs × sleep 20）

两次独立 dispatch 的对比（同一 workflow、同参数）：

| 指标                  | run 1        | run 2             |
| --------------------- | ------------ | ----------------- |
| 墙钟                  | 236s         | **236s**          |
| 峰值并发执行          | 13（t0+63s） | **13**（t0+117s） |
| 在途峰值（apply→end） | 19           | 18                |
| apply 滞后 p50 / p100 | 104s / 202s  | **104s / 202s**   |
| apply→开始执行 p50    | 11s          | 11s               |
| 单 job 执行 p50       | 23s          | 23s               |
| 前 60s 起跑数         | 23/100       | 23/100            |
| 最后一个 job 起跑     | t0+213s      | t0+213s           |

- 100/100 job 全部 COMPLETED。两次关键指标逐项一致——**平台分波调度是确定性策略而非随机池竞争**：喂入速率约 1 job/2s、在途上限约 19；稳定执行并发 12–13（在途 19 × 执行占比 ≈ 12.5，自洽）。
- 每个 job 独立拉起一个 k8s pod（namespace `octopus`），apply→执行 ~11s 是 pod 供给延迟。
- jobs 端点 `total_count=101`：100 个矩阵 job（`scan_0…scan_99`）+ 1 个聚合记录（identifier=`scan`，cost 贯穿全 run）。**矩阵展开保序**：`scan_0` 的 step 日志标记 `repo=repo-001`，即 index 与矩阵顺序一致。

### 4.3 并发能力换算（对 100 仓真实场景的推演）

- 本 workload（单 job 20s）下：GitHub 100 job ≈ 2m40s（20 并发），GitCode ≈ 4 分钟（约 12–19 在途）。两者都**远优于串行**（38+ 分钟）。
- 若真实度量扫描单仓 5 分钟：GitHub（20 并发）≈ 26 分钟；GitCode（按实测平均在途 ~10–13 并发）≈ 40–50 分钟。GitCode 的吞吐瓶颈在平台分波调度与 pod 拉起（每 job ~11s 供给延迟），不在单 job 执行速度。
- 上报并发：上报发生在各 job 内部（插件 HTTP 调用），job 并发天然等于上报并发；需在插件侧评估下游度量服务的 100 并发承压（重试/限流参数），此项进入正式功能设计。

### 4.4 job 级数据与日志 API（正式功能可直接复用）

- `GET /actions/runs/{rid}`：run 记录内嵌 `stages[0].jobs[]`（每 job：`identifier=scan_N`、`apply_time`、`start_time`、`end_time`、`execute_cost_time`、`status`）。
- `GET /actions/runs/{rid}/jobs?per_page=100&page=N`：全量 job 列表（`total_count=101`）。
- `POST /actions/runs/{rid}/jobs/{jid}/logs`：job 调度日志；**body 传 `{"step_id": "<步骤 uuid>"}` 取 step stdout**（`{"offset": N}` 分页，`has_more`/`end_offset`）。step 日志中可见 `JOB_START repo=repo-001 idx=repo-001 …`——程序化定位「哪个 job 扫了哪个仓」的完整链路已验证。
- job 级日志只含调度过程（pod apply → runner 注册 → `Complete job name: scan` → 资源释放），step stdout 必须按 step_id 取。

### 4.5 日志可读性（GitCode 侧约束下的可行方案）

- job/step 名都不能携带矩阵值 → UI job 列表 100 个条目都叫 `scan`（靠 `scan_0…scan_99` 序号区分）。
- 可行方案（按优先级）：
  1. **job 首行日志标记**：`echo "=== scan repo: ${{ matrix.repo }} ==="`——折叠日志预览第一行即见仓库名（run 内 `${{ }}` 表达式不受 name lint 约束，实测 echo 正常展开）。
  2. API 程序化归因：`identifier` 序号 × 矩阵保序，加上 step 日志标记，双保险。
  3. 上报时把 `matrix.repo` 作为插件输入参数传入，数据源头即带仓库标识（这是「上报无法区分数据来源」问题的正解，与日志无关）。

## 五、对统一 CI 仓方案的设计建议（供下轮 Full 模式 P1 评审输入）

1. **GitHub 侧**：`setup` job 读配置 → `fromJSON` 动态矩阵 → 每 job `matrix.repo` 注入插件输入；job 名自动区分仓库；并发由计划额度排队，无需管理。**配置文件驱动在 GitHub 上原生可行。**
2. **GitCode 侧**：动态矩阵不可用，二选一：
   - **方案 A（推荐）**：统一 CI 仓内加一个「生成器」job/脚本，把 `repos.json` 渲染成 workflow 文本里的静态矩阵并提交（机器人 PR 或本地脚本）；运行期 workflow 保持静态矩阵，并发、日志标记、API 归因全部按本报告实测路径走。
   - **方案 B**：固定数量分片 job（如 10 个 job、每 job 内部串行 10 个仓）——并发度 10、配置即普通文件，但单 job 失败影响面大、总时长劣于方案 A。
3. **跨平台代码注意**：`strategy.job-index` 语义不同（整数 vs 矩阵值字符串），插件与脚本一律以 `matrix.repo` 为锚；`strategy.job-total` 两平台均可用。
4. **上报准确性**：统一 CI 仓形态下，「数据来源」由 `matrix.repo` 输入参数显式携带，不再依赖仓库上下文推断——这正是本改造要解决的核心问题；同时插件需处理「无权访问某仓」「仓库不存在」等失败语义（进入下轮设计）。
5. **GitCode 开发流程注意**：统一 workflow 的迭代必须在默认分支（或合入默认分支）才能实测；分支上开发时无法通过 dispatch 验证（POC 已实证）。

## 六、遗留与下一步

- 本轮（Light）只做能力验证与结论固化，未动 code-metrics-action 插件代码。
- 正式功能（统一 CI 仓 + 配置文件驱动多仓扫描上报）按约定走 **Full 模式**，进入 P1 评审门禁（六文件评审材料 + 用户签核）后再设计实现；本报告第五节作为设计输入。
- 可选补充实验（如正式设计需要）：`max-parallel` 在 GitCode 的实际钳制效果、workflow 级 `concurrency`（1–120）与 100 job 的相互作用、GitHub 分片 job 的排队公平性。

## 附录

### A. 原始数据文件（.temp/）

| 文件                                                                 | 内容                                                        |
| -------------------------------------------------------------------- | ----------------------------------------------------------- |
| `gh_final_static.json` / `gh_final_dynamic.json`                     | GitHub 两 run 最终 run + jobs（含 started_at/completed_at） |
| `gc_matrix_static_run.json` / `gc_matrix_static_jobs.json`           | GitCode 静态 run 1（100 job 时间戳）                        |
| `gc_matrix_static_run2_run.json` / `gc_matrix_static_run2_jobs.json` | GitCode 静态 run 2（双样本）                                |
| `gc_push_static_failed.json` / `gc_push_dynamic_failed.json`         | GitCode 两 PUSH 解析失败 run 记录                           |
| `gc_job_scan0_full.log`                                              | GitCode job 调度日志样例                                    |
| `analyze_gh_final.py` / `analyze_gc_static.py`                       | 并发分析脚本（扫描线口径）                                  |

### B. 测试 workflow（两仓 `.gitcode/workflows/`、`.github/workflows/`）

- `matrix-concurrency-test.yml`：静态矩阵 100 × sleep 20（两平台）
- `matrix-dynamic-test.yml`：fromJSON 动态矩阵（两平台）
- `matrix-logreadability-test.yml`：step name 表达式探针（仅 GitCode，dispatch 400 即为结论证据）
- `test-config/repos.json`：100 仓配置样例

### C. GitCode v8 API 速查（本调研实证）

- 列表 `GET /api/v8/repos/{owner}/{repo}/actions/runs?per_page=&page=`（键 `workflow_runs`，条目键 `workflow_run_id`）
- 直查 `GET /api/v8/repos/{owner}/{repo}/actions/runs/{rid}`（内嵌 stages/jobs）
- Jobs `GET /api/v8/repos/{owner}/{repo}/actions/runs/{rid}/jobs?per_page=100&page=N`
- 日志 `POST /api/v8/repos/{owner}/{repo}/actions/runs/{rid}/jobs/{jid}/logs`（body：`{"step_id":…}` 选 step、`{"offset":…}` 翻页）
- 触发 `POST /api/v8/repos/{owner}/{repo}/actions/workflows/{file|workflow_id}/dispatches`，body `{"ref":"<branch>"}`
