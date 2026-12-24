# 代码仓 Tag 管理能力 — 详细设计

> FE 需求名称：【openLiBing-coderepo】代码仓管理新增 Tag 管理能力
> 流程模式：Full
> 评审范围：前后端总体方案；开发范围：`openlibing-coderepo` 后端
> 本文档与 `proposal.md`、`design-review.html`、`tasks.md` 共同构成实现与覆盖度比对基线；其中 `design-review.html` 同时承担交互式页面原型与设计串讲职责。

## 1. 方案设计

### 1.1 现状与代码依据

- `openlibing-web/apps/web-openlibing/src/views/Repos/index.vue` 的「分支管理」是项目维度页签，并非单仓详情。因此 Tag 管理同样按项目展示用户可访问的全部仓库，补充平台、仓库名称和仓库地址列。
- `BranchController` 已提供 `/repo/branch/list`、`/repo/branch/filter-meta`；Tag 使用独立 Controller/DTO/Mapper，避免污染承载代码度量、UT 覆盖率和告警字段的分支模型。
- `PushEventHandler` 当前明确只处理 `refs/heads/`，排除 `refs/tags/`；`GithubBranchChangeEventHandler` 当前只处理 `ref_type=branch`。GitCode/Gitee 的 Tag 推送是独立事件类型 `Tag Push Hook`（GitCode 官方文档证实 payload `ref` 形如 `refs/tags/test2`），事件分发按 `eventType` 精确匹配 `supportedEventTypes()`，`Tag Push Hook` 不会进入现有 `PushEventHandler`，因此 GitCode/Gitee 必须新增 `TagPushEventHandler`；`PushEventHandler` 仅对 GitHub `push` 事件的 `refs/tags/` 做扩展（兜底强制移动）。
- `RepoWebhook` 已存在 `tag_push_events` 字段；`refreshWebhookHandler` 已具备存量 webhook 检查与原地 PATCH 能力，可扩展订阅补齐而不删除重建 webhook。
- `XxlJobHandler`、`RepoSyncSubtaskExecutor` 已具备项目/仓库同步任务编排与单仓失败隔离基础，可复用其并发和结果汇总模式。

### 1.2 方案对比与结论

| 方案                                            | 优点                                               | 缺点                                               | 结论     |
| ----------------------------------------------- | -------------------------------------------------- | -------------------------------------------------- | -------- |
| 独立 `repo_tag` 表 + 平台适配器 + 增量/全量同步 | 查询稳定、统一分页排序、可最终一致；不影响分支领域 | 增加表和同步链路                                   | **采用** |
| 页面实时调用三方 Tag API                        | 初始代码少、数据实时                               | 受三方限流/分页影响；统一搜索、排序和定时同步困难  | 不采用   |
| 将 `repo_branch` 改为通用 ref 表                | 长期模型表面统一                                   | 分支表已有大量分支专属字段，迁移风险和改动范围过大 | 不采用   |

### 1.3 影响仓与组件

| 仓 / 组件              | 结论                     | 依据与交付                                                                                      |
| ---------------------- | ------------------------ | ----------------------------------------------------------------------------------------------- |
| `openlibing-coderepo`  | 需代码改动               | 新表、三平台适配、列表、同步、Webhook、定时任务、测试                                           |
| `openlibing-web`       | 需后续前端实现，本轮不改 | 依据原型新增 Tag 页签；消费本文 API 契约                                                        |
| `openlibing-framework` | 仅配置或数据             | `menu_url_info` 登记列表、筛选元数据、手动同步权限锚点；不改 Java 公共能力                      |
| `openlibing-gateway`   | 依赖但无需改动           | 复用 `/gateway/openlibing-coderepo/**` 路由、登录鉴权、CSRF 和 `userId` 注入                    |
| `openlibing-common`    | 依赖但无需改动           | 复用 `DataResult`、校验、操作日志能力；不下沉单服务 Tag 逻辑                                    |
| RDS MySQL              | 需数据变更               | coderepo Liquibase 创建 `repo_tag`                                                              |
| RabbitMQ               | 复用，无新队列           | Tag Webhook 继续走现有持久化 Webhook 事件链路                                                   |
| xxl-job                | 复用现有任务，无需新增   | Tag 全量对账作为同步仓库定时任务（`syncRepoInfoHandler`）的第六步执行，不新增独立任务或 handler |
| Nacos                  | 原则上无新增配置         | 若新增同步并发/批量上限配置，必须登记 `coderepo` dataId 的 beta/gamma/prod 值                   |
| APIG / OBS             | 不涉及                   | 面向登录用户的页面接口；不新增公网机机接口或 OBS 对象                                           |
| LTS / CCE              | 依赖但无需部署改动       | 日志增加 traceId/repoId；容量按 coderepo 2–4 副本评估                                           |

### 1.4 总体架构

```text
openlibing-web Tag 管理页
  ├─ POST /repo/tag/list
  ├─ POST /repo/tag/filter-meta
  └─ POST /project-repo/sync-repo-tag
           │
gateway：登录、CSRF、菜单权限、userId 注入
           │
openlibing-coderepo
  ├─ RepoTagController / RepoTagService
  ├─ RepoTagPlatformAdapter
  │    ├─ GitCode
  │    ├─ Gitee
  │    └─ GitHub
  ├─ RepoTagSyncService
  │    ├─ Webhook 单 Tag 增量
  │    ├─ 手动全量同步
  │    └─ 同步仓库定时任务内的 Tag 全量对账步骤
  └─ RepoTagInfoMapper → repo_tag
```

### 1.5 关键决策

| 决策             | 结论                                                                                       | 理由                                                                                                                    |
| ---------------- | ------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------- |
| 平台元数据缺失   | 缺失字段保存 `NULL`                                                                        | Commit 作者/时间不是 Tag 创建人/时间，禁止语义冒充                                                                      |
| 唯一键           | `repo_id + tag_name`                                                                       | Tag 名称在单仓唯一；支持强制移动时更新 Commit                                                                           |
| Webhook 策略     | 单 Tag 增量同步                                                                            | 降低每次事件的平台 API 请求和 DB 写入规模                                                                               |
| Webhook 事件路由 | GitCode/Gitee 新增 `TagPushEventHandler`（`Tag Push Hook`）；GitHub 扩展 push `refs/tags/` | `Tag Push Hook` 是独立事件类型，按 eventType 精确分发进不了现有 `PushEventHandler`；GitHub 强制移动只产生 push 事件     |
| 手动/定时策略    | 全量分页对账                                                                               | 修复 Webhook 丢失、乱序和平台字段变化                                                                                   |
| 删除策略         | 全量拉取完整成功后才能差集删除                                                             | 防止超时、限流、分页中断造成误删                                                                                        |
| 排序             | 代码仓、名称（Tag 名称）或创建时间白名单排序，追加稳定键                                   | 满足页面交互，并避免翻页重复或遗漏                                                                                      |
| 页面范围         | 项目维度全部可访问仓库                                                                     | 与现有分支管理信息架构一致                                                                                              |
| 列表跳转         | 代码仓名称、名称（Tag 名称）、Commit 均跳转托管平台对应页面                                | 服务端按平台 URL 规则基于 `repoUrl` 组装 `tagUrl`/`commitUrl`（规则实测后固化），前端新窗口打开，禁止伪造或使用失效链接 |

