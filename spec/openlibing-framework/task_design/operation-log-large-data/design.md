# 操作日志批量详情与异步补数设计

本地审核版 · 未发布　[需求与验收](./proposal.md) · [评审材料](./design-review.html) · [交互原型](./prototype.html) · [执行进度](./tasks.md) · [自测结果](./self-test.md)

## 1.方案设计

管理员一次修改 101 个仓库，应能按仓库逐一核对原值和新值。旧链路在处理器取数、公共脱敏、主表 TEXT 三处都可能丢数据。批量操作保留一条主日志，按资源拆分明细。展开时只加载当前项，筛选、分页、统计仍按主日志计算。

**首先确认这是一次写操作。** 菜单标记只决定是否留痕。公共切面传入真实 Controller 和方法，业务 Handler 先验证写入口，再按参数取值。只读请求可以有基础日志，`old_data`、`new_data` 均为 NULL，明细数为零。写操作为获取当次旧值执行的内部 SELECT 不会产生另一条查询日志。

**再确定每个值的取值时间。** 先复用授权后的业务结果。必须反映当次修改的字段在操作时固定。可容许稍后变化的展示名和大正文处理交给有上限的后台任务。业务响应无需等日志写入。已有的快照采集、业务本身和基础字段抽取仍有同步成本。

本次覆盖 common、含 gateway 和 framework 在内的 14 个在用服务，以及三个前端。已下线的 computing-resource-workspace 和独立任务调度仓不在范围内。下表列出本地明细修复和本轮异步调整，未要求业务重写取数框架。

## 2.实现逻辑设计

### 2.1 防止同参查询误补数

- gateway 清除外来标记，使用原有菜单匹配。common 的 `OperationLogContext` 绑定实际方法。Controller、方法名和必要的重载签名在匹配及分支取数时保持一致。零个、多个或无法确认的候选都跳过写补数。
- Codecheck 的 `RuleController.syncRuleAndSet` 与 `SensitiveController.getAllRulesConfig`、`queryRuleSetByProjectName` 都可能只有 projectId 和 userId。基线实测两条查询误中同步处理器，各多查一次项目，还把同步说明写进旧值。CICD 的详情和分析结果也曾误中配置处理器，产生两次额外读。GET 与 POST 均需覆盖。
- 无写 Handler 时只读状态和消息。删除旧的响应过大自动回填标记。保留仅补基础资源的既有导出处理。写处理器异常、校验或鉴权失败时不发前后值。旧记录是否误匹配必须结合当时菜单、方法和版本核实。

### 2.2 取数和线程边界

| 位置             | 负责的内容                                                                                                                | 故障处理                                                                     |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| 业务调用前后     | 固定可信身份、项目、资源 ID、当次结果、必要旧值及实际新值。能从已授权结果取值就复用，必要的回读限定字段、分组和权限       | 业务异常按原逻辑返回。不能确认的对象不拼凑前后值                             |
| 成功后的辅助查询 | 仅允许用已确定的标识查询展示信息。工具申请成功后补项目名，镜像构建或停止成功后仅补同项目的镜像名                          | 忙时跳过补名，失败不影响正文。不可据此修改归属、权限或成功状态               |
| 大正文准备       | 由独立的准备池直接交给空闲后台线程，无积压队列。只转交独立的字段副本和不可变字符串。负责深度脱敏、序列化计量、固定明细 ID | 无空闲名额、超限或无法安全处理时放弃整组正文，尝试发送一条基础日志，统计拒绝 |
| 原有异步写入     | 已脱敏、受在途字节约束的请求进入原有有界队列。一次操作一个包，完成或拒绝均归还额度。失败重试复用同一请求                  | 不在请求线程代跑，不改包重发。队列也满或写入持续失败时可能整条日志丢失       |

不将 Servlet 请求、登录凭据、整个上下文、可变业务实体或可变结果列表交给异步查询。普通留痕不占用大正文名额。普通小快照沿用短路径。日志处理器签名返回字符串时，构造最小快照所需的序列化仍在操作现场完成。日志不会在后台回查仓库或流水线的新状态，也不会在删除后查旧值。

### 2.3 存储、重放与读取

