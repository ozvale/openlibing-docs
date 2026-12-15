# Nightly 失败用例特权诊断日志自动采集 — 需求说明

## 需求背景

CI Nightly 任务由插件拉起容器执行测试用例。部分失败用例的根因位于底层（驱动、固件、内核），需要借助
`dmesg`、`msnpureport -f` 等命令定位，但这两条命令依赖特权模式，而插件启动的测试容器默认非特权。

因此需要在插件中引入**按需触发**的特权诊断采集流程：业务通过标签声明是否需要；某环境内有用例失败后，
基于该环境保留的 `envid` 拉起一个非占卡特权容器，执行诊断命令并按环境归集日志，任务结束后统一上传。

## 功能描述

### 做什么

1. **开关**：新增布尔参数 `--privileged_log`（默认 `False`），对应 pytest-orch 侧标签 `privileged-log`，
   图形化界面可配置，业务按需开启；未开启时行为与现状完全一致。
2. **环境级失败判定**：环境执行完、结果 xml 落盘后判定该环境内是否有用例失败（`failure` / `error`），
   有则视为该环境失败；不做用例级判定。
3. **节点记录**：申请测试环境时按 device 记录接口返回的 `node`（与 `ip` / 账号 / 端口同级），
   一个环境可能有多个 device 且 node 不同，需逐 device 记录。
4. **特权容器**：按环境涉及的 node 逐个申请非占卡（不挂载 NPU）特权容器：
   - `privileged = true`、镜像复用原 device 的 `image_label`
   - `extend_labels.kubernetes.io/hostname` 指定记录的 node
   - `health_ttl = 600`，正常心跳；特权容器 env_id 单独记录，**一定释放**，不受 `--debug_keep_env` 影响
5. **诊断命令**：在特权容器内执行 `dmesg`、`msnpureport -f`，设置超时并记录退出码；
   退出码与命令输出打印到流水线日志（便于定位，不随日志目录归档），
   `dmesg.log` 与 `msnpureport -f` 的导出目录打包件回传执行机。
6. **日志归集**：在 `archive_log_dir` 下创建 `dmesg-msnpureport-log`，按 `{unique_id}-{node}` 子目录归档
   （`unique_id` 取 `env_case_info.get("unique_id", "")`，与环境 id 同名，区别于特权容器 env_id），
   随任务统一上传，不并入 `all_conf_log.zip`。
7. **清理释放**：采集完成后销毁特权容器并释放对应测试环境 `envid`。

### 不做什么

- 不做用例级日志归属（同一机器上的日志无法归属到具体用例）。
- 不改造 pytest-orch 侧标签定义与图形化配置（本仓只接收布尔参数）。
- 不改变未开启开关时的默认链路、日志结构与上传内容。
- 不引入新的环境供应商（仅 k8s provider 支持特权容器）。

## 验收标准

- [ ] 未开启 `--privileged_log`：无特权容器申请、无 `dmesg-msnpureport-log` 目录内容，行为与现状一致。
- [ ] 开启且环境内用例全通过：不申请特权容器。
- [ ] 开启且环境内有用例失败：该环境每个 node 各申请一个特权容器，参数含 `privileged=true`
      与 `kubernetes.io/hostname=<node>`，镜像复用 device 的 `image_label`。
- [ ] 特权容器内 `dmesg.log` 与 `msnpureport -f` 打包件落盘到
      `dmesg-msnpureport-log/{unique_id}-{node}/`；命令退出码与输出打印到流水线日志，不随该目录归档。
- [ ] 特权容器在申请失败、命令超时、采集异常等所有路径下都被释放，且不受 `--debug_keep_env` 影响。
- [ ] 多环境并行时目录按环境隔离，互不覆盖。
- [ ] 非 k8s provider / Co-located / mock 模式下安全跳过并给出告警日志。

## 影响范围

| 文件                                                | 变更                                      |
| --------------------------------------------------- | ----------------------------------------- |
| `pytest-executor/main.py`                           | 新增 `--privileged_log` 参数并写入 Config |
| `pytest-executor/src/scheduler/scheduler_config.py` | 新增开关与超时/TTL 配置                   |
| `pytest-executor/src/scheduler/env_manager.py`      | 申请环境时按 device 记录 `node`           |
| `pytest-executor/src/diagnostic/`（新增）           | 特权容器申请、诊断执行、产物回收          |
| `pytest-executor/src/run_scheduler.py`              | 环境级失败判定 + 触发诊断采集             |
| `pytest-executor/src/report/xml_processor.py`       | 新增环境级失败判定方法                    |
| `pytest-executor/src/report/log_archiver.py`        | 诊断日志目录不并入 `all_conf_log.zip`     |
| `pytest-executor/tests/`                            | 新增单测                                  |

关联 Issue：https://gitcode.com/openlibing/openlibing-pytest-executor/issues/121
