# QEMU任务调度系统设计

> 本文与代码基线 `master@b4f45f8` 对齐，最后更新于 2026-12-07。文中以「类名#方法名」定位实现，不标注易漂移的行号。

## 1. 系统定位

QEMU 任务调度系统是 `openlibing-simulation` 的核心执行模块，负责 QEMU 仿真环境的全生命周期管理：任务创建与参数校验、节点环境申请、模拟器与镜像分发、QEMU 容器部署、状态流转、环境关闭回收，以及**启动恢复**与**超时自动回收**两类兜底机制。

## 2. 业务边界

| 边界类型 | 说明                                                                                                                                           |
| -------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| 上游依赖 | 节点管理模块（`NodeManageService`，负责环境申请与机器分配）、YAML 规格数据（`t_qemu_yaml_manage` / `t_qemu_yaml_content`，由节点分配链路读取） |
| 下游依赖 | MySQL、分布式锁服务（`DistributedLockService`）、SSH 隧道（`JschUtil`）                                                                        |
| 外部接口 | 经中间节点 ECS 的 SSH 隧道访问目标仿真机器                                                                                                     |
| 对外接口 | QEMU 任务 6 个接口 + 额外参数命令白名单 2 个接口，统一前缀 `/simulation/qemu`（详见 §4）                                                       |

## 3. 领域模型

### 3.1 核心实体

| 实体                     | 说明                                                    | 关键字段                                                                                                                                                                                                                                                          |
| ------------------------ | ------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `QemuTaskEntity`         | 任务主实体，继承 `SimulationVerificationTaskBaseEntity` | `id`、`name`、`status`、`createBy`、`environmentId`、`provisionType`（public/private）、`lastDispatchTime`、`config`、`runStatusList`                                                                                                                             |
| `QemuTaskConfigEntity`   | 任务配置                                                | `taskId`、`engineId`、`engineType`、`vmNum`、`nodeNumber`、`executeCommand`、`networkConfigInfo`、`networkConfig`（`List<ParameterCustomization>`）、`yamlManageId`、`yamlManageName`、`serverIp`、`qcowId`、`extraCommand`、`timeoutMinutes`、`scene`、`numaCpu` |
| `QemuContext`            | 一次部署的执行上下文（进程内）                          | `task`、`engine`、`remoteConnectList`、`envId`、`proxyPath`、`dockerName`、`runScript`、`basicPort`、`tunnelMap`（按 serverIp 维度）                                                                                                                              |
| `QemuRemoteConnect`      | 单台目标机器的连接与路径信息，继承 `RemoteConnect`      | `serverDeployPath`、`targetPath`、`qcowPath`、`patchPath`、`taskPath`、`confPath`、`scriptPath`、`yamlContentId`、`portList`                                                                                                                                      |
| `QemuPort`               | 端口映射项                                              | `serverName`、`portMapping`、`comment`                                                                                                                                                                                                                            |
| `QemuTaskViewInfoEntity` | 端口分配记录（对外环境视图的数据源）                    | `taskId`、`ip`、`tcpPort`、`qemuStartPort`、`qemuEndPort`、`thirdPort`、`controllerPort`、`containerName`                                                                                                                                                         |
| `QemuNodeInfoEntity`     | 节点 SSH 凭据（按节点下发）                             | `taskId`、`ip`、`username`、`password`（加密）、`port`                                                                                                                                                                                                            |
| `QemuExtraCommandEntity` | 额外参数命令白名单                                      | `id`、`name`、`creator`                                                                                                                                                                                                                                           |
| `LockEntity`             | 分布式锁实体                                            | `lockName`、`createdAt`、`expiredAt`、`ownerToken`（`@ToString.Exclude`）                                                                                                                                                                                         |

### 3.2 任务状态机

状态常量定义于 `Constans` 与 `QemuTaskServiceImpl`，实际流转如下：

