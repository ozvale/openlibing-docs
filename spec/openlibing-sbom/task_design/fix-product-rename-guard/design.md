# 【openlibing】【sbom】修复空 packageId 查询异常并加固改名门禁等系列异常处理 — 技术设计

## 方案概述

本需求为生产异常驱动的系列加固与冗余清理（Light 模式）：7 个独立异常修复点 + 1 项无用接口下线收敛为一次交付，共同目标是**把"外部输入异常 / 并发竞争 / 外部服务抖动"从"中断主流程的 5xx 异常"降级为"可观测的空结果或显式业务拒绝"，并清理无调用方的历史遗留入口**。核心改动：漏洞查询入口空参归一（恢复过滤语义）；addProduct 改名门禁（悲观锁 + 安全状态白名单）；batch create\* 事务隔离降级；quartz 锁原子化抢占（单语句 upsert）；VCS/UVP 外部调用兜底容错；SPDX 许可证列表离线加载；SbomController 6 个无用接口下线。除 SbomController 冗余入口下线外无在用接口契约变化、无 schema 变化、无新增组件。

## 问题清单与修复设计

### 1. queryVulnerability 空 packageId → IAE/NPE

**现状缺陷**：前端不传 `packageId`（空串）时 `UUID.fromString("")` 抛 `IllegalArgumentException: Invalid UUID string`（生产堆栈）；传 null 时 `findById(UUID.fromString(null))` NPE。空串的既有语义是"不按包过滤、查整个产品"，被异常破坏。

**修复设计**（`SbomServiceImpl#queryVulnerability`）：

```java
// packageId 为可选过滤：空串/空白归一为 null（null = 不过滤包、查整个产品），防止 UUID.fromString 抛 IAE
UUID packageUUID = StringUtils.isBlank(packageId) ? null : UUID.fromString(packageId);
```

`packageUUID` 直接传给 `vulnerabilityRepository.findByProductNameAndPackageIdAndSeverityAndVulId(...)`（该查询对 null 条件本就跳过过滤）；后续包查询增加 null 守卫：

```java
// packageUUID 为 null（未传/空串）时跳过包查询，避免 fromString(null) NPE
Package pkg =
    Objects.isNull(packageUUID)
        ? new Package()
        : packageRepository.findById(packageUUID).orElse(new Package());
```

空 `Package` 仅作为 `getVulnerabilityStatus(...)` 的展示兜底（漏洞状态判定按 productType 兜底），不参与过滤条件。

### 2. 改名门禁（addProduct 改名续跑）

**现状缺陷**：同一社区按相同 attr（`@>` 且 `<@`，限定同一 productType）以新名称重复上报时触发"改名续跑"。在途/待重试/漏洞刷新中的作业持有旧名快照（ExecutionContext productName），改名导致后续 step `findByName` 落空（`can't find xxx's product metadata`），任务失败且不可恢复。

**修复设计**（`SbomServiceImpl#addProduct` + `RawSbomRepository`）：

安全状态白名单——无在途（RUNNING / FINISH_PARSE）、无待重试（FAILED）、无漏洞刷新（VUL_REFRESHING）任务，即仅以下三者可安全改名：

```java
private static final Set<String> RENAME_ALLOWED_TASK_STATUSES =
    Set.of(
        SbomConstants.TASK_STATUS_WAIT,          // 尚未启动
        SbomConstants.TASK_STATUS_FINISH,        // 已终态（成功）
        SbomConstants.TASK_STATUS_FAILED_FINISH); // 已终态（失败熔断）
```

悲观锁查询（`RawSbomRepository`，投影仅取 id + taskStatus，避免加载 raw_sbom.value 大字段）：

```java
@Lock(LockModeType.PESSIMISTIC_WRITE)
@Query(
    "SELECT rs.id AS id, rs.taskStatus AS taskStatus FROM RawSbom rs "
        + "WHERE rs.product.id = :productId")
List<RawSbomStatusRef> findAllByProductIdWithLock(@Param("productId") UUID productId);
```

