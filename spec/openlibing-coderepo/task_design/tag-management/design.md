# 代码仓 Tag 管理能力 — 详细设计

> FE 需求名称：【openLiBing-coderepo】代码仓管理新增 Tag 管理能力
> 流程模式：Full
> 评审范围：前后端总体方案；开发范围：`openlibing-coderepo` 后端
> 本文档与 `proposal.md`、`design-review.html`、`tasks.md` 共同构成实现与覆盖度比对基线；其中 `design-review.html` 同时承担交互式页面原型与设计串讲职责。

## 1. 方案设计

### 1.1 现状与代码依据

- `openlibing-web/apps/web-openlibing/src/views/Repos/index.vue` 的「分支管理」是项目维度页签，并非单仓详情。因此 Tag 管理同样按项目展示用户可访问的全部仓库，补充平台、仓库名称和仓库地址列。
- `BranchController` 已提供 `/repo/branch/list`、`/repo/branch/filter-meta`；Tag 使用独立 Controller/DTO/Mapper，避免污染承载代码度量、UT 覆盖率和告警字段的分支模型。
- `PushEventHandler` 当前明确只处理 `refs/heads/`，排除 `refs/tags/`；`GithubBranchChangeEventHandler` 当前只处理 `ref_type=branch`。两者是 Tag Webhook 扩展的主要入口。
- `RepoWebhook` 已存在 `tag_push_events` 字段；`refreshWebhookHandler` 已具备存量 webhook 检查与原地 PATCH 能力，可扩展订阅补齐而不删除重建 webhook。
- `XxlJobHandler`、`RepoSyncSubtaskExecutor` 已具备项目/仓库同步任务编排与单仓失败隔离基础，可复用其并发和结果汇总模式。
- 现有导出通过后端生成 Excel；Tag 导出必须复用列表授权和查询条件，不能从前端当前页数据拼装。

### 1.2 方案对比与结论

| 方案                                            | 优点                                                       | 缺点                                                    | 结论     |
| ----------------------------------------------- | ---------------------------------------------------------- | ------------------------------------------------------- | -------- |
| 独立 `repo_tag` 表 + 平台适配器 + 增量/全量同步 | 查询稳定、统一分页排序、可导出、可最终一致；不影响分支领域 | 增加表和同步链路                                        | **采用** |
| 页面实时调用三方 Tag API                        | 初始代码少、数据实时                                       | 受三方限流/分页影响；统一搜索、排序、导出和定时同步困难 | 不采用   |
| 将 `repo_branch` 改为通用 ref 表                | 长期模型表面统一                                           | 分支表已有大量分支专属字段，迁移风险和改动范围过大      | 不采用   |

### 1.3 影响仓与组件

| 仓 / 组件              | 结论                     | 依据与交付                                                                    |
| ---------------------- | ------------------------ | ----------------------------------------------------------------------------- |
| `openlibing-coderepo`  | 需代码改动               | 新表、三平台适配、列表、同步、Webhook、定时任务、导出、测试                   |
| `openlibing-web`       | 需后续前端实现，本轮不改 | 依据原型新增 Tag 页签；消费本文 API 契约                                      |
| `openlibing-framework` | 仅配置或数据             | `menu_url_info` 登记列表、导出、手动同步权限锚点；不改 Java 公共能力          |
| `openlibing-gateway`   | 依赖但无需改动           | 复用 `/gateway/openlibing-coderepo/**` 路由、登录鉴权、CSRF 和 `userId` 注入  |
| `openlibing-common`    | 依赖但无需改动           | 复用 `DataResult`、校验、操作日志能力；不下沉单服务 Tag 逻辑                  |
| RDS MySQL              | 需数据变更               | coderepo Liquibase 创建 `repo_tag`                                            |
| RabbitMQ               | 复用，无新队列           | Tag Webhook 继续走现有持久化 Webhook 事件链路                                 |
| xxl-job                | 需任务编排               | 增加 Tag 全量对账执行步骤或独立 handler；最终实现按现有任务耗时评估确定       |
| Nacos                  | 原则上无新增配置         | 若新增同步并发/批量上限配置，必须登记 `coderepo` dataId 的 beta/gamma/prod 值 |
| APIG / OBS             | 不涉及                   | 面向登录用户的页面接口；导出直接响应文件，不新增公网机机接口或 OBS 对象       |
| LTS / CCE              | 依赖但无需部署改动       | 日志增加 traceId/repoId；容量按 coderepo 2–4 副本评估                         |