```mermaid
stateDiagram-v2
    [*] --> DISPATCHING: 创建任务（落库即派发中）
    DISPATCHING --> READY: 部署成功（记录 deploy_success_time）
    DISPATCHING --> FAILED: 环境申请失败 / 部署失败 / 恢复超重试上限
    READY --> ENV_CLEAN: 发起关闭（仅 READY 经「清理中」中间态）
    ENV_CLEAN --> ENDED: 清理成功
    ENV_CLEAN --> ENV_CLEAN_FAILED: 任一节点清理失败
    ENDED --> ENDED: 发起关闭且清理成功（原地保持）
    FAILED --> CLOSED: 发起关闭且清理成功
    CLOSED --> CLOSED: 再次关闭且清理成功（原地保持）
    ENV_CLEAN_FAILED --> CLOSED: 发起关闭且清理成功
    ENDED --> ENV_CLEAN_FAILED: 清理失败
    FAILED --> ENV_CLEAN_FAILED: 清理失败
    CLOSED --> ENV_CLEAN_FAILED: 清理失败
    ENV_CLEAN_FAILED --> ENV_CLEAN_FAILED: 清理再次失败
    FAILED --> [*]
    CLOSED --> [*]
    ENV_CLEAN_FAILED --> [*]
    ENDED --> [*]
    READY --> [*]: 超时自动回收走同一关闭链路
```

要点：

- 创建即置 `DISPATCHING`，真正的执行在异步线程池中进行，接口立即返回。
- 关闭**仅允许**在 `READY` / `FAILED` / `CLOSED` / `ENDED` / `ENV_CLEAN_FAILED` 状态下发起，其余状态直接返回 400 并回传当前状态（`QemuTaskServiceImpl#closeAutoQemuTask`）。
- 关闭清理失败时状态置 `ENV_CLEAN_FAILED`，且**保留** `t_qemu_task_view_info` 端口记录，避免端口被重新分配后与残留容器冲突。

关闭操作对每种合法前置状态的终态（`QemuTaskServiceImpl#resultOperation` / `#cleanDeploy`）：

| 前置状态           | 是否经 `ENV_CLEAN` 中间态 | 清理成功终态 | 清理失败终态       |
| ------------------ | ------------------------- | ------------ | ------------------ |
| `READY`            | 是                        | `ENDED`      | `ENV_CLEAN_FAILED` |
| `ENDED`            | 否                        | `ENDED`      | `ENV_CLEAN_FAILED` |
| `FAILED`           | 否                        | `CLOSED`     | `ENV_CLEAN_FAILED` |
| `CLOSED`           | 否                        | `CLOSED`     | `ENV_CLEAN_FAILED` |
| `ENV_CLEAN_FAILED` | 否                        | `CLOSED`     | `ENV_CLEAN_FAILED` |

> 注：`ENV_CLEAN` 中间态仅在从 `READY` 关闭时短暂写入；`ENDED` 关闭后原地保持 `ENDED`，其余非 `READY` 状态关闭成功后统一落到 `CLOSED`。

## 4. 接口清单

| API 路径                                          | 方法 | 功能                               | 关键入参                                                           |
| ------------------------------------------------- | ---- | ---------------------------------- | ------------------------------------------------------------------ |
| `/simulation/qemu/auto/task`                      | POST | 创建自动化任务（异步部署）         | `QemuTaskCreateDTO`                                                |
| `/simulation/qemu/auto/task`                      | GET  | 查询任务详情                       | `id`、`executor`（可选）                                           |
| `/simulation/qemu/auto/task/close`                | POST | 关闭任务（异步回收）               | `QemuTaskCloseDTO`（`id` / `operation` / `executor`）              |
| `/simulation/qemu/auto/task/env`                  | GET  | 查询仿真环境视图（**不返回密码**） | `taskId`、`executor`（可选）                                       |
| `/simulation/qemu/auto/task/env/credential`       | GET  | 按节点单独获取 SSH 凭据            | `taskId`、`ip`、`port`、`executor`（可选）                         |
| `/simulation/qemu/auto/task/list`                 | GET  | 分页查询任务列表（创建时间倒序）   | `status`（可选）、`serverIp`（可选）、`pageNo`、`pageSize`（≤100） |
| `/simulation/qemu/extra/command/add` `.../delete` | POST | 额外参数命令白名单的新增 / 删除    | 见 §8                                                              |

