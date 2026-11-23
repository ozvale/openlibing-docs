# 内部改进要求和重点工作实施计划（2026-11-07 当前增量）

> 执行要求：Standard 模式，按任务顺序使用 TDD；本轮完成后使用中文提交信息提交代码并推送至远程仓库。

**目标：** 基于 `pq_internal_improvement` 提供新增、分页、详情、修改、单条逻辑删除和批量逻辑删除能力，并以独立日志表强一致记录修改和删除快照。

**架构：** 沿用 `Controller → App Service → Domain Service → Mapper/MySQL`。App Service 负责权限、身份、DTO、事务和公共审计快照；Domain Service 负责归属校验、持久化和独立日志。

**技术栈：** Java 21、Spring Boot、MyBatis、MySQL 8.0、JUnit 5、Mockito、AssertJ、standalone MockMvc。

### Task 1：DDL、模型与 Mapper 契约

- [x] RED：扩展 SQL/Mapper 契约测试，覆盖日志表、业务字段、分页、归属条件、逻辑删除和显式参数绑定。
- [x] 新增 `pq_internal_improvement_log` DDL、`PqInternalImprovement`、`PqInternalImprovementLog`、两个 Mapper 接口及 XML。
- [x] 重跑 `ProductQualityPlanningSqlTest` 和 `ProductQualityCoreMapperXmlTest`。

### Task 2：Domain Service CRUD 与事务日志

- [x] RED：新增领域测试，覆盖新增、分页、详情、跨里程碑拒绝、修改新旧快照、单条/批量删除旧快照、影响行数和日志异常传播。
- [x] 实现 `ProductQualityInternalImprovementDomainService`。
- [x] 重跑领域测试并确认通过。

### Task 3：App Service 权限、DTO 与事务

- [x] RED：新增应用服务测试，覆盖读写权限、里程碑归属数据生成、审计字段保留、分页映射、批量去重和事务注解。
- [x] 新增 `InternalImprovementSaveReq`、`InternalImprovementResp`、`BatchDeleteReq` 和 `ProductQualityInternalImprovementService`。
- [x] 重跑应用服务测试并确认通过。

### Task 4：Controller 契约与 API 文档

- [x] RED：新增 Controller 测试，覆盖六个路由、统一响应、分页参数、批量 ID、字段必填和进展范围。
- [x] 实现 `ProductQualityInternalImprovementController`。
- [x] 新增 `internal-improvement-api.md`，确保请求、响应和错误语义与代码一致。

### Task 5：回归验证与中文交付

- [x] 运行 productquality 定向及回归测试：新增 43 个测试通过，productquality 回归 135 个测试通过，均无失败、错误或跳过。
- [x] 运行格式化、checkstyle、SpotBugs、PMD、全量测试和编译验证：全量 1086 个测试通过，静态检查无违规；JaCoCo 门禁通过，整体行覆盖率 70.11%，新增实现类行覆盖率均不低于 95.56%。
- [x] 执行 `git diff --check`、核对变更范围及每次提交不超过 1000 行；业务提交分别为 372、347、1000 行，文档提交为 295 行。
- [ ] 使用中文标题和描述提交业务仓与文档仓，并在推送前再次获得用户确认。

> 验证边界：已执行 SQL/Mapper 契约测试和分层单元测试，未连接真实 MySQL 执行 DDL、事务回滚或数据库集成测试。

---

# 历史计划：质量策划思路实施计划（2026-11-07）

> 执行要求：按任务顺序使用 TDD；本轮完成后提交代码并推送至远程仓库。

**目标：** 基于 `pq_quality_roadmap` 提供按里程碑查询和首次创建/后续更新能力，并以独立日志表强一致记录修改快照。同时完成产品质量 Controller 包结构重构。

**架构：** 沿用 `Controller → App Service → Domain Service → Mapper/MySQL`。App Service 负责权限、身份、DTO、事务和公共审计快照；Domain Service 负责持久化和独立修改日志。