1. 新增只记录新值，删除只记录旧值。批量按稳定资源 ID 配对，部分成功只采信已确认结果。缺失、重复、截短或跨权限域的标识不参与猜测配对。旧式单对象的小快照兼容主表。超过原 32 KiB 或触发原集合、节点省略时，前后值一起转成一项。缺少资源 ID 的旧单对象以父 ID 内部关联。
2. framework 先校验身份、标识、容量及正文互斥，在一笔独立日志事务内插入父行，按行数和字节分批插明细。失败或数量不符整笔回滚。父 ID 冲突先退出事务，再核对固定父字段和全部明细。原包重试沿用首笔由服务补齐的账号名、用户 ID 和姓名，避免人员查询恢复或暂时失败导致误报冲突。调用方明确提供的身份及全部明细必须一致，禁止覆盖或追加。
3. 列表只取主记录摘要。展开后按父 ID 授权，先读资源目录，再按父 ID 和明细 ID 取一对前后值。仅在整条记录没有明细时兼容历史主表，空页、越权、失败均不回退。历史已省略的内容无法恢复。
4. 单项直接展示，批量默认选中第一项，每页 20 条。大文本按长度、行数和行数乘积跳过昂贵的差异计算，以文本完整展示。保留原有两栏，切换和关闭时忽略迟到响应。无数据提示「未记录资源变更详情」，请求失败允许重试。

## 3.类设计

### 3.1 公共职责与新增文件

| 新增文件                                   | 必要性                                                              |
| ------------------------------------------ | ------------------------------------------------------------------- |
| common 的 `OperationLogResourceItem.java`  | 用同一个结构传递资源 ID、名称、明细 ID 和一对快照，避免并行数组错位 |
| common 的 `OperationLogResourceItems.java` | 负责标识唯一、单对象兼容分流、整包校验及报文计量                    |
| common 的 `OperationLogSnapshot.java`      | 给前后值独立的容量与脱敏规则，避免放宽请求、响应和错误消息限制      |
| framework 的 `log_operation_detail.xml`    | 在新表上建列及索引，注册读取路径，检查迁移前提                      |
| framework 的 `OperationLogBodyLimit.java`  | 在内部日志写入 MVC 解析前拒绝过大或过多的请求                       |
| framework 的 `OperationLogReadAccess.java` | 目录和正文复用同一父日志授权范围                                    |
| 三个前端各自的 `OperationLogItems.vue`     | 复用本仓的接口封装和展示组件，处理按需加载、游标和迟到响应          |

### 3.2 逐仓改动

以下省略 openlibing- 前缀。第一列提交是第一阶段明细修复完成后的本地基线，表中说明当时的改动。第 3.3 节给出第二阶段调整后的最终行为。公共组件通过既有依赖生效，无专属改动的服务只需重新构建验证。各仓使用 `fix-operation-log-large-data` 分支。