删除类语义在本模块表现为「关闭」，统一使用 POST。归属校验（`checkTaskOwner`）的身份来源恒为请求头 `X-Openlibing-User`（且需 `security.internal-auth.enabled=true`）；controller 的 `executor` 参数当前**不参与**归属判定（`resolveOperator` 只读该请求头）。因此无网关注入该头的直连调用会因操作者为 `null` 被拒（403）——**直连访问必须由网关或网络策略禁止**，属弱鉴权点（见 §11）。

## 5. 核心流程

### 5.1 创建与异步部署

```mermaid
sequenceDiagram
    autonumber
    participant C as 客户端
    participant Ctrl as QemuTaskController
    participant Svc as QemuTaskServiceImpl
    participant Pool as TASK_EXECUTOR
    participant Node as NodeManageService
    participant SSH as JschUtil
    participant DB as MySQL

    Ctrl->>Svc: saveAutoQemuTask(QemuTaskCreateDTO)
    Svc->>Svc: checkParam（identity/engine/qcow/network 等校验）
    Svc->>Svc: applyExtraCommand（白名单 + 字符集校验）
    Svc->>Node: checkSpecifiedServer（指定机器时同步预检）
    Svc->>DB: insertOrUpdateTask(status=DISPATCHING) + insertOrUpdateConfig
    Svc-->>Ctrl: 200 + 任务实体（立即返回）
    Svc->>Pool: execute → executeTask
    Pool->>Node: saveNodeManageTask（申请环境）
    Pool->>DB: 轮询 t_server_task 状态（最长 3 分钟，每 5 秒）
    alt 环境失败 / 超时
        Pool->>DB: status=FAILED，写 log_info
    else 环境就绪
        Pool->>SSH: 建立隧道、上传模拟器 / qcow、写 env.ini 与 aes.key
        Pool->>SSH: 执行 start_qemu.sh / connect.sh 等
        Pool->>DB: status=READY + deploy_success_time
    end
```

要点：

- 校验项包括引擎存在性、镜像存在性、网络参数、容器数量等；`engineType` 支持 `lingQuQemu` / `npuQemu` / `matrixSvrQemu`。
- 指定了 `serverIp` 时按私有化（`provisionType=private`）发放，否则由资源池自动分配（`public`）；public 任务环境就绪后会把首台机器 IP 回填到 `t_qemu_task_config.server_ip`。
- 部署密钥 `aes.key` 每次部署**随机生成**（`PasswordUtils.generatePassword(32)`），仅用于本次 `env.ini` 解密，与库内凭据加密用的 `security.aesgcm.key` 无关；部署结束（无论成败）在 `finally` 中删除目标节点上的 `aes.key` 并关闭全部隧道。
- 运行阶段记录写入 `t_simulation_verification_run_status`（`environment_prepare`、`qemu_deployment` 两段）。

### 5.2 关闭与回收

`closeAutoQemuTask` 只做状态白名单校验并把 `resultOperation(id, "close", "")` 提交到线程池，立即返回「环境关闭中」。真正的清理在 `resultOperation` → `cleanDeploy`：

1. 释放节点资源（`NodeManageService#releaseNodeManageTask`）；
2. 逐节点执行 `lingquQemuClose`（停容器、删任务目录、清理密钥）；
3. **全部节点成功**才删除 `t_qemu_task_view_info` 释放端口，否则置 `ENV_CLEAN_FAILED` 并保留端口记录；
4. 写入 `end_time`。

### 5.3 启动恢复（新增）

应用重启后，派发中断的任务需要重新拉起。机制由两个组件组成：

| 组件                                       | 职责                                                                                                                                      |
| ------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------- |
| `schedule/QemuTaskStartupRecoveryRunner`   | `ApplicationRunner`，启动完成后**延迟 120 秒**（等滚动发布中的旧 Pod 退出），在单线程守护线程池中执行一次恢复；`@PreDestroy` 时关闭线程池 |
| `service/impl/QemuTaskRecoveryServiceImpl` | 获取启动恢复锁 → 清理启动前遗留的分布式锁（保留恢复锁本身）→ 扫描 `DISPATCHING` 任务 → 逐任务重部署                                       |

恢复规则：

