# 「导出仓库」同步→异步迁移 — 详细设计（repo-export-async）

> 关联 Issue：https://gitcode.com/openlibing/openlibing-coderepo/issues/337
> 变更名：repo-export-async
> 前置依赖：`branch-list-export` 设计（PR openlibing/openlibing-docs#1514，评审中、暂未合入；归档路径 spec/openlibing-coderepo/task_design/branch-list-export/）先行落地——本设计**复用**其建立的 ListExport 异步链路（ListExportService / ListExportProducer / ListExportConsumer / ListExportRabbitConfig / ListExportEventDTO + `processExport` type 分发框架），不重复评审链路骨架
> 关键口径内联（供本设计独立评审）：CAS 状态机 INITIALIZED→BUILDING→UPLOADING→SUCCESS/FAILED（条件更新幂等）；MQ 队列 `list_export_queue*`（按环境后缀，持久化）；`data` 摘要 JSON 恒 <500 字符；鉴权同步 403 + 消费侧按事件 userId fresh 解析数据范围
> 方案基线：同 branch-list-export（仓内既有异步导出链路：UT 原始报告导出 `UtOriginalReportExportServiceImpl` + codecheck 静态告警导出先例）

## 需求背景

仓库管理页「导出仓库」是导出中心建成前的同步直下发实现：前端 `responseType: 'blob'` 请求文件流，成功直接触发浏览器下载；失败时错误文本被写进一个内容并非 Excel 的假 xlsx 文件，用户无法感知失败原因，也没有进度反馈。平台统一导出中心（framework 导出任务底座 + 前端全局「导出任务」浮层）建成后，UT 报告导出、codecheck 告警导出、分支列表导出均已接入异步链路。

本次：把「导出仓库」从同步直下发迁移到异步导出中心，与分支导出及其他列表导出统一体验（提交任务 → 浮层轮询 → 成功自动下载 / 失败明确提示）。

> 范围说明：分支列表导出（新增「导出分支」按钮与接口）不在本设计范围，见前置依赖文档 `branch-list-export`。本设计仅评审仓库导出特有的改动：接口契约变更、生成方法迁移、旧同步链路退役、前端适配、发布兼容。

## 1. 方案设计

### 1.1 总体方案

导出仓库接入 branch-list-export 落地的 ListExport 异步链路，不新建任何链路组件：

```text
【提交侧 — HTTP 线程】
index.vue「导出仓库」按钮（前端适配：去 blob，改提交任务 + 全局导出浮层）
  → POST /openlibing-coderepo/project-repo/export-repo  （既有路径，仅行为变更，body=QueryRepoDTO）
  → gateway（userId 注入 + 菜单权限）
  → ListExportService.submitRepoListExport          （新增方法，骨架同 submitProjectBranchExport）
      1. 参数业务校验（dto 为空或 projectId 为空 → 同步 JSON 失败提示；repoId 可选）
      2. 菜单权限解析（PermissionException 冒泡 → 403 JSON 同步拒绝）
      3. frameworkExportClient.createExportTask（type/fileName/identifier/data=摘要JSON）
      4. ListExportProducer.sendExportEvent（MQ：recordId + type + userId + 查询条件 JSON）
      5. 返回 DataResult<String>（导出记录 ID）→ 前端打开全局导出浮层轮询 framework 导出详情
【消费侧 — MQ 有界并发线程】（既有 ListExportConsumer，零改动）
ListExportConsumer.onMessage
  → ListExportService.processExport(event)
      1. CAS 抢占：INITIALIZED → BUILDING（framework 条件更新，幂等）
      2. 查询导出记录（取 fileName）
      3. 按 type 分发生成（本设计新增一个分支）：
           REPO_LIST_EXPORT   → RepoService.generateRepoListExcel（fresh 权限范围 + 全量查询 + 既有 RepoExportDelegate）
           返回 null → 回写 FAILED「当前筛选条件下无数据」
      4. 生成字节 → 临时文件 → CAS BUILDING → UPLOADING
      5. obsBucketService.uploadFile(yyyy-MM-dd/<UUID>, tempFile, fileName) → OBS 导出桶
      6. CAS UPLOADING → SUCCESS + objectKey；失败路径回写 FAILED + 截断原因
      7. finally 删除临时文件
【前端 — 全局导出浮层】（既有能力，非本次开发）
  轮询 framework 导出详情接口：导出任务已创建 / 导出文件生成中 / 正在上传文件 / 导出成功（自动下载）/ 导出失败：原因
```

