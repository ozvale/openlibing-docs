# result-progress-collector — 技术设计

## 方案概述

本方案包含两个子需求：

**子需求 1：执行期间进度采集**
在 `result_progress_collector.py` 中新增两个线程类，分别处理 local 模式（远端执行 pytest）和 remote 模式（本地执行 pytest）的进度采集：

- `LocalResultCollectThread`：local 模式，通过独立 SSH 连接远端，扫描 case-log（`TestCases/`）目录下已生成的 `*.html` 文件，解析用例名和状态，生成临时进度 XML；
- `RemoteResultCollectThread`：remote 模式，直接扫描本地 case-log 目录下已生成的 `*.html` 文件，解析用例名和状态，生成临时进度 XML。

两个线程均为 daemon，由主线程在 pytest 执行前 start、执行后 stop + join。临时进度 XML 仅用于执行期间观测，pytest 正常结束后由最终 results XML 覆盖，不参与结果校验与报告合并。

**子需求 2：环境申请失败占位结果生成**
新增 `EnvFailedResultGenerator` 类，在 `_allocate_environments_and_execute` 中检测到 `env_apply_status != "SUCCESS"` 时，为该环境块的所有用例生成 failed 状态的结果列表（`List[Dict]`），结果由 `SchedulerRunner` 在内存中收集，最终在 `upload_log_to_obs` 中合并到 `report.json` 的 `testCasesResult` 中，使失败用例在最终报告中可见。

## 架构决策

### 1. 独立线程而非集成到现有 SSH channel

**决策**：新建独立 daemon 线程，每 60s 建立独立 SSH 连接采集，不复用主线程的 SSH channel / transport。

**原因**：

- 主线程的 SSH channel 正在执行 `_ssh_run_with_streaming_output`，通过 `invoke_shell` 持续读取 pytest 输出，channel 处于占用状态，无法并行执行 `exec_command` 检查文件；
- 复用同一 transport 开多个 channel 在 paramiko 高并发下有 channel 泄漏风险；
- 独立连接隔离故障域：采集线程 SSH 失败不影响主线程用例执行。

**代价**：每 60s 建立一次 SSH 连接（含堡垒机跳板），有少量连接开销。但采集间隔 60s 远大于连接建立时间（通常 <2s），开销可接受。

### 2. 固定 60s 间隔，不通过 Config 暴露

**决策**：采集间隔固定为 60s，不新增 Config 参数。

**原因**：

- 采集频率是观测需求，非协议需求（与心跳保活的 `lease_health_ttl_seconds` 不同，后者是 K8s 调度协议参数）；
- 60s 平衡了时效性和连接开销：更短间隔增加 SSH 连接压力，更长间隔降低时效性；
- 与 Config 解耦降低配置复杂度，避免用户误配成忙循环（如 interval=0）。

### 3. 进度采集基于 case-log HTML 文件扫描而非 results XML 文件大小

**决策**：通过扫描 `--infra-log-dir` 指向的 `TestCases/` 目录下已生成的 `*.html` 文件，解析每个 HTML 中的用例 ID 和状态（Passed/Failed/Skipped），生成临时进度 XML。

**原因**：

- pytest junit XML 在 `pytest_sessionfinish` 时一次性写出，执行期间文件不存在或为空，无法用于增量进度检测；
- pytest-testkit 插件在每个用例 teardown 阶段即时生成 `{casename}.html` 日志报告，文件随用例执行逐步累积，天然反映执行进度；
- HTML 文件中包含 `<span class="status-badge">{status}</span>` 和 `<strong>Case ID:</strong> {case_id}`，可通过简单文本匹配提取用例名和状态；
- 生成临时 XML 后，后续可在 pytest 异常退出时作为 fallback 结果（正常执行时不使用）。

**代价**：每次采集需遍历 TestCases 目录树并读取多个 HTML 文件头部。但 HTML 文件体量小（通常 <100KB），且 60s 间隔下总开销可接受。

### 4. HTML 解析失败时 catch 异常跳过单个文件

**决策**：解析单个 HTML 文件时 `try: parse except Exception: skip`，不报错、不影响其他文件解析。

**原因**：

