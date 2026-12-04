# 分支管理列表支持导出分支数据 — 详细设计（异步导出中心方案）

> 关联 Issue：https://gitcode.com/openlibing/openlibing-coderepo/issues/331
> 变更名：branch-list-export
> 方案基线：仓内既有异步导出链路（UT 原始报告导出 `UtOriginalReportExportServiceImpl`）+ codecheck 静态告警导出（同为「带查询条件的列表导出」直接先例）

## 需求背景

用户需要把分支管理列表数据拿到表格工具中做盘点与审计汇报，当前无法导出。平台现已建成统一导出中心（framework 导出任务底座 + 前端全局「导出任务」浮层，UT 报告导出与 codecheck 告警导出均已接入）；存量「导出仓库」是导出中心建成前的同步直下发实现。本次：新增分支列表导出（异步）、迁移仓库列表导出（同步→异步），统一体验。

## 1. 方案设计

### 1.1 总体方案

两个列表导出共用一套异步导出链路，完整镜像仓内既有模式（提交侧创建任务 + MQ 解耦 + 消费侧 CAS 状态机生成上传 + 前端全局导出浮层轮询下载）：

```text
【提交侧 — HTTP 线程】
branches.vue「导出分支」/ index.vue「导出仓库」按钮（前端适配，浮层承接状态反馈）
  → POST /openlibing-coderepo/repo/branch/export        （新增，body=QueryProjectBranchDTO）
  → POST /openlibing-coderepo/project-repo/export-repo  （既有路径，行为变更，body=QueryRepoDTO）
  → gateway（userId 注入 + 菜单权限）
  → ListExportService.submitXxxExport
      1. 参数业务校验（projectId 等）
      2. 菜单权限解析（PermissionException 冒泡 → 403 JSON 同步拒绝）
      3. frameworkExportClient.createExportTask（type/fileName/identifier/data=摘要JSON）
      4. ListExportProducer.sendExportEvent（MQ：recordId + type + userId + 查询条件 JSON）
      5. 返回 DataResult<String>（导出记录 ID）→ 前端打开全局导出浮层轮询 framework 导出详情
【消费侧 — MQ 有界并发线程】
ListExportConsumer.onMessage
  → ListExportService.processExport(event)
      1. CAS 抢占：INITIALIZED → BUILDING（framework 条件更新，幂等）
      2. 查询导出记录（取 fileName）
      3. 按 type 分发生成：
           REPO_LIST_EXPORT    → RepoService.generateRepoListExcel（fresh 权限范围 + 全量查询 + RepoExportDelegate）
           BRANCH_LIST_EXPORT  → RepoService.generateProjectBranchExcel（同左 + BranchExportDelegate）
           返回 null → 回写 FAILED「当前筛选条件下无数据」
      4. 生成字节 → 临时文件 → CAS BUILDING → UPLOADING
      5. obsBucketService.uploadFile(yyyy-MM-dd/<UUID>, tempFile, fileName) → OBS 导出桶
      6. CAS UPLOADING → SUCCESS + objectKey；失败路径回写 FAILED + 截断原因
      7. finally 删除临时文件
【前端 — 全局导出浮层】（既有能力，非本次开发）
  轮询 framework 导出详情接口：导出任务已创建 / 导出文件生成中 / 正在上传文件 / 导出成功（自动下载）/ 导出失败：原因
```

### 1.2 对既有导出链路的对齐与偏离