### 1.2 与 branch-list-export 的对齐与差异

链路骨架（CAS 状态机、MQ 设计、`data` 摘要、幂等语义、状态响应矩阵、性能与安全口径）与 branch-list-export 完全一致，本节仅列差异：

| 维度         | branch-list-export（先行设计）                               | 本设计（repo-export-async）                                                                    |
| ------------ | ------------------------------------------------------------ | ---------------------------------------------------------------------------------------------- |
| 接口路径     | 新增 `/repo/branch/export`                                   | **沿用既有** `/project-repo/export-repo`，仅行为变更                                           |
| 菜单权限锚点 | 新常量 `PROJECT_BRANCH_EXPORT`（menu_url_info 登记为前置）   | **沿用既有** `UrlConstant.REPO_EXPORT`，平台无数据操作、无发布前置项                           |
| 提交入口     | `submitProjectBranchExport`                                  | 新增 `submitRepoListExport`（同骨架）                                                          |
| type         | `BRANCH_LIST_EXPORT`                                         | `REPO_LIST_EXPORT`（新增常量 + `processExport` 分发一个分支）                                  |
| 生成方法     | `generateProjectBranchExcel`（新 mapper 查询 + 新 Delegate） | `generateRepoListExcel`（**迁移既有 `exportRepoInfo` 主链路**，`RepoExportDelegateImpl` 复用） |
| Excel 列     | 20 列（新 `BranchExportDelegateImpl`，含各指标更新时间列）   | 33 列（既有 `RepoExportDelegateImpl`，**零改动**）                                             |
| 前端按钮     | branches.vue 新增「导出分支」                                | index.vue 既有「导出仓库」，仅改点击行为                                                       |
| 兼容性       | 纯新增接口                                                   | **破坏性契约变更**（blob 文件流 → DataResult JSON），见 §6 / §7                                |

用户确认的决策：导出走异步导出中心；仓库导出迁移与分支导出拆分为两个设计、分批交付（先分支、后仓库迁移）。

### 1.3 影响仓清单（requirement-design-check §0）

| 仓                     | 结论                               | 依据                                                                                                                                                                                                                                                                                                                                           |
| ---------------------- | ---------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `openlibing-coderepo`  | 需代码改动                         | `ListExportService` 扩展（提交入口 + type 分发分支）、`RepoController` 契约变更、`RepoService` 生成方法迁移、旧同步链路退役（§3）                                                                                                                                                                                                              |
| `openlibing-framework` | 无变更                             | 导出中心底座既有；`REPO_EXPORT` 已注册，`menu_url_info` 无新增操作（与分支导出的发布前置项不同）                                                                                                                                                                                                                                               |
| `openlibing-gateway`   | 依赖但无需改动                     | 服务级路由、userId 注入与菜单权限均为既有能力                                                                                                                                                                                                                                                                                                  |
| `openlibing-common`    | 依赖但无需改动                     | `DataResult` 既有；无 SDK 变更                                                                                                                                                                                                                                                                                                                 |
| `openlibing-repos-web` | 需代码改动（前端承接，非后端交付） | 子应用 index.vue「导出仓库」按钮 `exportRepoClick` 从 blob 下载改提交任务 + 打开全局导出浮层；api.ts 移除 `responseType: 'blob'`。由前端开发承接（接口契约见 api.md）                                                                                                                                                                          |
| `openlibing-web`       | 随本迭代下线旧实现（零异步适配）   | 仓库管理页为双实现：`ReposRouteSwitch` 按 `repos_subapp` 权限二选一——有权限走 repos-web 子应用，无权限回落宿主旧实现（`apps/web-openlibing/src/views/Repos/index.vue`，其 `exportRepoClick` 为 blob 直下载）。宿主旧实现**不做异步适配，随本迭代下线**：全部用户走 repos-web 子应用，不再按 `repos_subapp` 权限回落（契约变更发布前置，见 §7） |
| 中间件                 | 无新增                             | 复用 branch-list-export 已声明的 `list_export_queue*` 持久化队列（按环境后缀）与既有 `spring.rabbitmq.coderepo.*` 配置段                                                                                                                                                                                                                       |
| 数据                   | 无 DB 变更                         | 无表结构/Liquibase 变更；框架 `obs_file` 表为既有结构（复用）                                                                                                                                                                                                                                                                                  |
| 文档                   | 有                                 | 本设计 + api.md 更新（export-repo 响应契约变更）                                                                                                                                                                                                                                                                                               |