- HTML 文件在 teardown 阶段由 pytest-testkit 写入，写盘瞬间可能被采集线程读到不完整内容；
- 跳过当前文件后，下一次采集（60s 后）文件已完整，自然恢复；
- 单个文件解析失败不应中断整个采集循环。

### 5. 进度文件隔离在 progress_\<suffix\> 目录

**决策**：中间结果落在 `archive_log_dir/progress_<suffix>/progress.xml`，不覆盖最终结果 XML。

**原因**：

- 最终结果 `local_results_<suffix>.xml` / `remote_results_<suffix>.xml` 由现有 SCP 逻辑在 pytest 结束后拉取，是 `_validate_execution_results` 校验的依据；
- 进度文件是临时观测产物，隔离后即使进度采集异常也不会污染最终结果校验；
- pytest 正常执行结束后最终 results XML 存在，进度 XML 不被 `merge_xml_results` / `_validate_execution_results` 使用；
- 仅当 pytest 异常退出且最终 results XML 缺失时，进度 XML 可作为 fallback 被拷贝为最终结果（本次不实现该 fallback，仅保留可能性）。

### 6. remote 模式使用本地文件解析线程而非 SSH

**决策**：remote 模式（pytest 在调度器本地执行）使用 `RemoteResultCollectThread`，直接读本地文件，不走 SSH。

**原因**：

- remote 模式的 pytest 通过 `subprocess.Popen` 在本地执行，结果 XML 直接写本地磁盘（`self.archive_log_dir/remote_results_<suffix>.xml`）；
- 无需 SSH 连接，直接文件读取即可，开销更小。

### 7. 环境申请失败时生成占位结果而非跳过

**决策**：当 `env_apply_status != "SUCCESS"` 时，为该环境块所有用例生成 failed 状态的结果列表（`List[Dict]`），每个结果含 `name`/`number`/`beginTime`/`endTime`/`state`/`description` 六个字段，与 `report.json` 的 `testCasesResult` 格式一致。不生成 XML / HTML 文件，不回写 `env_case_info`。

**原因**：

- 现有逻辑直接 `return False`，用例不出现在 `report.json` 中，用户无法从报告看到失败原因；
- 生成结果列表后，由 `SchedulerRunner` 在内存中收集（`_env_failed_results`），最终在 `upload_log_to_obs` 中合并到 `report.json`，无需生成中间文件；
- 结果 dict 格式与 `_parse_testcase` 输出一致，`upload_log_to_obs` 直接拼接即可，无需修改 `merge_xml_results`。

**不重试环境申请**：`env_apply_status` 非 SUCCESS 即终态（已有轮询等待逻辑），占位结果只记录失败原因，不触发重试。

### 8. 占位结果在 `_allocate_environments_and_execute` 中生成，在 `upload_log_to_obs` 中合并

**决策**：占位结果生成逻辑放在 `run_scheduler.py` 的 `_allocate_environments_and_execute` 中，结果收集在 `SchedulerRunner._env_failed_results`，合并逻辑在 `report_uploader.py` 的 `upload_log_to_obs` 中。

**原因**：

- 环境申请失败发生在调度层（`env_manager.allocate_environments` 返回后立即判断），此时还未进入 executor；
- 放在调度层能在最早时机生成占位结果，内存收集后统一传给 `upload_log_to_obs`；
- executor 层不需要感知环境申请状态，职责分离；
- `upload_log_to_obs` 负责最终 `report.json` 的写入，合并逻辑放在这里最自然。

**无 XML 时的处理**：当所有 env 块都失败时，`archive_log_dir` 下无 `*.xml` 文件，原有逻辑会跳过 `report.json` 生成。新增逻辑在无 XML 但有 `env_failed_results` 时，直接用 `env_failed_results` 写 `report.json`。

## 涉及文件

