# 【openlibing】【sbom】修复空 packageId 查询异常并加固改名门禁等系列异常处理

## 需求背景

openlibing-sbom 生产环境暴露多类运行时异常，影响 SBOM 漏洞查询、制品改名续跑、batch 作业启动与 quartz 锁竞争等核心链路的可用性：

1. **漏洞查询 IAE/NPE（生产堆栈）**：`queryVulnerability` 接口在前端不传 `packageId`（空串）时，`UUID.fromString("")` 抛 `IllegalArgumentException: Invalid UUID string`；后续 `packageRepository.findById(UUID.fromString(packageId))` 对 null 值再抛 NPE。空串本应表示"不按包过滤、查整个产品"的过滤语义，现状被异常破坏。
2. **制品改名与任务执行数据失配**：同一社区按相同 attr 以新名称重复上报时触发"改名续跑"；在途作业持有旧名快照（ExecutionContext productName），改名会导致后续 step `findByName` 落空（`can't find xxx's product metadata`），任务失败且不可恢复。
3. **batch create\* 事务序列化冲突**：JobRepository create 事务默认 SERIALIZABLE，PG SSI 误伤并发启动/split 写元数据，产生 40001 报错噪音。
4. **quartz 锁竞争回滚污染**：`acquireLock` 沿用调用方事务，撞 `lock_name` 主键回滚把调用方事务标记 rollback-only，吞异常后提交抛 `UnexpectedRollbackException`。
5. **VCS 客户端异常中断主流程**：gitcode/gitee/github 获取仓库信息与许可证失败直接中断主流程，外部服务抖动放大为制品处理失败。
6. **UVP 严重度单条解析失败整批中断**：`persistVulScores` 中任一 severity 解析异常导致整批漏洞评分落库失败。
7. **SPDX 许可证列表在线拉取 I/O 告警**：生产环境无法出网访问 spdx.org，`SpdxListedLicenseException: I/O error reading license TOC` 告警噪音。
8. **SbomController 冗余无用接口**：`/querySbomPackageList`、`/querySbomPackages`、`/exportSbomFile`、`/exportSbom`、`/exportPackageSbom`、`/exportAllPackageSbom` 六个入口在该通道无调用方，属历史遗留冗余；同名能力已由 ApigController（APIG 网关通道）与 InternalController（内部通道）承载，SbomController 侧入口需下线清理。

关联 Issue: https://gitcode.com/openlibing/openlibing-sbom/issues/207

## 功能描述

- 漏洞查询：`queryVulnerability` 将空白 packageId 归一为 null（null = 不过滤包、查整个产品），修复 IAE 并消除 NPE 隐患
- 改名门禁：`addProduct` 改名时经悲观锁查询该产品全部 raw_sbom 任务状态，仅当全部处于安全状态（WAIT / FINISH / FAILED_FINISH）才放行，防止任务执行与数据失配
- batch：create\* 事务隔离级别 SERIALIZABLE 降为 READ_COMMITTED，消除 PG 序列化冲突报错；防重由任务占用（tryOccupy CAS）与运行中执行检查保证，唯一键约束仅兜底同参数（同毫秒双触发）并发插入
- quartz 锁：acquireLock 改为单语句原子 upsert（插入或接管已过期锁，受影响行数 0/1 判定），消除"查询 → 过期删 → 插入"多步操作的跨事务互等窗口；正常锁竞争与过期接管不产生异常（SQL 真异常时 PG 仍会使事务失效，由调用方按事务边界回滚，不由本方法恢复）
- VCS 客户端：gitcode/gitee/github 获取仓库信息与许可证失败时降日志并返回空兜底，不再中断主流程；ApigController 业务异常日志同步降级
- UVP：persistVulScores 逐条解析严重度并容错，单条失败不再整批中断；`severities` 数组中的 null 元素前置跳过（不进入解析，避免 catch 日志二次 NPE），非 null 但字段为空的 Severity 对象不跳过、走单条解析异常兜底
- 新增 `sbom-web/src/main/resources/resources/spdx-java-library.properties`（classpath 路径 `/resources/spdx-java-library.properties`，为 java-spdx-library 固定读取路径）：SPDX 许可证列表改用 jar 内置数据离线加载，消除 TOC 拉取 I/O 告警
- 下线无用接口：移除 SbomController 中 6 个无调用方冗余入口（`/querySbomPackageList`、`/querySbomPackages`、`/exportSbomFile`、`/exportSbom`、`/exportPackageSbom`、`/exportAllPackageSbom`），同步清理仅被这些入口使用的依赖引用，并同步调整 SbomControllerTest 中对应用例

