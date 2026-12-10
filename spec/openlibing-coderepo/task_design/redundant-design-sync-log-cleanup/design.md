# design：清理冗余接口调用、异常日志

- 需求名称（逐字）：`【openlibing】SRE-清理冗余接口调用、异常日志`
- 目标仓：`openlibing/openlibing-coderepo`
- 关联 Issue：openlibing/openlibing-coderepo#336（原始需求）；openlibing/openlibing-docs#224（本仓设计归档）
- 变更目录：`redundant-design-sync-log-cleanup`
- 需求依据：APM 近 7 天（2026-12-02 ~ 12-09）21 类 error 日志 54,202 条的清理分析报告；本期为第一批（P0：#1 #3 #13）

## 1. 方案设计

### 1.1 目标

1. **#1**：消除 update-repo 链路无变化的冗余设计同步调用；设计同步失败日志按 HTTP 状态分级并补齐定位字段（对应 24,627 条）。
2. **#3**：通知配置事件按坐标兜底查询仓库，消除「已接入仓库被误判未接入」（对应 6,350 条）。
3. **#13**：统一 `token_expiration` 入库格式并清洗存量，恢复过期令牌标记能力（对应 12 条 + 功能缺陷）。
4. 三项落地后 APM error 总量预期 54,202 → 约 23,213 条（-57.2%）。

### 1.2 现状与证据（P0 三项）

| #   | 现状                                                                                                                                                                                      | 证据                                                                      |
| --- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| 1   | add/update 链路无条件调用 `syncDesignProject`（Feign 无服务间鉴权头，恒 401）；catch 吞掉全部异常仅打印 message                                                                           | RepoServiceImpl.java:2513、DesignInterface.java:33；7 天 24,627 条        |
| 2   | `NotifyConfigEventHandler#getAccessToken` 走 `selectByUrl` 纯精确匹配，无坐标兜底                                                                                                         | NotifyConfigEventHandler.java:369、RepoInfoMapper.java:38；7 天 6,350 条  |
| 3   | `token_expiration` 为 VARCHAR：Github 存响应头原串（`"2026-12-25 12:00:00 UTC"`）、GitCode 存 ISO_INSTANT（`2026-12-25T12:00:00Z`）；失效 UPDATE 与 `UTC_TIMESTAMP()` 比较恒抛 MySQL 1292 | XxlJobHandler.java:1096、RepoInfoMapper.xml:1431、RepoInfoEntity.java:281 |

### 1.3 方案

1. **#1 调用门控 + 日志分级**：update 链路合并「库中旧值 + 本次提交值」为有效值，与旧值比较；任一设计相关字段变化才调用 design。失败日志拆分 `FeignException` / 普通异常，401/403/429 记 WARN、其余 ERROR，统一补充 repoId/projectId/type/status。
2. **#3 坐标兜底**：改用 `resolveByCoordinate`（对齐 `MergeRequestEventHandler` 既有实现），域名与 `.git` 后缀差异不再 miss；真未接入仓库降 WARN 并按仓库去重。
3. **#13 格式归一化 + 白名单 + 存量清洗**：写入侧统一 `yyyy-MM-dd HH:mm:ss`；失效 UPDATE 加格式白名单过滤（脏格式跳过并留痕）；一次性 SQL 清洗存量。

### 1.4 取舍与备选方案

| 方案                                 | 结论     | 原因                                                                            |
| ------------------------------------ | -------- | ------------------------------------------------------------------------------- |
| #1 字段差异门控 + 日志分级           | 采用     | 从源头消除冗余调用，日志随调用量下降自然收敛；改动集中单类                      |
| #1 仅日志降级/节流                   | 不采用   | 调用量与 401 风险仍在，只是隐藏日志                                             |
| #1 补服务间鉴权                      | 本期不做 | 网关侧改造跨团队，列为长期方案；门控先止血                                      |
| #3 改 `selectByUrl` 为 LIKE 模糊匹配 | 不采用   | 误匹配风险；`resolveByCoordinate` 是同工程已验证实现                            |
| #13 改 DATETIME 列类型               | 本期不做 | 涉及全量存量迁移与回滚风险；统一字符串格式 + 白名单已恢复功能，列类型改造列遗留 |
| #13 仅修读取侧解析                   | 不采用   | 不解决失效 UPDATE 恒抛 1292 的主链路问题                                        |