| 仓及明细修复提交                 | 主要修改                                                                                                                                                                                                         | 检视重点                                      |
| -------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------- |
| common `f7d2fd41`                | OperationLogAspect、OperationLogContext 按真实方法匹配。OperationLogRecorder 移除查询响应超长兜底，透传 items、处理脱敏、容量和异步重试。                                                                        | 空匹配、同参冲突、敏感字段和在途额度          |
| framework `36e72430`             | InternalServerImpl 和 OperationLogMapper 写父子事务。OperationLogServiceImpl、工具历史支持授权读取与摘要。清理分批限量。22 个处理器收紧范围，Wiki 采集文档变更，角色、成员、看板、公告与工具审核按授权对象采集。 | 误匹配、事务回滚、读取权限、查询次数与清理    |
| coderepo `2af39c99`              | RepoLogHandler 复用批改和批删授权行，按 repoId 配对。分支、项目、成员限定写方法。LoggingServiceImpl 及列表 SQL 支持摘要。                                                                                        | 空 ID 禁查、跨项目、授权前取数、101 项乱序    |
| sca `08c6f3fe`                   | 扫描与屏蔽按写方法、项目和操作人筛选。分组读旧值，按本次 UUID 找新增记录。邮件、通知、版本扫描隔离查询与导出。                                                                                                   | 数量条件与 SQL 返回范围一致，维持补偿重放语义 |
| cicd `1b940862`                  | PipelineConfigLogHandler 区分重载，保留已授权旧值和更新结果。镜像删除复用授权循环，标签按 ID 配对。白名单、快捷方式固定写入口，列表支持摘要。                                                                    | 写后真实值、删除前状态、镜像详情排除          |
| codecheck `0157798d`             | 同步规则、测试、敏感规则及屏蔽限定入口。StaticAlarmAssignLogHandler 使用授权查询的责任人投影和成功问题 ID 配对。                                                                                                 | 同参查询不读项目，500 项指派完整              |
| design-api-management `1cf43cfe` | 扫描路径按主键及自然键分组分页，查归属并校验平台项目。拆分配置记录删除与新增。仓库及接口导入排除查询与导出。                                                                                                     | 平台项目不可合并错配                          |
| platform-release `f98b110e`      | 模板按项目、角色和有效 ID 分组，关联按主键分页。评审、轮次、安全扫描、配置与病毒扫描区分同名查询和真实变更。                                                                                                     | 同名入口隔离，101 个模板                      |
| gateway `3b284c2f`               | 仅登录及用户控制器的 WebFlux 切面绑定实际方法，读取状态和消息。PersonalCenterHandler 限定变更入口。                                                                                                              | 全局转发路径无新增逻辑                        |
| sbom `dd46a6c6`                  | SbomFileLogHandler 区分建品和同名查询。仅保留必要产品、类型和任务信息，包查询、导出及文件内容不写快照。                                                                                                          | 核对查询、导出与发布                          |
| anti-poison `edec684f`           | 屏蔽、规则、规则集和任务规则限定写方法。ParamModel 在本次操作保留已授权原 ID 和白名单字段，按扫描任务核对项目。                                                                                                  | 不记录扫描原文，避免主键重置后错配            |
| metric `1d7ba617`                | DashboardCommonLogHandler 按五类看板控制器的写方法匹配。                                                                                                                                                         | 指标、领域或维度的同参查询不补数              |
| ai `0bf53b11`                    | 仅升级 common，沿用 AiToolManageLogHandler。                                                                                                                                                                     | 保留原 100 项业务校验                         |
| ops `195a4a44`                   | 仅升级 common，沿用产品质量和看板备注快照。                                                                                                                                                                      | 长备注与只读请求                              |
| vulnerability `1dcfc031`         | 仅升级 common，CveLogHandler 导出仍只补资源信息。                                                                                                                                                                | 大导出不写正文                                |
| web `350bc334`                   | operationLogUnified.vue、Repos/operationLog.vue、reviewHistory.vue 三入口按父 ID 读取明细。                                                                                                                      | 管理、仓库、工具各自的权限                    |
| repos-web `0c05b1c9`             | OperationLog.vue 用项目摘要，点击再按资源取值。                                                                                                                                                                  | 翻页后切换仓库，关闭保留筛选                  |
| cicd-web `ef16c679`              | PipelineLog/index.vue 通过 handleShowDetail 读取选中项，长文本跳过昂贵比较。                                                                                                                                     | 流水线权限、长文本尾部和迟到响应              |

### 3.3 本次异步调整及检视修复

相对第 3.2 节的基线，只有下列五仓继续改动，没有新增独立生产类。其余服务通过更新公共依赖获得线程隔离。网关路由和三个前端没有第二轮改动。