| 维度                                                                               | UT 报告导出 / codecheck 告警导出（既有）                 | 本次方案                                                                                                                                                                                                                                                                                                                                                                                                           |
| ---------------------------------------------------------------------------------- | -------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 提交即返回任务 ID、进度由前端轮询 framework 导出浮层                               | 一致                                                     | 一致                                                                                                                                                                                                                                                                                                                                                                                                               |
| CAS 状态机（INITIALIZED→BUILDING→UPLOADING→SUCCESS/FAILED，`ExportStatus` 复用）   | 一致                                                     | 一致                                                                                                                                                                                                                                                                                                                                                                                                               |
| MQ：默认交换机 + 持久化队列（环境后缀命名）+ PERSISTENT 消息 + 发送失败回写 FAILED | 一致                                                     | 一致                                                                                                                                                                                                                                                                                                                                                                                                               |
| 消费并发：`codeMetricsListenerContainerFactory`（prefetch=1）+ `concurrency="2-4"` | 一致                                                     | 一致                                                                                                                                                                                                                                                                                                                                                                                                               |
| 消费失败不重投，由用户重新点击触发（每次点击新建任务）                             | codecheck 一致；UT 带复用/提交锁/判死重建                | **采 codecheck 语义**：列表数据可变，不做任务去重复用，无需 Redisson 提交锁与判死重建逻辑（卡死任务由 framework 清理任务回收，用户重点即可）                                                                                                                                                                                                                                                                       |
| 导出上下文存放                                                                     | 均存 `obs_file.data`（BETA 实查该列为 **varchar(500)**） | **必要偏离**：查询条件放 **MQ 消息体**（消息体无 500 字符限制）；`data` 只存摘要 JSON（userId/projectId/conditionsHash/submittedAt，恒 < 500）。理由：仓库/分支列表筛选含多选列表（updateBys 等可达数十项），条件 JSON 现实场景可超 500 字符，放 `data` 会在极端筛选组合下提交失败；消息体为唯一生成来源，无双源不一致问题（无复用/补发场景，消息丢失→任务卡 INITIALIZED→用户重点新建任务，与 codecheck 语义一致） |
| 消费侧权限                                                                         | UT/codecheck 消费侧不复检                                | **偏离**：消费侧按事件中的 userId **重新解析**数据范围（`resolveAccessibleRepoScope`），生成时刻与列表口径一致，防提交后权限回收                                                                                                                                                                                                                                                                                   |
| 文件名                                                                             | codecheck：`静态告警<ts>.xlsx`                           | `代码仓列表<ts>.xlsx` / `分支列表<ts>.xlsx`（`yyyyMMddHHmmss`，framework fileName ≤255）                                                                                                                                                                                                                                                                                                                           |
| 无数据                                                                             | codecheck：前置校验失败回写 FAILED                       | 回写 FAILED「当前筛选条件下无数据」，不产出空文件（issue 要求明确提示；导出浮层直接展示失败原因）                                                                                                                                                                                                                                                                                                                  |

用户确认的决策：导出走异步导出中心（本次两个导出一起迁移）。

### 1.3 影响仓清单（requirement-design-check §0）

| 仓                     | 结论                          | 依据                                                                                                                                                                                                                             |
| ---------------------- | ----------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `openlibing-coderepo`  | 需代码改动                    | 本仓新增 ListExport 链路（Service/Producer/Consumer/RabbitConfig/EventDTO）、BranchExportDelegate、`/repo/branch/export` 接口、导出仓库接口行为变更                                                                              |
| `openlibing-framework` | 仅配置或数据                  | 导出中心底座（`/export/internal-server/create                                                                                                                                                                                    | update | query`）为既有能力，代码无变更；仅 `menu_url_info` 数据登记新 URL（挂「查询分支信息」menu_id=100038），用户手动（BETA/PROD 各一次），**发布前置项** |
| `openlibing-gateway`   | 依赖但无需改动                | 服务级路由 `/openlibing-coderepo/**` 既有；userId 注入与菜单权限为既有能力                                                                                                                                                       |
| `openlibing-common`    | 依赖但无需改动                | `DataResult` 既有；无 SDK 变更                                                                                                                                                                                                   |
| `openlibing-web`       | 需代码改动（非本次交付）      | 两个导出按钮改「提交任务 + 打开全局导出浮层」；`exportRepoClick` 从 blob 下载改提交任务；新增 `BRANCH_EXPORT` 常量与 API 方法。由前端开发承接（接口契约见 api.md，Phase 3 产出）                                                 |
| 中间件                 | RabbitMQ 队列新增（代码声明） | 持久化队列 bean 由 `ListExportRabbitConfig` 启动时声明，队列名取 Nacos/yaml 配置按环境后缀（beta `_v2` / gama / prod），无需手工建队列；无 APIG/OBS 桶配置/Nacos dataId 新增（队列名走既有 `spring.rabbitmq.coderepo.*` 配置段） |
| 数据                   | 无 DB 变更                    | 无表结构/Liquibase 变更；框架 `obs_file` 表为既有结构（复用）                                                                                                                                                                    |
| 文档                   | 有                            | 本 spec 五件套 + api.md（两个接口契约，含导出仓库响应变更）                                                                                                                                                                      |