### 1.6 发布顺序与回滚

1. 先发布数据库 changeSet 和后端。此时新接口存在但前端未调用，不影响现有功能。
2. 执行存量 webhook 订阅补齐和首次 Tag 全量同步；失败仓保留待重试，不阻塞后端发布。
3. 前端依据本 SPEC 上线 Tag 页签。
4. 回滚前端只隐藏新入口；回滚后端时先停止同步仓库定时任务（Tag 对账已并入其中）和 webhook Tag 处理，再回滚应用。`repo_tag` 为新增独立表，可保留数据；如必须回滚表结构，Liquibase rollback 仅在确认无旧版本实例访问后执行。

## 2. 实现逻辑设计

### 2.1 统一领域模型

平台适配层输出标准化对象 `PlatformTag`：

```java
record PlatformTag(
    String name,
    String commitSha,
    String message,
    String platformCreateBy,
    Instant platformCreateTime) {}
```

- `commitSha` 取 Tag 引用或对象递归解析后最终指向的 Commit；平台返回内容无法解析到 Commit 时记录告警并跳过该条，不把未知对象伪装成 Commit。
- 字符串统一 trim；空串转 `NULL`；超长字段按契约拒绝/跳过并记录异常，不静默截断。例外：`tag_message` 落库为 `TEXT`，仅极端超过 65535 字节上限时置 NULL 并告警，不因说明超长丢弃整条 Tag 记录。

### 2.2 列表查询流程

1. Controller 接收 `QueryProjectTagDTO`，`userId` 由网关注入，前端不传。
2. 校验 `projectId`、分页范围、平台枚举、排序方向和文本长度。
3. 复用现有项目权限服务解析用户可访问的 `repoIds`；无可访问仓库直接返回空页。
4. 列表、count 与筛选元数据共用 `repo_tag JOIN repo_info`（`repo_tag.repo_id = repo_info.id`）：平台过滤与展示取 `repo_info.platform`，项目隔离取 `repo_info.project_id`，代码仓名称/地址/跳转取 `repo_info` 展示名与仓库 URL；`repo_tag` 不冗余 `platform/project_id/repo_name` 列。Mapper 在授权 `repoIds` 范围内应用平台、代码仓、Tag 名称、创建人过滤。
5. count 与列表使用同一条件构造；排序固定白名单，禁止客户端传 SQL 字段名。
6. Entity 转 VO 时 ID 序列化为字符串；空元数据保持 `null`；`tagUrl`/`commitUrl` 由服务端按平台 URL 规则基于 `repoUrl` 与 `tagName`/`commitSha` 组装（组装规则见第 10 章实测项 7），并对 URL 做编码处理。

建议请求：

```json
{
  "projectId": 10001,
  "platforms": ["gitcode", "gitee"],
  "repoNameLike": "coderepo",
  "tagNameLike": "v1.2",
  "platformCreateBys": ["release-bot"],
  "pageNum": 1,
  "pageSize": 20,
  "sortField": "platformCreateTime",
  "sortOrder": "desc"
}
```

建议响应 `data`：

```json
{
  "records": [
    {
      "id": "1934512345678901248",
      "platform": "gitcode",
      "repoId": 20001,
      "repoName": "openlibing-coderepo",
      "repoUrl": "https://gitcode.com/openlibing/openlibing-coderepo",
      "tagName": "v1.2.0",
      "tagUrl": "https://gitcode.com/openlibing/openlibing-coderepo/tree/v1.2.0",
      "commitSha": "0123456789abcdef0123456789abcdef01234567",
      "commitUrl": "https://gitcode.com/openlibing/openlibing-coderepo/commit/0123456789abcdef0123456789abcdef01234567",
      "tagMessage": "release 1.2.0",
      "platformCreateBy": "user",
      "platformCreateTime": "2026-12-02T10:00:00+08:00"
    }
  ],
  "total": 1,
  "pageNum": 1,
  "pageSize": 20
}
```

### 2.3 筛选元数据查询

1. 新增 `POST /repo/tag/filter-meta`，整体契约对齐现有 `query-repo-filter-meta`，请求复用列表筛选 DTO，并通过 `filterMetaDimensions` 声明本次需要的平台或创建人维度。
2. 白名单维度仅允许 `platform`、`platformCreateBy`；代码仓和名称均使用模糊文本输入，不枚举高基数候选值。
3. 点击平台或创建人筛选维度时，前端按需请求该维度；响应项统一包含 `value`、`label`、`count`。
4. 候选项必须限定在当前用户对 `projectId` 可访问的仓库范围内；其他已选维度、代码仓关键字和 Tag 名称参与计数，当前维度自身的已选值不参与该维度候选查询，保证用户可以继续增选。
5. `platform_create_by IS NULL` 或空字符串不返回候选项；结果按 `count DESC, label ASC` 排序；单维度候选全量返回、不截断（创建人基数为项目内可访问仓库的实际创建人集合，随数据量增长而非固定常量，容量验证与超阈值降级口径见 §5；历史 100 项上限导致低频创建人在筛选搜索中误报「查询不到」，已移除）。
6. 候选值和预览计数在 SQL 侧 `GROUP BY`，不得加载全部 Tag 到内存聚合；列表、count、筛选元数据共用筛选条件和授权范围构造。

建议请求：

```json
{
  "projectId": 10001,
  "platforms": ["gitcode"],
  "repoNameLike": "coderepo",
  "tagNameLike": "v1",
  "platformCreateBys": [],
  "filterMetaDimensions": ["platformCreateBy"]
}
```

建议响应 `data`：

```json
{
  "filterMeta": {
    "platformCreateBy": {
      "items": [
        { "value": "release-bot", "label": "release-bot", "count": 9 },
        { "value": "chenning", "label": "chenning", "count": 4 }
      ]
    }
  }
}
```

### 2.4 手动全量同步

1. 校验用户对 projectId 的写权限，以该用户在项目内全部可访问仓库作为同步范围。
2. 按仓库提交同步子任务；同一 repoId 使用现有分布式任务/锁机制防并发。
3. 服务端按「仓库私有 Token → 项目级 Token → 全局公共 Token」现有顺序解析令牌，令牌不进入 DTO、日志、MQ 正文或响应。
4. 适配器逐页拉取直至完整结束；每页数量、next page/cursor 和总条数口径按平台实测实现。
5. 按 Tag 名称内存去重；同名不同 Commit 以平台最终结果为准并告警。
6. 单事务批量 upsert 当前仓 Tag；仅当全部分页成功后，按本次名称集合删除本地差集。
7. 返回成功/失败摘要。失败摘要使用 repoId、仓库名和脱敏错误分类，不回显平台响应中的敏感 URL/header。