| 仓        | 操作时固定的信息与省掉的查询                                                                                                                                                                                                                                                                        | 后台工作、故障与权限边界                                                                                                                                                                                                                                                                                      |
| --------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| common    | `OperationLogRecorder`、`OperationLogResourceItems` 按真实写入口、成功结果和容量检查，交接字符串与独立字段副本。`OperationLogContext` 仅在当前请求内复用旧值。`AbstractLogHandler.afterFailure` 默认不执行，按需提取安全的失败说明                                                                  | `OperationLogExecutor` 在原写入池前增加零排队的准备池。`OperationLogBizFields` 只允许延后补名称。`OperationLogSnapshot`、`OperationLogPayloadSanitizer` 处理大正文、嵌套敏感键、跨行凭据及含代码的 Markdown 文档。`OperationLogLakeAdapter` 从已经固定的报文取元数据                                          |
| framework | 工具申请复用业务授权，只保留一次必要读取，审核按确认版本采集。Wiki 批量删除复用当前请求已鉴权并成功删除的记录，按原 ID 集合、回收站状态、可见性及行数核对，不为日志再读正文或刷新权限。权限、成员关联及工具配置对每张关联列表各查一次，取上限加一行识别超量。移除用户导出补数，保留全失败的成员错误 | 仅工具申请成功后可补项目名。`InternalServerImpl` 核对原包与明细，`OperationLogReadAccess`、`OperationLogServiceImpl` 复核父记录和已批准申请，历史异常再次脱敏。`OperationLogBodyLimit` 仅保护日志入口。迁移检查表结构并禁止误删已有明细。文档更新快照读取失败保留成功主键。工具与成员的业务授权和返回保持原样 |
| coderepo  | `RepoServiceImpl` 固定实际写入的操作人、时间和规范化语言。`RepoLogHandler` 复用授权行，去掉令牌，按 repoId 对齐，仅覆盖本次确认更新的字段。批改不再按每 100 个 ID 回读。`SpaceUserLogHandler` 校验成员项目和标识                                                                                    | 两侧仅传独立快照，按 UTF-8 计量，嵌套字段由 common 脱敏。未选字段沿用原值。分支操作沿用现场取值，不把可变状态延迟到后台                                                                                                                                                                                       |
| cicd      | `PipelineServiceImpl` 按数据库主键复用已授权配置与成功写入的配置、更新人、时间，取消单项和批量回查。`PipelineOperationLogSnapshot` 从副本中去掉来源及变量。`PrLabelServiceImpl`、`PrAccessLabelHandler` 复用原查询与实际插入字段，移除额外标签 SQL。镜像删除仍逐项鉴权                              | `PipelineConfigLogHandler` 按真实重载区分写操作，缺任一侧不伪造新增。镜像同步直接取名，构建和停止只在成功后按镜像 ID 后台补同项目的名称。单项镜像更新保留现场读，依据真实归属和主键核对两侧，避免把未写入的空字段当成清空。查询失败或繁忙时保留标识。日志临时字段不参与请求、响应、转发或对象打印             |
| codecheck | `StaticAlarmOperation` 在原项目范围一次获取最多 500 个问题的 ID 与责任人，`StaticAlarmAssignLogHandler` 核对实际成功数量。`IgnoretreeDelegateImpl` 成功后复用已授权项目和分支，`TestingCenterLogHandler` 省去三次重复读取                                                                           | `IgnorePathSetting` 的本地审计字段不参与传输。`RuleSetLogHandler` 限定真实写入口。指派数量不符时只保留确认过的项目，业务更新条件和返回协议不变                                                                                                                                                                |

**并发编辑的验收口径。** 旧值是本次业务已授权读取的记录。未勾选字段沿用本次读取值，不为日志追加查询。仓库和流水线的操作后快照只覆盖本次实际写入的字段。例如甲只修改说明，乙在同时修改分支，甲的日志中分支沿用甲读取时的值。该快照不能还原其他事务的中间版本。对于只提供修改总数的告警批量指派，计数一致也无法证明每项的并发顺序。没有为日志新增业务锁、逐条更新、事务重试或提交后的整批回查。必须在操作现场读取的其他处理器仍有原有的并发窗口。

**如何审核业务改动。** 先看各仓的 Service 或 Delegate 中复用的业务值，再看同仓 Handler 的入口、成功与授权判断，最后检查 common 的交接和 framework 的父子事务。临时 DTO 字段只在本机传递，不能由客户端伪造。原响应、鉴权、更新条件与事务边界要与基线逐项比对。

### 3.4 旧限量清理与兜底对齐

第二阶段后复查发现三仓仍保留早期 100 项省略逻辑，与 common 的容量兜底重复，且阻止超量场景的明细落库。本轮删除后改为全量采集，行为与其余各仓对齐；基线为 3.2 节所列提交。

| 仓及提交                    | 删除内容                                                                                                                                 | 保留的守卫                                                              |
| --------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------- |
| platform-release `0e93feef` | OperationLogHandlerSupport 的 MAX_SNAPSHOT_ITEMS、OMITTED、oversized、bounded，及 6 个 Handler 与 5 个 Operation 的 100 项分支、限量回查 | 组装后由 common 按明细数、请求与单侧字节降级，Operation 层无本地预检    |
| ai `7c3e6bf`                | AiToolManageLogHandler 新旧快照的 `_omitted` 标记与 `limit(100)`，改为按 ID 配对全量采集分发明细                                         | fillDistributionItems 先按 1 万项、16 MiB、4 MiB 预检，再由 common 兜底 |
| gateway `a52a54bd`          | PersonalCenterHandler 账号绑定超 100 条时的整体省略快照                                                                                  | 落库时由 common 的快照容量检查兜底                                      |