### 1.5 非目标

- 不修改 design 服务鉴权协议、令牌获取/解密逻辑（长期方案另行立项）。
- 不新增 Feign fallback、重试、退避；不调整 design 客户端超时配置。
- 不修改对外接口出入参与字段语义。
- P1（#2 #4 #5 #6 #7 #10 #17 #18 #20 #21）与 P2（#8 #9 #11 #12 #14 #15 #16 #19）批次不在本期实现范围，仅保留路线（见 proposal 第三节）。

## 2. 实现逻辑设计

### 2.1 #1 update 链路设计同步门控（RepoServiceImpl）

#### 2.1.1 时序

```text
1. updateRepoInfo 校验并构建 updateEntity（仅含本次提交字段）
2. repoInfoMapper.updateRepo(updateEntity) 落库（落库不受门控影响）
3. executePostUpdateActions:
   3.1 同步用户、异步同步分支、设置规则集（保持现状）
   3.2 designEntity = mergeDesignSyncEntity(dataEntity, updateEntity)   // 合并有效值
   3.3 projectInfo = projectInfoMapper.queryById(designEntity.projectId) // 唯一一次项目查询，允许 null
   3.4 required = isDesignSyncRequired(dataEntity, designEntity, repoDTO, projectInfo)
   3.5 required = true  → syncDesignProject(designEntity, buildDesignProjectInfo(designEntity, repoDTO, projectInfo), accessToken, "update")
       required = false → logger.debug("syncDesignProject skipped, ...")
```

要点（吸收检视意见）：

- **项目查询唯一一次**：步骤 3.3 的 `queryById` 结果作为参数显式传给 `isDesignSyncRequired` 与 `buildDesignProjectInfo`，两处不再各自查询；§5 性能设计与本时序、§2.1.4 伪代码口径一致。
- **空值分支不抛异常**：`designEntity.projectId == null`（尚未关联项目的仓库）或 `queryById` 返回 null（项目已删除）时，跳过项目名比较与回填，按「项目名未变化」处理；整个门控阶段不产生异常，不改变 update 请求结果（与现状「异常被 catch 吞掉」行为对齐，不引入新回归点）。

#### 2.1.2 字段比较规则（含清空语义）

字段分两类，null 语义显式约定：

- **可清空字段**（repoUrl、repoName、repoLanguage、platformOwner、projectName）：提交值为 `null` **或空串**均视为「清空该字段」，参与比较，并作为有效值下发给 design（与 `updateRepo` 落库行为一致，避免「库已清空、design 保留旧值且无迹可查」）。
- **不可清空字段**（platform、projectId、autoTriggerDesignScan）：提交值为 `null` 视为「本次未修改」，回退库中旧值；不允许通过 null 清空（与表单语义一致）。

| 字段                  | 旧值来源                                                                 | 新值来源（有效值）                                                 | 比较方式         |
| --------------------- | ------------------------------------------------------------------------ | ------------------------------------------------------------------ | ---------------- |
| repoUrl               | `dataEntity.repoUrl`                                                     | 可清空：null/空串=清空；否则取提交值                               | `Objects.equals` |
| repoName              | `dataEntity.repoName`                                                    | 同上                                                               | `Objects.equals` |
| repoLanguage          | `dataEntity.repoLanguage`                                                | 同上                                                               | `Objects.equals` |
| platformOwner         | `dataEntity.platformOwner`                                               | 同上                                                               | `Objects.equals` |
| projectName           | `dataEntity.projectName`（**提交前保存的项目名**，repo_info 表冗余字段） | 可清空：null/空串=清空；`repoDTO.projectName` 非空则用之，否则旧值 | `Objects.equals` |
| platform              | `dataEntity.platform`                                                    | 不可清空：null=未修改回退旧值，否则提交值                          | `Objects.equals` |
| projectId             | `dataEntity.projectId`                                                   | 同上                                                               | `Objects.equals` |
| autoTriggerDesignScan | `dataEntity.autoTriggerDesignScan`                                       | 同上                                                               | `Objects.equals` |
| accessToken           | —                                                                        | `repoDTO.isEditAccessToken == true` 即视为变更（含清空令牌）       | 布尔判定         |

