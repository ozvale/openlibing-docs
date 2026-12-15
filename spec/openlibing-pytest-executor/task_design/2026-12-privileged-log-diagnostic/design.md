# Nightly 失败用例特权诊断日志自动采集 — 技术设计

## 方案概述

新增 `pytest-executor/src/diagnostic/` 子包，封装「环境级失败判定 → 按 node 申请非占卡特权容器 →
执行 `dmesg` / `msnpureport -f` 并回收产物 → 无条件释放特权容器」闭环。由
`SchedulerRunner._allocate_environments_and_execute` 在**释放测试环境之前**调用，因此现场在整个采集
期间保持存活，采集完成后统一释放。

## 架构决策

1. **失败判定归属 xml 层**：在 `XmlProcessor` 增加静态方法 `has_failed_case(xml_files)`，
   逐个解析 `testcase` 的 `failure` / `error` 节点；调度侧只按环境聚合结果做门禁，避免在
   `run_scheduler` 里重复实现 xml 解析。
2. **node 记录就地回填**：`EnvironmentManager` 在两处按 `name` 匹配设备时回填 `node`
   （apply 响应 `devices.nodes_1`、状态轮询 `groups.nodes_1`），取 `env_res.get("node")`，
   只在非空时写入，兼容不返回该字段的调度端。
3. **特权容器生命周期独立**：特权容器 env_id 由 `PrivilegedLogCollector` 自己持有，**不进入**
   `EnvironmentManager.task_ids`，因此不会被 `release_all()` 回收、也不受 `--debug_keep_env` /
   `preserve_env` 影响，在 `finally` 中一定释放。
4. **命令超时双保险**：远端用 `timeout -s KILL <T>` 包裹命令，退出码单独落盘（`dmesg.exit` /
   `msnpureport.exit`，仅存在于特权容器内，不随日志目录回传）；SSH channel 侧再设
   `channel_timeout = T + 30` 兜住网络挂死。
   命令 stdout/stderr 一律重定向到远端文件，避免大输出撑爆 channel 缓冲区。
5. **导出目录按时间戳目录回收**：`msnpureport -f` 执行时已在 `/tmp/privileged-diag` 下，
   产物是同级的 `YYYY-MM-DD-HH-MM-SS` 时间戳目录；按该模式筛出后逐个 `tar -czf` 打包，
   并记录打包后文件大小。目录不存在（命令失败或超时）时只记日志不报错。
6. **`--docker` 参数按运行时自适应**：特权容器只由 k8s provider 申请，运行时通常是
   containerd，此时带 `--docker` 会被 msnpureport 以 255 拒绝
   （`--docker only used in docker env.`）；仅在 cri-dockerd 等 docker 运行时下才必须带。
   因此先不带 `--docker` 执行，失败再补该参数重试一次，常规路径只跑一次，
   两条命令的输出都落在流水线日志。
7. **上传保持独立目录**：`dmesg-msnpureport-log` 在 `LogArchiver.archive_conf_log_zip()` 中排除，
   保持为独立目录，由 `ObsClientUtil.put_file(archive_log_dir)` 递归上传。
8. **心跳复用现有组件**：特权容器申请成功后启动 `LeaseHeartbeatClient`（TTL 取
   `Config.privileged_log_health_ttl_seconds`，默认 600），释放前先 stop。
9. **安全前置判断**：仅当 `Config.privileged_log=True`、`env_provider == k8s`、
   非 Co-located / 非 `exec_in_runner`、非 mock task、`env_apply_status == SUCCESS` 时执行；
   其余情况打一条 INFO/WARNING 后跳过，不申请任何资源。

## 关键流程

```
_allocate_environments_and_execute(env_case_info)
├── allocate_environments()            # 记录 device.node
├── run_tests_on_host()                # 结果 xml 落盘
└── finally
    ├── heartbeat.stop()
    ├── PrivilegedLogCollector.collect_if_needed(env_case_info, is_mock_task)
    │   ├── 门禁判断（开关/provider/状态/mock）→ 不满足直接返回
    │   ├── has_failed_case(本环境 xml) → 无失败直接返回
    │   └── for device in device_list:
    │       ├── node = device.get("node")，缺省跳过并告警
    │       ├── env_id = apply_privileged_env(node, device.image_label)
    │       ├── heartbeat.start()
    │       ├── 轮询至 Running/Ready → 取 pod_ip / ssh_port / 账号
    │       ├── mkdir -p /tmp/privileged-diag
    │       ├── timeout dmesg        > dmesg.log / dmesg.exit
    │       ├── timeout msnpureport -f > msnpureport.log / msnpureport.exit
    │       ├── 打包存在的导出目录 → *.tar.gz
    │       ├── scp -r → archive_log_dir/dmesg-msnpureport-log/{unique_id}-{node}/
    │       └── finally: heartbeat.stop() + release_env_k8s(特权 env_id)
    └── release_env(task_id, preserve_env)   # 原有测试环境释放逻辑不变
```