- 只恢复 `lastDispatchTime` 早于 `dispatch-grace-seconds`（默认 120 秒）的任务，避免误抢刚提交的任务。
- 单任务重跑前先抢 `qemu_task_exec_{taskId}` 执行锁；清理残留（停容器、删远端目录、释放环境与端口、清运行态）后用**同一 taskId** 重新部署。
- `retryCount >= 8` 直接置 `FAILED` 并写日志，不再重试。
- 恢复锁在提交后继续持有到 `startup-lock-min-hold-seconds`（默认 600 秒），避免另一副本重启后重复恢复同一批任务。
- 两个组件均带 `@ConditionalOnProperty(matchIfMissing = true)`，可通过 `qemu.recovery.enabled=false` 关闭。

### 5.4 超时自动回收（新增）

`schedule/QemuTaskTimeoutCleanTask` 每 2 分钟（`qemu.timeout-clean.cron`）执行一次：

1. 抢巡检锁 `simulation_qemu_timeout_clean_lock`（TTL 300 秒），同一时刻只允许一个副本扫描；
2. `findTimeoutTaskIds` 按「`deploy_success_time` + 任务配置的 `timeout_minutes`」筛选已超时的任务；
3. 对每个任务调 `closeTaskByTimeout`：确认仍为 `READY` → 抢执行锁 → 提交异步关闭。

未配置 `timeout_minutes` 的任务不参与超时回收。

## 6. 并发与分布式锁

所有锁基于 MySQL 表 `distributed_lock`，接口语义见《分布式锁系统设计.md》。本模块使用的锁：

| 锁名模式                             | 用途                                                     | TTL                                            | 重试                |
| ------------------------------------ | -------------------------------------------------------- | ---------------------------------------------- | ------------------- |
| `qemu_task_exec_{taskId}`            | 任务级执行锁，正常部署与启动恢复共用，防止多副本重复执行 | 默认 120 秒，守护线程每 40 秒续期              | 单次获取            |
| `qemu_port_ip_{ip}`                  | 端口分配                                                 | 1800 秒                                        | 最多 120 次 × 10 秒 |
| `qemu_file_{ip}_{engineId\|qcowId}`  | 模拟器 / 镜像上传                                        | 3600 秒（qcow 7200 秒）                        | 最多 300 次 × 10 秒 |
| `qemu_image_{ip}_{version}`          | 节点 docker 镜像加载                                     | 同文件锁                                       | 同文件锁            |
| `simulation_startup_recovery_lock`   | 启动恢复互斥                                             | 获取 600 秒；续期用 `startup-lock-ttl-seconds` | 单次获取            |
| `simulation_qemu_timeout_clean_lock` | 超时巡检互斥                                             | 300 秒                                         | 单次获取            |

执行锁由 `LOCK_RENEWER`（2 线程守护调度池）定时 `renewLock`，执行结束后 `renewFuture.cancel` 并释放，形成获取与释放成对。

## 7. 端口管理

端口分配实现于 `QemuTaskServiceImpl#doAllocatePortsAndSave`：

- 先在 **3000–5000** 区间查找**连续 11 个**空闲端口；
- 空闲判定 = 数据库 `t_qemu_task_view_info` 中同 IP 已分配端口 ∪ 节点上 `ss -tuln` 实际监听端口（一次全量查询，替代逐端口探测；解析为空视为异常并中止分配）；
- 11 个端口的用途映射：

| 端口                            | 偏移    | 用途            |
| ------------------------------- | ------- | --------------- |
| `tcpPort`                       | 起始    | SSH / 基础端口  |
| `qemuStartPort` ~ `qemuEndPort` | +1 ~ +8 | QEMU 实例端口段 |
| `thirdPort`                     | +9      | 第三方服务端口  |
| `controllerPort`                | +10     | 控制器端口      |

分配结果写入 `t_qemu_task_view_info`，既是环境视图的数据源，也是端口占用的事实记录。本模块**没有** FREE / ALLOCATED / IN_USE 状态机。

## 8. 额外参数命令白名单（新增）

`t_qemu_extra_command` 维护允许追加到 `env.ini` 的命令名白名单，由 `QemuExtraCommandController`（`/simulation/qemu/extra/command/add|delete`）管理：