## 2. 实现逻辑设计

### 2.1 提交侧（共用骨架，两个入口）

`ListExportService.submitRepoListExport(userId, dto)` / `submitProjectBranchExport(userId, dto)`：

1. **参数业务校验**（同步 JSON 失败提示）：
   - 分支：dto 为空或 `projectId` 为空 → `DataResult.failureMessage("项目id不能为空，请确认传参")`；
   - 仓库：dto 为空或 `projectId`/`repoId` 均为空 → 对齐既有口径提示（项目 ID 或仓库 ID 至少传一个）。
2. **菜单权限同步校验**（不包 try-catch，`PermissionException` 冒泡 → `GlobalExceptionHandler` → 403「无权限」JSON）：
   - 仓库：`verifyAndResolveRepoScope(userId, null, projectId, repoId, UrlConstant.REPO_EXPORT)`（沿用既有常量与语义）；
   - 分支：`resolveAccessibleRepoScope(userId, null, projectId, UrlConstant.PROJECT_BRANCH_EXPORT)`（新常量，注册到菜单 100038）。
3. **序列化查询条件**：fastjson2 序列化 DTO → `queryJson`（分页字段随 DTO 序列化，消费侧生成时忽略）。
4. **创建导出任务**：`frameworkExportClient.createExportTask(userId, createDTO)`：
   - `type`：`REPO_LIST_EXPORT` / `BRANCH_LIST_EXPORT`；
   - `fileName`：`代码仓列表<yyyyMMddHHmmss>.xlsx` / `分支列表<yyyyMMddHHmmss>.xlsx`；
   - `identifier`：`repo-list-export:<userId>:<UUID>` / `branch-list-export:<userId>:<UUID>`（唯一性令牌，无去重语义）；
   - `data`：摘要 JSON `{"userId","projectId","conditionsHash","submittedAt"}`（`conditionsHash` = queryJson 的 SHA-256 十六进制前 16 位，供排查比对；恒 < 500 字符）；
   - 创建失败（ok=false / data 空）→ `failureMessage("提交导出任务失败")`。
5. **发送 MQ 事件**：`listExportProducer.sendExportEvent(recordId, type, userId, queryJson)`；发送失败由 Producer 兜底回写 FAILED（条件更新 INITIALIZED），提交侧仍返回成功（用户在浮层看到失败原因后重点）。
6. 返回 `DataResult.successData(String.valueOf(recordId))`。

结构对齐既有：RuntimeException 兜底 catch 返回「提交导出任务失败」（mirror UT/codecheck 提交段）。

### 2.2 消费侧（CAS 状态机 + 类型分发）

`ListExportService.processExport(ListExportEventDTO event)`：

1. `event` / `exportRecordId` 判空 → warn 日志返回（防御）。
2. **CAS 抢占** `INITIALIZED → BUILDING`（`casUpdateStatus`，失败=已消费/已终态 → skip）。
3. 查询导出记录（`queryExportRecord(recordId)`）：取 `fileName`（OBS 上传元数据）；查不到 → `markFailedIfStillInPreState` 回写 FAILED 释放（mirror UT 防御）。
4. **分发生成**（`type` 判定）：
   - `REPO_LIST_EXPORT`：`repoService.generateRepoListExcel(userId, parse(queryJson))`；
   - `BRANCH_LIST_EXPORT`：`repoService.generateProjectBranchExcel(userId, parse(queryJson))`；
   - 未知 type → FAILED（「未知导出类型：<type>」）。