## 涉及文件

| 文件                                                     | 操作 | 说明                                                                                                                        |
| -------------------------------------------------------- | ---- | --------------------------------------------------------------------------------------------------------------------------- |
| `pytest-executor/main.py`                                | 修改 | 新增 `--privileged_log`（`store_true`，默认 False）并写入 Config                                                            |
| `pytest-executor/src/scheduler/scheduler_config.py`      | 修改 | 新增 `privileged_log`、`privileged_log_cmd_timeout_seconds`、`privileged_log_health_ttl_seconds`、`privileged_log_dir_name` |
| `pytest-executor/src/scheduler/env_manager.py`           | 修改 | apply 响应与状态轮询回填 `node`                                                                                             |
| `pytest-executor/src/diagnostic/__init__.py`             | 新增 | 导出 `PrivilegedLogCollector`                                                                                               |
| `pytest-executor/src/diagnostic/privileged_log.py`       | 新增 | 特权容器申请、就绪等待、命令执行、产物回收、释放                                                                            |
| `pytest-executor/src/report/xml_processor.py`            | 修改 | 新增 `has_failed_case` 环境级失败判定                                                                                       |
| `pytest-executor/src/report/log_archiver.py`             | 修改 | `all_conf_log.zip` 排除诊断日志目录                                                                                         |
| `pytest-executor/src/run_scheduler.py`                   | 修改 | 初始化采集器、创建大目录、失败后触发采集                                                                                    |
| `pytest-executor/tests/test_privileged_log_collector.py` | 新增 | 门禁、payload、目录命名、异常路径释放                                                                                       |
| `pytest-executor/tests/test_xml_processor_has_failed.py` | 新增 | 失败判定单测                                                                                                                |
| `pytest-executor/tests/test_env_manager_device_match.py` | 修改 | 补充 node 回填断言                                                                                                          |

## 特权容器申请参数

```json
{
  "env_definition": {
    "nodes_1": [
      {
        "cpu_arch": "ARM",
        "name": "device",
        "res_type": "container",
        "privileged": true,
        "image_label": "<复用原 device 的 image_label>"
      }
    ]
  },
  "extend_env_comments": {
    "job_info": "<platform>-<job_unique_id>"
  },
  "ssh_mesh": "group",
  "extend_labels": { "kubernetes.io/hostname": "<device.node>" },
  "health_ttl": 600
}
```

`job_info` 与正常测试容器申请时格式完全一致，不加额外后缀。

## 日志目录结构

```
archive_log_dir/
└── dmesg-msnpureport-log/
    ├── <unique_id>-<node_1>/
    │   ├── dmesg.log                      # 集群侧原始 dmesg 输出
    │   └── msnpureport-<timestamp>.tar.gz # msnpureport -f 导出目录打包
    └── <unique_id>-<node_2>/ ...
```

## 风险 & 缓解

| 风险                 | 缓解                                                                                                             |
| -------------------- | ---------------------------------------------------------------------------------------------------------------- |
| 特权容器泄漏占资源   | `try/finally` 保证释放；释放异常只记录不抛出；不受 `debug_keep_env` 影响                                         |
| 诊断命令挂死         | 远端 `timeout -s KILL` + channel 超时双保险；退出码单独落盘（137 = 被 KILL，124 = 默认 TERM 超时），仅记录不归类 |
| 导出目录过大影响上传 | 打包后记录体积；超过 OBS 单文件限制时由 `put_file` 跳过并打印 error，不影响主流程                                |
| 调度端不返回 `node`  | 逐 device 告警跳过，不阻塞环境释放与任务结果                                                                     |
| 多环境并行互相覆盖   | 目录按 `{unique_id}-{node}` 隔离，采集器无共享可变状态                                                           |
| 采集拖慢整体任务     | 仅在开启开关且环境失败时触发，单环境内按 node 串行；不占用 NPU                                                   |

## 跨仓影响

无接口契约变更。pytest-orch 侧只需将标签 `privileged-log` 透传为 `--privileged_log` 布尔参数，
不属于本仓改动范围。

关联 Issue：https://gitcode.com/openlibing/openlibing-pytest-executor/issues/121