### 1.4 总体架构

```text
openlibing-web Tag 管理页
  ├─ POST /repo/tag/list
  ├─ POST /repo/tag/filter-meta
  ├─ POST /repo/tag/export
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
  │    └─ xxl-job 定时全量对账
  └─ RepoTagInfoMapper → repo_tag
```

### 1.5 关键决策

| 决策            | 结论                                   | 理由                                               |
| --------------- | -------------------------------------- | -------------------------------------------------- |
| Tag 类型        | 同时支持附注 Tag 与轻量 Tag            | Git 原生允许两类 Tag；不能漏掉真实发布标记         |
| 轻量 Tag 元数据 | 缺失字段保存 `NULL`                    | Commit 作者/时间不是 Tag 创建人/时间，禁止语义冒充 |
| 唯一键          | `repo_id + tag_name`                   | Tag 名称在单仓唯一；支持强制移动时更新 Commit      |
| Webhook 策略    | 单 Tag 增量同步                        | 降低每次事件的平台 API 请求和 DB 写入规模          |
| 手动/定时策略   | 全量分页对账                           | 修复 Webhook 丢失、乱序和平台字段变化              |
| 删除策略        | 全量拉取完整成功后才能差集删除         | 防止超时、限流、分页中断造成误删                   |
| 排序            | 创建时间 + ID 稳定排序，空时间固定置底 | 分页稳定，并兼容轻量 Tag                           |
| 页面范围        | 项目维度全部可访问仓库                 | 与现有分支管理信息架构一致                         |

### 1.6 发布顺序与回滚

1. 先发布数据库 changeSet 和后端。此时新接口存在但前端未调用，不影响现有功能。
2. 执行存量 webhook 订阅补齐和首次 Tag 全量同步；失败仓保留待重试，不阻塞后端发布。
3. 前端依据本 SPEC 上线 Tag 页签。
4. 回滚前端只隐藏新入口；回滚后端时先停止 Tag 定时任务和 webhook Tag 处理，再回滚应用。`repo_tag` 为新增独立表，可保留数据；如必须回滚表结构，Liquibase rollback 仅在确认无旧版本实例访问后执行。

## 2. 实现逻辑设计

### 2.1 统一领域模型

平台适配层输出标准化对象 `PlatformTag`：

```java
record PlatformTag(
    String name,
    String commitSha,
    RepoTagType type,
    String message,
    String platformCreateBy,
    Instant platformCreateTime) {}
```

- `type` 仅允许 `ANNOTATED`、`LIGHTWEIGHT`。
- 适配器无法可靠判定时不得猜测：按平台 API 明确字段判定；若平台只返回扁平结构，需通过详情接口或实测结果建立平台专属映射。
- `commitSha` 取 Tag 最终 peel 后指向的 Commit；平台返回非 Commit 对象时记录告警并跳过该条，不把未知对象伪装成 Commit。
- 字符串统一 trim；空串转 `NULL`；超长字段按契约拒绝/跳过并记录异常，不静默截断。

### 2.2 列表查询流程

1. Controller 接收 `QueryProjectTagDTO`，`userId` 由网关注入，前端不传。
2. 校验 `projectId`、分页范围、平台枚举、排序方向和文本长度。
3. 复用现有项目权限服务解析用户可访问的 `repoIds`；无可访问仓库直接返回空页。
4. Mapper 在 `repoIds` 范围内应用平台、代码仓、Tag 名称、创建人过滤。
5. count 与列表使用同一条件构造；排序固定白名单，禁止客户端传 SQL 字段名。
6. Entity 转 VO 时 ID 序列化为字符串；空元数据保持 `null`。

建议请求：