5. 返回 `null` → 回写 `FAILED("当前筛选条件下无数据")`（不产出空文件）。
6. 生成字节写临时文件（`Files.createTempFile("list-export-", ".xlsx")` + write）。
7. **CAS** `BUILDING → UPLOADING`（失败 → `markFailedIfStillInPreState`）。
8. `obsBucketService.uploadFile("<yyyy-MM-dd>/<UUID>", tempFile, entity.getFileName())` → 失败 → FAILED「OBS 上传失败」。
9. **CAS** `UPLOADING → SUCCESS` + `objectKey`（`expectedMessages=[UPLOADING]`，防覆盖并发 FAILED；失败 → `markFailedIfStillInPreState`）。
10. `finally` 删除临时文件（`deleteTempFileQuietly`）。
11. 异常分层 catch（mirror codecheck）：
    - `PermissionException` → FAILED「无权限」（消费侧 fresh 权限解析被拒）；
    - `JSONException` → FAILED「查询条件解析失败：…」；
    - `IllegalArgumentException` → FAILED（参数类错误）；
    - `RuntimeException` → FAILED「系统异常：…」。

**生成方法（RepoServiceImpl，均为 fresh 口径）**：

- `generateRepoListExcel(userId, dto)`：`resolveAccessibleRepoScope(userId, null, projectId, REPO_EXPORT)` → `buildRepoQueryEntity` + `applyRepoScope` → `queryRepoInfoExport` 全量 → 空则返回 null → `getRepoBranchCount(dtos, true, false)` → `repoExportDelegate.exportRepoList(spaceEntities)` → byte[]。（即既有 `exportRepoInfo` 主链路原样迁移，错误文本返回值改为异常/空语义。）
- `generateProjectBranchExcel(userId, dto)`：`resolveAccessibleRepoScope(userId, null, projectId, PROJECT_BRANCH_EXPORT)` → `buildProjectBranchQueryEntity` + `applyAccessibleRepoScope` → `repoBranchInfoMapper.queryProjectBranchExport` 全量（新 mapper 方法，复用既有 SQL 片段、无 limit）→ 空则返回 null → `buildProjectBranchInfoList` → `branchExportDelegate.exportBranchList(vos)` → byte[]。

### 2.3 MQ 设计

- **事件 DTO** `ListExportEventDTO`（`business/dto/export/`）：`Integer exportRecordId; String type; String userId; String queryJson;`（fastjson2 序列化，与本仓既有 MQ 消费者一致）。
- **队列**：`ListExportRabbitConfig` 声明持久化队列，队列名取 `spring.rabbitmq.coderepo.list_export_queue`：
  - beta（application.yaml）：`list_export_queue_beta_v2`（沿用 beta 队列 `_v2` 隔离惯例）；
  - gama：`list_export_queue_gama`；prod：`list_export_queue_prod`。
- **生产者** `ListExportProducer`：默认交换机 + routing key=队列名 + PERSISTENT；发送失败 → 条件回写 FAILED（`expectedMessages=[INITIALIZED]`，防覆盖消费者终态）。
- **消费者** `ListExportConsumer`：`@RabbitListener(queues="${spring.rabbitmq.coderepo.list_export_queue}", containerFactory="codeMetricsListenerContainerFactory", concurrency="2-4")`；消息体 JSON 解析失败 → error 日志 + ACK 丢弃（防毒消息）。

### 2.4 状态与响应矩阵

**同步响应（提交接口）**：

| 场景                                | 响应                                                                 |
| ----------------------------------- | -------------------------------------------------------------------- |
| 提交成功                            | 200 + `DataResult<String>`（导出记录 ID）                            |
| 参数缺失                            | `DataResult` JSON（业务提示）                                        |
| 无权限（URL 未注册 / 角色无权限点） | `DataResult` JSON（403「无权限」，`ErrorCode.PERMISSION_EXCEPTION`） |
| framework 创建任务失败 / 未预期异常 | `DataResult` JSON（「提交导出任务失败」）                            |

**异步终态（导出浮层可见，`ExportStatus` message）**：

| 终态               | message                                      |
| ------------------ | -------------------------------------------- |
| 成功               | 「导出成功」（objectKey 回写，浮层自动下载） |
| 无数据             | 「导出失败：当前筛选条件下无数据」           |
| 消费侧无权限       | 「导出失败：无权限」                         |
| 生成/上传/系统异常 | 「导出失败：具体原因」（截断 255）           |