删除的静态限量不改变当前业务行为：现有批量不超过 100 项，组装结果与原限量内一致。若未来放开批量规模，组装阶段的全量回查与序列化开销先于 common 兜底发生，platform-release 的 Operation 层没有本地预检，需先加回查上限或分页。framework 的 SpaceUserLogHandler、PermGroupLogHandler 仍保留资源名列摘要，属主表列长的展示层截断，不属于本次清理范围。

### 3.5 本地审核索引

在对应仓执行 `git diff <基线>..HEAD` 可一次看完本轮净改动。查看包含明细表阶段的全部改动用 `git diff upstream/HEAD...HEAD`。下表统计第二阶段异步调整与 3.4 节限量清理。第二阶段五仓共改动 60 个生产文件、28 个测试文件。生产代码合计增加 1,077 行、删除 751 行，含 Mapper、SQL 与配置；限量清理三仓另计于下表。

| 仓               | 基线至本地提交           | 生产 / 测试文件 | 生产文件（同名 Java 与 XML 合并列示）                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| ---------------- | ------------------------ | --------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| common           | `f7d2fd41a4..45ec78eaef` | 9 / 3           | AbstractLogHandler、OperationLogExecutor、OperationLogLakeAdapter、OperationLogPayloadSanitizer、OperationLogRecorder、OperationLogResourceItems、OperationLogSnapshot、OperationLogBizFields、OperationLogContext                                                                                                                                                                                                                                                                                                                                          |
| framework        | `36e72430b6..c8d19d8fe1` | 28 / 12         | OperationLogController、MicroservicesLogDTO、ReviewToolUseApplyDTO、OperationLogMapper（含 XML）、RolePermissionMapper（含 XML）、ToolUseConfigMapper（含 XML）、UserRoleMapper（含 XML）、WikiMapper（含 XML）、OperationLogReadAccess、WikiService、InternalServerImpl、OperationLogServiceImpl、ToolInfoServiceImpl、ToolProjectUseServiceImpl、WikiServiceImpl、OperationLogSnapshotPolicy、PermissionRoleLogHandler、SpaceUserLogHandler、ToolProjectLogHandler、UserManageLogHandler、WikiLogHandler、OperationLogBodyLimit、log_operation_detail.xml |
| coderepo         | `2af39c9990..45e1420a61` | 4 / 3           | BatchEditRepoInfoDTO、RepoServiceImpl、RepoLogHandler、SpaceUserLogHandler                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| cicd             | `1b940862c2..1760906632` | 13 / 6          | BatchPipelineRelationDTO、PipelineRelationDTO、PrLabelInfoVO、PrLabelMapper（含 XML）、ImageServiceImpl、PipelineServiceImpl、PrLabelServiceImpl、ImageLogHandler、OperationLogHandlerSupport、PipelineConfigLogHandler、PrAccessLabelHandler、PipelineOperationLogSnapshot                                                                                                                                                                                                                                                                                 |
| codecheck        | `0157798d86..06e6ed0682` | 6 / 4           | IgnoretreeDelegateImpl、IgnorePathSetting、StaticAlarmOperation、RuleSetLogHandler、StaticAlarmAssignLogHandler、TestingCenterLogHandler                                                                                                                                                                                                                                                                                                                                                                                                                    |
| platform-release | `f98b110e..0e93feef44`   | 12 / 1          | OperationLogHandlerSupport、ReleaseConfigHandler、LtsBaseInfoHandler、LtsConfigHandler、PublishReviewHandler、ManyFrameworkHandler、LtsRoundHandler、ReleaseConfigurationOperation、PublishReviewOperation、ManyFrameworkReleaseOperation、LtsConfigOperation、LtsBaseInfoOperation、OperationLogQueryBudgetTest                                                                                                                                                                                                                                            |
| ai               | `0bf53b11..7c3e6bf392`   | 1 / 1           | AiToolManageLogHandler、AiToolManageLogHandlerTest                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| gateway          | `3b284c2f..a52a54bdc8`   | 1 / 0           | PersonalCenterHandler                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |

## 4.数据模型设计

`log_operation` 结构、索引和历史数据保持原样。新增 `log_operation_detail`，一条主记录有零至多条明细。存在明细时主记录两侧均为 NULL，正文只存一份。无外键和历史回填。