`RawSbomStatusRef` 为新增查询投影接口（`UUID getId()` / `String getTaskStatus()`），非实体。

互斥语义：与任务抢占在同一把行锁上排队——自选模式 `for update skip locked` 抢任务、定向模式原子 UPDATE 均先持有行锁，改名校验在同一把行锁上排队，谁先拿锁谁先决定状态，**消除"检查时 WAIT、转眼被作业抢占"的竞态窗口**。

门禁判定（`addProduct` 改名分支）：存在任一 `taskStatus != null && !RENAME_ALLOWED_TASK_STATUSES.contains(taskStatus)` 的 raw_sbom → `logger.warn` + 抛 `AddProductException`（消息含旧名、新名、busy raw_sbom id、当前状态、白名单）；否则放行改名（原"改名续跑，不重复创建"逻辑不变）。

### 3. batch create\* 事务隔离降级

**现状缺陷**：JobRepository create 事务默认 SERIALIZABLE，PG SSI 误伤并发启动 / split 写元数据，产生 40001 报错噪音。

**修复设计**（`JobConfiguration`）：`isolationLevelForCreate = Isolation.READ_COMMITTED`。正确性不依赖隔离级别防重，各机制角色分离：

- **防重（主）**：任务级互斥由上游保证——定向触发走 `selectWaitRawSbomStep.tryOccupy(taskId)` CAS 抢占（仅一个实例能把 WAIT 任务置为 RUNNING），job 级另有 `findRunningJobExecutions` 运行中检查；`JobConfigurationTest` 已覆盖占用 / 启动失败回滚 / 续跑流程；
- **`startTimestamp` 的角色**：经 `JobParametersBuilder.addLong` 传入，属 identifying 参数（参与 JOB_KEY 计算），作用是**保证补偿重试可行**——start 异常回滚 WAIT 后同任务再次触发可创建新 JobInstance，避免"同参数 instance 已存在导致后续 start 永远失败"；它不是防重手段，反而使常规路径每次启动的 JOB_KEY 都不同；
- **唯一约束兜底（极端窗口）**：仅当同任务同毫秒双触发（identifying 参数完全相同 → 同 JOB_NAME + JOB_KEY 并发插入）时，后到者撞 `sbom_job_inst_un` 唯一键，`jobOperator.start` 失败走既有 catch 回滚 WAIT，不产生重复执行；
- **降级的意义**：并发创建的是 JOB_KEY 不同的独立实例，本无逻辑冲突；SERIALIZABLE 下被 PG SSI 谓词冲突误伤（40001 噪音），READ_COMMITTED 消除误伤，正确性由上述机制保证。

### 4. quartz 锁原子化抢占

**现状缺陷**：原实现"查询 → 过期则删 → 插入"多步操作。沿用调用方事务（REQUIRED）时，插入撞 `lock_name` 主键的回滚会把调用方事务标记 rollback-only，吞异常后提交抛 `UnexpectedRollbackException`；即便拆成 REQUIRES_NEW 独立事务，"外层 `deleteLock` 未提交 + 内层新事务插入同名行"仍存在跨事务互等（死锁）窗口。

**修复设计**：抢锁与过期接管合并为**一条原子 SQL**（`QuartzLockRepository#acquireLock`）：

```sql
INSERT INTO quartz_lock (lock_name, lock_by, lock_expire_time)
VALUES (:lockName, :lockBy, TO_CHAR(NOW() + (:expireMinutes * INTERVAL '1 minute'), 'YYYY-MM-DD HH24:MI:SS'))
ON CONFLICT (lock_name) DO UPDATE
  SET lock_by = EXCLUDED.lock_by, lock_expire_time = EXCLUDED.lock_expire_time
  WHERE quartz_lock.lock_expire_time <= TO_CHAR(NOW(), 'YYYY-MM-DD HH24:MI:SS')
```

