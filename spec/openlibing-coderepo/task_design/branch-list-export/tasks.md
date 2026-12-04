# branch-list-export — 实现任务

## 进度: 0/12 complete

### 提交侧

- [ ] Task 1: `UrlConstant` 新增 `PROJECT_BRANCH_EXPORT`；新增 `ListExportEventDTO`（exportRecordId/type/userId/queryJson）
- [ ] Task 2: 新增 `ListExportService` / `ListExportServiceImpl`：两个提交入口（参数校验 + 权限解析冒泡 + 序列化条件 + 摘要 data + createExportTask + 发 MQ），type 常量与文件名/identifier 构造
- [ ] Task 3: 新增 `ListExportRabbitConfig`（持久化队列，配置化队列名）+ `ListExportProducer`（PERSISTENT 发送，失败条件回写 FAILED）+ 三环境 yaml 增加 `spring.rabbitmq.coderepo.list_export_queue`
- [ ] Task 4: `BranchController` 新增 `POST /repo/branch/export`（复用 `QueryProjectBranchDTO`，不分页校验）；`RepoController.exportRepo` 契约变更为 `DataResult<String>` 并改调 `submitRepoListExport`
- [ ] Task 5: 删除同步链路残留：`RepoController.reportExcel` / `getExportFileTime`；`RepoService.exportRepoInfo` 迁移为 `generateRepoListExcel`（提交前与用户确认删除清单）

### 生成侧

- [ ] Task 6: `RepoServiceImpl.generateRepoListExcel`：fresh 范围解析 + 既有查询链（buildRepoQueryEntity/applyRepoScope/queryRepoInfoExport/getRepoBranchCount）+ RepoExportDelegate；空数据返回 null
- [ ] Task 7: `RepoBranchInfoMapper` + XML 新增 `queryProjectBranchExport`（复用 projectBranchFromJoin/Where/OrderBy，无 limit）
- [ ] Task 8: 新增 `BranchExportDelegate` / `BranchExportDelegateImpl`（SXSSF、13 列表头、取值口径、公式注入转义、空值 --）
- [ ] Task 9: `RepoServiceImpl.generateProjectBranchExcel`：fresh 范围解析 + queryProjectBranchExport + buildProjectBranchInfoList + BranchExportDelegate；空数据返回 null

### 消费侧

- [ ] Task 10: `ListExportServiceImpl.processExport`：CAS 状态机 + type 分发 + 临时文件 + OBS 上传 + 终态回写 + 异常分层 catch（PermissionException/JSONException/IllegalArgument/RuntimeException）
- [ ] Task 11: 新增 `ListExportConsumer`（@RabbitListener + codeMetricsListenerContainerFactory + concurrency 2-4，毒消息丢弃）

### 测试与验证

- [ ] Task 12: 单测全套：`ListExportServiceImplTest`（提交/消费全路径）、`ListExportProducerTest`、`ListExportConsumerTest`、`ListExportRabbitConfigTest`、`BranchExportDelegateImplTest`、`RepoServiceImplTest` 增补（两个生成方法）、`RepoControllerTest`/`BranchControllerTest` 增补；跑全量 `mvn test` + 增量覆盖率 ≥80% + pre-commit 全 Passed + 本地预检视收敛