### 2.5 Webhook 增量同步

#### GitCode / Gitee（新增 `TagPushEventHandler`）

- GitCode/Gitee 的 Tag 推送是独立事件类型 `Tag Push Hook`，事件分发按 `eventType` 精确匹配，不会进入现有 `PushEventHandler`；新增 `TagPushEventHandler`（supportedEventTypes 含 `Tag Push Hook`，两平台共用），与分支逻辑隔离。
- payload `ref` 格式：GitCode 官方文档证实带 `refs/tags/` 前缀（如 `refs/tags/test2`）；Gitee 官方文档未给 payload 示例。Handler 对 `ref` 归一化（有前缀则剥离，无前缀按裸名处理），两种实测结果都不改架构。
- 判定不依赖 `created/deleted` 标志（GitCode/Gitee payload 无该字段）：`before` 全零视为新建；删除判定推定为 `after` 全零（官方文档未写明，见第 10 章实测项 2）；其余视为强制移动。
- 新建或强制移动不能只信任 payload 的不完整元数据：使用服务端令牌按 Tag 名称查询平台详情，标准化后 upsert；删除按 `repo_id + tag_name` 幂等删除。
- webhook 创建和刷新必须启用 `tag_push_events`，原地 PATCH 保留 URL、secret 和其他事件订阅。

#### GitHub（事件路径矩阵）

| 事件                                     | 场景           | 处理              |
| ---------------------------------------- | -------------- | ----------------- |
| `create` + `ref_type=tag`                | 新建           | 查询详情并 upsert |
| `delete` + `ref_type=tag`                | 删除           | 幂等删除          |
| `push` + `refs/tags/*` + `deleted=false` | 新建或强制移动 | 查询详情并 upsert |
| `push` + `refs/tags/*` + `deleted=true`  | 删除           | 幂等删除          |

- Tag 强制移动（不删重建）只产生 `push` 事件，不触发 `create`，因此 `PushEventHandler` 必须扩展 `refs/tags/` 路由，且仅此扩展，分支逻辑保持不变。
- GitHub `create/delete` 与 `push` 可能重复投递，由唯一约束、upsert 和幂等删除消化重复事件。

#### 多行命中与失败隔离

- 仓库识别优先使用规范化的平台坐标（平台 + owner + repo），兼容 atomgit.com/gitcode.com 等既有域名变化，禁止只比较原始 URL 全串。
- 精确匹配和容错匹配结果取并集，按 repoId 去重。
- 逐 repoId try/catch；一条失败不终止其余关联记录。失败事件由现有 MQ 重试/可观测链路处理，定时全量同步最终兜底。

### 2.6 定时全量对账

- 2026-12-10 变更：Tag 定时对账并入同步仓库定时任务，不再是独立 xxl-job 任务；执行频率即同步仓库定时任务的频率，全量同步所有项目仓库；分批限并发，单仓失败不阻断其他仓库，失败仓由下一轮继续校正。
- 落点为 `XxlJobHandler.syncRepoInfoHandler` → `runSyncRepoInfoJob` 在 `syncProjectsByJob(...)` 之后新增的第六步 `syncProjectTagsByJob(projectIdFilter, errors, warnings)`（errors 只收集任务级失败，仓级失败明细经 warnings 汇总进操作日志说明，任务仍记成功）；`RepoTagSyncHandler` 及其测试已删除，不再需要单独配置 xxl-job，原全局 job 锁与 `XxlJobHelper.handleFail/handleSuccess` 一并移除。
- 目标仓按项目分组（LinkedHashMap 保持查询序），逐项目复用项目级 Tag 锁 `ProjectConstant.PROJECT_TAG_SYNC_LOCK_PREFIX`（`coderepo:tag:project-sync-lock:{projectId}`）`tryLock(0, TimeUnit.SECONDS)`；抢不到锁则整项目跳过且不计失败，多实例并发由该锁互斥。
- 项目内按 `TagSyncProperties.getJobBatchSize()`（配置前缀 `tag-sync`，默认 50）分批调用 `RepoTagSyncService.syncProjectTags`，批次内平台请求串行、并发恒为 1。
- 目标范围剔除 `hasRepo="0"` 的已移除仓；`projectId` 任务参数同样生效；无项目归属的仓 warn 跳过。
- 失败口径（2026-12-11 变更）：Tag 对账失败仓不再按分支口径 `errors.add(...)` 计入同步仓库定时任务的 errors（errors 只收集任务级失败），改为 `warnings.add("项目" + projectId + describeTagFailures(summary))` 汇总进同步仓库定时任务操作日志说明（任务仍记成功），并同步 `logger.warn` 服务日志留痕，不再单独写 Tag 项目级操作日志；明细最多展开 20 条、超出折叠为「，…等N个仓」，单条原因超 500 字符截断加 `...`，仓名缺失回退 `repoId`、再兜底「未知仓库」。`SyncRepoTagOperationLogWriter` 仍保留，仅供手动 `/sync-repo-tag` 使用。
- 仓库批次和平台请求并发设置硬上限；默认值若配置化，进入 Nacos `coderepo` dataId，并给出 beta/gamma/prod 数值。
- 失败仓进入下次重试候选，不把失败状态作为永久排除条件。

### 2.7 前端交付边界（本轮不实现）

- 新增 `Tag 管理` 页签和独立组件，不在 `branches.vue` 中堆叠逻辑。
- 筛选：复用现有 `CategorySearch` 两阶段交互。点击筛选框先展示平台、代码仓、名称、创建人四个可筛选字段，选中字段后再进入对应值编辑器；平台和创建人按需调用 `/repo/tag/filter-meta` 展示候选项及数量，代码仓和名称使用模糊输入。代码仓关键字匹配用户授权范围内的仓库展示名称，确认后生成条件标签并可继续添加；状态写入独立 URL Query，并与 branchFilter 隔离。
- Commit 列显示短 SHA，点击跳转对应托管平台 Commit 页，悬浮展示完整 SHA 并可复制；说明按固定列宽省略并以悬浮展示完整内容；空字段显示 `--`。
- 代码仓名称沿用现有蓝色链接样式并跳转对应托管平台仓库；名称（Tag 名称）与 Commit 均以链接样式跳转对应托管平台 Tag 页与 Commit 页，链接地址使用服务端返回的 `tagUrl`/`commitUrl` 并新窗口打开，不得使用前端自行拼接或不可信来源的链接。
- 支持代码仓、名称（Tag 名称）和创建时间升降序；默认按创建时间降序。代码仓按页面展示的仓库名称排序，并追加 `repo_id、id` 保证稳定；名称按 `tag_name` 排序并追加 `id`；创建时间排序时空值无论升降序均置底，并追加 `id`。
- 无筛选条件且列表为空时显示“暂无 Tag 数据”；存在筛选条件且无命中时显示“未找到符合条件的 Tag”。
- 同步展示全成功/部分成功/全部失败摘要。
- 目标态布局、筛选交互和文案以 `design-review.html` 的“页面效果演示”模式为准，接口字段以本文为准。