要点（吸收检视意见）：

- **projectName 旧值取 repo_info 表冗余字段**（提交前保存的项目名），而非项目表当前名——保证「项目表改名、repo 表冗余名未同步」场景可被比较检出（新值取有效项目名，旧值取 repo 表保存名，两者可不等），验收用例「项目名变化、projectId 不变 → 触发同步」可达。
- **参数口径统一**：`isDesignSyncRequired(dataEntity, designEntity, repoDTO, projectInfo)` 第 4 参固定为**旧项目实体（可为 null）**，与 2.1.1 时序、2.1.4 伪代码一致；`buildDesignProjectInfo` 独立承担「构造下发给 design 的有效项目实体」，不复用比较逻辑。
- `projectId` 变化时直接判定为变更，不再比较项目名；`createBy`、`gitBranch`（固定 master）、`createTime` 不参与比较（update 不可改 / 每次取当前时间）。

#### 2.1.3 日志分级

| 场景                  | 级别       | 输出字段                                                           |
| --------------------- | ---------- | ------------------------------------------------------------------ |
| update 判定无需同步   | DEBUG      | repoId、projectId                                                  |
| Feign 401 / 403 / 429 | WARN       | repoId、projectId、type、status、截断 message（经 `LogSanitizer`） |
| Feign 其他状态码      | ERROR      | repoId、projectId、type、status、堆栈                              |
| 非 Feign 异常         | ERROR      | repoId、projectId、type、堆栈                                      |
| add/update 正常调用   | 不新增日志 | —                                                                  |

message 截断 500 字符，防 design 大段响应体污染日志；`LogSanitizer.sanitize` 防 CRLF 日志注入。

#### 2.1.4 关键伪代码

```java
// executePostUpdateActions 内替换原无条件调用
RepoInfoEntity designEntity = mergeDesignSyncEntity(dataEntity, updateEntity);
ProjectInfoEntity projectInfo = designEntity.getProjectId() == null
    ? null : projectInfoMapper.queryById(designEntity.getProjectId());  // 唯一一次查询，允许 null
if (isDesignSyncRequired(dataEntity, designEntity, repoDTO, projectInfo)) {
  syncDesignProject(designEntity,
      buildDesignProjectInfo(designEntity, repoDTO, projectInfo),   // 复用同一 projectInfo，不再查询
      repoDTO.getAccessToken(), "update");
} else {
  logger.debug("syncDesignProject skipped, no design-related field changed, repoId:{}, projectId:{}",
      designEntity.getRepoId(), designEntity.getProjectId());
}

// isDesignSyncRequired 内项目名分支（空值安全）
String oldName = dataEntity.getProjectName();          // repo_info 表保存名
String newName = effectiveProjectName(repoDTO, projectInfo, designEntity, oldName);
boolean projectChanged = !Objects.equals(oldName, newName);
// projectInfo == null 时 newName 回退 oldName → projectChanged = false，不抛异常

// syncDesignProject 内日志分支
} catch (FeignException e) {
  int status = e.status();
  if (status == 401 || status == 403 || status == 429) {
    logger.warn("syncDesignProject auth/limit failed, repoId:{}, projectId:{}, type:{}, status:{}, msg:{}",
        repoId, projectId, type, status, abbreviate(sanitize(e.getMessage())));
  } else {
    logger.error("syncDesignProject failed, repoId:{}, projectId:{}, type:{}, status:{}",
        repoId, projectId, type, status, e);
  }
} catch (Exception e) {
  logger.error("syncDesignProject failed, repoId:{}, projectId:{}, type:{}",
      repoId, projectId, type, e);
}
```

### 2.2 #3 通知配置事件坐标兜底（NotifyConfigEventHandler）

```text
现链路：handle → getAccessToken → repoInfoMapper.selectByUrl(webhook URL) → miss 即 error
新链路：handle → getAccessToken → repoCoordinateResolver.resolveByCoordinate(event 坐标)
        ├─ 命中 → 取仓库与 token，后续逻辑不变
        └─ 未命中（真未接入）→ WARN（按仓库 URL 去重）+ 返回 null，与原 miss 行为一致
```