| 文件                                                          | 操作 | 说明                                                                                                                  |
| ------------------------------------------------------------- | ---- | --------------------------------------------------------------------------------------------------------------------- |
| `pytest-executor/src/executor/result_progress_collector.py`   | 新增 | `LocalResultCollectThread` / `RemoteResultCollectThread`：进度采集线程                                                |
| `pytest-executor/src/executor/pytest_executor.py`             | 修改 | import 线程类；`_execute_local_cases_collect_result` / `_execute_remote_cases` 启停线程                               |
| `pytest-executor/src/executor/env_failed_result_generator.py` | 新增 | `EnvFailedResultGenerator`：生成 failed 结果列表（`List[Dict]`），不生成文件                                          |
| `pytest-executor/src/run_scheduler.py`                        | 修改 | 新增 `_env_failed_results` 属性；`_allocate_environments_and_execute` 中 env 失败时收集结果；传给 `upload_log_to_obs` |
| `pytest-executor/src/report/report_uploader.py`               | 修改 | `upload_log_to_obs` 新增 `env_failed_results` 参数，合并到 `report.json`                                              |
| `pytest-executor/tests/test_result_progress_collector.py`     | 新增 | 线程生命周期、HTML 解析、增量检测单测                                                                                 |
| `pytest-executor/tests/test_env_failed_result_generator.py`   | 新增 | 占位结果列表生成单测                                                                                                  |
| `pytest-executor/tests/test_env_failed_integration.py`        | 新增 | `_allocate_environments_and_execute` 环境失败路径 + `upload_log_to_obs` 合并 report.json 集成测试                     |

## 核心流程

### local 模式进度采集（远端执行 pytest）

```mermaid
graph TD
    A[_execute_local_cases_collect_result] --> B[创建 progress_dir]
    B --> C[启动 LocalResultCollectThread]
    C --> D[SSH streaming 执行 pytest]
    D --> E[pytest 结束]
    E --> F[stop + join 采集线程]
    F --> G[SCP 拉取最终结果 XML]
    G --> H[返回 exit_code]
```

### 采集线程内部循环（local SSH 模式）

```mermaid
graph TD
    A[while not stop_event] --> B[SSH 连接远端]
    B --> C[find + sed 扫描 TestCases/*.html]
    C --> D{有 HTML 文件?}
    D -->|否| E[log no new results]
    D -->|是| F[解析输出提取 case_id|status]
    F --> G[生成临时 progress.xml]
    G --> H[log progress stats]
    E --> I[sleep 60s]
    H --> I
    I --> A
```

### 采集线程内部循环（remote 本地模式）

```mermaid
graph TD
    A[while not stop_event] --> B[os.walk 扫描 TestCases 目录]
    B --> C{有 HTML 文件?}
    C -->|否| D[log no new results]
    C -->|是| E[逐文件读取提取 case_id|status]
    E --> F[生成临时 progress.xml]
    F --> G[log progress stats]
    D --> H[sleep 60s]
    G --> H
    H --> A
```

### 环境申请失败占位结果生成

```mermaid
graph TD
    A[_allocate_environments_and_execute] --> B[allocate_environments]
    B --> C{env_apply_status == SUCCESS?}
    C -->|是| D[正常执行用例]
    C -->|否| E[EnvFailedResultGenerator.generate]
    E --> F[返回 List Dict 结果]
    F --> G[extend 到 _env_failed_results]
    G --> H[return False]
    H --> I[所有 env 块执行完毕]
    I --> J[upload_log_to_obs]
    J --> K[合并 env_failed_results 到 report.json]
```

## 类设计

### `LocalResultCollectThread`（local 模式）