## 2. 实现逻辑设计

### 2.1 提交侧：`ListExportService.submitRepoListExport(userId, dto)`

1. **参数业务校验**（同步 JSON 失败提示）：dto 为空或 `projectId` 为空 → 同步提示「项目 id 不允许为空，请联系运维人员处理」（对齐既有链路实际口径：既有 `exportRepo` / `exportRepoInfo` 无「projectId/repoId 至少传一个」的显式校验，`projectId` 为必填范围锚点——缺失时由下游 `resolveAccessibleRepoScope` 拒绝；`repoId` 可选，传则单仓精确导出，不传按项目范围导出。「不传即不过滤」适用于仓库名等筛选字段，`projectId` 是列表页所在项目上下文的范围锚点，两者不冲突）。
2. **菜单权限同步校验**（不包 try-catch，`PermissionException` 冒泡 → `GlobalExceptionHandler` → 403「无权限」JSON）：`verifyAndResolveRepoScope(userId, null, projectId, repoId, UrlConstant.REPO_EXPORT)`——既有 5 参方法（`CommonServiceImpl`）：`repoId` 非空时单仓精确校验（`verifyPermissionsByProduct`），为空时退化为项目维度校验；提交侧同步拒绝，无权限不创建任务。与消费侧 4 参 `resolveAccessibleRepoScope` 的选用差异见 §2.2。
3. **序列化查询条件**：fastjson2 序列化 `QueryRepoDTO` → `queryJson`（分页字段随 DTO 序列化，消费侧生成时忽略）。
4. **创建导出任务**：`frameworkExportClient.createExportTask(userId, createDTO)`：
   - `type`：`REPO_LIST_EXPORT`（`ListExportService` 新增常量）；
   - `fileName`：`代码仓列表<yyyyMMddHHmmss>.xlsx`（framework fileName ≤255）；
   - `identifier`：`repo-list-export:<userId>:<UUID>`（唯一性令牌，无去重语义）；
   - `data`：摘要 JSON `{"userId","projectId","conditionsHash","submittedAt"}`（`conditionsHash` = queryJson 的 SHA-256 十六进制前 16 位，供排查比对；恒 < 500 字符）；
   - 创建失败（ok=false / data 空）→ `failureMessage("提交导出任务失败")`。
5. **发送 MQ 事件**：`listExportProducer.sendExportEvent(recordId, type, userId, queryJson)`（既有）；发送失败由 Producer 兜底回写 FAILED（条件更新 INITIALIZED），提交侧仍返回成功。
6. 返回 `DataResult.successData(String.valueOf(recordId))`。

结构对齐 `submitProjectBranchExport`：兜底 catch 先捕获并重抛 `PermissionException`（保证步骤 2 的 403「无权限」JSON 契约不被吞掉），再对其余 `RuntimeException` 兜底返回「提交导出任务失败」。