### 不做什么

- 不改任何在用接口的 HTTP 契约（路径、出入参结构、成功响应语义均不变；仅消除异常路径）
- 不改任务状态机的状态集合与流转、maxRestart 熔断计数逻辑
- 不新增数据库表 / 索引 / 迁移脚本（改名门禁复用现有 raw_sbom 表行锁）
- 不动 ApigController / InternalController 中的同名接口及其调用链（对外 APIG 通道与内部通道行为不变）
- 不删除对外接口文档 `doc/api/`（对应 APIG 通道接口仍有效）
- 前端零改动；CI / sbom-action 零改动
- 不引入新组件、新外部依赖（仅配置文件 + 既有依赖内部行为）

## 验收标准

- [x] packageId 为空串/空白时 queryVulnerability 正常返回该产品全部漏洞（过滤语义 = 不按包过滤），不再抛 IAE/NPE
- [x] 改名门禁生效：产品下全部 raw_sbom 处于 WAIT / FINISH / FAILED_FINISH 时放行改名；任一处于 RUNNING / FAILED / VUL_REFRESHING 等非安全状态时拒绝并抛 `AddProductException`，产品名保持旧名
- [x] 悲观锁互斥：改名校验与任务抢占在同一把行锁上排队，消除"检查时 WAIT、转眼被作业抢占"的竞态窗口
- [x] batch 并发启动不再出现 PG 40001 序列化冲突；防重由任务占用（tryOccupy CAS）与运行中执行检查保证，`sbom_job_inst_un` 唯一约束仅兜底同参数（同毫秒双触发）并发插入（验证方式：代码审查 + 上线后日志观测，运行时行为单测无法证明）
- [x] quartz 抢锁为单语句原子 upsert（插入或接管已过期锁，受影响行数 0 = 被持有且未过期），消除"查询 → 过期删 → 插入"多步操作的跨事务互等窗口，正常锁竞争与过期接管均不产生异常；SQL 真异常时 PG 事务仍会失效，由调用方按事务边界回滚（QuartzLockManagerImplTest 覆盖成功/竞争失败/仓库异常路径 3 用例，仅证明返回值语义，不证明事务恢复）
- [x] VCS gitcode/gitee/github 拉取仓库信息/许可证失败时返回空兜底，主流程继续（验证方式：代码审查 + 上线后日志观测）
- [x] UVP 单条 severity 解析失败仅跳过该条，其余评分正常落库；`severities` 中的 null 元素前置跳过，非 null 空字段对象按单条解析失败兜底（UvpServiceImplTest 空列表用例 + `Arrays.asList(null, 合法条目)` 混合用例 + 评分解析异常用例）
- [x] SPDX 许可证识别不再产生 TOC 在线拉取 I/O 告警（验证方式：代码审查 + 上线后告警观测）
- [x] SbomController 中 6 个无用接口（`querySbomPackageList` / `querySbomPackages` / `exportSbomFile` / `exportSbom` / `exportPackageSbom` / `exportAllPackageSbom`）移除，`/openlibing-sbom/sbom-api/` 下对应路径不再暴露；ApigController / InternalController 同名接口不受影响，对外 APIG 通道行为不变
- [x] SbomControllerTest 中对这 6 个入口的用例同步移除/调整
- [x] 单元测试（两组命令分别执行、互不覆盖）：`mvn -B -ntp -pl sbom-web -am test -Dtest=SbomServiceImplTest` → SbomServiceImplTest 147 用例全绿 0 失败（含 2 个新增改名门禁用例、参数化白名单、非法 packageId）；`mvn -B -ntp -pl sbom-web -am test -Dtest=UvpServiceImplTest` → UvpServiceImplTest 16 用例全绿 0 失败（含 MixedNullAndValidSeverities / WithScoreParsingError / EmptyReferencesAndSeverities）；`-Dtest=SbomServiceImplTest` 只选择 SbomServiceImplTest，不能证明 UVP 用例，故分两组取证
- [x] pre-commit 质量门禁通过（spotless / checkstyle / spotbugs / pmd / gitleaks）