```python
class LocalResultCollectThread(threading.Thread):
    """daemon 线程: 每 60s SSH 连接远端, 扫描 case-log HTML 生成进度 XML。"""

    _INTERVAL_SECONDS = 60

    _SSH_CMD_TIMEOUT = 5
    _SCP_TRANSPORT_TIMEOUT = 30

    # 远端扫描方式: ls -d 列出 TestCases 下用例子目录, SCP 拉取 HTML 和
    # _log.zip 到本地 progress_dir 暂存后读取本地副本解析, 避免远端 sed
    # 二次取内容; 增量追踪 _processed_dirs / _collected_files, 仅处理新目录

    @staticmethod
    def _parse_html(content: str) -> Tuple[str, str]:
        """从 HTML 内容提取 case_id、status 和 duration。"""
        cid_match = re.search(r"Case ID:</strong>\s*([^<]+)", content)
        st_match = re.search(r'status-badge">([^<]+)', content)
        dur_match = re.search(r"Duration:</strong>\s*([\d.]+)", content)
        case_id = cid_match.group(1).strip() if cid_match else "unknown"
        status = st_match.group(1).strip().lower() if st_match else "unknown"
        duration = dur_match.group(1).strip() if dur_match else "0"
        return case_id, status, duration

    @staticmethod
    def _build_progress_xml(
        results: List[Tuple[str, str, str]], output_path: Path
    ) -> None:
        """从 (case_id, status, duration) 列表生成临时 junit XML。

        状态映射: passed 留空, failed/skipped 生成对应子元素,
        其余未识别状态 (unknown/error 等) 生成 <failure>,
        防止 fallback 场景下被 XmlProcessor 默认解析为 passed。
        """
        testsuites = ET.Element("testsuites")
        suite = ET.SubElement(testsuites, "testsuite")
        suite.set("name", "progress")
        seen: set[tuple[str, str]] = set()
        for case_id, status, duration in results:
            name, classname = derive_classname(case_id)
            if (name, classname) in seen:
                continue
            seen.add((name, classname))
            tc = ET.SubElement(suite, "testcase")
            tc.set("name", name)
            tc.set("classname", classname)
            tc.set("time", duration)
            if status == "passed":
                pass
            elif status == "failed":
                ET.SubElement(tc, "failure")
            elif status == "skipped":
                ET.SubElement(tc, "skipped")
            else:
                fail = ET.SubElement(tc, "failure")
                fail.set("message", f"未知状态: {status}")
        tree = ET.ElementTree(testsuites)
        tree.write(output_path, encoding="utf-8", xml_declaration=True)

    @staticmethod
    def _log_progress(results: List[Tuple[str, str]], env_id: str) -> None:
        total = len(results)
        passed = sum(1 for _, s in results if s == "passed")
        failures = sum(1 for _, s in results if s == "failed")
        skipped = sum(1 for _, s in results if s == "skipped")
        logger.info(
            f"[result-collector][{env_id}] progress: "
            f"total={total}, passed={passed}, "
            f"failures={failures}, skipped={skipped}"
        )

    def __init__(
        self,
        ssh_clients_factory,
        server_info: Dict,
        remote_testcases_dir: str,
        local_progress_dir: Path,
        env_id: str,
    ):
        super().__init__(daemon=True, name=f"result-collector-{env_id}")
        self._ssh_clients_factory = ssh_clients_factory
        self._server_info = server_info
        self._remote_testcases_dir = remote_testcases_dir
        self._local_progress_dir = local_progress_dir
        self._env_id = env_id
        self._stop_event = threading.Event()

    def run(self) -> None:
        while not self._stop_event.is_set():
            try:
                self._collect_once()
            except Exception as e:
                logger.warning(
                    f"[result-collector][{self._env_id}] collect failed: {e}"
                )
            self._stop_event.wait(self._INTERVAL_SECONDS)

    def stop(self) -> None:
        self._stop_event.set()

    def _collect_once(self) -> None:
        with self._ssh_clients_factory(
            "progress_collect", self._server_info
        ) as (_, target_client):
            scan_cmd = self._SCAN_CMD_TEMPLATE.format(
                testcases_dir=shlex.quote(self._remote_testcases_dir)
            )
            _, stdout, _ = target_client.exec_command(scan_cmd)
            raw_output = stdout.read().decode().strip()

            if not raw_output:
                logger.info(
                    f"[result-collector][{self._env_id}] no case-log HTML yet"
                )
                return

            results: List[Tuple[str, str]] = []
            for line in raw_output.splitlines():
                parts = line.split("|", 1)
                if len(parts) == 2:
                    results.append((parts[0], parts[1].strip().lower()))

            if not results:
                return

            progress_file = self._local_progress_dir / "progress.xml"
            self._build_progress_xml(results, progress_file)
            self._log_progress(results, self._env_id)
```

### `RemoteResultCollectThread`（remote 模式）