**技术栈：** Java 21、Spring Boot、MyBatis、MySQL 8.0、JUnit 5、Mockito、AssertJ、standalone MockMvc。

### Task 1：Controller 包重构

- [ ] 新建 `api.controller.productquality` 包
- [ ] 将 `ProductQualityCatalogController`、`ProductQualityMilestoneController`、`ProductQualityVersionSummaryController` 迁移到该包
- [ ] 更新所有引用这些 Controller 的 import 路径
- [ ] 更新对应测试文件的包路径

### Task 2：DDL、模型与 Mapper 契约

- [ ] 新增 `pq_quality_roadmap_log` DDL
- [ ] 新增 `PqQualityRoadmap`、`PqQualityRoadmapLog` 领域模型
- [ ] 新增 `PqQualityRoadmapMapper`、`PqQualityRoadmapLogMapper` 接口及 XML
- [ ] 更新 `ProductQualityPlanningSqlTest` 和 `ProductQualityCoreMapperXmlTest` 契约测试

### Task 3：Domain Service 保存与事务日志

- [ ] 新增 `ProductQualityRoadmapDomainServiceTest`
- [ ] 实现 `ProductQualityRoadmapDomainService`

### Task 4：App Service 权限、DTO 与事务

- [ ] 新增 `RoadmapSaveReq`、`RoadmapResp`
- [ ] 新增 `ProductQualityRoadmapServiceTest`
- [ ] 实现 `ProductQualityRoadmapService`

### Task 5：Controller 契约与回归交付

- [ ] 新增 `ProductQualityRoadmapControllerTest`
- [ ] 实现 `ProductQualityRoadmapController`
- [ ] 运行 productquality 回归测试
- [ ] 运行格式化、checkstyle、编译验证
- [ ] 提交 commit 并推送

---

# 历史计划：质量策划版本摘要实施计划（2026-11-07）

> 执行要求：按任务顺序使用 TDD；用户明确要求开发完成后不要提交代码，因此不执行 commit、push、PR 或归档操作。

**目标：** 基于 `pq_version_summary` 提供按里程碑查询和首次创建/后续更新能力，并以独立日志表强一致记录修改快照。

**架构：** 沿用 `Controller → App Service → Domain Service → Mapper/MySQL`。App Service 负责权限、身份、DTO、事务和公共审计快照；Domain Service 负责持久化、HTML 清理和独立修改日志。

**技术栈：** Java 21、Spring Boot、MyBatis、MySQL 8.0、OWASP Java HTML Sanitizer、JUnit 5、Mockito、AssertJ、standalone MockMvc。

### Task 1：DDL、模型与 Mapper 契约

- [x] RED：扩展 `ProductQualityPlanningSqlTest` 和 `ProductQualityCoreMapperXmlTest`，断言日志表字段/索引、有效摘要查询、显式 SQL、库名前缀和模型字段。
- [x] 运行两个契约测试并确认因日志表和新 Mapper 不存在而失败。
- [x] GREEN：新增 `pq_version_summary_log` DDL、`PqVersionSummary`、`PqVersionSummaryLog`、两个 Mapper 及 XML，并在 `pom.xml` 固定 HTML Sanitizer 版本。
- [x] 重跑同一测试并确认通过（14 个测试）。

### Task 2：Domain Service 保存与事务日志

- [x] RED：新增 `ProductQualityVersionSummaryDomainServiceTest`，覆盖空查询、首次创建不写日志、后续更新旧/新快照、HTML 清理、影响行数异常和日志失败传播。
- [x] 运行领域测试并确认因领域服务不存在而失败。
- [x] GREEN：实现最小领域服务，创建与更新分离，更新和日志插入不捕获并吞掉异常。
- [x] 重跑领域测试并确认通过（7 个测试，显式加载 Mockito Agent）。

### Task 3：App Service 权限、DTO 与事务