### 2.8 异常矩阵

| 场景                                                                                 | 处理                                                                                                                                                                      |
| ------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Token 缺失/失效                                                                      | 单仓失败，保留旧数据，进入摘要；不影响其他仓                                                                                                                              |
| 限流/超时/5xx                                                                        | 可重试；全量未完成时禁止差集删除                                                                                                                                          |
| 平台返回 2xx 非 200（2026-12-11 实测：GitCode tags 列表/详情固定返回 `201 Created`） | `isSuccessStatus` 按 2xx 区间判定成功（与分支链路 `isSuccessful()` 口径一致）；严格判 200 会把成功响应误报为 CLIENT_ERROR，导致 GitCode 全仓 Tag 同步失败（PR !396 修复） |
| 返回重复 Tag                                                                         | 按名称去重并告警；最终 upsert                                                                                                                                             |
| Tag 强制移动                                                                         | 唯一键命中后更新 Commit 与元数据                                                                                                                                          |
| Webhook 重投/乱序                                                                    | upsert/delete 幂等；定时全量最终修正                                                                                                                                      |
| 同仓并发全量同步                                                                     | 分布式互斥；后触发任务返回处理中或复用任务                                                                                                                                |
| 单条平台字段非法                                                                     | 记录平台、repoId、Tag 名称和原因；不得截断后入库                                                                                                                          |
| 全量结果为空                                                                         | 只有确认平台请求完整成功且仓库确实为空时才清空本地                                                                                                                        |
| 用户跨项目传 repoId                                                                  | 统一无权限/资源不存在口径，禁止存在性探测                                                                                                                                 |

### 2.9 同步结果记录

- `repo_tag` 保存同步后的 Tag 数据，以及本地 `create_time/update_time`，不增加逐 Tag `sync_time`。
- 手动同步复用 `SyncProgressService`（Redis 临时进度）反馈执行中状态，并在完成后返回全成功、部分成功或全部失败摘要；列表页面不新增持久化同步状态字段，不新建同步状态表。
- 同步触发人、触发方式、开始/结束时间写入现有操作日志；定时对账不再单独写 Tag 项目级操作日志，仓级失败明细经 warnings 汇总进同步仓库定时任务操作日志说明（2026-12-11 变更：任务仍记成功，失败仓不计入 errors，明细经 warnings 落操作日志说明并同步 `logger.warn` 服务日志留痕），见 §11.7。
- 操作日志状态口径（2026-12-10 变更，取代 2026-12-09「任一仓失败即记失败」）：执行结果只表达「接口是否受理成功」——接口层失败记失败；异步受理后的内部结果（部分/全部仓失败、批次未完成、执行异常、被更新任务取代）一律记成功且不写失败信息，内部失败明细只写服务日志。`/sync-repo-tag` 已加入 `AsyncOperationLogSkipFilter`（框架主切面不再写起止时间相同的行），Tag `begin` 移到握手成功之后，空仓直接成功返回时补一条成功操作日志。手动同步与完整同步的 Tag 阶段统一采用该口径；定时对账不经接口受理，失败仓不计入同步仓库定时任务 errors，仓级失败明细经 warnings 汇总进其操作日志说明（任务仍记成功）并同步 `logger.warn` 服务日志留痕，见 §11.7。
- 列表接口只查询 Tag 业务数据，不依赖操作日志或任务日志。

## 3. 类设计

### 3.1 新增类

| 类                                              | 职责                                                                                                                     |
| ----------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| `TagPushEventHandler`                           | GitCode/Gitee `Tag Push Hook` 事件解析、`ref` 归一化与仓库定位，业务写入委托 `RepoTagSyncService`                        |
| `RepoTagController`                             | 列表、筛选元数据与手动同步三个接口的统一入口（`/repo/tag/list`、`/repo/tag/filter-meta`、`/project-repo/sync-repo-tag`） |
| `RepoTagService` / `RepoTagServiceImpl`         | 授权范围和查询编排                                                                                                       |
| `RepoTagSyncService` / `RepoTagSyncServiceImpl` | 单仓全量、单 Tag 增量、差集删除和结果汇总                                                                                |
| `RepoTagPlatformAdapter`                        | 三平台统一 Tag 契约                                                                                                      |
| `GitCodeRepoTagAdapter`                         | GitCode API 字段与分页适配                                                                                               |
| `GiteeRepoTagAdapter`                           | Gitee API 字段与分页适配                                                                                                 |
| `GithubRepoTagAdapter`                          | GitHub ref/tag object/commit 递归解析适配                                                                                |
| `RepoTagInfoEntity`                             | `repo_tag` 映射                                                                                                          |
| `RepoTagInfoMapper` + XML                       | 查询、upsert、删除、count                                                                                                |
| `QueryProjectTagDTO`                            | 列表请求参数                                                                                                             |
| `RepoTagVO`                                     | 页面返回模型                                                                                                             |
| `TagSyncResultDTO`                              | 手动/定时同步摘要                                                                                                        |

### 3.2 修改类

| 类                                                  | 修改点                                                                                                                                                                                                                                                                                                                                                                                                         |
| --------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `PushEventHandler`                                  | 仅对 GitHub `push` 事件扩展 `refs/tags/` 路由（新建/强制移动/删除兜底），分支逻辑保持不变                                                                                                                                                                                                                                                                                                                      |
| `GithubBranchChangeEventHandler` 或新增并列 handler | 处理 `ref_type=tag`；若为保持单一职责，推荐新增 `GithubTagChangeEventHandler`                                                                                                                                                                                                                                                                                                                                  |
| `RepoServiceImpl`                                   | webhook 订阅创建/刷新补齐 tag 事件；新增仓库时异步补一次单仓 Tag 同步（`buildRepoTagSyncTask`，在 `addRepoInfo` 的 afterCommit 与无事务两个分支、`syncRepoBranchInfo`、`importSigRepoByJob` 三处 `submitTaskQuietly(tagSyncTask, "syncRepoTags", repoId)`，内部 catch 后只 `logger.error`；单仓同步走 `RepoTagSyncService.syncRepoTags`，仓库级锁 `distributed_lock:REPO_TAG_SYNC:%d`）；避免承载 Tag 查询业务 |
| `XxlJobHandler`                                     | 在 `syncRepoInfoHandler` → `runSyncRepoInfoJob` 中新增第六步 `syncProjectTagsByJob`，不新增独立 handler                                                                                                                                                                                                                                                                                                        |
| `RepoWebhook`                                       | 核对/复用 `tag_push_events` 序列化字段                                                                                                                                                                                                                                                                                                                                                                         |
| `db.changelog.xml`                                  | include 新 changeSet                                                                                                                                                                                                                                                                                                                                                                                           |

### 3.3 依赖方向

Controller → Service → SyncService/Mapper；SyncService → Adapter + Mapper。Adapter 不依赖 Controller/Service，不直接写数据库。Webhook handler 只解析事件和定位仓库，业务写入统一委托 SyncService，避免三套同步逻辑漂移。