- 语义：锁行不存在 → 插入即抢占成功；已存在且**已过期** → 本实例接管（UPDATE 命中）；已存在且未过期 → `WHERE` 不命中，语句返回受影响行数 0；
- `QuartzLockManagerImpl` 按受影响行数判定：1 = 抢占成功返回 true；0 = 被其他实例持有且未过期（预期竞争）→ `logger.info` + 返回 false；仓库真异常 → `logger.error` 补堆栈 + 返回 false；
- 单语句在同一事务内完成，消除"查询 → 过期删 → 插入"多步操作的**跨事务互等窗口**；正常锁竞争（锁未过期，受影响行数 0）与过期接管都不产生异常，因此不再需要 `REQUIRES_NEW` 与撞键 `DataIntegrityViolationException` 捕获；随之删除 `deleteLock` / `queryLockByLockName` / `isExpired` 等多步支撑方法；
- **保障边界（数据库真异常）**：上述"无回滚传播"只适用于**正常锁竞争与过期接管**两条路径。若 SQL 真异常（连接中断 / 超时 / 语句错误等），PostgreSQL 会把当前事务置为 aborted，`QuartzLockManagerImpl` 的 `catch` 只保证记录堆栈并返回 false，**不恢复调用方事务**；调用方仍需按自身事务边界回滚 / 重试，不能依赖本方法把事务"救活"。

配套单测（`QuartzLockManagerImplTest`）：抢占成功（行数 1）/ 竞争失败（行数 0）/ 仓库异常三条路径。

### 5. VCS 客户端异常兜底

**现状缺陷**：gitcode/gitee/github 获取仓库信息与许可证失败（网络抖动 / 404 / 响应结构变化）直接中断主流程，外部服务抖动放大为制品处理失败；部分路径日志级别 error 噪音大。

**修复设计**：

| 类                       | 改动                                                                                                                                                                                                                                                                |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `GitCodeApi`             | `getRepoLanguages` catch 范围补 `IllegalArgumentException` / `NullPointerException`；`getRepoLicense` 外层 try/catch Exception → warn + 返回 `""`；`fetchLicenseFromApi` / `fetchLicenseFromRawFile` 各自兜底 warn + 返回 `""`（API 失败自动回落 LICENSE 文件解析） |
| `GiteeApi` / `GithubApi` | `getRepoInfo` / `getRepoLicense` 异常兜底返回 null / `""`，日志降 warn                                                                                                                                                                                              |
| `VcsServiceImpl`         | `getRepoInfo` 兜底返回 null，调用方按"无语言信息"降级处理                                                                                                                                                                                                           |
| `ApigController`         | 业务异常日志降级（error → warn / info），与异常语义对齐                                                                                                                                                                                                             |

兜底值为空时下游按"缺失该字段"处理（如语言列空、许可证空），不再失败任务。

### 6. UVP persistVulScores 逐条容错

**现状缺陷**：任一 severity 的 type/score 解析异常（`findVulScoringSystemByName` 未知类型、`calculateScore` 非法向量）导致整批漏洞评分落库中断。

**修复设计**（`UvpServiceImpl#persistExternalVulRefChunk` 内 persistVulScores 段）：`severities` 数组中的 **null 元素**（`ObjectUtils.isEmpty(severity)` 命中 null / 空容器）**前置跳过**——不进入解析，也避免 null 元素在 catch 日志拼接中二次 NPE；**注意前置跳过只覆盖 null 元素**：非 null 但 type/score 字段为空的 `Severity` 对象不会被前置跳过，仍会进入评分解析，由下方单条 try/catch 兜住（属"单条解析失败"分支，不是前置跳过场景）；`severityName` 在托管实体字段赋值前计算，避免解析异常留下半更新实体；其余单条 severity 处理整段包 try/catch Exception，失败 `logger.error`（含 type/score/scoreValue 三元组与异常堆栈）后 continue 下一条；既有 `NumberFormatException` 分支日志 error → warn（解析回退默认值 0 属预期降级）。配套单测（`UvpServiceImplTest`）：`severities` 为空列表前置返回用例 + 混合用例（`Arrays.asList(null, 合法条目)`：null 元素跳过、合法条目正常落库）+ 评分解析异常用例。

