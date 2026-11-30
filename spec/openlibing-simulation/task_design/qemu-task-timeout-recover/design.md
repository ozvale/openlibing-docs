# Qemu 任务超时回收 — 技术方案

## 1. 数据模型

### 1.1 t_qemu_task_config 新增 timeout_minutes

changelog：`v1.0.0/t_qemu_task_config.xml`，changeSet id `20261119_add_timeout_minutes_to_t_qemu_task_config`。

| 字段            | 类型      | 说明                                             |
| --------------- | --------- | ------------------------------------------------ |
| timeout_minutes | INT，可空 | 任务超时时间（分钟）；为空表示不参与定时超时回收 |

### 1.2 t_simulation_verification_task_base 新增 deploy_success_time

changelog：`v1.0.0/t_simulation_verification_task_base.xml`，changeSet id `20261119_add_deploy_success_time_to_task_base`。

| 字段                | 类型            | 说明                           |
| ------------------- | --------------- | ------------------------------ |
| deploy_success_time | TIMESTAMP，可空 | 部署成功时间，超时回收计时起点 |

两个 changeSet 均带 `preConditions`（表存在且列不存在，`onFail=MARK_RAN`）和 `rollback`。

## 2. 接口与模型变更

| 位置                                                  | 变更                                                                 |
| ----------------------------------------------------- | -------------------------------------------------------------------- |
| `QemuTaskConfigCreateDTO`                             | 新增 `Integer timeoutMinutes`，`@Min(1)` / `@Max(525600)`，可为空    |
| `QemuTaskConfigEntity`                                | 新增 `Integer timeoutMinutes`                                        |
| `SimulationVerificationTaskBaseEntity`（entity/qemu） | 新增 `Date deploySuccessTime`（JSON 格式化为 `yyyy-MM-dd HH:mm:ss`） |
| `QemuTaskServiceImpl#mapConfigDtoToEntity`            | 透传 `timeoutMinutes`                                                |
| `QemuTaskMapper.xml#insertOrUpdateConfig`             | insert / on duplicate update 增加 `timeout_minutes`                  |
| `QemuTaskMapper.xml#findTaskById` + `BasicTaskResult` | 返回 `config.timeout_minutes`、`base.deploy_success_time`            |

## 3. 部署成功时间写入

`QemuTaskServiceImpl#resultOperation` 中 `Constans.SUCCESS` 会映射为 `READY`。改造后：

```text
resultOperation(taskId, SUCCESS)
  -> status = READY
  -> qemuTaskMapper.updateTaskStatusById(taskId, READY)
  -> taskBaseMapper.updateDeploySuccessTime(taskId, now)
  -> return
```

READY 分支提前返回，与原逻辑等价（原逻辑对 READY 也只是更新状态，不进入 cleanDeploy）。
其它状态（FAILED / close）保持原逻辑不变。

## 4. 定时超时回收

### 4.1 扫描 SQL

`SimulationVerificationTaskBaseMapper#findTimeoutTaskIds(now)`：

```sql
select base.id
from t_simulation_verification_task_base base
inner join t_qemu_task_config config on config.task_id = base.id
where base.status = 'READY'
  and base.is_deleted = '0'
  and config.is_deleted = '0'
  and base.deploy_success_time is not null
  and config.timeout_minutes is not null
  and config.timeout_minutes > 0
  and date_add(base.deploy_success_time, interval config.timeout_minutes minute) < #{now}
```

### 4.2 定时任务

`schedule/QemuTaskTimeoutCleanTask`：

- `@Scheduled(cron = "${qemu.timeout-clean.cron:0 */5 * * * ?}")`，默认每 5 分钟。
- `@ConditionalOnProperty(prefix="qemu.timeout-clean", name="enabled", matchIfMissing=true)`。
- 先获取巡检锁 `simulation_qemu_timeout_clean_lock`（TTL 默认 300s），拿不到直接跳过，保证多副本互斥。
- 扫描到任务后逐个调用 `QemuTaskService#closeTaskByTimeout(taskId)`，`finally` 释放巡检锁。
- 异常只记录 `ExceptionSummary.type(e)`，不打印异常详情，避免敏感信息泄露。

### 4.3 单任务回收

`QemuTaskServiceImpl#closeTaskByTimeout`：

```text
1. taskId 为空 -> false
2. findTaskById，任务不存在或状态 != READY -> false
3. 获取 qemu_task_exec_<taskId> 执行锁（与部署/启动恢复共用），拿不到 -> false
4. 提交 TASK_EXECUTOR 异步执行：
   a. 重新读取任务，状态仍为 READY 才继续（防提交后状态被改变）
   b. resultOperation(taskId, "close", "") -> 复用现有关闭清理流程
   c. finally 释放执行锁（带 ownerToken 校验）
5. 提交失败（如队列满）-> 释放锁并返回 false
```

回收结果与人工关闭一致：

- 有环境且清理成功 -> `ENDED`，写 `end_time`，删除 view info 释放端口记录。
- 清理失败 -> `ENV_CLEAN_FAILED`，保留 view info 以保护端口。

异步提交的收益：关闭流程包含 SSH/容器清理，耗时可能数分钟；异步执行不占用 Spring 调度线程，巡检锁只覆盖扫描与提交，TTL 内即可释放。

## 5. 并发与幂等

| 风险                          | 措施                                                                            |
| ----------------------------- | ------------------------------------------------------------------------------- |
| 多副本同时扫描                | 巡检分布式锁（带 ownerToken，`finally` 释放）                                   |
| 定时回收与部署/启动恢复并发   | 复用任务级执行锁 `qemu_task_exec_<taskId>`                                      |
| 提交后任务被用户关闭/状态变化 | 异步执行前二次读取并校验 `READY`                                                |
| 同一任务重复进入扫描结果      | 扫描按任务 id 返回；状态在 close 开始即被置为 `ENV_CLEAN`，下一轮不再命中 READY |

已知边界：用户手动关闭接口本身未持有执行锁，极端情况下与定时回收同时触发仍可能并发执行清理；这是改造前的既有行为，本次不扩大修改范围。

## 6. 配置项

```yaml
qemu:
  timeout-clean:
    enabled: true # 总开关
    cron: 0 */5 * * * ? # 巡检周期
    lock-ttl-seconds: 300 # 巡检锁 TTL
```

`exec-lock-ttl-seconds` / `exec-lock-renew-seconds` 复用 `qemu.recovery` 下既有配置。

## 7. 测试策略

| 层         | 用例                                                                                          |
| ---------- | --------------------------------------------------------------------------------------------- |
| DTO 校验   | `EntityValidationTest`：null 通过、0 拒绝、1 通过、525601 拒绝                                |
| 部署成功   | `QemuTaskServiceImplCleanTest`：READY 时调用 `updateDeploySuccessTime`                        |
| 单任务回收 | `QemuTaskServiceImplCleanTest`：空 id / 任务不存在 / 非 READY / 锁未获取 / 正常提交并异步关闭 |
| 定时任务   | `QemuTaskTimeoutCleanTaskTest`：锁未获取跳过、无超时任务、正常提交、查询异常仍释放锁          |
| 全量       | `mvn test` + JaCoCo 行覆盖率 >= 20%                                                           |

## 8. 回滚

- 应用回滚：旧版本不读取新字段；若回滚期间仍有个别调用方传 `timeoutMinutes`，建议应用与数据库同批回滚，避免旧版本反序列化行为不一致。
- 数据库回滚：两个 changeSet 均提供 `dropColumn` rollback。
- 定时任务可通过 `qemu.timeout-clean.enabled=false` 立即关闭，无需回滚代码。
