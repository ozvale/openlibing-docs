# result-progress-collector — 实现任务

## 进度

### Task 1: 新增 `_ResultCollectorThread` 类

- [ ] 在 `pytest_executor.py` 中新增 `_ResultCollectorThread(threading.Thread)`
- [ ] `__init__` 接收 `ssh_clients_factory` / `scp_client_factory` / `server_info` / `remote_xml_path` / `local_progress_dir` / `env_id`
- [ ] `run()` 循环：`_collect_once()` + `stop_event.wait(30)`
- [ ] `_collect_once()`：SSH 连接 → stat 文件大小 → 有增量时 SCP 拉取 → 解析
- [ ] `_parse_progress()` 静态方法：ET.parse 解析 junit XML，统计 total/passed/failures/errors
- [ ] `stop()` 设置 stop_event
- [ ] daemon=True，线程名含 env_id

### Task 2: 新增 `_LocalResultParserThread` 类

- [ ] 在 `pytest_executor.py` 中新增 `_LocalResultParserThread(threading.Thread)`
- [ ] `__init__` 接收 `xml_path` / `env_id`
- [ ] `run()` 循环：`_check_once()` + `stop_event.wait(30)`
- [ ] `_check_once()`：检查本地文件存在 → 比较文件大小 → 有增量时解析
- [ ] `_parse_progress()` 复用 `_ResultCollectorThread._parse_progress`
- [ ] daemon=True，线程名含 env_id

### Task 3: local 模式集成

- [ ] `_execute_local_cases_collect_result` 中，pytest 执行前创建 `progress_dir` 并启动 `_ResultCollectorThread`
- [ ] try/finally 中 stop + join(timeout=10)
- [ ] 确保线程启停不影响现有 SCP 最终结果拉取逻辑

### Task 4: remote 模式集成

- [ ] `_execute_remote_cases` 中，subprocess.Popen 前启动 `_LocalResultParserThread`
- [ ] try/finally 中 stop + join(timeout=10)
- [ ] 确保 xml_path 为 `self.archive_log_dir / remote_results_<suffix>.xml`

### Task 5: 新增 `EnvFailedResultGenerator` 类

- [ ] 新增 `pytest-executor/src/executor/env_failed_result_generator.py`
- [ ] `generate()` 静态方法：接收 `env_case_info` / `failure_reason`，返回 `List[Dict]`（不写文件）
- [ ] 每个用例生成结果 dict：`name`/`number`/`beginTime`/`endTime`/`state="failed"`/`description`/`resultDownloadUrl=""`/`envDownloadUrl=""`
- [ ] `description` 标注 `Environment allocation failed: {failure_reason}`
- [ ] `case_list` 为空时 warning 并返回空列表
- [ ] 跳过非 dict/str 类型的 case 元素和空 case_id

### Task 6: 调度层集成占位结果生成

- [ ] `run_scheduler.py` `_allocate_environments_and_execute` 中，`env_apply_status != "SUCCESS"` 时调用 `EnvFailedResultGenerator.generate()`
- [ ] 传入 `env_case_info` / `self.archive_log_dir` / `env_apply_status`
- [ ] 生成后仍 `return False`（JOB 仍报 FAILURE）

### Task 7: 单测

- [ ] 新增 `tests/test_result_progress_collector.py`
  - [ ] 测试 `_parse_html` 正常解析（含 case_id / status / duration）
  - [ ] 测试 `_parse_html` 字段缺失时返回 unknown / "0"
  - [ ] 测试 `_build_progress_xml` 生成 junit XML（passed 留空、failed 生成 `<failure>`、skipped 生成 `<skipped>`、未识别状态生成 `<failure message="未知状态">`）
  - [ ] 测试 `_build_progress_xml` 按 name+classname 去重
  - [ ] 测试 `LocalResultCollectThread` stop_event 触发退出
  - [ ] 测试 `RemoteResultCollectThread` 增量追踪（已处理目录不重复扫描）
- [ ] 新增 `tests/test_env_failed_result_generator.py`
  - [ ] 测试正常生成（每个用例返回 failed dict，含 8 字段）
  - [ ] 测试 `case_list` 为空时返回空列表
  - [ ] 测试非 dict / str 类型 case 元素跳过
  - [ ] 测试空 case_id 跳过
  - [ ] 测试 `env_case_info` 入参不被回写（deepcopy 前后快照对比）
- [ ] 新增 `tests/test_env_failed_integration.py`
  - [ ] 测试全部 env 失败、archive_log_dir 无 `*.xml` 时 `upload_log_to_obs` 直接写 report.json
  - [ ] 测试部分 env 成功、部分 env 失败时合并结果到 testCasesResult
  - [ ] 测试 `_env_failed_results` 为空时不影响正常路径

## 验证清单

### 子需求 1：进度采集

- [ ] `pytest pytest-executor/tests/test_result_progress_collector.py` 全部通过
- [ ] local 模式：用例执行期间日志可见采集进度
- [ ] local 模式：HTML 解析异常时不报 ERROR，跳过单个文件
- [ ] local 模式：pytest 结束后采集线程 stop + join，不阻塞最终结果拉取
- [ ] remote 模式：subprocess 执行期间日志可见采集进度
- [ ] remote 模式：subprocess 结束后采集线程 stop + join
- [ ] 进度文件隔离：`progress_<suffix>/progress.xml` 不覆盖 `local_results_<suffix>.xml`
- [ ] 采集线程异常不影响主流程用例执行（线程内 catch 所有异常）

### 子需求 2：环境申请失败占位结果

- [ ] `pytest pytest-executor/tests/test_env_failed_result_generator.py` 全部通过
- [ ] `pytest pytest-executor/tests/test_env_failed_integration.py` 全部通过
- [ ] 环境申请失败时生成 failed 结果 dict（不落盘 XML / HTML）
- [ ] `env_case_info` 入参不被回写
- [ ] `report.json` 中包含环境申请失败的用例，`state="failed"`，`description` 标注环境失败原因
- [ ] 全部 env 失败、archive_log_dir 无 `*.xml` 时 `upload_log_to_obs` 直接写 report.json
- [ ] 环境申请失败的用例在测试报告中可见，失败原因清晰
- [ ] 正常执行的环境块不受占位结果影响
- [ ] `_validate_execution_results` 不因占位 XML 误判（占位 XML 不设置 `local_results_xml` / `remote_results_xml` 字段）