### 2.2 消费侧：`processExport` 分发扩展 + `generateRepoListExcel`

- `ListExportService.processExport` 的 type 分发**新增一个分支**：`REPO_LIST_EXPORT` → `repoService.generateRepoListExcel(userId, parse(queryJson))`。其余步骤（CAS 抢占、无数据 FAILED、临时文件、OBS 上传、状态机、异常分层 catch）全部既有复用，零改动。
- **生成方法 `generateRepoListExcel(userId, dto)`**（RepoServiceImpl，fresh 口径，既有 `exportRepoInfo` 主链路**原样迁移**）：
  `resolveAccessibleRepoScope(userId, null, projectId, REPO_EXPORT)` → `buildRepoQueryEntity` + `applyRepoScope` → `queryRepoInfoExport` 全量 → 空则返回 null（无数据语义，替代原错误文本返回值）→ `getRepoBranchCount(dtos, true, false)` → `repoExportDelegate.exportRepoList(spaceEntities)` → byte[]。
  - 权限拒绝抛 `PermissionException`（消费侧 catch → FAILED「无权限」）；
  - **权限方法选用说明**（提交侧 5 参 `verifyAndResolveRepoScope` vs 消费侧 4 参 `resolveAccessibleRepoScope`，均为既有方法、签名与实码一致，见 `CommonServiceImpl`）：消费侧沿用既有 `exportRepoInfo` 的 4 参口径——fresh 解析项目维度可访问仓库集合，经 `applyRepoScope` 收窄查询范围；`repoId` 不参与权限解析，而是作为查询条件随 `queryJson` 反序列化由 `buildRepoQueryEntity` 落入过滤。单仓导出场景下，提交侧 5 参方法已做 `verifyPermissionsByProduct` 单仓精确校验，消费侧在项目范围收窄后再按 `repoId` 过滤查询结果——仓库维度收窄不丢失，两层校验互补；
  - Excel 列与取值口径 33 列**零改动**（既有 `RepoExportDelegateImpl`：公式注入转义、SXSSF 窗口 100 流式生成均为既有实现）。

### 2.3 状态与响应矩阵

同 branch-list-export §2.4（提交成功/参数缺失/无权限 403/创建失败均 `DataResult` JSON；异步终态：导出成功、无数据、消费侧无权限、异常截断 255 在导出浮层展示），不再重复；本设计唯一新增的对外差异是接口响应契约变化，见 §6.1。

## 3. 类设计

### 3.1 修改

| 类                        | 变更                                                                                                                       |
| ------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| `ListExportService(Impl)` | + type 常量 `REPO_LIST_EXPORT`；+ `submitRepoListExport`；`processExport` 分发 + 一个 type 分支                            |
| `RepoController`          | `exportRepo` 返回类型 void → `DataResult<String>`，改为调 `listExportService.submitRepoListExport`                         |
| `RepoService(Impl)`       | + `generateRepoListExcel`（fresh 权限范围 + 全量查询 + 既有 Delegate；返回 null=无数据；权限拒绝抛 `PermissionException`） |

### 3.2 删除（既有同步链路退役）

| 项                                                          | 说明                                                                                |
| ----------------------------------------------------------- | ----------------------------------------------------------------------------------- |
| `RepoController.reportExcel` / `getExportFileTime` 私有方法 | 文件流写响应逻辑随同步链路退役                                                      |
| `RepoService.exportRepoInfo` 及实现                         | 被 `generateRepoListExcel` 取代（主链路逻辑迁移，错误文本返回值改为异常/null 语义） |

> 删除均为同步直下发链路的退役，替代实现完整承接其查询条件、权限口径与 Excel 列（`RepoExportDelegateImpl`、`queryRepoInfoExport` 等生成组件原样复用）。

### 3.3 测试