## 4. 数据模型设计

### 4.1 `repo_tag` 表

| 列                     | 类型           | 空值 | 说明                                                                                                                                                                              |
| ---------------------- | -------------- | ---- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `id`                   | `BIGINT`       | 否   | Java 雪花算法生成；接口按字符串返回                                                                                                                                               |
| `repo_id`              | `INT`          | 否   | 关联 `repo_info.id`，沿用现有仓库 ID 类型                                                                                                                                         |
| `tag_name`             | `VARCHAR(255)` | 否   | 原始 Tag 名称                                                                                                                                                                     |
| `commit_sha`           | `VARCHAR(64)`  | 否   | 兼容 SHA-1/SHA-256                                                                                                                                                                |
| `tag_message`          | `TEXT`         | 是   | 托管平台返回的 Tag 说明；未返回时为 NULL；对齐仓内自由长文本用 `TEXT` 的惯例；不建索引、不参与筛选排序；极端超过 TEXT 上限（65535 字节）时置 NULL 并记录告警，不丢弃整条 Tag 记录 |
| `platform_create_by`   | `VARCHAR(255)` | 是   | 托管平台侧 Tag 创建人；未返回时为 NULL                                                                                                                                            |
| `platform_create_time` | `DATETIME(3)`  | 是   | 托管平台侧 Tag 创建时间；未返回时为 NULL；统一存 UTC，接口序列化为带时区偏移的 ISO-8601（如 `2026-12-02T10:00:00+08:00`），页面展示时区由前端按平台统一策略处理                   |
| `create_time`          | `DATETIME(3)`  | 否   | Tag 首次同步至 openLiBing 的本地落库时间                                                                                                                                          |
| `update_time`          | `DATETIME(3)`  | 否   | Tag 内容在 openLiBing 的最近变更时间                                                                                                                                              |

命名口径：借鉴 `repo_info` 对平台元数据和本地审计字段的分层，`platform_*` 专门承载代码托管平台返回的 Tag 元数据；无前缀的 `create_time/update_time` 仅表示 openLiBing 本地记录生命周期。页面“Tag 创建人/Tag 创建时间”分别映射 `platform_create_by/platform_create_time`，不展示本地落库时间。本表由 Webhook、手动同步或定时同步批量写入，不存在稳定的逐 Tag 人工录入人和更新人语义，因此不保存本地 `create_by/update_by`；同步触发人、触发方式、开始/结束时间及结果统一通过同步任务记录和操作日志追踪。逐行 `sync_time` 不参与当前完整拉取后的集合差集对账，且会与更新时间形成重复写入，因此不保存。

字段命名分层约定：数据库列名统一 snake_case（如 `tag_name`、`commit_sha`、`platform_create_time`），Java 实体/DTO/VO 字段与接口 JSON 字段统一 camelCase（如 `tagName`、`commitSha`、`platformCreateTime`），文中按所在层书写、不在同层混用，二者是对同一字段的分层表示而非不一致。空值表述同样分层：SQL 字面量、DDL 说明与 SQL 语句使用 `NULL`，Java/JSON 空值使用 `null`。

约束与索引：

```text
PRIMARY KEY (id)
UNIQUE KEY uk_repo_tag_name (repo_id, tag_name)
KEY idx_repo_tag_page (repo_id, platform_create_time, id)
```

- `repo_id + tag_name` 的 utf8mb4 索引长度在设计范围内；无需哈希列。
- `repoNameLike`、`tagNameLike` 的包含匹配无法命中普通 B-Tree，不为其添加无效索引；查询必须先用当前用户有权访问的 repoIds 缩小集合，再匹配仓库展示名称或 Tag 名称。
- 不建物理外键，保持与既有领域表一致；仓库删除链路必须显式删除 Tag，另以定时孤儿清理/测试兜底。
- 新表无存量默认值迁移；首次全量同步产生数据。平台未返回的可空字段不做回填。

### 4.2 upsert 语义

- 插入：生成雪花 ID，写入全部平台字段，并设置本地 `create_time/update_time`。
- 更新：保留原 ID 和本地 `create_time`；仅当 commit、说明或 `platform_create_by/platform_create_time` 等内容发生变化时更新业务字段和 `update_time`，无变化的定时对账不执行无意义更新。
- 平台字段从有值变空时必须写 `NULL`，避免平台数据变更后残留旧说明或创建元数据。
- 差集删除在完整拉取成功事务内或使用同步批次标记实现；不得使用“先全删再插入”。

## 5. 性能设计

- 列表 `pageSize` 最大 100，禁止无界查询（`filter-meta` 单维度候选全量返回为明确例外，见下条）。`sortField` 仅允许 `repoName/tagName/platformCreateTime`：代码仓排序映射为受控的仓库名称列并追加 `repo_id、id`，名称排序映射 `tag_name` 并追加 `id`，创建时间排序追加 `id`；禁止直接拼接客户端字段名。
- 全量同步逐页消费，单仓 Tag 名称集合需设置容量保护；若平台 Tag 数超过硬上限，任务失败并保留旧数据，不截断后差集删除。
- 批量 upsert 分批执行（建议每批 200–500，最终以 JDBC/SQL 实测为准）。
- 平台请求设置连接/读取超时、有限重试和指数退避；429 尊重 `Retry-After`。
- 手动/定时同步共享仓库级互斥，避免重复请求平台和 DB 写放大。
- coderepo prod 为 2–4 副本，容量按最多 4 副本估算；全局并发上限必须跨实例可控，不能只使用无界本地线程池。
- 上线前对典型权限范围、Tag 模糊搜索、Tag 名称/创建时间排序和代码仓名称排序（含 `repo_tag JOIN repo_info`）SQL 执行 `EXPLAIN`；授权 repoIds 为大 IN 列表时重点评估跨仓 `ORDER BY` 的 filesort 影响；记录数据量和 P95 响应时间。
- `filter-meta` 候选项容量验证与降级口径：该接口无分页入参，单维度候选全量返回，响应条数等于授权范围内去重后的创建人集合大小（非固定常量），SQL 侧必须 `GROUP BY` 聚合，不得加载全部 Tag 到内存。Task 12 需实测典型与极端项目的创建人去重数及单次响应体大小；实测超阈值时按以下口径降级——平台创建人维度改为服务端关键字匹配，或保留全量返回但设置可观测阈值与监控告警，不得退回静默截断（避免低频创建人搜索再次误报「查询不到」）。

## 6. API 接口设计

### 6.1 `POST /repo/tag/list`