- [x] RED：新增 `ProductQualityVersionSummaryServiceTest`，覆盖读写权限、空响应、里程碑项目/名称生成、创建审计、更新审计保留、公共快照和事务注解。
- [x] 运行应用服务测试并确认失败。
- [x] GREEN：实现 `VersionSummarySaveReq`、`VersionSummaryResp` 和 `ProductQualityVersionSummaryService`，数字字符串项目 ID 转为 DDL 对应的 `Integer`。
- [x] 重跑应用服务测试并确认通过（8 个测试）。

### Task 4：Controller 契约与回归交付

- [x] RED：新增 `ProductQualityVersionSummaryControllerTest`，覆盖两个路由、统一响应、请求体、正整数 Query 参数和无路径变量。
- [x] 运行 Controller 测试并确认失败，随后实现 `ProductQualityVersionSummaryController` 并重跑通过（6 个测试）。
- [x] 运行版本摘要定向测试及 `ProductQuality*Test` 回归（92 个测试通过，0 失败、0 错误）。
- [x] 运行 `mvn spotless:apply` 后重跑定向测试（35 个测试通过），checkstyle 0 违规，跳过测试的编译成功。
- [x] 执行 `git diff --check`、`git status --short`，核对变更范围；未执行真实 MySQL DDL、事务回滚或数据库集成验证。
- [x] 最终报告接口、变更文件、实际测试证据和未验证项，明确未提交代码，不进入 Phase 4/5。

---

# 历史计划：质量策划目录查询实施计划（2026-11-05）

> 执行要求：按任务顺序使用 TDD；用户明确要求开发完成后不要提交代码，因此不执行 commit、push、PR 或归档操作。

**目标：** 基于 `pq_basic_catalog` 和 `pq_milestone_catalog` 提供左侧基础目录树及指定里程碑的完整右侧目录树查询接口。

**架构：** 沿用 `Controller → App Service → Domain Service → Mapper/MySQL`。每个接口一次查询当前范围全部节点，应用服务按 `parentId` 在内存组树，避免 N+1 和递归 CTE。

**技术栈：** Java 21、Spring Boot、MyBatis、MySQL 8.0、JUnit 5、Mockito、AssertJ、standalone MockMvc。

## 当前任务

### Task 1：目录模型与 Mapper 契约

**文件：**

- Create: `domain/model/productquality/PqBasicCatalog.java`、`PqMilestoneCatalog.java`
- Create: `domain/mapper/productquality/PqBasicCatalogMapper.java`、`PqMilestoneCatalogMapper.java`
- Create: `resources/mapper/productquality/PqBasicCatalogMapper.xml`、`PqMilestoneCatalogMapper.xml`
- Modify: `src/test/java/com/openlibing/ops/domain/mapper/productquality/ProductQualityCoreMapperXmlTest.java`

- [ ] RED：断言左查询固定 `catalog_level=0`，右查询仅绑定 `milestone_id` 且不包含 `catalog_id` 查询条件，同时保留 `catalog_id` 响应映射；两表使用 `openlibing_quality` 前缀、无 `deleted` 条件、按 `sort_no,id` 排序。
- [ ] 运行 Mapper 契约测试并确认因新实现不存在而失败。
- [ ] GREEN：实现两个独立模型、Mapper 和 XML；不复用旧 `PqPlanCatalog`，模型不继承 `PqBaseModel`。
- [ ] 重跑同一测试并确认通过。

### Task 2：Domain 与 App Service 组树

**文件：**

- Create: `domain/service/productquality/ProductQualityCatalogDomainService.java`
- Create: `api/response/productquality/CatalogResp.java`
- Create: `app/service/productquality/ProductQualityCatalogService.java`
- Create: 对应 Domain/App JUnit 测试。

- [ ] RED：覆盖 Mapper 单 `milestoneId` 参数委托、白名单拒绝、基础/里程碑 DTO 映射、空结果、三级乱序父子挂载、稳定顺序和叶子 `children=[]`。
- [ ] 运行 Domain/App 测试并确认失败。
- [ ] GREEN：一次查询后以 ID 索引和父 ID 关系组树；基础根为 level 0，里程碑根为 `parentId=null`，不跨里程碑查询范围挂接节点。
- [ ] 重跑同一测试并确认通过。

