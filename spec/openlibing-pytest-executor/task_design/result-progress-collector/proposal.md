# result-progress-collector

## 需求背景

`openlibing-pytest-executor/pytest-executor` 当前用例执行流程中存在两类问题：

**问题 1：执行过程不可见**
测试结果（junit XML）只在**用例执行结束后**才通过 SCP 一次性拉回（`_execute_local_cases_collect_result` 第二段 SCP）。用例可能运行数十分钟甚至数小时，期间调度机无法得知远端 pytest 已完成多少用例、哪些已 pass / fail，用户和运维只能等最终结果。

**问题 2：环境申请失败时用例无结果**
当环境申请失败（`env_apply_status != "SUCCESS"`）时，`_allocate_environments_and_execute` 在 [run_scheduler.py:273-276](file:///home/tzing/openlibing/openlibing-pytest-executor/pytest-executor/src/run_scheduler.py#L273-L276) 直接 `return False`，用例**从未被执行**。这导致：

- `archive_log_dir` 下没有该环境块的 results XML 文件；
- `merge_xml_results` 解析时该环境块的用例不会出现在 `report.json` 中；
- `_validate_execution_results` 因 `local_results_xml` / `remote_results_xml` 为 None 而返回 False，JOB 报 FAILURE；
- **用户在测试报告中看不到这些用例的失败原因**，只能从调度日志中翻找 "Environment allocation failed"。

父 issue `openlibing/openlibing-pytest-executor#65` 的"框架可靠性优化"方向中，子需求 5（心跳保活）解决了环境被调度服务回收的问题，但**用例执行过程中的进度可见性**和**环境申请失败时的用例结果缺失**仍未覆盖。

本需求解决两个问题：

1. 在用例执行期间启动独立子线程，每 60s 连接远端环境拉取中间结果 XML，实现进度可见；
2. 环境申请失败时，为该环境块的所有用例生成占位 results XML（junit 格式）和 HTML 报告，失败原因标注为环境问题，使所有用例在最终报告中可见。

## 功能描述

### 子需求 1：执行期间进度采集

- 在 local 模式（远端执行 pytest）和 remote 模式（本地调度器执行 pytest）中，用例执行前启动一个 daemon 子线程；
- 子线程每 60s 连接对应环境（local 模式走 SSH，remote 模式读本地文件），检查结果 XML 是否有增量；
- 有增量时拉取（SCP / 文件拷贝）到 `archive_log_dir/progress_<suffix>/` 目录，解析 junit XML 记录已完成用例的 pass / fail / error 统计；
- 用例执行结束后（无论成功失败），主线程 stop 并 join 子线程，清理进度文件。

### 子需求 2：环境申请失败时生成占位结果

- 当 `_allocate_environments_and_execute` 中 `env_apply_status != "SUCCESS"` 时，为该环境块的 `case_list` 中每个用例生成一条 **failed** 状态的结果记录（`List[Dict]`），在内存中收集，不落盘 XML / HTML 文件；
- 每条记录的 `description` 标注失败原因（如 `"Environment allocation failed: env_apply_status=FAILED"`）；
- 结果记录包含 `name`/`number`/`beginTime`/`endTime`/`state="failed"`/`description`/`resultDownloadUrl=""`/`envDownloadUrl=""` 字段，与 `report.json` 的 `testCasesResult` 格式一致；
- `SchedulerRunner` 在内存中收集各环境块的占位结果（`_env_failed_results`），最终在 `upload_log_to_obs` 中合并到 `report.json` 的 `testCasesResult` 中。

### 行为细节

- **采集间隔**：固定 60s，不通过 Config 暴露（与心跳保活的 interval 策略不同，采集频率是观测需求而非协议需求）；
- **增量检测**：通过远端文件大小变化判断是否有新结果，避免无变化时重复拉取；
- **XML 不完整兜底**：pytest 写入 junit XML 是流式的，采集时 XML 可能不完整。解析时 catch `ParseError` 跳过本次，不报错；
- **daemon 线程**：设为 daemon=True，主线程异常退出时采集线程不会阻塞进程退出；
- **SSH 连接独立**：采集线程每次建立独立 SSH 连接，不复用主线程的 channel / transport，避免相互干扰；
- **进度文件隔离**：中间结果放在 `progress_<suffix>/progress.xml`，不与最终结果 `local_results_<suffix>.xml` / `remote_results_<suffix>.xml` 混淆；
- **占位结果不落盘**：只在内存生成 `List[Dict]`，不写 XML / HTML 文件，不回写 `env_case_info`，不参与 `merge_xml_results` / `_validate_execution_results` 的文件扫描，避免污染最终结果校验；
- **result.json 集成**：占位结果由 `SchedulerRunner` 在内存中收集（`_env_failed_results`），`upload_log_to_obs` 合并到 `report.json` 的 `testCasesResult` 中，`state="failed"`，`description` 标注环境失败原因。

### 不做什么

- 不在进度文件中维护用例级别的详细状态（只做统计级日志，不做结构化进度查询接口）；
- 不修改现有最终结果拉取逻辑（`_execute_local_cases_collect_result` 第二段 SCP 保持不变）；
- 不对 remote 模式（本地执行）做 SSH 采集（pytest 在调度器本地跑，直接读本地文件即可）；
- 不引入 Config 参数控制采集间隔 / 开关（固定 60s + 始终启用，降低配置复杂度）；
- 不做用例级别的实时进度推送（如 WebSocket / 日志流），仅做周期性快照采集；
- 不在环境申请失败时重试环境申请（已有轮询等待逻辑，失败即终态）；
- 不为占位结果生成 XML / HTML 文件（只在内存生成 `List[Dict]`，避免污染 `archive_log_dir` 的结果校验）。

## 验收标准

- [ ] **AC-1 local 模式进度采集**
  - [ ] `_execute_local_cases_collect_result` 执行 pytest 前，启动 `LocalResultCollectThread`；
  - [ ] 子线程每 60s 通过独立 SSH 连接远端，`ls -d` 列出 `TestCases/` 下用例子目录；
  - [ ] 增量追踪 `_processed_dirs`，对新目录 SCP 拉取 `*.html` 和 `*_log.zip` 到 `archive_log_dir/progress_<suffix>/` 暂存；
  - [ ] 读取本地 HTML 副本解析 case_id / status / duration，生成 `progress.xml`；
  - [ ] HTML 解析异常时 catch 跳过单个文件，不报错；
  - [ ] pytest 执行结束后（含正常结束 / 异常退出），主线程 stop + join 子线程（timeout 60s）；
- [ ] **AC-2 remote 模式进度采集**
  - [ ] `_execute_remote_cases` 执行 pytest 前，启动 `RemoteResultCollectThread`；
  - [ ] 子线程每 60s 扫描本地 `TestCases/` 目录，增量追踪 `_processed_dirs`；
  - [ ] 对新目录中的 `*.html` 读取解析，生成与 local 模式相同的 `progress.xml`；
  - [ ] subprocess 结束后 stop + join 子线程（timeout 60s）；
- [ ] **AC-3 线程生命周期安全**
  - [ ] 采集线程为 daemon，主线程异常退出时不会阻塞进程；
  - [ ] stop + join timeout 60s，超时后线程自行退出（daemon 保证）；
  - [ ] 采集线程内部 catch 所有异常，不会因采集失败影响主流程用例执行；
- [ ] **AC-4 进度文件隔离与清理**
  - [ ] 进度文件落在 `archive_log_dir/progress_<suffix>/` 下，不覆盖最终结果 XML；
  - [ ] 最终结果拉取逻辑不受进度采集影响（最终 XML 仍由现有 SCP 逻辑拉取）；
- [ ] **AC-5 环境申请失败占位结果生成**
  - [ ] `_allocate_environments_and_execute` 中 `env_apply_status != "SUCCESS"` 时，调用 `EnvFailedResultGenerator.generate()`；
  - [ ] 为 `case_list` 中每个用例生成 failed 状态的结果 dict（`name`/`number`/`beginTime`/`endTime`/`state="failed"`/`description`/`resultDownloadUrl=""`/`envDownloadUrl=""`）；
  - [ ] `description` 含 `env_apply_status` 值（如 `"Environment allocation failed: env_apply_status=FAILED"`）；
  - [ ] 只在内存生成 `List[Dict]`，不落盘 XML / HTML 文件，不回写 `env_case_info`；
  - [ ] `case_list` 为空时返回空列表，跳过非 dict/str 类型和空 case_id；
- [ ] **AC-6 占位结果集成到报告**
  - [ ] `SchedulerRunner` 在内存中收集各环境块的占位结果到 `_env_failed_results`；
  - [ ] `upload_log_to_obs` 将 `_env_failed_results` 合并到 `report.json` 的 `testCasesResult` 中；
  - [ ] `report.json` 中包含环境申请失败的用例，`state="failed"`，`description` 标注环境失败原因；
  - [ ] `archive_log_dir` 下不出现占位 XML / HTML 文件，`_validate_execution_results` / `merge_xml_results` 不受占位结果影响；
- [ ] **AC-7 通用收尾**
  - [ ] 单测覆盖：HTML 解析、进度 XML 生成、线程 stop/join、占位结果生成（含空 case_list / 非 dict 类型跳过）、env_failed 集成到 report.json；
  - [ ] PR 关联父 issue `#65`；
  - [ ] PR 加 `ai-assisted` 标签；
  - [ ] 沿用 Standard 模式，commit 粒度 = 一轮 AI 编码交付。

## 影响范围

| 文件                                                          | 操作 | 说明                                                                                                                                       |
| ------------------------------------------------------------- | ---- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `pytest-executor/src/executor/pytest_executor.py`             | 修改 | 新增 `_ResultCollectorThread` / `_LocalResultParserThread`；在 `_execute_local_cases_collect_result` 和 `_execute_remote_cases` 中启停线程 |
| `pytest-executor/src/executor/env_failed_result_generator.py` | 新增 | 环境申请失败时的占位 XML + HTML 生成器                                                                                                     |
| `pytest-executor/src/run_scheduler.py`                        | 修改 | `_allocate_environments_and_execute` 中 env_apply_status 失败时调用占位结果生成                                                            |
| `pytest-executor/tests/test_result_progress_collector.py`     | 新增 | 线程生命周期、XML 解析、增量检测单测                                                                                                       |
| `pytest-executor/tests/test_env_failed_result_generator.py`   | 新增 | 占位 XML / HTML 生成单测                                                                                                                   |

## 关联

- 父需求：openlibing/openlibing-pytest-executor#65（蓝区测试框架及插件优化）
- 关联已交付：scheduler-reliability-202610 子需求 5（心跳保活，已解决环境被回收问题）