### 7. SPDX 许可证列表离线加载

**现状缺陷**：java-spdx-library 2.0.3 的 `Configuration` 固定从 classpath `/resources/spdx-java-library.properties` 读配置（不读 Spring Environment），生产无法出网访问 spdx.org 时产生 `SpdxListedLicenseException: I/O error reading license TOC` 告警。

**修复设计**：新增 `sbom-web/src/main/resources/resources/spdx-java-library.properties`（嵌套 `resources/` 目录是库的固定 classpath 路径，非笔误）：

```properties
org.spdx.useJARLicenseInfoOnly=true
```

`true` = 跳过在线拉取 license 列表，直接使用 jar 内置数据；需要更新 license 列表时升级 java-spdx-library 依赖版本。

### 8. SbomController 无用接口下线

**现状缺陷**：SbomController 中存在 6 个历史遗留入口，在该通道无任何调用方，属无用接口：

| 接口路径                | 注解              | 说明                           |
| ----------------------- | ----------------- | ------------------------------ |
| `/querySbomPackageList` | `@PostMapping`    | 制品软件包列表查询（旧版分页） |
| `/querySbomPackages`    | `@GetMapping`     | 制品软件包列表查询             |
| `/exportSbomFile`       | `@RequestMapping` | SBOM 文件导出                  |
| `/exportSbom`           | `@RequestMapping` | SBOM 导出                      |
| `/exportPackageSbom`    | `@RequestMapping` | 软件包 SBOM 导出               |
| `/exportAllPackageSbom` | `@RequestMapping` | 制品全部软件包 SBOM 导出       |

同名能力已由 ApigController（APIG 网关通道，对外正式入口）与 InternalController（内部通道）承载，SbomController 侧入口冗余，继续保留只会增加攻击面与维护成本（swagger 暴露无用 endpoint、异常路径无人消费）。

**修复设计**（`SbomController`）：

- 删除上述 6 个 endpoint 方法（含 `@Operation` swagger 描述、`@SaCheckLogin`/鉴权注解、方法体及日志）；
- 同步清理仅被这些入口使用的 `@Autowired` 依赖引用与 import（若某依赖仍被其他在用接口引用则保留）；
- 同步移除/调整 `SbomControllerTest` 中针对这 6 个入口的用例（如 `querySbomPackages` 权限校验、`exportSbom*` 下载分支测试）。

**范围边界（强制）**：

- 仅移除 SbomController 中的 6 个入口；**不动** ApigController / InternalController 中的同名接口及其调用链、service 实现；
- 不删除 `doc/api/` 下的接口文档（文档对应 APIG 通道接口，仍有效）；
- 下线后 `/openlibing-sbom/sbom-api/` 下这 6 个路径返回 404（Spring 默认 NoHandlerFound 行为），对外 APIG 通道（`/sbom-api/*`）行为不变。

## 涉及文件