### Task 3：Controller 查询契约

**文件：**

- Create: `api/controller/ProductQualityCatalogController.java`
- Create: `src/test/java/com/openlibing/ops/api/controller/ProductQualityCatalogControllerTest.java`

- [ ] RED：覆盖两个 GET 路由、`Result<List<CatalogResp>>`、嵌套 `children` JSON、右接口必填正整数 `milestoneId` 参数及无写操作日志。
- [ ] 运行 Controller 测试并确认失败。
- [ ] GREEN：实现 `/projects/product-quality/catalogs/basic` 和 `/projects/product-quality/catalogs/milestone`，无效参数不调用 Service。
- [ ] 重跑同一测试并确认通过。

### Task 4：回归验证与本地交付

- [ ] 运行所有 `ProductQualityCatalog*Test` 和 `ProductQualityCoreMapperXmlTest`。
- [ ] 运行 `mvn "-Dtest=ProductQuality*Test" test` 回归。
- [ ] 运行 `mvn spotless:apply` 后重跑定向测试，再运行 checkstyle 和跳过测试的编译。
- [ ] 执行 `git diff --check`、`git status --short`，核对变更范围；无 MySQL 时明确未做真实数据库集成验证。
- [ ] 最终报告接口、变更文件、实际测试证据和未验证项，明确未提交代码，不进入 Phase 4/5。

---

# 历史计划：里程碑 CRUD 与事务修改日志实施计划

> 执行要求：按任务顺序使用 TDD；本轮用户明确要求全程不提交代码，因此不执行 commit、push、PR 或归档操作。

**目标：** 依据当前 `pq_milestone` DDL 交付字符串项目 ID 的里程碑增删改查接口，并以独立日志表强一致记录修改和删除快照。

**架构：** 沿用 `Controller → App Service → Domain Service → Mapper/MySQL`。App Service 负责白名单权限、token 用户、DTO、事务和公共 AOP 快照；Domain Service 负责持久化、唯一性和事务日志；独立 `pq_milestone_log` 不依赖 best-effort AOP。

**技术栈：** Java 21、Spring Boot、MyBatis-Plus、MySQL 8.0、JUnit 5、Mockito、AssertJ、standalone MockMvc。

---

## 0. 实施约束

- [x] 用户已确认设计，目标仓为 `openlibing-ops`，当前分支为 `yanhongbing_fork_01`。
- [x] 当前 SQL 是里程碑结构权威来源：无 `deleted`，有 `project_name`，`project_id` 为字符串。
- [x] 本轮不实现策划初始化、目录、其他策划表接口或旧项目成员角色矩阵。
- [ ] 不切换分支，不修改其他业务仓，不把 spec 文件加入业务仓。
- [ ] 全程不 commit、不 push、不创建 PR；每轮反馈后也只保留本地变更。
- [ ] 每个实现步骤先观察对应测试失败，再写最小实现并观察同一测试通过。

### Task 1：修正 DDL、里程碑模型与 Mapper 契约

**文件：**

- Modify: `openlibing-ops/src/main/resources/sql/V20261104__product_quality_planning.sql`
- Modify: `openlibing-ops/src/main/java/com/openlibing/ops/domain/model/productquality/PqMilestone.java`
- Create: `openlibing-ops/src/main/java/com/openlibing/ops/domain/model/productquality/PqMilestoneLog.java`
- Modify: `openlibing-ops/src/main/java/com/openlibing/ops/domain/mapper/productquality/PqMilestoneMapper.java`
- Create: `openlibing-ops/src/main/java/com/openlibing/ops/domain/mapper/productquality/PqMilestoneLogMapper.java`
- Modify: `openlibing-ops/src/main/resources/mapper/productquality/PqMilestoneMapper.xml`
- Modify: `openlibing-ops/src/test/java/com/openlibing/ops/infrastructure/sql/ProductQualityPlanningSqlTest.java`
- Modify: `openlibing-ops/src/test/java/com/openlibing/ops/domain/mapper/productquality/ProductQualityCoreMapperXmlTest.java`