```json
{
  "projectId": 10001,
  "platforms": ["gitcode", "gitee"],
  "repoIds": [20001],
  "tagNameLike": "v1.2",
  "platformCreateBys": ["release-bot"],
  "pageNum": 1,
  "pageSize": 20,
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
      "commitSha": "0123456789abcdef0123456789abcdef01234567",
      "tagType": "ANNOTATED",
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

1. 新增 `POST /repo/tag/filter-meta`，整体契约对齐现有 `query-repo-filter-meta`，请求复用列表筛选 DTO，并通过 `filterMetaDimensions` 声明本次需要的平台、代码仓或创建人维度。
2. 白名单维度仅允许 `platform`、`repoId`、`platformCreateBy`；Tag 名称继续使用模糊文本输入，不枚举高基数候选值。
3. 点击某一筛选维度时，前端按需请求该维度；响应项统一包含 `value`、`label`、`count`。代码仓的 `value` 为 repoId、`label` 为仓库展示名，避免同名仓库无法区分。
4. 候选项必须限定在当前用户对 `projectId` 可访问的仓库范围内；其他已选维度和 Tag 名称参与计数，当前维度自身的已选值不参与该维度候选查询，保证用户可以继续增选。
5. `platform_create_by IS NULL` 或空字符串不返回候选项；结果按 `count DESC, label ASC` 排序，单维度最多返回 100 项并通过 `truncated` 标识是否截断。
6. 候选值和预览计数在 SQL 侧 `GROUP BY + LIMIT`，不得加载全部 Tag 到内存聚合；列表、导出、筛选元数据共用筛选条件和授权范围构造。

建议请求：

```json
{
  "projectId": 10001,
  "platforms": ["gitcode"],
  "repoIds": [20001],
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
      ],
      "truncated": false
    }
  }
}
```

### 2.4 手动全量同步

1. 校验用户对 projectId 的写权限，解析可操作仓库范围；传入 repoIds 时必须是该范围的子集。
2. 按仓库提交同步子任务；同一 repoId 使用现有分布式任务/锁机制防并发。
3. 服务端按「仓库私有 Token → 项目级 Token → 全局公共 Token」现有顺序解析令牌，令牌不进入 DTO、日志、MQ 正文或响应。
4. 适配器逐页拉取直至完整结束；每页数量、next page/cursor 和总条数口径按平台实测实现。
5. 按 Tag 名称内存去重；同名不同 Commit 以平台最终结果为准并告警。
6. 单事务批量 upsert 当前仓 Tag；仅当全部分页成功后，按本次名称集合删除本地差集。
7. 返回成功/失败摘要。失败摘要使用 repoId、仓库名和脱敏错误分类，不回显平台响应中的敏感 URL/header。

### 2.5 Webhook 增量同步

#### GitCode / Gitee

- `ref` 以 `refs/tags/` 开头时进入 Tag 分支，与现有 `refs/heads/` 分支逻辑隔离。
- 删除事件按平台已实测字段或全零 SHA 判定，按 `repo_id + tag_name` 幂等删除。
- 新建或强制移动不能只信任 payload 的不完整元数据：使用服务端令牌按 Tag 名称查询平台详情，标准化后 upsert。
- webhook 创建和刷新必须启用 `tag_push_events`，原地 PATCH 保留 URL、secret 和其他事件订阅。

#### GitHub

- `create/delete` 事件中仅处理 `ref_type=tag`；`ref` 为 Tag 名称。
- create 查询 Tag ref/object 并 peel 到 Commit；delete 幂等删除。
- GitHub create/delete 与 push 可能重复投递，唯一约束和 upsert 保证幂等。

#### 多行命中与失败隔离

- 仓库识别优先使用规范化的平台坐标（平台 + owner + repo），兼容 atomgit.com/gitcode.com 等既有域名变化，禁止只比较原始 URL 全串。
- 精确匹配和容错匹配结果取并集，按 repoId 去重。
- 逐 repoId try/catch；一条失败不终止其余关联记录。失败事件由现有 MQ 重试/可观测链路处理，定时全量同步最终兜底。

### 2.6 定时全量对账

- 优先复用现有仓库同步任务编排，将 Tag 作为独立子任务；若会显著拉长既有任务窗口，则实现独立 `repoTagSyncHandler`。开发前用仓库数、Tag 数和平台限流数据做选择，禁止无数据拍板。
- 多实例下通过 xxl-job 分片/现有锁保证同一目标只执行一次。
- 仓库批次和平台请求并发设置硬上限；默认值若配置化，进入 Nacos `coderepo` dataId，并给出 beta/gamma/prod 数值。
- 失败仓进入下次重试候选，不把失败状态作为永久排除条件。

### 2.7 导出

- `POST /repo/tag/export` 请求字段与列表一致，忽略 `pageNum/pageSize`，仍校验其他字段。
- 授权范围、筛选条件和排序构造复用列表逻辑。
- 列顺序：平台、代码仓名称、代码仓地址、Tag 名称、对应 Commit、Tag 类型、Tag 说明、创建人、创建时间。
- 使用 SXSSF/现有流式导出底座；字符串通过现有 `escapeFormulaInjection` 防 Excel 公式注入。
- 单次导出设置上限（实现前按现有导出基线确认，建议 50,000 行）；超限返回明确错误，禁止截断。

### 2.8 前端交付边界（本轮不实现）

- 新增 `Tag 管理` 页签和独立组件，不在 `branches.vue` 中堆叠逻辑。
- 筛选：复用现有 `CategorySearch` 两阶段交互。点击筛选框先展示平台、代码仓、Tag 名称、创建人四个可筛选字段，选中字段后再进入对应值编辑器；平台、代码仓和创建人按需调用 `/repo/tag/filter-meta` 展示候选项及数量，Tag 名称使用模糊输入。确认后生成条件标签并可继续添加，状态写入独立 URL Query，并与 branchFilter 隔离。
- Commit 显示短 SHA，悬浮完整值并可复制；说明超长省略；空字段显示 `--`。
- 默认创建时间降序；切换升/降序时空值均置底。
- 区分「仓库确实无 Tag」与「筛选无结果」空态。
- 同步展示全成功/部分成功/全部失败摘要；导出使用当前筛选与排序。
- 目标态布局、筛选交互和文案以 `design-review.html` 的“页面效果演示”模式为准，接口字段以本文为准。

### 2.9 异常矩阵

| 场景                | 处理                                               |
| ------------------- | -------------------------------------------------- |
| Token 缺失/失效     | 单仓失败，保留旧数据，进入摘要；不影响其他仓       |
| 限流/超时/5xx       | 可重试；全量未完成时禁止差集删除                   |
| 返回重复 Tag        | 按名称去重并告警；最终 upsert                      |
| Tag 强制移动        | 唯一键命中后更新 Commit 与元数据                   |
| Webhook 重投/乱序   | upsert/delete 幂等；定时全量最终修正               |
| 同仓并发全量同步    | 分布式互斥；后触发任务返回处理中或复用任务         |
| 单条平台字段非法    | 记录平台、repoId、Tag 名称和原因；不得截断后入库   |
| 全量结果为空        | 只有确认平台请求完整成功且仓库确实为空时才清空本地 |
| 用户跨项目传 repoId | 统一无权限/资源不存在口径，禁止存在性探测          |
| 导出超限            | 明确提示缩小范围，不生成不完整文件                 |

## 3. 类设计

### 3.1 新增类

| 类                                              | 职责                                                         |
| ----------------------------------------------- | ------------------------------------------------------------ |
| `RepoTagController`                             | 列表、导出入口；或列表/导出拆分 Controller，遵循仓内现有结构 |
| `RepoTagService` / `RepoTagServiceImpl`         | 授权范围、查询、导出编排                                     |
| `RepoTagSyncService` / `RepoTagSyncServiceImpl` | 单仓全量、单 Tag 增量、差集删除和结果汇总                    |
| `RepoTagPlatformAdapter`                        | 三平台统一 Tag 契约                                          |
| `GitCodeRepoTagAdapter`                         | GitCode API 字段与分页适配                                   |
| `GiteeRepoTagAdapter`                           | Gitee API 字段与分页适配                                     |
| `GithubRepoTagAdapter`                          | GitHub ref/tag object/commit peel 适配                       |
| `RepoTagInfoEntity`                             | `repo_tag` 映射                                              |
| `RepoTagInfoMapper` + XML                       | 查询、upsert、删除、count                                    |
| `QueryProjectTagDTO`                            | 列表/导出请求参数                                            |
| `RepoTagVO`                                     | 页面返回模型                                                 |
| `TagSyncResultDTO`                              | 手动/定时同步摘要                                            |

### 3.2 修改类

| 类                                                  | 修改点                                                                        |
| --------------------------------------------------- | ----------------------------------------------------------------------------- |
| `PushEventHandler`                                  | 增加 `refs/tags/` 事件路由，保留分支逻辑                                      |
| `GithubBranchChangeEventHandler` 或新增并列 handler | 处理 `ref_type=tag`；若为保持单一职责，推荐新增 `GithubTagChangeEventHandler` |
| `RepoServiceImpl`                                   | webhook 订阅创建/刷新补齐 tag 事件；避免承载 Tag 查询业务                     |
| `XxlJobHandler`                                     | 接入 Tag 全量对账任务或新增 handler 方法                                      |
| `RepoWebhook`                                       | 核对/复用 `tag_push_events` 序列化字段                                        |
| `db.changelog.xml`                                  | include 新 changeSet                                                          |

### 3.3 依赖方向

Controller → Service → SyncService/Mapper；SyncService → Adapter + Mapper。Adapter 不依赖 Controller/Service，不直接写数据库。Webhook handler 只解析事件和定位仓库，业务写入统一委托 SyncService，避免三套同步逻辑漂移。

## 4. 数据模型设计

### 4.1 `repo_tag` 表

| 列                     | 类型            | 空值 | 说明                                                  |
| ---------------------- | --------------- | ---- | ----------------------------------------------------- |
| `id`                   | `BIGINT`        | 否   | Java 雪花算法生成；接口按字符串返回                   |
| `repo_id`              | `INT`           | 否   | 关联 `repo_info.id`，沿用现有仓库 ID 类型             |
| `tag_name`             | `VARCHAR(255)`  | 否   | 原始 Tag 名称                                         |
| `commit_sha`           | `VARCHAR(64)`   | 否   | 兼容 SHA-1/SHA-256                                    |
| `tag_type`             | `VARCHAR(16)`   | 否   | `ANNOTATED` / `LIGHTWEIGHT`                           |
| `tag_message`          | `VARCHAR(2000)` | 是   | 附注说明；轻量 Tag 为 NULL                            |
| `platform_create_by`   | `VARCHAR(255)`  | 是   | 托管平台侧 Tag 创建人；轻量 Tag 为 NULL               |
| `platform_create_time` | `DATETIME(3)`   | 是   | 托管平台侧 Tag 创建时间；轻量 Tag 为 NULL，统一存 UTC |
| `sync_time`            | `DATETIME(3)`   | 否   | 最近成功同步时间                                      |
| `create_time`          | `DATETIME(3)`   | 否   | 本地记录创建时间；由数据库或持久化层写入              |
| `update_time`          | `DATETIME(3)`   | 否   | 本地更新时间                                          |

命名口径：`platform_*` 专门承载代码托管平台返回的业务元数据；无前缀的 `create_time/update_time` 仅表示 openLiBing 本地记录生命周期。该口径与现有 `repo_info.platform_create_by/platform_create_time` 一致，避免同一字段同时表达“远端 Tag 创建时间”和“本地落库时间”。本表由同步任务写入，不额外保存本地 `create_by`；触发人通过同步任务和操作日志追踪。

约束与索引：

```text
PRIMARY KEY (id)
UNIQUE KEY uk_repo_tag_name (repo_id, tag_name)
KEY idx_repo_tag_page (repo_id, platform_create_time, id)
```

- `repo_id + tag_name` 的 utf8mb4 索引长度在设计范围内；无需哈希列。
- `%tagName%`、`%repoUrl%` 无法命中普通 B-Tree，不为其添加无效索引；查询先用权限范围/repoId 缩小集合。
- 不建物理外键，保持与既有领域表一致；仓库删除链路必须显式删除 Tag，另以定时孤儿清理/测试兜底。
- 新表无存量默认值迁移；首次全量同步产生数据。轻量 Tag 空字段是业务语义，不做回填。

### 4.2 upsert 语义

- 插入：生成雪花 ID，写入全部平台字段和时间戳。
- 更新：保留原 ID 和本地 `create_time`，更新 commit、类型、`platform_create_by/platform_create_time`、sync_time/update_time。
- 平台字段从有值变空时必须写 `NULL`，避免 Tag 从附注/平台变更后残留旧说明。
- 差集删除在完整拉取成功事务内或使用同步批次标记实现；不得使用“先全删再插入”。

## 5. 性能设计

- 列表 `pageSize` 最大 100，禁止无界查询；稳定排序追加 `id`。
- 全量同步逐页消费，单仓 Tag 名称集合需设置容量保护；若平台 Tag 数超过硬上限，任务失败并保留旧数据，不截断后差集删除。
- 批量 upsert 分批执行（建议每批 200–500，最终以 JDBC/SQL 实测为准）。
- 平台请求设置连接/读取超时、有限重试和指数退避；429 尊重 `Retry-After`。
- 手动/定时同步共享仓库级互斥，避免重复请求平台和 DB 写放大。
- coderepo prod 为 2–4 副本，容量按最多 4 副本估算；全局并发上限必须跨实例可控，不能只使用无界本地线程池。
- 上线前对典型权限范围、Tag 模糊搜索和创建时间排序 SQL 执行 `EXPLAIN`；记录数据量和 P95 响应时间。

## 6. API 接口设计

### 6.1 `POST /repo/tag/list`

- 用途：项目维度 Tag 分页列表。
- 身份：`userId` 由网关注入；前端不传。
- 请求：见 2.2；`projectId` 必填，`pageNum >= 1`，`1 <= pageSize <= 100`。
- 排序：仅 `sortOrder=asc|desc`，字段固定 `platformCreateTime`。
- 响应：`DataResult<Page<RepoTagVO>>` 或仓内等价分页结构。

### 6.2 `POST /repo/tag/export`

- 用途：按列表相同条件导出全部命中项。
- 请求：与列表相同但忽略分页；仍禁止任意排序字段。
- 响应：xlsx 文件；超限返回明确业务错误。

### 6.3 `POST /repo/tag/filter-meta`

- 用途：按需查询平台、代码仓、创建人筛选候选项和当前组合条件下的预览计数。
- 请求：复用列表筛选字段，忽略分页和排序；`filterMetaDimensions` 仅允许 `platform`、`repoId`、`platformCreateBy`。
- 响应：`data.filterMeta.<dimension>.items[]`，每项包含 `value`、`label`、`count`；同时返回 `truncated`。
- 语义：计算某维度候选项时排除该维度自身已选值，保留其他维度和 `tagNameLike`；创建人空值不进入候选项。
- 权限与容量：复用列表可访问 repoIds；单维度最多 100 项，SQL 侧聚合、计数、排序和截断。

### 6.4 `POST /project-repo/sync-repo-tag`

- 用途：手动触发项目或指定仓库 Tag 全量同步。
- 请求：`projectId` 必填，`repoIds` 可选且有集合上限（建议 100）；`userId/userName` 均由网关或服务端上下文提供，前端不伪造身份。
- 响应：总数、成功数、失败数、失败仓库脱敏摘要、任务标识（若沿用异步任务）。
- 权限：独立写权限；全部数据出口按同一可操作范围过滤。

### 6.5 错误码口径

| 类型          | 口径                                                    |
| ------------- | ------------------------------------------------------- |
| 参数非法      | 指明字段和允许范围，不回显 SQL/平台响应                 |
| 无权限/不存在 | 统一信息，避免资源探测                                  |
| 同步进行中    | 返回可识别业务状态，不重复启动                          |
| 平台失败      | 返回平台类型、仓库展示名、错误分类；不返回 Token/header |
| 导出超限      | 提示缩小筛选条件                                        |

## 7. 安全设计

- 所有页面接口经 gateway 登录、CSRF、菜单权限；新增 URL 写入 `menu_url_info`，手动同步使用写权限锚点。
- 对 projectId/repoIds 做对象级授权；列表、count、筛选元数据、导出、同步使用同一范围解析结果。
- 后端只使用网关注入 userId，不信任前端身份字段；直连缺失身份参数时拒绝。
- 平台 Token 只在服务端解析和调用，禁止进入返回体、Tag 表、MQ 正文和日志。
- Webhook 继续复用现有验签、防重放、入口/消费幂等和失败重试机制；Tag handler 不降低安全标准。
- Tag 名称、说明、创建人属于外部不可信文本：限制长度、拒绝非法控制字符；HTML 展示依赖前端转义；Excel 导出做公式注入转义。
- 日志使用参数化记录，异常 URL 去除 query/凭据；关键链路记录 traceId、repoId、平台、Tag 名称和结果。
- 本需求不新增内部/机机接口、Feign、APIG 或 Nacos 内部鉴权前缀。

## 8. 测试设计

### 8.1 自动化测试

| 层级       | 重点                                                       |
| ---------- | ---------------------------------------------------------- |
| Adapter    | 三平台分页和字段归一；附注/轻量；非 Commit 对象；限流/超时 |
| Mapper     | 唯一约束、upsert 清空旧字段、差集删除、权限范围、稳定分页  |
| Service    | 授权、完整成功才删除、并发互斥、部分失败摘要、容量上限     |
| Webhook    | 三平台新增/删除/移动、重投、乱序、多行命中、失败隔离       |
| Job        | 空目标、分批、重试、单仓失败、失败终态可再次同步           |
| Export     | 列/排序/筛选一致、空值、公式注入、超限、越权               |
| Controller | 参数校验、网关注入参数、统一错误口径                       |

### 8.2 联调与验收

按 `local-env/verify/tag-management-selftest.md` 执行。GitCode、Gitee、GitHub 各至少覆盖一个附注 Tag、一个轻量 Tag，以及新增、删除、强制移动。Webhook 场景之外必须验证手动和定时全量兜底。

### 8.3 质量闸门

- 行为变化增量行覆盖率 ≥80%。
- 受影响测试和全量构建通过。
- 变更文件 pre-commit 全部 Passed。
- Java coding-standards 自检通过。
- 本地预检视多轮收敛，末轮零新增意见。
- 全部 SPEC 交付物逐条覆盖度比对通过；合并后的 `design-review.html` 同时检查页面原型与设计串讲覆盖度。

## 9. 需求设计自检核对表

| 检查项           | 结论   | 依据或原因                                                                     |
| ---------------- | ------ | ------------------------------------------------------------------------------ |
| 架构与跨仓影响面 | 符合   | 已判定 coderepo/web/framework/gateway/common 及 RDS/MQ/xxl-job/Nacos/LTS       |
| 筛选/排序/分页   | 符合   | 平台/仓库/创建人候选项按需聚合，Tag 名称模糊，创建时间白名单排序，分页上限 100 |
| URL 直达         | 符合   | Tag 页签状态通过独立 query 恢复；不以多字段复合标识单条记录                    |
| 主键与 ID        | 符合   | 雪花 ID；接口字符串传递                                                        |
| 表结构与索引     | 符合   | 唯一键长度可控；创建时间索引对应真实查询；不建无效模糊索引                     |
| 存量数据         | 符合   | 新表无默认值迁移；首次全量同步；轻量 Tag 空值不回填                            |
| 接口精简         | 符合   | 四个页面明确接口；筛选元数据按现有模式独立承载候选项查询；同步逻辑共用核心服务 |
| 批量能力         | 符合   | 手动 repoIds 集合设置上限；单仓核心逻辑复用                                    |
| 身份参数         | 符合   | userId 网关注入，前端不传，后端必填                                            |
| 展示/筛选口径    | 符合   | 列表与导出复用条件；轻量 Tag 统一 null/`--`                                    |
| 跨入口一致性     | 符合   | Webhook 增量与手动/定时全量统一落 RepoTagSyncService                           |
| 接口授权         | 符合   | 对象级授权；列表/count/筛选元数据/导出/同步同范围；同步独立写权限              |
| 敏感数据         | 符合   | Token 仅服务端使用，不入库/消息/日志/响应                                      |
| Webhook 与幂等   | 符合   | 复用验签防重放；唯一约束/upsert/delete 幂等；多行全处理                        |
| 资源上限         | 符合   | pageSize、repoIds、候选项、导出量、平台 Tag 数、并发与批次均设硬上限           |
| 内部/机机接口    | 不适用 | 本需求无新增 Feign/APIG/internal 接口                                          |
| Nacos 鉴权前缀   | 不适用 | 无新增内部路径；如同步并发配置化仅新增非敏感运行参数                           |
| 状态自愈         | 符合   | 失败仓不会永久排除；下次手动/定时继续复核；失败不覆盖旧数据                    |
| 发布顺序与回滚   | 符合   | DB/后端先行、同步初始化、前端后发；任务可停、独立表可保留                      |

## 10. 待实现前实测项

以下内容不能凭经验写死，编码前必须对三个平台各取样验证并把结果回填到代码测试夹具或本文增量修订：

1. Tag 列表/详情 API 的分页方式、最大页大小、轻量/附注字段差异。
2. GitCode/Gitee Tag 新增、删除、强制移动 webhook 的事件头、`ref`、before/after 与 Tag 详情可查询时序。
3. GitHub annotated tag object peel 到 Commit 的响应结构，以及 create/delete 是否与 push 重复投递。
4. 三个平台 webhook 订阅创建/更新参数，确保原地 PATCH 不清空 URL、secret 或其他事件。
5. 现有权限菜单中 Tag 查询、导出和同步应绑定的具体 `menu_info.identification`；禁止未经数据核对自行新造权限码。