## 影响范围

| 文件                                                                                        | 操作 | 说明                                                                                                       |
| ------------------------------------------------------------------------------------------- | ---- | ---------------------------------------------------------------------------------------------------------- |
| `sbom-web/.../service/sbom/impl/SbomServiceImpl.java`                                       | 修改 | queryVulnerability 空 packageId 归一 + 改名门禁                                                            |
| `dao/.../RawSbomRepository.java`                                                            | 修改 | 新增 `findAllByProductIdWithLock`（悲观锁 + 状态投影）                                                     |
| `dao/.../RawSbomStatusRef.java`                                                             | 新增 | raw_sbom 状态校验投影接口（id + taskStatus）                                                               |
| `batch/.../batch/job/JobConfiguration.java`                                                 | 修改 | create\* 事务 READ_COMMITTED                                                                               |
| `clients/.../lock/QuartzLockManagerImpl.java`、`dao/.../QuartzLockRepository.java`          | 修改 | acquireLock 单语句原子 upsert（过期接管内建于 WHERE 子句）；删除 deleteLock / queryLockByLockName          |
| `clients/.../vcs/GitCodeApi.java`、`GiteeApi.java`、`GithubApi.java`、`VcsServiceImpl.java` | 修改 | 仓库信息/许可证获取异常兜底，日志降级                                                                      |
| `sbom-web/.../controller/ApigController.java`                                               | 修改 | 业务异常日志降级（error → warn/info）                                                                      |
| `sbom-web/.../service/vul/impl/UvpServiceImpl.java`                                         | 修改 | persistVulScores 逐条容错                                                                                  |
| `sbom-web/src/main/resources/resources/spdx-java-library.properties`                        | 新增 | SPDX 许可证离线加载开关                                                                                    |
| `sbom-web/src/test/.../SbomServiceImplTest.java`                                            | 修改 | 改名门禁放行/拒绝单测（检视回应后补参数化白名单/非法 packageId 用例）                                      |
| `sbom-web/src/test/.../clients/lock/QuartzLockManagerImplTest.java`                         | 新增 | quartz 抢锁单测：成功 / 竞争失败 / 仓库异常（被测类在 clients 模块，测试按业务仓实际落点放 sbom-web 模块） |
| `sbom-web/src/test/.../service/vul/impl/UvpServiceImplTest.java`                            | 修改 | UVP 容错单测：空列表 / null 元素混合 / 评分解析异常                                                        |
| `sbom-web/.../controller/SbomController.java`                                               | 修改 | 移除 6 个无用接口 endpoint                                                                                 |
| `sbom-web/src/test/.../SbomControllerTest.java`                                             | 修改 | 同步移除/调整对应用例                                                                                      |

## 跨仓影响

无。本次仅涉及 openlibing-sbom 单仓（sbom-web / batch / clients / dao 四模块）内部加固；除 SbomController 6 个无调用方冗余入口下线外，对外正式通道（APIG）接口契约不变，无新增数据库访问路径，无环境侧部署动作。