| 测试类                              | 覆盖                                                                                                                    |
| ----------------------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| `ListExportServiceImplTest`（增补） | `submitRepoListExport`：参数校验/权限冒泡/创建失败；`processExport` 分发 `REPO_LIST_EXPORT`、无数据 FAILED、权限 FAILED |
| `RepoServiceImplTest`（增补）       | `generateRepoListExcel`：范围落查询、空数据返回 null、权限异常                                                          |
| `RepoControllerTest`（增补）        | export-repo 契约变更（`DataResult<String>`）                                                                            |

不新增测试类（链路骨架测试在 branch-list-export 已建）；不新增表实体/配置类（队列与配置复用既有）。

## 4. 数据模型设计

不涉及数据库变更。新增持久化数据均为 framework 导出中心既有结构（`obs_file` 表）：

- `type` = `REPO_LIST_EXPORT`（varchar(255) 自由字符串，无需平台注册）；
- `identifier` 唯一性令牌（无去重查询诉求）；`data` 摘要 JSON（恒 < varchar(500)）；
- `object_key` = `<yyyy-MM-dd>/<UUID>`（OBS 导出桶，framework 清理任务回收过期记录）。

MQ 队列复用 branch-list-export 已声明的 `list_export_queue*`（按环境后缀），无新增。

## 5. 性能设计

同 branch-list-export §5（提交接口毫秒级返回；消费有界并发 2-4 × prefetch=1；SXSSF 窗口 100 流式写；RDS 复用既有索引路径；OBS 对象由 framework 清理任务管理）。仓库导出特有量化（33 列 vs 分支 20 列）：单行 VO 含仓库地址、描述、代码度量等长字符串列，估算 ~2–3 KB/行（分支行 ~1 KB 的 2–3 倍）；5 万行全量 DTO+VO 双份驻留估算 ~300 MB（单任务峰值），消费并发 2-4 最坏情况叠加 ~600 MB–1.2 GB 堆增量。**BETA 压测验收项**：5 万行单任务 + 4 并发任务峰值堆增量 ≤ 容器堆上限 50%，超阈值触发降级预案（消费并发 2→1，或全量查询改分批读取 + SXSSF 增量写——届时单独评审，不在本设计实施范围）；导出为低频手动操作，无限流设计。

## 6. API 接口设计

### 6.1 变更：`POST /openlibing-coderepo/project-repo/export-repo`（响应契约变化 — 破坏性）

| 项                   | 旧                                       | 新                                                                                             |
| -------------------- | ---------------------------------------- | ---------------------------------------------------------------------------------------------- |
| 路径 / 入参 / 权限锚 | 不变                                     | 不变（`REPO_EXPORT` 既有注册，无平台数据操作）                                                 |
| 成功响应             | xlsx 文件流（blob 下载）                 | `DataResult<String>`（导出记录 ID，浮层承接下载）                                              |
| 失败响应             | 错误文本写进假 xlsx 文件（用户不可感知） | `DataResult` JSON（参数提示 / 403「无权限」/「提交导出任务失败」）；异步失败在浮层展示明确原因 |
| 前端适配             | `responseType: 'blob'` + `exportFile`    | 移除 blob，解析 JSON，复用 `useExportTaskSubmit` → 全局导出浮层                                |

### 6.2 前端契约（api.md 详述，发前端开发）

- **改造范围**：仅 openlibing-repos-web 子应用（index.vue / api.ts）。仓库管理页存在双实现：`ReposRouteSwitch` 按 `repos_subapp` 权限二选一——有权限走本子应用，无权限回落宿主旧实现（`apps/web-openlibing/src/views/Repos/index.vue`）。宿主旧实现不做异步适配，随本迭代下线（全部用户走子应用、不再按 `repos_subapp` 权限回落），发布前置见 §7。
- 子应用 index.vue「导出仓库」按钮点击行为：提交任务 → 全局「导出任务」浮层（既有组件）轮询任务状态 → 成功自动下载 / 失败展示原因；按钮防抖/loading 保留（提交请求本身）。
- 子应用 api.ts：移除 `responseType: 'blob'` 与 `exportFile` 直下载调用，方法改返回 `DataResult<String>`。
- **同窗发布**：前端适配与后端契约变更必须同一发布窗口上线（见 §7）。

