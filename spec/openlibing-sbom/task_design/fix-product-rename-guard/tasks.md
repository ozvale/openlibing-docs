# 【openlibing】【sbom】修复空 packageId 查询异常并加固改名门禁等系列异常处理 — 实现任务

## 进度: 10/10 complete

- [x] Task 1: 漏洞查询空参归一 — `SbomServiceImpl#queryVulnerability`：`StringUtils.isBlank(packageId) ? null : UUID.fromString(packageId)` 归一后传 repository（null 跳过包过滤）；包查询 null 守卫 `Objects.isNull(packageUUID) ? new Package() : findById(...)`，消除 IAE/NPE
- [x] Task 2: 改名门禁 DAO — `dao/.../RawSbomRepository.java` 新增 `findAllByProductIdWithLock`（`@Lock(PESSIMISTIC_WRITE)` + JPQL 投影仅取 id/taskStatus，避免加载 value 大字段）+ 新增 `dao/.../RawSbomStatusRef.java` 投影接口
- [x] Task 3: 改名门禁服务层 — `SbomServiceImpl`：`RENAME_ALLOWED_TASK_STATUSES = Set.of(WAIT, FINISH, FAILED_FINISH)`；addProduct 改名分支先 `findAllByProductIdWithLock`，存在非白名单状态（null 视为安全）→ warn + `AddProductException`（消息含旧名/新名/raw sbom id/状态/白名单），否则走原改名续跑
- [x] Task 4: batch 事务隔离 — `JobConfiguration`：`isolationLevelForCreate = Isolation.READ_COMMITTED`（原 SERIALIZABLE 消 PG 40001；防重由任务占用 tryOccupy CAS + 运行中执行检查保证，唯一约束仅兜底同毫秒双触发）
- [x] Task 5: quartz 锁原子化抢占 — `QuartzLockRepository#acquireLock` 改单语句原子 upsert（`INSERT ... ON CONFLICT (lock_name) DO UPDATE ... WHERE lock_expire_time <= NOW()`，插入或接管已过期锁）；`QuartzLockManagerImpl` 按受影响行数判定：1 = 抢占成功 true；0 = 被持有且未过期 → info + false（预期竞争）；仓库真异常 error 补堆栈 + false；删除 deleteLock / queryLockByLockName / isExpired 多步支撑方法；配套 `QuartzLockManagerImplTest` 3 用例（成功/竞争失败/异常）
- [x] Task 6: VCS 兜底 — `GitCodeApi`（getRepoLanguages catch 扩充 IllegalArgumentException/NPE；getRepoLicense 外层兜底；fetchLicenseFromApi/RawFile 各自 warn + `""`）、`GiteeApi`/`GithubApi`（getRepoInfo/getRepoLicense 兜底 null/`""`）、`VcsServiceImpl`（getRepoInfo 兜底 null）、`ApigController`（业务异常日志降级）
- [x] Task 7: UVP 容错 — `UvpServiceImpl#persistVulScores` 段：单条 severity 整段 try/catch，失败 error（type/score/scoreValue）continue；NumberFormatException 分支 error → warn
- [x] Task 8: SPDX 离线加载 — 新增 `sbom-web/src/main/resources/resources/spdx-java-library.properties`（库固定 classpath `/resources/` 前缀）：`org.spdx.useJARLicenseInfoOnly=true`
- [x] Task 9: 测试与质量门禁 — 新增 `testAddProduct_RenameAllowed_WhenRawSbomsInSafeStatus` / `testAddProduct_RenameRejected_WhenRawSbomRunning` 单测（SbomServiceImplTest 用例全绿，含检视回应后补的参数化白名单/混合 severity/非法 packageId 用例）；`mvn -B -ntp -pl sbom-web -am test -Dtest=SbomServiceImplTest` 编译 + 测试通过；pre-commit（spotless/checkstyle/spotbugs/pmd/gitleaks）全过；commit `256d7702`（检视修复 `7d7d50c3`）→ PR #221 关联 Issue #207
- [x] Task 10: SbomController 无用接口下线 — 移除 6 个无调用方入口：`/querySbomPackageList`（@PostMapping）、`/querySbomPackages`（@GetMapping）、`/exportSbomFile`、`/exportSbom`、`/exportPackageSbom`、`/exportAllPackageSbom`（@RequestMapping），同步清理仅被这些入口使用的依赖引用与 import；`SbomControllerTest` 中对应用例同步移除/调整；**范围边界**：不动 ApigController / InternalController 同名接口，不删 `doc/api/` 接口文档（对应 APIG 通道仍有效）
