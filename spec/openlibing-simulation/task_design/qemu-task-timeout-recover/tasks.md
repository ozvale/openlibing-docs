# Qemu 任务超时回收 — 实现任务

## 进度: 12/12 complete

### 数据库

- [x] D1: `v1.0.0/t_qemu_task_config.xml` 新增 `timeout_minutes`（INT，可空，单位分钟）
- [x] D2: `v1.0.0/t_simulation_verification_task_base.xml` 新增 `deploy_success_time`（TIMESTAMP，可空）

### 实体 / DTO / Mapper

- [x] E1: `QemuTaskConfigEntity` 新增 `timeoutMinutes`
- [x] E2: `QemuTaskConfigCreateDTO` 新增 `timeoutMinutes`（`@Min(1)` / `@Max(525600)`）
- [x] E3: `entity/qemu/SimulationVerificationTaskBaseEntity` 新增 `deploySuccessTime`
- [x] M1: `QemuTaskMapper.xml#insertOrUpdateConfig` 写入/更新 `timeout_minutes`
- [x] M2: `QemuTaskMapper.xml#findTaskById` + `BasicTaskResult` 返回 `timeout_minutes`、`deploy_success_time`
- [x] M3: `SimulationVerificationTaskBaseMapper` 新增 `updateDeploySuccessTime` / `findTimeoutTaskIds` 及 XML

### 业务逻辑

- [x] S1: `QemuTaskServiceImpl#mapConfigDtoToEntity` 透传 `timeoutMinutes`
- [x] S2: `QemuTaskServiceImpl#resultOperation` 在 READY 时写入 `deploy_success_time`
- [x] S3: `QemuTaskService#closeTaskByTimeout` + 实现（执行锁 + 二次状态校验 + 异步 close）
- [x] S4: 新增 `schedule/QemuTaskTimeoutCleanTask`（巡检锁 + 定时扫描 + 异常兜底）
- [x] S5: `application.yaml` 新增 `qemu.timeout-clean.{enabled,cron,lock-ttl-seconds}`

### 测试与验证

- [x] T1: `EntityValidationTest` 覆盖 `timeoutMinutes` 边界
- [x] T2: `QemuTaskServiceImplCleanTest` 覆盖部署成功写时间与 `closeTaskByTimeout` 分支
- [x] T3: 新增 `QemuTaskTimeoutCleanTaskTest`（锁互斥/空结果/提交/异常兜底）
- [x] T4: `mvn -DskipTests compile`、`mvn test` 通过（surefire 报告 0 failure / 0 error）
- [x] T5: pre-commit 通过、业务 PR 关联 Issue 并打 `ai-assisted` 标签（!214、!215、!216）

### 涉及文件

新增 Java：`schedule/QemuTaskTimeoutCleanTask.java`、`src/test/.../schedule/QemuTaskTimeoutCleanTaskTest.java`
修改 Java：`QemuTaskConfigEntity`、`QemuTaskConfigCreateDTO`、`SimulationVerificationTaskBaseEntity`、`QemuTaskService`、`QemuTaskServiceImpl`、`SimulationVerificationTaskBaseMapper`、`QemuTaskServiceImplCleanTest`、`EntityValidationTest`
修改 XML：`mapper/QemuTaskMapper.xml`、`mapper/SimulationVerificationTaskBaseMapper.xml`、`db/changelog/v1.0.0/t_qemu_task_config.xml`、`db/changelog/v1.0.0/t_simulation_verification_task_base.xml`
修改 YAML：`application.yaml`