```python
class RemoteResultCollectThread(threading.Thread):
    """daemon 线程: 每 60s 扫描本地 case-log HTML 生成进度 XML。"""

    _INTERVAL_SECONDS = 60

    def __init__(
        self,
        testcases_dir: Path,
        local_progress_dir: Path,
        env_id: str,
    ):
        super().__init__(daemon=True, name=f"result-parser-{env_id}")
        self._testcases_dir = testcases_dir
        self._local_progress_dir = local_progress_dir
        self._env_id = env_id
        self._stop_event = threading.Event()

    def run(self) -> None:
        while not self._stop_event.is_set():
            try:
                self._check_once()
            except Exception as e:
                logger.warning(
                    f"[result-parser][{self._env_id}] check failed: {e}"
                )
            self._stop_event.wait(self._INTERVAL_SECONDS)

    def stop(self) -> None:
        self._stop_event.set()

    def _check_once(self) -> None:
        if not self._testcases_dir.exists():
            return

        html_files = list(self._testcases_dir.rglob("*.html"))
        if not html_files:
            return

        results: List[Tuple[str, str]] = []
        for html_file in html_files:
            try:
                content = html_file.read_text(encoding="utf-8", errors="ignore")
                case_id, status = LocalResultCollectThread._parse_html(content)
                results.append((case_id, status))
            except Exception:
                continue

        if not results:
            return

        progress_file = self._local_progress_dir / "progress.xml"
        LocalResultCollectThread._build_progress_xml(results, progress_file)
        LocalResultCollectThread._log_progress(results, self._env_id)
```

### `EnvFailedResultGenerator`（环境申请失败占位结果）

```python
class EnvFailedResultGenerator:
    """环境申请失败时, 为用例生成 failed 结果列表, 供 report.json 合并。"""

    @staticmethod
    def generate(
        env_case_info: Dict,
        failure_reason: str,
    ) -> List[Dict]:
        """生成 env failed 用例结果列表 (不写文件)。

        Args:
            env_case_info: 环境块信息, 含 case_list
            failure_reason: 失败原因 (如 env_apply_status 值)

        Returns:
            List[Dict]: 用例结果列表, 每项含 name/number/state/
                        beginTime/endTime/description
        """
        case_list = env_case_info.get("case_list", [])
        if not case_list:
            logger.warning(
                "EnvFailedResultGenerator: case_list is empty, skip"
            )
            return []

        now_ms = int(time.time() * 1000)
        description = f"Environment allocation failed: {failure_reason}"
        results: List[Dict] = []

        for case in case_list:
            case_id = (
                case.get("case_id", "")
                if isinstance(case, dict)
                else str(case)
            )
            results.append({
                "name": case_id,
                "number": case_id,
                "beginTime": now_ms,
                "endTime": now_ms,
                "state": "failed",
                "description": description,
            })

        logger.info(
            f"EnvFailedResultGenerator: generated {len(results)} "
            f"failed results for env_id={env_case_info.get('unique_id', '')}"
        )
        return results
```

### 集成点

**`_execute_local_cases_collect_result` 中（pytest 执行前）**：

```python
progress_dir = self.archive_log_dir / f"progress_{suffix}"
progress_dir.mkdir(parents=True, exist_ok=True)

remote_testcases_dir = f"{remote_log_dir}/TestCases"

collector = LocalResultCollectThread(
    ssh_clients_factory=self._get_ssh_clients_with_retry,
    server_info=server_info,
    remote_testcases_dir=remote_testcases_dir,
    local_progress_dir=progress_dir,
    env_id=env_case_info.get("unique_id", ""),
)
collector.start()

try:
    exit_code = self._ssh_run_with_streaming_output(...)
finally:
    collector.stop()
    collector.join(timeout=10)
```

**`_execute_remote_cases` 中（subprocess 执行前）**：

```python
progress_dir = self.archive_log_dir / f"progress_{suffix}"
progress_dir.mkdir(parents=True, exist_ok=True)

local_testcases_dir = Path(log_dir_name) / "TestCases"

parser = RemoteResultCollectThread(
    testcases_dir=local_testcases_dir,
    local_progress_dir=progress_dir,
    env_id=env_case_info.get("unique_id", ""),
)
parser.start()

try:
    process.wait()
finally:
    parser.stop()
    parser.join(timeout=10)
```