- 用途：项目维度 Tag 分页列表。
- 身份：`userId` 由网关注入；前端不传。
- 请求：见 2.2；`projectId` 必填，`pageNum >= 1`，`1 <= pageSize <= 100`；`platformCreateBys` 不设个数上限（创建人基数为项目内可访问仓库的实际创建人集合，天然有界，与仓库列表建仓人筛选同口径；曾设 50 个数上限导致多选超 50 误报参数不合法，已移除）。
- 排序：`sortField` 仅允许 `repoName/tagName/platformCreateTime`，`sortOrder` 仅允许 `asc/desc`；默认 `platformCreateTime desc`。`repoName` 映射仓库展示名，追加 `repo_id、id` 稳定排序；`tagName` 映射 `tag_name`，追加 `id` 稳定排序；`platformCreateTime` 的 NULL 无论升降序都置底并追加 `id`。
- 响应：`DataResult<Page<RepoTagVO>>` 或仓内等价分页结构；每条记录含 `tagUrl`/`commitUrl`（服务端按平台 URL 规则组装）。

### 6.2 `POST /repo/tag/filter-meta`

- 用途：按需查询平台、创建人筛选候选项和当前组合条件下的预览计数。
- 请求：复用列表筛选字段，忽略分页和排序；`filterMetaDimensions` 仅允许 `platform`、`platformCreateBy`。代码仓通过 `repoNameLike` 模糊筛选，不属于候选项维度。
- 响应：`data.filterMeta.<dimension>.items[]`，每项包含 `value`、`label`、`count`；单维度候选全量返回、不截断。
- 语义：计算某维度候选项时排除该维度自身已选值，保留其他维度和 `tagNameLike`；创建人空值不进入候选项。
- 权限与容量：复用列表可访问 repoIds；SQL 侧聚合、计数、排序，不设候选数量上限（容量验证与超阈值降级口径见 §5）。

### 6.3 `POST /project-repo/sync-repo-tag`

- 用途：手动触发项目维度 Tag 全量同步，覆盖当前项目全部可访问仓库。
- 请求：`projectId` 必填；`userId/userName` 均由网关或服务端上下文提供，前端不伪造身份。
- 启动响应：立即返回 `taskId`，任务初始化完成时可同时返回 `total`；不返回尚未产生的终态统计。
- 终态响应：前端通过 `querySyncProgress` 查询；任务完成后返回 `total`、`successCount`、`failCount` 与失败仓库脱敏摘要 `failReasons`。
- 权限：独立写权限；全部数据出口按同一可操作范围过滤。

### 6.4 错误码口径

| 类型          | 口径                                                    |
| ------------- | ------------------------------------------------------- |
| 参数非法      | 指明字段和允许范围，不回显 SQL/平台响应                 |
| 无权限/不存在 | 统一信息，避免资源探测                                  |
| 同步进行中    | 返回可识别业务状态，不重复启动                          |
| 平台失败      | 返回平台类型、仓库展示名、错误分类；不返回 Token/header |

## 7. 安全设计

- 所有页面接口经 gateway 登录、CSRF、菜单权限；新增 URL 写入 `menu_url_info`，手动同步使用写权限锚点。
- 对 projectId/repoIds 做对象级授权；列表、count、筛选元数据、同步使用同一范围解析结果。
- 后端只使用网关注入 userId，不信任前端身份字段；直连缺失身份参数时拒绝。
- 平台 Token 只在服务端解析和调用，禁止进入返回体、Tag 表、MQ 正文和日志。
- Webhook 继续复用现有验签、防重放、入口/消费幂等和失败重试机制；Tag handler 不降低安全标准。
- Tag 名称、说明、创建人属于外部不可信文本：限制长度、拒绝非法控制字符；HTML 展示依赖前端转义。
- `tagUrl`/`commitUrl` 由服务端按固化规则从 `repoUrl` 与名称/SHA 组装并做 URL 编码，页面链接新窗口打开并带 `rel="noopener"`；禁止前端自行拼接或使用不可信来源的链接。
- 日志使用参数化记录，异常 URL 去除 query/凭据；关键链路记录 traceId、repoId、平台、Tag 名称和结果。
- 本需求不新增内部/机机接口、Feign、APIG 或 Nacos 内部鉴权前缀。

## 8. 测试设计

### 8.1 自动化测试

| 层级       | 重点                                                          |
| ---------- | ------------------------------------------------------------- |
| Adapter    | 三平台分页和字段归一；最终 Commit 解析；缺失元数据；限流/超时 |
| Mapper     | 唯一约束、upsert 清空旧字段、差集删除、权限范围、稳定分页     |
| Service    | 授权、完整成功才删除、并发互斥、部分失败摘要、容量上限        |
| Webhook    | 三平台新增/删除/移动、重投、乱序、多行命中、失败隔离          |
| Job        | 空目标、分批、重试、单仓失败、失败终态可再次同步              |
| Controller | 参数校验、网关注入参数、统一错误口径                          |

### 8.2 联调与验收

对 GitCode、Gitee、GitHub 各执行以下联调用例矩阵：

- 有说明、有创建元数据的 Tag；
- 无说明或无创建元数据的 Tag；
- Tag 新建；
- Tag 删除；
- 同名 Tag 强制移动；
- 手动全量同步；
- 定时全量兜底。

Webhook 场景之外必须验证手动和定时全量兜底，确保 Webhook 丢失或乱序时仍可最终一致。

### 8.3 质量闸门

- 行为变化增量行覆盖率 ≥80%。
- 受影响测试和全量构建通过。
- 变更文件 pre-commit 全部 Passed。
- Java coding-standards 自检通过。
- 本地预检视多轮收敛，末轮零新增意见。
- 全部 SPEC 交付物逐条覆盖度比对通过；合并后的 `design-review.html` 同时检查页面原型与设计串讲覆盖度。

## 9. 需求设计自检核对表

| 检查项           | 结论   | 依据或原因                                                                                                                                                                    |
| ---------------- | ------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 架构与跨仓影响面 | 符合   | 已判定 coderepo/web/framework/gateway/common 及 RDS/MQ/xxl-job/Nacos/LTS                                                                                                      |
| 筛选/排序/分页   | 符合   | 平台/创建人候选项按需聚合，代码仓/名称模糊，代码仓/名称/创建时间白名单排序，分页上限 100                                                                                      |
| URL 直达         | 符合   | Tag 页签状态通过独立 query 恢复；不以多字段复合标识单条记录                                                                                                                   |
| 主键与 ID        | 符合   | 雪花 ID；接口字符串传递                                                                                                                                                       |
| 表结构与索引     | 符合   | 唯一键长度可控；创建时间索引对应真实查询；不建无效模糊索引                                                                                                                    |
| 存量数据         | 符合   | 新表无默认值迁移；首次全量同步；平台缺失字段不回填                                                                                                                            |
| 接口精简         | 符合   | 三个页面明确接口；筛选元数据按现有模式独立承载候选项查询；同步逻辑共用核心服务                                                                                                |
| 批量能力         | 符合   | 手动同步范围为项目全部可访问仓库；单仓核心逻辑复用                                                                                                                            |
| 身份参数         | 符合   | userId 网关注入，前端不传，后端必填                                                                                                                                           |
| 展示/筛选口径    | 符合   | 列表与 count 复用条件；平台未返回的元数据统一 null/`--`                                                                                                                       |
| 跨入口一致性     | 符合   | Webhook 增量与手动/定时全量统一落 RepoTagSyncService                                                                                                                          |
| 接口授权         | 符合   | 对象级授权；列表/count/筛选元数据/同步同范围；同步独立写权限                                                                                                                  |
| 敏感数据         | 符合   | Token 仅服务端使用，不入库/消息/日志/响应                                                                                                                                     |
| Webhook 与幂等   | 符合   | 复用验签防重放；唯一约束/upsert/delete 幂等；多行全处理                                                                                                                       |
| 资源上限         | 符合   | pageSize、repoIds、平台 Tag 数、并发与批次均设硬上限；`filter-meta` 候选项按授权范围内实际创建人集合全量返回（不设固定上限，容量验证与降级口径见 §5），SQL 侧 `GROUP BY` 聚合 |
| 内部/机机接口    | 不适用 | 本需求无新增 Feign/APIG/internal 接口                                                                                                                                         |
| Nacos 鉴权前缀   | 不适用 | 无新增内部路径；如同步并发配置化仅新增非敏感运行参数                                                                                                                          |
| 状态自愈         | 符合   | 失败仓不会永久排除；下次手动/定时继续复核；失败不覆盖旧数据                                                                                                                   |
| 发布顺序与回滚   | 符合   | DB/后端先行、同步初始化、前端后发；任务可停、独立表可保留                                                                                                                     |