**状态机**（framework `obs_file.message`，与 UT/codecheck 完全一致）：`导出任务已创建` →（CAS）→ `导出文件生成中` →（CAS）→ `正在上传文件` →（CAS）→ `导出成功`；任一步失败 → `导出失败：<原因>`（终态）。

### 2.5 幂等与重建语义（对齐 codecheck 列表导出）

- **每次点击新建任务**：列表数据可变，不做跨请求任务复用，无 Redisson 提交锁、无判死重建（卡死任务由 framework 清理任务过期回收）。
- **消息重复投递**：消费侧 INITIALIZED CAS 抢占天然幂等，重复消息 no-op。
- **MQ 消息丢失**（发送失败回写 FAILED / broker 丢失致卡 INITIALIZED / 消费中途死亡致卡 BUILDING）：用户重新点击即新建任务，无需自动补偿。

## 3. 类设计

### 3.1 新增

| 类                                                  | 位置                     | 职责                                                                                                                                  |
| --------------------------------------------------- | ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------- |
| `ListExportService` / `ListExportServiceImpl`       | `business/service`       | 两个提交入口 + `processExport`（CAS 状态机 + 分发 + 临时文件 + 上传 + 失败回写）；type 常量 `REPO_LIST_EXPORT` / `BRANCH_LIST_EXPORT` |
| `ListExportProducer`                                | `business/service`       | MQ 事件发送 + 发送失败条件回写 FAILED                                                                                                 |
| `ListExportConsumer`                                | `business/service`       | 消费事件，调 `processExport`；毒消息丢弃                                                                                              |
| `ListExportRabbitConfig`                            | `common/config/rabbitmq` | 持久化队列声明（配置化队列名）                                                                                                        |
| `ListExportEventDTO`                                | `business/dto/export`    | MQ 消息体（recordId/type/userId/queryJson）                                                                                           |
| `BranchExportDelegate` / `BranchExportDelegateImpl` | `business/service`       | 分支 Excel 生成（镜像 `RepoExportDelegateImpl`）                                                                                      |

### 3.2 修改

| 类                                     | 变更                                                                                                                                                                     |
| -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `UrlConstant`                          | + `PROJECT_BRANCH_EXPORT = "/openlibing-coderepo/repo/branch/export"`（`REPO_EXPORT` 沿用）                                                                              |
| `BranchController`                     | + `exportProjectBranch(userId, queryDTO)` → `DataResult<String>`（复用 `QueryProjectBranchDTO`，不挂 Query 校验组、分页字段忽略、排序白名单生效）                        |
| `RepoController`                       | `exportRepo` 返回类型 void → `DataResult<String>`，改为调 `listExportService.submitRepoListExport`                                                                       |
| `RepoService` / `RepoServiceImpl`      | + `generateRepoListExcel` / `generateProjectBranchExcel`（fresh 权限范围 + 全量查询 + Delegate；返回 null=无数据；权限拒绝抛 `PermissionException`）                     |
| `RepoBranchInfoMapper` + XML           | + `queryProjectBranchExport(@Param("info") ProjectBranchQueryEntity)`：复用 `projectBranchFromJoin/Where/OrderBy`，去掉 limit；列清单与 `queryProjectBranchByLimit` 一致 |
| `application.yaml` / `-gama` / `-prod` | + `spring.rabbitmq.coderepo.list_export_queue`（按环境后缀取值）                                                                                                         |

### 3.3 删除（既有同步链路退役）

| 项                                                          | 说明                                                                                |
| ----------------------------------------------------------- | ----------------------------------------------------------------------------------- |
| `RepoController.reportExcel` / `getExportFileTime` 私有方法 | 文件流写响应逻辑随同步链路退役                                                      |
| `RepoService.exportRepoInfo` 及实现                         | 被 `generateRepoListExcel` 取代（主链路逻辑迁移，错误文本返回值改为异常/null 语义） |

> 删除均为同步直下发链路的退役，替代实现完整承接其查询条件、权限口径与 Excel 列（`RepoExportDelegateImpl`、`queryRepoInfoExport` 等生成组件原样复用）。