- 复用 `RepoCoordinateResolverImpl#resolveByCoordinate`（MergeRequestEventHandler.java:882 同款），从事件中提取平台 + owner + repo 组成坐标解析，天然兼容域名差异与 `.git` 后缀差异。
- WARN 去重：沿用该 handler 既有的 3 分钟/仓 Redis 限流（:520）机制输出；每仓库每窗口最多一条，不再重复打 error。
- 事件缺坐标字段（无法解析）时按未命中处理，同样走 WARN 去重路径。

### 2.3 #13 令牌过期时间格式统一（XxlJobHandler / RepoInfoMapper）

1. **写入归一化**：`XxlJobHandler` 保存 repo token 的 `token_expiration` 前，统一格式化为 `yyyy-MM-dd HH:mm:ss`（UTC）：
   - Github 响应头原串（`"2026-12-25 12:00:00 UTC"`）→ 解析后格式化；
   - GitCode ISO_INSTANT（`2026-12-25T12:00:00Z`）→ `Instant` 解析后格式化；
   - 解析失败 → 置 null 并记 WARN（含 repo 标识，不含 token 值）。
2. **失效 UPDATE 白名单**：`RepoInfoMapper.xml:1431` 的 UPDATE 改为仅匹配统一格式：

```sql
UPDATE repo_info SET token_status='invalid'
WHERE token_expiration IS NOT NULL
  AND token_expiration NOT LIKE '%[^0-9]%'  -- 占位示意，实际按正则白名单实现见 tasks
  AND STR_TO_DATE(token_expiration, '%Y-%m-%d %H:%i:%s') < UTC_TIMESTAMP()
```

实现采用「正则格式校验 + STR_TO_DATE」组合；不符合白名单的脏格式行跳过（不参与比较、不置 invalid），并在任务日志输出跳过行计数 WARN，保证 SQL 不再抛 1292。
3. **存量清洗**：发布配套执行一次性清洗 SQL，将两种历史格式归一化为统一格式；清洗失败的行保持原值、由白名单跳过，不阻塞任务。

### 2.4 验证与测试点

| 用例                                                 | 预期                                                               |
| ---------------------------------------------------- | ------------------------------------------------------------------ |
| 仅修改备注等非设计字段                               | `isDesignSyncRequired` 返回 false，不调用 `updateRope`，DEBUG 留痕 |
| 逐字段修改设计相关字段（8 个字段任一）               | 返回 true，调用 `updateRope`                                       |
| 可清空字段提交 null / 空串                           | 视为清空：返回 true，payload 中该字段为空                          |
| 不可清空字段提交 null                                | 回退旧值；其余字段不变时不触发调用                                 |
| 勾选编辑 accessToken（含清空令牌）                   | 返回 true                                                          |
| 项目名变化、projectId 不变（repo 表旧名 ≠ 有效新名） | 返回 true，调用 `updateRope`                                       |
| projectId 为 null / queryById 返回 null              | 不抛异常，项目名按未变化处理                                       |
| 项目查询次数                                         | 每次 update 至多一次 `queryById`（门控与 payload 共用）            |
| `syncDesignProject` 遇 401/403/429                   | WARN，含 repoId/projectId/type/status，无堆栈                      |
| `syncDesignProject` 遇 500 / 非 Feign 异常           | ERROR，含堆栈                                                      |
| add 链路                                             | 仍无条件调用 `addRope`                                             |
| webhook URL 与 repoUrl 域名 / `.git` 差异            | `resolveByCoordinate` 命中，不误判未接入                           |
| 真未接入仓库 webhook                                 | WARN 且按仓库去重                                                  |
| token_expiration 两种历史格式入库                    | 统一为 `yyyy-MM-dd HH:mm:ss`                                       |
| 失效 UPDATE 含脏格式行                               | 跳过脏行不抛 1292，统一格式行正常置 invalid                        |

## 3. 类设计