## 10. 待实现前实测项

以下内容不能凭经验写死，编码前必须对三个平台各取样验证并把结果回填到代码测试夹具或本文增量修订：

1. Tag 列表/详情 API 的分页方式、最大页大小，以及说明、创建人、创建时间等字段的返回差异。**已实测（2026-12-11）**：GitCode tags 列表/详情对查询请求固定返回 `201 Created`（非 200），成功判定必须按 2xx 区间（`isSuccessStatus`），已回填 §2.8；Gitee/GitHub 仍按 2xx 兼容处理。
2. GitCode/Gitee `Tag Push Hook` 删除事件判定字段（payload 无 `created/deleted` 标志，推定 `after` 全零为删除，需实测）；Gitee payload `ref` 是否带 `refs/tags/` 前缀（GitCode 官方文档已证实带前缀，Gitee 文档未给 payload 示例）；强制移动（同名 Tag 改指新 Commit）是否触发 `Tag Push Hook` 及其 `before/after` 取值形态（推定均为非零，需实测）；Tag 详情可查询时序。
3. 三个平台 Tag 名称的最大允许长度，核对是否超出 `repo_tag.tag_name VARCHAR(255)` 列宽；超出则调整列宽并回填本文，行为口径（超长拒绝/跳过 + 告警，列表不静默缺 Tag）不变。
4. GitHub Tag 引用或对象递归解析到最终 Commit 的响应结构，以及 create/delete 是否与 push 重复投递。
5. 三个平台 webhook 订阅创建/更新参数，确保原地 PATCH 不清空 URL、secret 或其他事件。
6. 现有权限菜单中 Tag 查询和同步应绑定的具体 `menu_info.identification`；禁止未经数据核对自行新造权限码。
7. 三个平台 Tag 页与 Commit 页的 URL 形态（如 GitCode/Gitee 用 `/tree/{tag}` 等、GitHub 用 `/releases/tag/{tag}` 等），以及 `tagName`/`commitSha` 中需转义的字符；`tagUrl`/`commitUrl` 组装规则实测后固化到适配器并回填本文。

## 11. 完整仓库同步接入 Tag（本轮增量设计）

### 11.1 范围与顺序

`POST /project-repo/sync-repo` 的既有授权、请求和响应契约不变。完整链路调整为：令牌元数据刷新 → 仓库详情/分支/成员 MQ 批次 → SIG/组织仓对齐 → **重新查询项目仓库并执行 Tag 全量同步**。重新查询确保本轮新增的 SIG/组织仓进入 Tag 阶段。

独立 `POST /project-repo/sync-repo-tag` 保留。项目级“同步分支”由其他需求负责，本轮不新增或修改其后端接口。

2026-12-10 变更：新增仓库时异步补一次单仓 Tag 同步（与分支同口径）——`RepoServiceImpl.buildRepoTagSyncTask(RepoInfoEntity)` 在 `addRepoInfo`（afterCommit 与无事务两个分支）、`syncRepoBranchInfo`、`importSigRepoByJob` 三处 `submitTaskQuietly(tagSyncTask, "syncRepoTags", repoId)`；任务内部 catch 后只 `logger.error`，不阻断主流程；单仓同步走 `RepoTagSyncService.syncRepoTags`，仓库级锁 `distributed_lock:REPO_TAG_SYNC:%d`。

### 11.2 项目级 Tag 单飞协调

锁 key 统一收敛到 `ProjectConstant.PROJECT_TAG_SYNC_LOCK_PREFIX`，由独立 Tag 服务、完整同步与定时对账三处共用，禁止各入口各自维护一套锁：

1. 同项目使用现有 `coderepo:tag:project-sync-lock:{projectId}` 分布式锁，跨实例最多一个 Tag 全量执行者（定时对账逐项目 `tryLock(0)`，抢不到即跳过该项目，不计失败）。
2. 独立 Tag 入口提交任务后，在 HTTP 成功返回前等待异步任务完成“持锁成功/发现占用”启动握手；避免接口已返回但任务尚未持锁时被完整同步抢先的竞态。
3. 完整同步若取得锁，则在当前完整同步任务中执行 Tag，不初始化或更新 `SyncTaskType.TAG` 进度。
4. 完整同步若发现锁已被独立 Tag 持有，则等待原任务释放锁，不重复拉取；释放后读取独立 Tag 终态并合并到本次 `SyncTaskResult`。若持锁者不维护 Tag 进度（如定时对账），则等待其释放后由本次完整同步自行执行 Tag 阶段（首次执行，非重试）。
5. 独立 Tag 若发现完整同步已持锁，返回“当前项目正在同步 Tag”，不创建第二个执行任务。
6. 等待设硬超时并恢复中断标志；超时、被中断、终态缺失或失败均使完整同步 `result.fail(...)`，但不自动重试。2026-12-10 变更：`syncProjectTagsAsRepoStep` 持仓库项目锁等 Tag 锁改为分段等待 + 段间复核代次（总预算与 `TAG_SYNC_REUSE_WAIT_SECONDS` 一致，每段最多阻塞 `PROJECT_SYNC_LOCK_WAIT_SEGMENT_MILLIS`），进入 Tag 阶段前、等待前、等待结束拿到锁后均复核代次，被更新任务取代时立即中止并释放仓库项目锁。

### 11.3 权限与进度隔离

- 用户直接调用独立 Tag 接口：继续使用 `UrlConstant.SYNC_REPO_TAG` 做项目与仓库范围写权限校验。
- 完整同步内部 Tag 阶段：继承已通过的 `UrlConstant.SYNC_REPO` 授权，不调用独立 Tag Controller/Service 入口，不要求用户额外拥有 Tag 专项权限。
- 独立 Tag 原任务拥有并更新 Tag 进度；完整同步等待它时只读取终态，不改写 Tag 进度。
- 完整同步自己执行 Tag 时，失败仅进入仓库同步结果与 `SyncTaskType.REPO` 进度（操作日志按受理成功记录，见 §11.7）；仓库同步按钮继续使用 `SyncTaskType.REPO` 进度。