- 新增：`name` 必填、不可重复，失败返回 400；
- 删除：仅创建人可删除（`X-Openlibing-User`）；
- 使用：创建任务时 `extraCommandList` 中每一项必须命中白名单，且满足字符集 `^[A-Za-z0-9._=,:/@+-]+$`（拒绝空格、引号、换行与 shell 元字符，防 `env.ini` 注入），通过后按空格拼接写入 `t_qemu_task_config.extra_command`。
- `env.ini` 写入方式：多个白名单项以**单个空格**拼接为 `extra_command` 字符串，后续作为 `env.ini` 的追加内容被 shell `source` 执行。
- 键值覆盖风险：字符集允许 `=`，因此白名单项可写成 `KEY=VALUE` 形式；一旦其 `KEY` 与 `env.ini` 中已有键同名，将在 source 时**覆盖**原有取值。新增白名单项时应避免与既有键冲突。
- 授权与审批：`add` 接口无专门的角色校验或审批流，仅将 `X-Openlibing-User` 记为 `creator`；`delete` 仅允许创建人删除。白名单变更本身即等价于「授权追加写入 `env.ini`」，需依赖调用方管控。

## 9. 数据库表

| 表                                     | 用途                                                                          |
| -------------------------------------- | ----------------------------------------------------------------------------- |
| `t_simulation_verification_task_base`  | 任务主表（状态、创建人、环境 ID、派发时间、重试次数、部署成功时间、结束时间） |
| `t_qemu_task_config`                   | 任务配置（引擎、镜像、网络、YAML、额外命令、超时分钟等）                      |
| `t_qemu_task_view_info`                | 端口分配记录                                                                  |
| `t_qemu_node_info`                     | 节点 SSH 凭据（密码二次加密）                                                 |
| `t_qemu_extra_command`                 | 额外参数命令白名单                                                            |
| `t_qemu_run_script`                    | 历史脚本表，当前 Service 层已无读写入口                                       |
| `distributed_lock`                     | 分布式锁                                                                      |
| `t_simulation_verification_run_status` | 运行阶段记录                                                                  |

## 10. 配置项

```yaml
qemu:
  recovery:
    enabled: true # 启动恢复开关
    startup-delay-seconds: 120 # 启动后延迟
    dispatch-grace-seconds: 120 # 只恢复早于该值的 DISPATCHING 任务
    startup-lock-ttl-seconds: 180 # 启动恢复锁续期 TTL
    startup-lock-min-hold-seconds: 600 # 启动恢复锁最小持有时间
    exec-lock-ttl-seconds: 120 # 执行锁 TTL
    exec-lock-renew-seconds: 40 # 执行锁续期间隔
  timeout-clean:
    enabled: true
    cron: 0 */2 * * * ?
    lock-ttl-seconds: 300
```

另有由 Nacos / Apollo 下发的 `qemuProxyNodeIp`（中间节点 ECS）、`security.part1`、`security.aesgcm.key`、`security.internal-auth.enabled` 等。

## 11. 已知局限

| #   | 局限                         | 说明                                                                                                                                     |
| --- | ---------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | 部署执行无条件走异步         | 创建接口返回 200 仅代表「已受理」，调用方需轮询任务状态                                                                                  |
| 2   | 环境轮询超时 3 分钟          | `executeTask` 内固定 180 秒，未做成可配置                                                                                                |
| 3   | 单机部署分支                 | `lingquQemuExecute` 当前仅处理单机（`remoteConnectList.size() == 1`），多机直接返回失败                                                  |
| 4   | `t_qemu_run_script` 为遗留表 | Service 层已无读写入口，仅建表脚本保留                                                                                                   |
| 5   | 端口范围为固定常量           | 3000–5000 / 连续 11 个为硬编码，扩容需改代码                                                                                             |
| 6   | 启动恢复不区分副本角色       | 依赖分布式锁互斥，无法指定由哪个副本执行恢复                                                                                             |
| 7   | 身份依赖网关注入头（弱鉴权） | 归属校验只信任 `X-Openlibing-User`（且 internal-auth 开启），`executor` 参数不参与判定；无该头的直连调用一律 403，直连必须由网络策略禁止 |