| 文件                                                                                        | 操作 | 说明                                                                                                                                                   |
| ------------------------------------------------------------------------------------------- | ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `sbom-web/src/main/java/org/opensourceway/sbom/service/sbom/impl/SbomServiceImpl.java`      | 修改 | ① queryVulnerability 空 packageId 归一 + 包查询 null 守卫；② `RENAME_ALLOWED_TASK_STATUSES` 白名单 + 改名门禁；③ copyright 正则不匹配日志 error → warn |
| `dao/src/main/java/org/opensourceway/sbom/dao/RawSbomRepository.java`                       | 修改 | 新增 `findAllByProductIdWithLock`（`@Lock(PESSIMISTIC_WRITE)` + JPQL 投影）                                                                            |
| `dao/src/main/java/org/opensourceway/sbom/dao/RawSbomStatusRef.java`                        | 新增 | 状态校验投影接口（`getId()` / `getTaskStatus()`）                                                                                                      |
| `batch/src/main/java/org/opensourceway/sbom/batch/job/JobConfiguration.java`                | 修改 | `isolationLevelForCreate = Isolation.READ_COMMITTED`                                                                                                   |
| `clients/src/main/java/org/opensourceway/sbom/clients/lock/QuartzLockManagerImpl.java`      | 修改 | 按受影响行数判定：1 = 抢占成功；0 = 被持有且未过期 → info + 返回 false；仓库真异常 error 补堆栈                                                        |
| `dao/src/main/java/org/opensourceway/sbom/dao/QuartzLockRepository.java`                    | 修改 | `acquireLock` 改为单语句原子 upsert（`ON CONFLICT ... DO UPDATE ... WHERE` 过期接管）；删除 deleteLock / queryLockByLockName / isExpired 多步支撑方法  |
| `clients/src/main/java/org/opensourceway/sbom/clients/vcs/GitCodeApi.java`                  | 修改 | getRepoLanguages catch 范围扩充；getRepoLicense / fetchLicenseFromApi / fetchLicenseFromRawFile 兜底降级                                               |
| `clients/src/main/java/org/opensourceway/sbom/clients/vcs/GiteeApi.java` / `GithubApi.java` | 修改 | getRepoInfo / getRepoLicense 兜底返回 null / `""`                                                                                                      |
| `clients/src/main/java/org/opensourceway/sbom/clients/vcs/VcsServiceImpl.java`              | 修改 | getRepoInfo 兜底 null                                                                                                                                  |
| `sbom-web/src/main/java/org/opensourceway/sbom/controller/ApigController.java`              | 修改 | 业务异常日志降级                                                                                                                                       |
| `sbom-web/src/main/java/org/opensourceway/sbom/service/vul/impl/UvpServiceImpl.java`        | 修改 | persistVulScores 单条 try/catch 容错；NumberFormatException 日志降 warn                                                                                |
| `sbom-web/src/main/resources/resources/spdx-java-library.properties`                        | 新增 | `org.spdx.useJARLicenseInfoOnly=true`（库固定 classpath 路径）                                                                                         |
| `sbom-web/src/test/java/org/opensourceway/sbom/service/sbom/impl/SbomServiceImplTest.java`  | 修改 | 新增 2 个改名门禁单测（检视回应后补参数化白名单 / 非法 packageId 用例）                                                                                |
| `sbom-web/src/test/java/org/opensourceway/sbom/clients/lock/QuartzLockManagerImplTest.java` | 新增 | 抢锁判定 3 用例：抢占成功（行数 1）/ 竞争失败（行数 0）/ 仓库异常（被测类在 clients 模块，测试按业务仓实际落点放 sbom-web 模块）                       |
| `sbom-web/src/test/java/org/opensourceway/sbom/service/vul/impl/UvpServiceImplTest.java`    | 修改 | UVP 容错单测：空列表 / `Arrays.asList(null, 合法条目)` 混合 / 评分解析异常                                                                             |
| `sbom-web/src/main/java/org/opensourceway/sbom/controller/SbomController.java`              | 修改 | 移除 6 个无用接口 endpoint 及其独占依赖引用                                                                                                            |
| `sbom-web/src/test/java/org/opensourceway/sbom/controller/SbomControllerTest.java`          | 修改 | 同步移除/调整对这 6 个入口的用例                                                                                                                       |

## 关键代码变更对比

**改名门禁（SbomServiceImpl#addProduct 改名分支）——改动前后**：

```java
// ── 改动前（现状）：直接改名，在途作业持有旧名快照会 findByName 落空 ──
// 同社区按相同 attr 以新名称重复上报时，将制品名改为当前请求名（改名续跑，不重复创建）
logger.info("product name updated from [{}] to [{}] ...", existed.getName(), req.getProductName());
```