### 3.4 分支导出列与取值口径（`BranchExportDelegateImpl`）

表头 13 列固定顺序：代码托管平台 / 代码仓 / 分支名称 / 是否默认分支 / 未处理告警数 / 代码规模（行）/ 平均函数代码行数 / 平均圈复杂度 / 总代码重复率（%）/ 总文件重复率（%）/ UT行覆盖率（%）/ 更新人 / 更新时间。

- 入参 `List<ProjectBranchInfoVO>`（复用 `buildProjectBranchInfoList` 组装，保证与列表页同口径）；
- `platform`/`repoUrl`/`branchName`/`updateBy` 原值，空 → `--`；`isDefault`：`1`→是、否则否；
- `staticAlertCount` 数值，null → `--`；度量五项取 `metrics.<x>.value`（`MetricItemVO`），无快照 → `--`；UT 行覆盖率取 `utCoverage.lineCoverage`；
- `updateAt` 格式化 `yyyy-MM-dd HH:mm:ss`（GMT+8），null → `--`；
- 全部单元格公式注入转义（`=+-@\t\r\n` 起头前置单引号，复用 `RepoExportDelegateImpl` 模式）；SXSSF 窗口 100 流式生成。

### 3.5 测试

| 测试类                                                    | 覆盖                                                                                                            |
| --------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| `ListExportServiceImplTest`（新）                         | 提交：参数校验/权限冒泡/创建失败；消费：CAS 抢占、分发、无数据 FAILED、权限 FAILED、上传/成功路径、临时文件清理 |
| `ListExportProducerTest` / `ListExportConsumerTest`（新） | 发送成功/失败回写；消息解析/毒消息丢弃                                                                          |
| `ListExportRabbitConfigTest`（新）                        | 队列名取配置（mirror `UtOriginalReportRabbitConfigTest`）                                                       |
| `BranchExportDelegateImplTest`（新）                      | 表头/数据行/转义/空值/格式化                                                                                    |
| `RepoServiceImplTest`（增补）                             | 两个生成方法：范围落查询、空数据返回 null、权限异常                                                             |
| `RepoControllerTest` / `BranchControllerTest`（增补）     | 契约变更 / 新接口                                                                                               |

不新增表实体/配置类；无 Nacos 新 dataId（队列名落在既有 `spring.rabbitmq.coderepo.*` 配置段）。

## 4. 数据模型设计

不涉及数据库变更。新增的持久化数据均为 framework 导出中心既有结构（`obs_file` 表）：

- `type` ∈ `REPO_LIST_EXPORT` / `BRANCH_LIST_EXPORT`（varchar(255)，无需平台注册，BETA 现存 `UT_ORIGINAL_REPORT`/`STATIC_ALARM_EXPORT`/`EXEC_LOG` 即自由字符串）；
- `identifier` 唯一性令牌（无去重查询诉求）；
- `data` 摘要 JSON（恒 < varchar(500)）；
- `object_key` = `<yyyy-MM-dd>/<UUID>`（OBS 导出桶，framework 清理任务回收过期记录）。

MQ 队列为 broker 侧声明（启动时 RabbitAdmin 自动创建持久化队列），非 DB 对象。

## 5. 性能设计

- **HTTP 线程池解耦**：提交接口毫秒级返回（权限解析 + 一次 Feign 创建 + 一次 MQ 发送）；重活（全量查询 + Excel 生成 + OBS 上传）移到消费者有界并发（2-4 消费者 × prefetch=1）。
- **内存**：消费线程生成万级行分支 Excel：全量行 + VO 组装双份驻留估算 5 万行约 100–150 MB（SXSSF 窗口 100 行流式写，生成内存 O(窗口)），生成结果落临时文件后上传；对照 coderepo prod 单副本 limit 8 GiB、近 7 天峰值约 48%、HPA 2-4 副本可承受；导出为低频手动操作，2-4 并发上限即内存上界保护。
- **RDS 水位**（内存 74%、慢查询 2844 次/12h）：生成查询与列表查询同构（同 where/order、无 limit），复用既有索引路径，不新增慢查询模式；由低频手动触发。
- **OBS**：导出桶对象 `<date>/<UUID>`，无桶配置变更；对象生命周期由 framework 清理任务管理（既有）。
- **MQ**：消息体含查询条件 JSON（典型 < 2 KB），单条消息 trivial；队列吞吐无压力（手动低频）。
- 无限流设计（低频用户操作，与既有导出同口径）。