| 字段                       | 类型与用途                                                                                                                              |
| -------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| id                         | CHAR(36)，主键。发送端生成 UUID 字符串，重放保持不变                                                                                    |
| operation_log_id           | VARCHAR(255)，与父 ID 字符集和排序规则匹配                                                                                              |
| resource_id、resource_name | VARCHAR(255)，资源 ID 非空、区分大小写（`resource_id` 列级排序规则 `utf8mb4_0900_bin`，`resource_name` 沿用表默认），展示名称可空且脱敏 |
| old_data、new_data         | MEDIUMTEXT，可分别为空，至少有一侧有效                                                                                                  |
| payload_bytes              | 按两列实际字节之和生成，NULL 按 0。清理用索引估算批量，无需读取正文                                                                     |

唯一键 `(operation_log_id, resource_id)` 防重复，`resource_id` 使用 `utf8mb4_0900_bin` 排序规则区分大小写，`repoA` 与 `repoa` 视为不同资源，避免仅大小写不同的资源 ID 触发唯一键冲突并与等值查询口径一致；索引 `idx_log_item (operation_log_id, id, payload_bytes)` 用于目录及清理计量。使用既有日志字符串 ID 契约，便于发送前确定和重试。MySQL 8 的本地执行计划已验证目录与清理命中该索引。

## 5.性能设计

交接前先按字符串长度快速筛查，单侧原始快照不超过 4,194,304 个 UTF-16 代码单元，批量两侧累计不超过 16,777,216 个。超过这些值会提前拒绝，包含大量随后可能被遮盖的内容时也一样。该判断只用于避免在请求线程扫描大字符串。下述精确字节限制仍独立执行。

- 单项单侧按脱敏后的 UTF-8 计量，保护值 4 MiB。整包按含转义、名称和父字段的报文计量，最多 16 MiB、10,000 项。仅日志专用计量器按默认 Feign 的 UTF-8 编码，将合法的扩展汉字或表情按四字节计量，仍计入引号和换行的转义开销。接收端另按实际流入的字节限量。100 控制分组或调度，1,000 与 1,001 均为测试点。原有业务校验另行生效。
- 每实例按最大堆每 256 MiB 允许一个并发名额，最少 1、最多 4。准备池按此限制并发，辅助查库在同一准备池中额外限每实例 1 个。小堆仅有一个名额时，慢补名会占住该名额，后续大包可能只留基础日志。原写线程池默认核心 2、最多 8、队列 1,000。已脱敏明细在途上限每个名额 16 MiB，共 16 至 64 MiB。解析、写入、单项读取各有保护，各阶段可能重叠，业务对象和临时副本也占堆。
- 接收端仅保护内部日志写入路径。长度超 16 MiB 返回 413。超过 64 KiB 或长度未知需取得许可，繁忙返回 503。分块读取受实际字节约束，结束或异常释放。明细写入仍受原有数据库写许可约束。
- 保留期六个月。沿用 `BatchPersonalDataJob` 每 15 分钟最多 100 批，`OperationLogCleanupBatch` 每批独立事务，锁定到期主记录，先删明细再删父行，核对数量。每批最多 500 条主记录、1,000 项或 16 MiB 正文。单条父日志超过行预算时独批推进。按上批规模缩小候选，小日志逐步恢复。监控事务、锁等待、积压和复制延迟。
- 验证时分别计时业务线程返回和日志完成，比较 P95、堆与 GC、数据库调用和连接池等待。慢库、工作线程占满、小日志混合时核对 `operation_log_detail_rejected_total`、写拒绝、丢失和恢复。网关转发、业务写入、日志读取分开测。保护措施不能代替环境压测。

## 6.API接口设计

| 接口                                               | 契约                                                                                                                          |
| -------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| 原 `POST /internal-server/add/microservices/log`   | 新增可选 items，每项含 detailId、resourceId、resourceName、oldData、newData。重用内部服务鉴权。旧包、定时任务 add/finish 兼容 |
| 原管理、仓库、流水线、工具列表                     | 管理中心读摘要。其余需要兼容旧客户端的入口传 `compact=true`，只控制传输。保留既有筛选、排序和统计                             |
| `GET /manage/operation-logs/{id}/items`            | 首次返回父摘要与资源目录。按 cursor 固定取 20 项，返回下一页游标。按父 ID 和明细 ID 顺序，不查正文与总数                      |
| `GET /manage/operation-logs/{id}/items/{detailId}` | 每次只读当前父记录下的目标明细。历史无明细的记录按原权限适配为单项                                                            |

