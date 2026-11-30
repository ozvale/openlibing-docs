# Qemu 仿真任务可配置超时、部署成功时间与定时回收

## 需求背景

- 业务 Issue：待创建/关联（Phase 1 闸门，PR 创建前确认）。
- 现状：
  - Qemu 任务创建接口（`POST /simulation/qemu/auto/task`）只能创建并部署环境，**没有超时控制**。
  - 任务部署成功后若调用方忘记关闭，环境（节点、端口、容器）会一直被占用，只能人工排查清理。
- 目标：
  - 创建接口支持按任务配置超时时间（分钟）。
  - 记录部署成功时间，作为超时计时起点。
  - 部署成功后由定时任务按超时时间自动回收，未配置超时时间的任务不参与回收。

## 功能描述

做什么：

- `t_qemu_task_config` 新增 `timeout_minutes`（INT，可空）：任务超时时间，单位分钟；为空表示不参与超时回收。
- `t_simulation_verification_task_base` 新增 `deploy_success_time`（TIMESTAMP）：部署成功时间。
- 创建接口 `QemuTaskConfigCreateDTO` 新增 `timeoutMinutes`（可选，1 ~ 525600），透传到实体与 `insertOrUpdateConfig`；查询接口 `findTaskById` 一并返回。
- 部署成功（`resultOperation` 走到 READY）时写入 `deploy_success_time`。
- 新增定时任务 `QemuTaskTimeoutCleanTask`：
  - 扫描 `status = READY` 且 `deploy_success_time + timeout_minutes < now` 的任务（`timeout_minutes` 为空/非正数不参与）。
  - 复用现有 close 关停流程回收环境（释放节点/端口、清理容器、写 `end_time`、状态置 `ENDED`）。
  - 多副本通过 `DistributedLockService` 巡检锁互斥，任务级复用 `qemu_task_exec_<taskId>` 执行锁防止与部署/用户关闭并发。

不做什么：

- 不改动现有 close 接口语义；超时回收只是复用同一套清理逻辑。
- 不做超时提醒/通知。
- 不修改 `t_simulation_verification_task_base` 现有字段含义，不迁移历史数据。

## 验收标准

- [ ] 创建接口可传 `timeoutMinutes`；不传时任务不参与超时回收；非法值（<=0、超过 525600）被拒绝。
- [ ] 部署成功任务写入 `deploy_success_time`；查询接口可返回该时间与超时配置。
- [ ] 定时任务可扫描出超时任务并提交回收，回收后任务状态与人工关闭一致（ENDED / ENV_CLEAN_FAILED）。
- [ ] `timeout_minutes` 为空的任务永远不会被定时任务选中。
- [ ] 多副本部署时同一时刻只有一个副本执行扫描（巡检锁）。
- [ ] `mvn test` 通过（含新增单测），JaCoCo 行覆盖率不低于 20%。
- [ ] pre-commit 通过；业务 PR 关联 Issue 并打 `ai-assisted` 标签。

## 影响范围

- 仓：openlibing-simulation（业务代码），openlibing-docs（本 spec）。
- 数据库：`t_qemu_task_config`、`t_simulation_verification_task_base` 各新增 1 列（Liquibase changelog）。
- 接口：创建接口新增可选字段（向后兼容）；查询接口新增返回字段。
- 不影响：现有部署/恢复流程、节点管理、资源管理接口、Dockerfile、pom 依赖。