## 7. 发布与回滚（破坏性变更处置）

- **前置依赖**：branch-list-export 后端（ListExport 链路）先上线，本设计后端再部署。
- **兼容性**：export-repo 响应为破坏性变更（文件流 → JSON）。旧前端 + 新后端 = 点击导出后下载到含错误 JSON 的假 xlsx，功能不可用；新前端 + 旧后端 = 文件流按 JSON 解析失败，功能不可用。**两端必须同窗发布**，不做双协议并存（导出为低频手动操作，影响面小，用户确认可接受）。
- **宿主旧实现下线前置**：宿主旧实现（`ReposRouteSwitch` 无 `repos_subapp` 权限时回落的 `apps/web-openlibing/src/views/Repos/index.vue`，blob 直下载调用方）随本迭代下线——仓库管理页全部用户走 repos-web 子应用，不再按 `repos_subapp` 权限二选一。**契约变更上线前置：宿主旧实现已下线（export-repo 无 blob 调用方残留），或与其下线同窗发布**；否则无权限回落用户的导出会直接失效（假 xlsx）。
- **发布顺序**：后端部署（契约变更生效，窗口尽量缩短）→ 前端紧随同窗上线；BETA 验证 export-repo 全链路（成功/无数据/无权限）后再 PROD。
- **回滚**：前后端一起回滚至同步直下发版本；已生成的 `obs_file` 任务记录不受影响（framework 清理任务回收）。

## 8. 安全设计

同 branch-list-export §7（鉴权同步 403 + 消费侧按事件 userId fresh 解析数据范围、`data` 摘要含 userId 属既有模式、framework 天然操作留痕、消费端 CAS 幂等）。仓库导出特有：

- **敏感数据（本设计显式判定，不继承分支导出「无敏感字段」结论）**：33 列中含令牌元数据 7 列（列序第 13–19 列：令牌账号名 / 令牌状态 / 令牌来源 / 令牌过期时间 / 令牌权限范围 / 令牌权限状态 / 令牌角色，枚举以 master 现码 `RepoExportDelegateImpl.TABLE_HEADERS` 为准），**不含令牌值本身**；该部分数据与仓库元数据同受 `applyRepoScope` 收窄，仅随导出者当前可访问的仓库范围带出，与仓库列表页可见口径一致；
- **SQL 注入**：LIKE 经 `SqlLikeUtil.escape`、排序白名单（复用 `buildRepoQueryEntity` 既有私有方法）；
- **权限口径**：既有 `exportRepoInfo` 的权限解析逻辑（`applyRepoScope`）原样迁移，导出数据范围与列表同口径（提交后权限回收则生成失败）。

## 设计自检核对表（requirement-design-check）

仅列与 branch-list-export 有差异的检查项，其余全部沿用其结论（筛选能力分级、不传即不过滤、网关注入身份参数、主键字符串、幂等、容量上限、内部接口鉴权等均同口径）：