| 类 / 方法                                    | 变更类型         | 说明                                                                                                               |
| -------------------------------------------- | ---------------- | ------------------------------------------------------------------------------------------------------------------ |
| `RepoServiceImpl#executePostUpdateActions`   | 修改             | 门控 + 单次项目查询 + 合并实体下发；移除对 `updateEntity` 无条件回填 repoUrl/platform/projectId 的写法             |
| `RepoServiceImpl#syncDesignProject`          | 修改             | catch 拆分 `FeignException` / `Exception` 分级；新增 `feign.FeignException` import                                 |
| `RepoServiceImpl#mergeDesignSyncEntity`      | 新增（包级可见） | 按 2.1.2 语义合并旧值与提交值（含可清空/不可清空分类处理）                                                         |
| `RepoServiceImpl#isDesignSyncRequired`       | 新增（包级可见） | 执行 2.1.2 比较；第 4 参为旧项目实体（可为 null），项目名分支空值安全                                              |
| `RepoServiceImpl#buildDesignProjectInfo`     | 新增（包级可见） | 构造下发给 design 的有效项目实体；projectName 为空且 `projectInfo != null` 时回填，复用传入 `projectInfo` 不再查询 |
| `NotifyConfigEventHandler#getAccessToken`    | 修改             | `selectByUrl` 改 `resolveByCoordinate`；未命中降 WARN 按仓去重                                                     |
| `XxlJobHandler`（token 保存处）              | 修改             | `token_expiration` 归一化 `yyyy-MM-dd HH:mm:ss`                                                                    |
| `RepoInfoMapper.xml`（TokenChange UPDATE）   | 修改             | 加格式白名单过滤；配套存量清洗 SQL                                                                                 |
| `DesignInterface` / `RepoCoordinateResolver` | 不变             | Feign 契约与坐标解析实现复用既有                                                                                   |

方法包级可见是为同包单测直接覆盖比较逻辑，不改变 `RepoService` 接口。

## 4. 数据模型设计

- `repo_info.token_expiration`：列类型保持 VARCHAR，**入库格式统一**为 `yyyy-MM-dd HH:mm:ss`（UTC）。
- 存量数据：一次性清洗 SQL 归一化历史两种格式（Github 响应头原串 / GitCode ISO_INSTANT）。
- 不新增/修改表结构、字段、索引与缓存（列类型改 DATETIME 列为遗留建议，见 1.4 取舍）。

## 5. 性能设计

- #1：每次 update 增加一次内存字段比较，开销可忽略；**项目信息查询至多一次**（`queryById` 主键查询，门控与 payload 构造共用同一结果，与 2.1.1 时序、2.1.4 伪代码一致）；命中门控时净省一次跨服务 Feign 调用。不引入锁、缓存或异步线程，无并发行为变化。
- #3：`resolveByCoordinate` 为既有实现（含 SQL 解析），与 `selectByUrl` 同数量级；WARN 去重复用既有 Redis 限流键，无新增存储。
- #13：白名单正则匹配在 UPDATE 执行于数据库侧；`STR_TO_DATE` 仅对白名单行执行；存量清洗为一次性 SQL。任务频率不变（定时任务第二步）。

## 6. API接口设计

不适用（对外接口不变）。

说明：update 链路调用 design 内部接口 `/project/update-repo` 时，payload 由「仅本次提交字段」改为「旧值 + 本次提交值」的完整有效值（含清空语义），字段集合与含义不变，属内部数据补全，不构成接口契约变更。

## 7. 安全设计

- 日志不输出 accessToken、加密令牌或请求体；仅输出 repoId、projectId、type、HTTP 状态码与截断后的响应摘要（`LogSanitizer` 防 CRLF 注入）。
- #13 归一化失败的 WARN 只含 repo 标识（repoId/repoUrl），不含 token 值与响应原文。
- 不改变鉴权协议、令牌获取/解密流程与权限校验。
- 401/403/429 降 WARN 不改变控制流：仍吞掉异常、不阻断仓库编辑主流程，与现状一致。
- 门控与坐标兜底仅影响是否发起远程调用 / 查询路径，不影响仓库数据落库与用户可见结果；门控阶段对空值分支显式防护，不引入新的 500 回归点。