### 11.4 失败语义

Tag 摘要 `failCount > 0` 即视为完整同步失败，失败摘要写入 `SyncTaskResult` 与仓库同步进度；完整同步操作日志按受理成功记录、不写失败信息（见 §11.7）。已成功同步的仓库不回滚，失败仓旧 Tag 数据仍按既有“完整快照成功才差集删除”规则保留。本轮不增加自动重试、专项重试接口、部分失败新状态或新按钮；用户可稍后通过现有独立 Tag 入口发起一次普通任务。

### 11.5 类与测试变更

- 修改：`RepoTagServiceImpl` 在独立任务内完成抢锁与启动握手；`RepoServiceImpl.syncProjectTagsAsRepoStep` 承担完整同步 Tag 阶段的等锁（分段等待 + 段间复核代次）、终态复用与结果映射；`XxlJobHandler.syncProjectTagsByJob` 定时对账逐项目抢同一把锁（`RepoTagSyncHandler` 及其测试已删除，不再需要单独配置 xxl-job）。
- 测试：覆盖两个入口的先后竞态、跨实例锁占用、等待结果复用、持锁者无进度时自行执行、权限不串用、进度不串写、部分失败/超时/终态缺失，测试先于生产代码。

### 11.6 维护边界与影响面核对

本轮可修改仓为 `openlibing-coderepo`、`openlibing-repos-web`、`openlibing-docs`。`openlibing-gateway`、`openlibing-framework`、`openlibing-common` 仅核对：没有新增 HTTP 路径、权限码、公共 DTO 或网关规则，预期无需修改；若代码核验发现必须修改，将先停止并重新向用户确认范围。

### 11.7 操作日志口径（仓库同步 ↔ Tag 同步，2026-12-10 推翻重写）

**背景**：仓库同步的单仓子任务（分支 / 令牌元信息 / 令牌权限 / SIG 仓录入 / 成员）失败只计入 Redis 进度 `failedCount`，不回传 `SyncTaskResult`；Tag 同步曾按 2026-12-09 口径「任一仓失败即记失败」并附明细写入操作日志。2026-12-10 用户口径推翻该判定：操作日志执行结果只表达「接口是否受理成功」。

**已确认口径**：

- 接口层失败记失败（受理前失败统一由 `AsyncOperationLogFailureRecorder` 补记，不再直写日志）；异步受理后的内部结果（部分/全部仓失败、批次未完成、执行异常、被更新任务取代）一律记成功且不写失败信息，内部失败明细只写服务日志。
- `/sync-repo-tag` 已加入 `AsyncOperationLogSkipFilter`，框架主切面不再写起止时间相同的行；Tag `begin` 移到任务侧握手成功之后；空仓直接成功返回时补一条成功操作日志，避免剥掉操作日志头后该次点击无审计记录。
- 逐仓失败事实仍以 `SyncProgressService` 进度哈希 `failedCount` / `failReasons` 为准（进度弹窗承载）；`RepoSyncTaskConsumer` 在子任务终态失败时通过 `SyncProgressService.appendFailReason`（Lua 原子去重追加、上限 100 条、TTL 与进度一致）向 REPO 进度 `failReasons` 追加 `仓名(子任务同步失败)` 的既有机制不变，仓名取 `RepoSyncTaskMessage.repoName`，缺失回退 `repoUrl`，再回退 `repoId=N`，中间态失败不追加。
- `RepoSyncSubtaskDispatcher.describeBatchFailures(projectId)` 在批次 `FINISHED` 后读取进度生成失败摘要（明细最多 20 条，超出折叠为 `…等Y个仓`）：手动入口 `RepoServiceImpl.submitProjectSyncTask` 仅据此置 `SyncTaskResult` 失败与进度展示，操作日志按受理成功记录、不写失败信息；定时入口 `XxlJobHandler` 2026-12-11 起不再 `errors.add`，批次失败摘要只 `logger.warn` 服务日志留痕（仓级失败时任务仍记成功），不进操作日志说明（对齐手动受理口径）。经 `warnings` 汇总进同步仓库定时任务操作日志说明的是 Tag 对账失败仓明细（见下一条）。批次 `TIMEOUT`（记失败）/ `SUPERSEDED`（记 warnings）仍按既有口径处理。
- 定时对账不写 Tag 项目级操作日志：Tag 对账失败仓 2026-12-11 起不再计入同步仓库定时任务的 errors，失败明细经 `warnings` 汇总进同步仓库定时任务操作日志说明（任务仍记成功），并同步 `logger.warn` 服务日志留痕；明细最多展开 20 条、超出折叠为「，…等N个仓」，单条原因超 500 字符截断加 `...`，仓名缺失回退 `repoId`、再兜底「未知仓库」——折叠/截断格式不变，出口由 errors 改为 warnings 汇总进操作日志说明与服务日志。
- `RepoTagSyncHandler.buildSummaryMessage` 与 `RepoTagServiceImpl.buildSyncSummaryMessage`（含 `repoLabel` / `truncateFailReason` 及摘要限流常量）已删除/失效；`SyncRepoTagOperationLogWriter` 仍保留，仅供手动 `/sync-repo-tag` 使用。
- `RepoSyncBatchServiceImpl.markTaskDone` 终态登记改为 Lua 原子脚本（扣减 pending、累加 failed、续期一步完成），等待端读到 pending=0 时 failed 必已落地。
- `SyncRepoOperationLogWriter` / `SyncRepoTagOperationLogWriter` 对 `exMessage` 做 10000 字符兜底截断（追加「…（已截断）」），空白视为无内容。

**副作用说明**：成员同步（`REPO_USER`）等单仓子任务失败只进入进度 `failedCount` 与 `SyncTaskResult`，不再使操作日志记失败（2026-12-11 起手动与定时入口口径一致）；不新增「部分成功」状态。

**涉及类**：`RepoSyncSubtaskType`（`label`）、`RepoSyncTaskMessage`（`repoName`）、`RepoSyncTaskProducer`、`SyncProgressService` / `SyncProgressServiceImpl`、`RepoSyncTaskConsumer`、`RepoSyncSubtaskDispatcher`、`RepoSyncBatchServiceImpl`、`RepoServiceImpl`、`XxlJobHandler`、`RepoTagServiceImpl`、`AsyncOperationLogSkipFilter`、`AsyncOperationLogFailureRecorder`、`SyncProgressVO`、`SyncRepoOperationLogWriter`、`SyncRepoTagOperationLogWriter`；测试覆盖消费端终态 / 中间态 / 成功三分支、批次摘要分布与折叠、被取代场景记成功且不写失败信息、Tag 摘要仓名回退、`appendFailReason` 脚本参数、`exMessage` 截断与空白。