## 6. API接口设计

### 6.1 新增：`POST /openlibing-coderepo/repo/branch/export`

| 项         | 契约                                                                                                                                                                                                |
| ---------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| query 参数 | `userId`（必填，**网关注入**，前端不传；`@NotBlank` 防御绕网关直连）                                                                                                                                |
| body       | 复用 `QueryProjectBranchDTO`：`projectId` 必填（业务校验）；`platforms`/`updateBys`/`isDefaults` 多选、`repoUrlLike`/`branchNameLike` 模糊、`sortField`/`sortOrder` 生效；`pageNum`/`pageSize` 忽略 |
| 成功响应   | 200 + `DataResult<String>`（data=导出记录 ID，前端打开全局导出浮层轮询）                                                                                                                            |
| 失败响应   | 参数缺失业务提示 / 403「无权限」/「提交导出任务失败」（均 `DataResult` JSON）                                                                                                                       |
| 权限       | 菜单点「查询分支信息」（menu_id=100038）——**发布前置项**：`menu_url_info` 登记 URL+POST（用户手动）；数据范围：提交侧与消费侧均按列表同口径解析                                                     |

### 6.2 变更：`POST /openlibing-coderepo/project-repo/export-repo`（响应契约变化）

| 项                   | 旧                                    | 新                                                |
| -------------------- | ------------------------------------- | ------------------------------------------------- |
| 路径 / 入参 / 权限锚 | 不变                                  | 不变（`REPO_EXPORT` 既有注册，无平台数据操作）    |
| 成功响应             | xlsx 文件流（blob 下载）              | `DataResult<String>`（导出记录 ID，浮层承接下载） |
| 前端适配             | `responseType: 'blob'` + `exportFile` | 移除 blob，解析 JSON，打开导出浮层                |

### 6.3 前端契约（api.md 详述，发前端开发）

- 两个导出按钮的统一行为：点击 → 提交任务 → 全局「导出任务」浮层（既有组件）轮询任务状态 → 成功自动下载 / 失败展示原因；
- `branches.vue` 仅项目模式提供「导出分支」入口（单仓模式不提供）；
- 按钮点击防抖/loading 仍保留（提交请求本身）。

## 7. 安全设计

- **鉴权**：提交侧菜单 URL 权限同步 403（无权限不创建任务）；消费侧按事件 userId **fresh 解析数据范围并落到查询**（仓库角色仅导出名下仓库的数据；提交后权限回收则生成失败）。`userId` 仅信网关注入值；事件中的 userId 为服务端自写（源自注入值），消费侧为内部调用不构成信任边界突破。
- **敏感信息**：导出内容为分支/仓库元数据与聚合度量，不含令牌/凭证/源码字段；日志中 userId 经 `LogSanitizer`（沿用既有惯例）；`data` 摘要含 userId 属既有模式（UT 的 identifier/data 同样含 userId，framework 仅创建人可见）。
- **硬编码**：无新增硬编码地址/凭证；队列名走配置（环境后缀）。
- **审计**：framework 导出中心记录 `creator`/时间（天然操作留痕）；导出为读操作，与既有导出同口径不写 `log_operation`。
- **公式注入**：`BranchExportDelegateImpl` 单元格值转义（复用既有模式，覆盖 CSV 另存等下游场景）。
- **SQL 注入**：LIKE 经 `SqlLikeUtil.escape`、排序白名单（复用 `buildProjectBranchQueryEntity`/`buildRepoQueryEntity` 既有私有方法）。
- **消费端幂等**：CAS 条件更新防并发/重复消费副作用；发送失败条件回写防终态覆盖。

## 设计自检核对表（requirement-design-check）