| 检查项                    | 结论   | 依据或原因                                                                                                                                                                   |
| ------------------------- | ------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 0.x 架构与跨仓影响面      | 符合   | framework/gateway/common 零变更零数据操作；repos-web 子应用前端同窗适配；宿主旧实现随本迭代下线（发布前置见 §7）；MQ 队列复用（§1.3）                                        |
| 接口精简三问              | 符合   | 沿用既有入口 URL 不改路径，与分支导出提交入口命名/结构对称                                                                                                                   |
| 接口授权（锚点/范围闭环） | 符合   | 沿用既有 `REPO_EXPORT` 锚点，无发布前置项；范围闭环到生成查询（提交侧 + 消费侧双重）                                                                                         |
| 敏感数据全链路            | 符合   | 33 列含令牌元数据 7 列（账号名/状态/来源/过期时间/权限范围/权限状态/角色，不含令牌值），受 `applyRepoScope` 收窄随导出范围一并受限（§8 显式判定，按现码 TABLE_HEADERS 枚举） |
| 可扩展性                  | 符合   | 仅新增一个 type 分发分支，验证 ListExport 链路「新增列表导出只需 type 扩展」的可扩展性                                                                                       |
| 对外契约向后兼容          | 需说明 | export-repo 响应契约为**破坏性变更**（blob→JSON）——前后端同窗发布（§7），用户确认接受；分支导出已在先行设计中作为纯新增接口单独评审                                          |
| 文档口径与发布状态一致    | 符合   | api.md 更新 export-repo 契约并标注生效版本                                                                                                                                   |

## 验收标准

- [ ] 前置：branch-list-export 后端已上线（ListExport 链路可用）。
- [ ] 导出仓库接口契约变为 `DataResult<String>`，点击后提交任务并打开全局导出浮层。
- [ ] 异步生成 33 列 Excel（列口径与列表一致，既有 `RepoExportDelegateImpl` 零改动），浮层轮询下载全链路可用。
- [ ] 旧同步链路（`reportExcel` / `getExportFileTime` / `exportRepoInfo`）无残留引用，随本设计退役。
- [ ] 无权限 403 JSON；数据范围与列表同口径（含消费侧 fresh 解析）。
- [ ] 无数据回写 FAILED「当前筛选条件下无数据」，前端浮层明确展示。
- [ ] 前后端同窗发布方案确认（发布窗口与回滚步骤见 §7）。
- [ ] 宿主旧实现已下线：仓库管理页全部用户走 repos-web 子应用（`ReposRouteSwitch` 不再按 `repos_subapp` 权限二选一回落），export-repo 无 blob 调用方残留。
- [ ] 增量行覆盖率 ≥ 80%。

## 实施任务清单

> 依赖 branch-list-export 全部任务（ListExport 链路 + 分支导出）落地后执行。

| #   | 任务                                                                                                                                                                                                                             | 涉及                           |
| --- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------ |
| R1  | `ListExportService`：+ `REPO_LIST_EXPORT` 常量、+ `submitRepoListExport`、`processExport` 分发分支                                                                                                                               | openlibing-coderepo            |
| R2  | `RepoService(Impl)`：+ `generateRepoListExcel`（迁移 `exportRepoInfo` 主链路：`buildRepoQueryEntity` + `applyRepoScope` → `queryRepoInfoExport` → `getRepoBranchCount` → `repoExportDelegate.exportRepoList`；返回 null=无数据） | openlibing-coderepo            |
| R3  | `RepoController`：`exportRepo` 返回类型 void → `DataResult<String>` 改调 `submitRepoListExport`；删除 `reportExcel` / `getExportFileTime` 私有方法与 `exportRepoInfo` 声明/实现                                                  | openlibing-coderepo            |
| R4  | 单测增补：`ListExportServiceImplTest` / `RepoServiceImplTest` / `RepoControllerTest`（§3.3）                                                                                                                                     | openlibing-coderepo            |
| R5  | 前端：openlibing-repos-web 子应用 index.vue `exportRepoClick` 去 blob 改提交任务 + 打开全局导出浮层；api.ts 移除 `responseType: 'blob'`。宿主旧实现（openlibing-web）不做适配，随本迭代下线（发布前置见 §7）                     | openlibing-repos-web（子应用） |
| R6  | 发布：后端 + 前端同窗上线；BETA 验证 export-repo 全链路（成功/无数据/无权限）后 PROD；确认回滚步骤                                                                                                                               | 发布窗口                       |
| R7  | 文档：api.md 更新 export-repo 响应契约（blob 文件流 → `DataResult<String>`，含失败响应矩阵与生效版本标注），随本设计交付到同目录                                                                                                 | openlibing-docs                |