原 `GET /manage/operation-logs/{id}` 继续兼容。原接口无法让 5 个入口逐页定位且仅加载一项，故增加两个只读路径。不新增开关页面、批量导出或写接口。身份由可信网关注入，前端不传用户身份。资源 ID 按字符串处理。

**列表与详情的兼容约定。** 主表列表的 `hasDetail` 沿用旧字段含义，无法判断新表是否有明细，不作为展示详情的门槛。目录首屏的 `summary.hasDetail` 表示有可展示的资源或历史正文。仓库、流水线传 `compact=true` 只让列表省去正文，详情仍加载完整前后值。工具历史列表不再返回 oldData、newData 或 params。新版工具入口用当前工具的 `toolId` 请求 `/manage/operation-logs/{id}/items`，选中资源后携带同一 toolId 请求 `/manage/operation-logs/{id}/items/{detailId}`。每次重新鉴权。旧页面依赖列表正文，发布窗口须同步更新并刷新前端缓存。

## 7.安全设计

### 鉴权

管理入口复核日志管理权限。仓库和流水线分别携带 `scope=repo` 或 `scope=pipeline` 及 projectId，按父记录项目、成员、菜单和模块授权，保留镜像排除。工具历史携带 toolId，校验工具访问、成功状态、关联资源或批准申请和允许模块。客户端参数只用于收窄范围。跨父游标、拼接 ID、越权或撤权不返回摘要、名称或正文。两条路径复用现有菜单权限，无匿名放行。

### 敏感信息

业务只取原授权范围和必要字段。已有令牌排除规则保持生效，递归脱敏后才能进入普通写队列和内部传输。不能安全脱敏则放弃整批明细。异常、诊断日志和数据湖不输出正文，页面按文本渲染。后台不能依赖请求线程的权限上下文。

### 硬编码

沿用内部服务鉴权配置与现有连接池，不在代码和文档写凭据或环境地址。发布前核对实际生效的 `internal.auth.path-prefix` 覆盖内部写入路径。无新增外部回调、消息队列或内部认证豁免。

### 审计日志

沿用 `X-Operation-Log` 的可信来源和实际菜单。目录、单项及普通只读查询均不产生变更快照。失败记录保留可安全取得的基础信息。公共组件按日志 ID、阶段及安全原因追踪拒绝。工具审核、文档删除、镜像、标签和流水线等批量处理器在已有主日志 ID 时记录该 ID 及已知的数量、长度或字节数。操作前取数时主日志 ID 尚未生成，此类异常只能按处理器、时间和安全错误类型定位。过载时不假造数据。

## 附录 A　发布顺序与回退

同一发布窗口先验证新表及菜单，再确保所有 framework 实例均支持写入、授权读取和清理，核对五入口后启用各生产者。common 的本地 `1.0.21.10-SNAPSHOT` 需替换为正式制品。`operation-log.detail.enabled` 默认开启，接收端尚未就绪时应在生产者显式关闭，含 framework 自身。确认配置实际生效。

回退先停发新明细包并排空在途请求，保留接收、读取、清理和已落库数据。开关不消除前置取数成本，异步逻辑异常需回退对应服务版本。停发期间可能仅有基础日志，记录受影响时段。禁止删表或重新查询当前状态补历史。建表变更集禁止执行数据库自动回滚或手动删除迁移记录。应用回退保持数据库及迁移历史不动，再次发布时沿用已执行的建表记录。

## 附录 B　设计自检与取舍

- 直接扩主表需要评估线上 DDL、旧列表读取放大与回退。按资源拆主日志会改变计数。独立明细表代价为父子事务和清理，换取原表稳定和按项读取。
- 统一延后所有 Handler 可能丢失已删除旧值或读到后续状态。仅把与时点无关的辅助查询和高成本处理放入受限后台，敏感原文不能堆积在普通队列。
- 筛选、排序和入口定位沿用原页。目录固定游标顺序，弹窗以唯一父 ID 定位，无独立详情路由。无新状态枚举、默认历史回填、外部回调或前端写操作。
- 迁移冲突、原子回滚、同包重放、父子授权与清理均有隔离验证。真实身份、生产峰值、服务间传输与部署顺序需环境验证。实测条件、未达门槛和复核步骤见[自测说明](./self-test.md)。