**步骤：**

- [ ] RED：更新 SQL 契约测试，使表集合对应当前 DDL 加 `pq_milestone_log`；断言里程碑无 `deleted`、有 `project_name`，项目内名称唯一索引存在。
- [ ] RED：断言日志表严格包含 `id/milestone_id/old_data/new_data/update_by/update_time`，JSON 仅用于思维导图和日志新旧快照；删除旧 `pq_quality_plan` 唯一键假设。
- [ ] RED：更新 Mapper 契约，断言 `projectId` 为 `String`、里程碑包含 `projectName` 和自身审计字段、不使用 `@TableLogic`；断言查询/修改/删除带 `id + project_id` 且无 `deleted` 条件。
- [ ] 运行 `mvn "-Dtest=ProductQualityPlanningSqlTest,ProductQualityCoreMapperXmlTest" test`，确认新断言因实现未更新而失败。
- [ ] GREEN：修改 `pq_milestone` 唯一索引并新增日志表 DDL；不得 DROP 或重建已有业务表。
- [ ] GREEN：将 `PqMilestone` 改为匹配 DDL 的独立实体；新增日志实体和 MySQL Mapper，不继承 `BaseMapper`，在 XML 中显式实现 `insert` 等 SQL。
- [ ] GREEN：实现按项目查询、分页、按归属修改/物理删除及名称计数 SQL，全部参数绑定，所有表名添加 `openlibing_quality` 库名前缀，排序固定 `id DESC`。
- [ ] 重跑同一定向测试并确认通过。

### Task 2：实现 Domain Service 唯一性和事务日志持久化

**文件：**

- Create: `openlibing-ops/src/main/java/com/openlibing/ops/domain/service/productquality/ProductQualityMilestoneDomainService.java`
- Create: `openlibing-ops/src/test/java/com/openlibing/ops/domain/service/productquality/ProductQualityMilestoneDomainServiceTest.java`

**步骤：**

- [ ] RED：覆盖创建/详情/分页委托；跨项目或不存在记录按当前业务异常语义拒绝。
- [ ] RED：覆盖新增和修改为重复名称时拒绝，数据库并发唯一键冲突转换为业务参数异常。
- [ ] RED：覆盖修改日志的旧/新完整 JSON、删除日志旧 JSON 和 `newData=null`、创建不插日志、操作者和操作时间。
- [ ] RED：覆盖更新/删除影响行数不为 1 时不写日志，日志插入异常继续向外抛出以触发上层事务回滚。
- [ ] 运行 `mvn "-Dtest=ProductQualityMilestoneDomainServiceTest" test`，确认失败原因是领域服务尚不存在。
- [ ] GREEN：实现最小领域服务；修改/删除接收已按项目查询的旧实体，业务 SQL 和日志插入不捕获并吞掉异常。
- [ ] 重跑领域测试并确认通过。

### Task 3：实现 App Service 权限、事务、DTO 和公共审计快照

**文件：**

- Create: `openlibing-ops/src/main/java/com/openlibing/ops/api/request/productquality/MilestoneSaveReq.java`
- Create: `openlibing-ops/src/main/java/com/openlibing/ops/api/response/productquality/MilestoneResp.java`
- Create: `openlibing-ops/src/main/java/com/openlibing/ops/app/service/productquality/ProductQualityMilestoneService.java`
- Create: `openlibing-ops/src/test/java/com/openlibing/ops/app/service/productquality/ProductQualityMilestoneServiceTest.java`

**步骤：**