| 检查项                     | 结论   | 依据或原因                                                                                                                                                           |
| -------------------------- | ------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 0.x 架构与跨仓影响面       | 符合   | gateway 无改动、framework 仅菜单数据登记、common 无变更、web 由前端承接、RabbitMQ 队列代码声明（§1.3）                                                               |
| 筛选能力分级               | 符合   | 复用列表筛选（枚举多选/名称模糊）（§6.1）                                                                                                                            |
| 不传即不过滤               | 符合   | 复用列表语义                                                                                                                                                         |
| 服务端分页 + pageSize 上限 | 不适用 | 导出为全量任务，无分页；列表接口分页契约不变                                                                                                                         |
| 二级页面 URL 直达          | 不适用 | 非新增页面                                                                                                                                                           |
| 接口精简三问               | 符合   | 沿用既有两个入口 URL（仓库导出不改路径）；新开分支导出接口与既有导出命名/结构对称                                                                                    |
| 数据变更批量支持           | 不适用 | 纯读操作                                                                                                                                                             |
| 网关注入身份参数           | 符合   | `userId` 后端必填校验、仅信注入值（§7）                                                                                                                              |
| 主键/雪花/ID 字符串        | 符合   | 导出记录 ID 为 Integer（obs_file 主键，超出 JS 安全整数前量级充足；前端契约按字符串返回）                                                                            |
| 索引长度/必要性            | 不适用 | 无索引变更；复用既有查询路径                                                                                                                                         |
| 新字段存量取值             | 不适用 | 无新字段/迁移                                                                                                                                                        |
| 可扩展性                   | 符合   | 未知导出类型 FAILED 防御；后续新列表导出可按 type 扩展（当前不预留）                                                                                                 |
| 展示与筛选口径一致         | 符合   | 导出列=列表列、取同一 VO 口径；生成时 fresh 范围解析                                                                                                                 |
| 跨入口能力一致性           | 需说明 | 单仓模式不提供导出：issue 范围为项目维度；单仓接入由前端后续决策                                                                                                     |
| 接口授权（锚点/范围闭环）  | 符合   | 仓库导出沿用既有锚点；分支导出新锚点注册列为发布前置项；范围闭环到生成查询（提交侧+消费侧双重）                                                                      |
| 敏感数据全链路             | 符合   | 导出内容无敏感字段；日志脱敏（§7）                                                                                                                                   |
| 外部回调/幂等              | 符合   | MQ 消费 CAS 幂等；消息丢失=用户重点（codecheck 语义）；无回调                                                                                                        |
| 容量上限                   | 符合   | 条件经 MQ 传递无 500 字符限制（偏离理由 §1.2）；消费并发 2-4×prefetch=1 即内存上界；文件名 ≤255                                                                      |
| 内部/机机接口鉴权          | 符合   | 消费侧→framework Feign 走既有 `InternalAuthRequestInterceptor`（common）+ `/export/internal-server/*` 已在框架内部鉴权前缀内；本服务新增接口均为面向用户的经网关接口 |
| Feign 内部鉴权与路径前缀   | 符合   | 复用既有 `FrameworkExportClient`（contextId 唯一），无新前缀                                                                                                         |
| 状态字段自愈               | 符合   | 卡死终态由「用户重点新建任务」+ framework 清理任务回收（§2.5），无不可恢复终态                                                                                       |
| 对外契约向后兼容           | 需说明 | `export-repo` 响应契约为**破坏性变更**（blob→JSON）——用户确认本次一并迁移，前端同步适配（api.md）；分支导出为纯新增                                                  |
| 文档口径与发布状态一致     | 符合   | api.md 在交付后产出并标注生效版本                                                                                                                                    |

## 验收标准（与 proposal.md 一致）

- [ ] 分支导出接口提交任务 → 异步生成 13 列 Excel → 浮层轮询下载全链路可用。
- [ ] 导出仓库接口契约变为 `DataResult<String>`，异步链路与分支导出一致。
- [ ] 无权限 403 JSON；数据范围与列表同口径（含消费侧 fresh 解析）。
- [ ] 无数据回写 FAILED 明确提示。
- [ ] 超长筛选组合可正常提交（条件走 MQ 消息体）。
- [ ] 增量行覆盖率 ≥ 80%。