```java
// ── 改动后：改名门禁——先悲观锁定该制品名下全部 raw_sbom（投影仅取 id + 状态），
//    仅当全部处于安全状态（WAIT / FINISH / FAILED_FINISH）才允许改名 ──
List<RawSbomStatusRef> lockedRawSboms = sbomFileRepository.findAllByProductIdWithLock(existed.getId());
Optional<RawSbomStatusRef> busy =
    lockedRawSboms.stream()
        .filter(it -> it.getTaskStatus() != null
            && !RENAME_ALLOWED_TASK_STATUSES.contains(it.getTaskStatus()))
        .findFirst();
if (busy.isPresent()) {
  logger.warn("product rename from [{}] to [{}] rejected: raw sbom [{}] is in task status [{}]",
      existed.getName(), req.getProductName(), busy.get().getId(), busy.get().getTaskStatus());
  throw new AddProductException(("cannot rename product [%s] to [%s]: raw sbom [%s] is in task "
      + "status [%s], rename is only allowed when all raw sboms are in %s")
      .formatted(existed.getName(), req.getProductName(),
          busy.get().getId(), busy.get().getTaskStatus(), RENAME_ALLOWED_TASK_STATUSES));
}
// 门禁通过后走原改名续跑逻辑（不重复创建）
```

**测试**（SbomServiceImplTest）：

- `testAddProduct_RenameAllowed_WhenRawSbomsInSafeStatus`：产品下 raw_sbom 状态为 WAIT + null（历史脏数据）→ 改名放行，`existed.getName()` 更新为新名；
- `testAddProduct_RenameRejected_WhenRawSbomRunning`：存在 RUNNING → 抛 `AddProductException`，`existed.getName()` 保持旧名；断言异常消息中旧/新制品名、raw sbom id、当前状态、白名单成员全部实际替换（无残留 `%s`）——覆盖 `.formatted` 作用于完整模板的回归。

## 风险 & 缓解

| 风险                                                 | 缓解                                                                                                                                                                                                             |
| ---------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 改名门禁误拒（安全状态判定过严，正常改名被拒）       | 白名单覆盖 WAIT（尚未启动）/ FINISH / FAILED_FINISH（已终态）全部安全态；拒绝时异常消息带状态与白名单，便于定位；被拒上报方可重试                                                                                |
| 历史脏数据 taskStatus 为 null 被误判为非安全         | 门禁过滤条件 `taskStatus != null`——null 视为安全（无任务状态可失配）                                                                                                                                             |
| READ_COMMITTED 下 JobInstance 重复创建               | 防重由任务占用 CAS（`tryOccupy`）与运行中执行检查保证；`sbom_job_inst_un` 唯一约束仅兜底同参数（同毫秒双触发）并发插入，撞键走既有 catch 回滚 WAIT；`startTimestamp`（identifying 参数）的作用是保证补偿重试可行 |
| VCS 兜底空值导致下游数据缺失（语言/许可证空）        | 下游按"缺失字段"降级处理；warn 日志保留可观测性；与"任务失败"相比属可接受降级                                                                                                                                    |
| UVP 单条容错后评分缺失                               | error 日志含 type/score/scoreValue 三元组可追溯；整批其余评分正常落库                                                                                                                                            |
| 离线 license 列表滞后（新许可证不在 jar 内置数据中） | 升级 java-spdx-library 依赖版本即更新；与生产无法出网相比属必然取舍                                                                                                                                              |
| 增量覆盖率：VCS/batch 改动未配套新测试               | 改名门禁（核心行为变化）已补 2 个单测；quartz 抢锁 3 用例与 UVP null 元素/混合用例已补（UvpServiceImplTest 16 用例全绿）；其余为异常兜底路径，CI diff-cover 若红灯再补                                           |
| 接口下线误伤隐藏调用方（6 个入口被直连访问）         | 评估为无调用方的冗余通道入口；对外正式调用统一走 APIG 通道（接口路径 `/sbom-api/*`，不带 `/openlibing-sbom` 前缀），不受影响；若极端情况出现调用，回滚即恢复                                                     |

## 跨仓影响

仅 openlibing-sbom 单仓内部（sbom-web / batch / clients / dao 四模块）；除 SbomController 6 个无调用方冗余入口下线（对外正式 APIG 通道契约不变）外，无在用接口契约变化、无 schema/迁移、无新增外部依赖与环境侧部署动作。