- [ ] RED：覆盖 `canRead/canWrite` 拒绝、token 用户写入审计人、请求体不能覆盖项目/主键/创建审计字段。
- [ ] RED：覆盖创建、详情、分页和修改响应完整映射；创建不写独立日志由 Domain Service 契约保证。
- [ ] RED：覆盖修改/删除先捕获旧公共快照、成功后捕获新快照；删除公共新快照为空。
- [ ] RED：反射断言创建/修改/删除具有 `@Transactional`，日志或持久化异常不被 App Service 吞掉。
- [ ] 运行 `mvn "-Dtest=ProductQualityMilestoneServiceTest" test`，确认失败。
- [ ] GREEN：实现强类型请求/响应和应用服务；写方法使用事务，权限复用现有服务，不增加项目角色逻辑。
- [ ] 重跑应用服务测试及 `ProductQualityPermissionServiceTest`，确认通过且无权限回归。

### Task 4：提供前端可调用的 Controller 接口

**文件：**

- Create: `openlibing-ops/src/main/java/com/openlibing/ops/api/controller/ProductQualityMilestoneController.java`
- Create: `openlibing-ops/src/test/java/com/openlibing/ops/api/controller/ProductQualityMilestoneControllerTest.java`

**步骤：**

- [ ] RED：用 standalone MockMvc 覆盖五个路由、统一 `Result/PageResult`、`@RequestParam` 参数传递和 JSON 时间字段，并断言不使用 `@PathVariable`。
- [ ] RED：覆盖项目名称、里程碑名称、计划时间必填，长度、正整数 ID、页码和页大小边界；无效请求不调用 Service。
- [ ] RED：反射确认 POST/PUT/DELETE 带公共 `@LogApi`，GET 不带写操作日志。
- [ ] 运行 `mvn "-Dtest=ProductQualityMilestoneControllerTest" test`，确认失败。
- [ ] GREEN：实现 `/projects/product-quality/milestones` 下 POST 新增、GET 分页、GET `/detail`、POST `/update`、POST `/delete`，`projectId` 和 `id` 均使用 `@RequestParam`。
- [ ] 重跑 Controller 测试并确认通过。

### Task 5：回归验证与交付

**文件：**

- Modify: 仅修复回归发现的本轮缺陷及对应测试，不做无关重构。

**步骤：**

- [ ] 运行 `mvn "-Dtest=ProductQualityMilestoneDomainServiceTest,ProductQualityMilestoneServiceTest,ProductQualityMilestoneControllerTest,ProductQualityPlanningSqlTest,ProductQualityCoreMapperXmlTest" test`，全部通过。
- [ ] 运行 `mvn "-Dtest=ProductQuality*Test" test`，完成 productquality 回归；若旧总体方案测试与当前 SQL 冲突，仅修正已确认过期契约，不扩展业务范围。
- [ ] 运行 `mvn spotless:apply`，再重跑上述定向测试，避免格式化后未验证。
- [ ] 运行 `mvn checkstyle:check` 和 `mvn -DskipTests compile`；记录实际结果，失败则修复本轮问题后重跑。
- [ ] 执行 `git diff --check` 和 `git status --short`，核对仅有本轮业务文件及三份 docs spec；确认没有凭证、无关格式化或 spec 混入业务仓。
- [ ] 如本机无可用 MySQL 8.0，明确记录未执行真实 DDL 和事务回滚集成验证，不声称数据库集成通过。
- [ ] 最终仅报告变更文件、测试证据、未验证项和“未提交代码”，进入用户自测，不自动进入 Phase 4/5。

## 完成定义

- [ ] 五个里程碑接口可用，项目归属、字段校验、白名单权限和服务端审计人正确。
- [ ] 同项目名称唯一；里程碑模型、Mapper 与当前 DDL 一致，无逻辑删除假设。
- [ ] 修改和删除分别写入正确新旧快照，日志失败可回滚；创建不写独立日志。
- [ ] 定向及 productquality 回归有实际执行证据，未执行项如实说明。
- [ ] 工作区保留全部本地修改，未产生 commit、push 或 PR。