**`_allocate_environments_and_execute` 中（环境申请失败时）**：

```python
env_apply_status = env_case_info.get("env_apply_status")
if env_apply_status != "SUCCESS":
    logger.error(f"Environment allocation failed for env_id: {env_id}")
    failed_results = EnvFailedResultGenerator.generate(
        env_case_info=env_case_info,
        failure_reason=env_apply_status or "UNKNOWN",
    )
    self._env_failed_results.extend(failed_results)
    return False
```

**`upload_log_to_obs` 中（合并 env_failed_results 到 report.json）**：

```python
def upload_log_to_obs(
    self,
    env_block: Dict[str, Any],
    test_items: Dict[str, Dict],
    env_failed_results: List[Dict[str, Any]] = None,
) -> List[Dict[str, Any]]:
    if env_failed_results is None:
        env_failed_results = []

    if not list(self.archive_log_dir.glob("*.xml")):
        if env_failed_results:
            report_json = {"testCasesResult": env_failed_results}
            report_output_file = self.archive_log_dir / "report.json"
            with open(report_output_file, "w", encoding="utf-8") as f:
                json.dump(report_json, f, indent=2, ensure_ascii=False)
            return env_failed_results
        return []

    # 正常路径：合并 env_failed_results 到 testCasesResult
    report_json = {
        "testCasesResult": result_json_list + env_failed_results
    }
```

## 风险 & 缓解

| 风险                                                                | 影响 | 缓解措施                                                                                                                           |
| ------------------------------------------------------------------- | ---- | ---------------------------------------------------------------------------------------------------------------------------------- |
| 采集线程 SSH 失败影响主流程                                         | 高   | 线程内 catch 所有异常；daemon=True；独立 SSH 连接不复用主线程 channel                                                              |
| HTML 文件写盘瞬间被读到不完整内容                                   | 低   | 单文件解析 catch Exception 跳过，60s 后下次采集自然恢复                                                                            |
| 进度文件污染最终结果校验                                            | 中   | 进度文件隔离在 `progress_<suffix>/` 目录，不覆盖最终 XML；不设置 `local_results_xml` / `remote_results_xml` 字段                   |
| stop + join 超时线程未退出                                          | 低   | daemon=True 保证主进程退出时线程自动结束；timeout 10s 足够                                                                         |
| 远端 TestCases 目录不存在（pytest 尚未生成日志）                    | 低   | `find` 命令 `2>/dev/null` 静默处理；本地模式 `exists()` 检查                                                                       |
| 并发环境块间的线程名冲突                                            | 低   | 线程名含 `env_id`，天然唯一                                                                                                        |
| 多线程并发写 `_env_failed_results`                                  | 中   | `_allocate_environments_and_execute` 在 ThreadPoolExecutor 线程中调用，`list.extend` 是线程安全的                                  |
| 全部 env 失败时无 XML 导致 report.json 不生成                       | 中   | `upload_log_to_obs` 无 XML 但有 `env_failed_results` 时直接写 report.json                                                          |
| SSH shell 命令兼容性（sed/grep 差异）                               | 低   | 使用 POSIX 兼容的 `sed -n` 提取模式，不依赖 `grep -P`；测试覆盖常见远端发行版                                                      |
| `env_failed_results` 与正常 `testCasesResult` 字段格式不一致        | 中   | 结果 dict 严格遵循 `name`/`number`/`beginTime`/`endTime`/`state`/`description` 六字段，与 `_parse_testcase` 输出一致               |
| `env_failed_results` 缺少 `resultDownloadUrl`/`envDownloadUrl` 字段 | 低   | env 失败用例未执行，无日志和环境产物可下载，报告中下载链接为空属预期行为；如需展示可在 `EnvFailedResultGenerator` 中补空字符串字段 |
| `case_list` 为空时返回空列表                                        | 低   | `EnvFailedResultGenerator` 检查 `case_list` 为空时返回 `[]`                                                                        |

## 跨仓影响

无跨仓影响。本次仅在 `openlibing-pytest-executor/pytest-executor/` 内部修改。
