# design：清理冗余接口调用、异常日志

- 需求名称（逐字）：`【openlibing】SRE-清理冗余接口调用、异常日志`
- 目标仓：`openlibing/openlibing-coderepo`
- 关联 Issue：openlibing/openlibing-coderepo#336
- 变更目录：`redundant-design-sync-log-cleanup`

## 1. 方案设计

### 1.1 目标

1. 消除 `update-repo` 链路上与设计同步无关的冗余远程调用。
2. 规范设计同步失败日志：补齐定位字段，按 HTTP 状态分级，消除 1500+ 条/日的重复 ERROR。

### 1.2 现状与调用链

```text
add 链路：
RepoController#addRepoInfo → RepoServiceImpl#addRepoInfo
  → syncDesignProject(repoInfoEntity, projectInfoEntity, accessToken, "add")
  → DesignInterface#addRope

update 链路：
RepoController#updateRepoInfo → RepoServiceImpl#updateRepoInfo
  → repoInfoMapper.updateRepo(updateEntity)
  → executePostUpdateActions(...)
  → syncDesignProject(updateEntity, projectInfoEntity, accessToken, "update")
  → DesignInterface#updateRope
```

问题：

- `executePostUpdateActions` 在每次 update 后无条件调用 `syncDesignProject`，未判断本次提交是否真的修改了设计同步相关字段；外部调用方以约 1 次/分钟频率更新仓库信息，形成持续冗余调用。
- `syncDesignProject` 的 catch 块（`RepoServiceImpl.java` 约 L2512-L2514）吞掉全部异常，仅打印 `e.getMessage()`，缺少 repoId/projectId/type/HTTP 状态；401/403/429 与真实异常统一记为 ERROR。

### 1.3 方案

1. **调用门控（仅 update 链路）**：在 `executePostUpdateActions` 中先合并出「设计同步有效值」，再与库中旧值比较；无变化时跳过 `syncDesignProject`，有变化时才调用。add 链路保持无条件调用。
2. **日志分级**：在 `syncDesignProject` 中拆分 `FeignException` 与普通异常；401/403/429 记 WARN，其余 Feign 异常与普通异常记 ERROR，并统一补充 repoId、projectId、type、status。
3. **有效值合并**：update 链路的 `updateEntity` 只包含本次提交的字段，直接传给 design 会缺失未提交字段；改为基于库中旧值 + 本次非 null 值合并后再构造 `ProjectDTO`，保证真实调用时 payload 完整。

### 1.4 取舍与备选方案

| 方案 | 结论 | 原因 |
|---|---|---|
| 字段差异门控 + 日志分级 | 采用 | 从源头消除冗余调用，日志噪声随调用量下降自然收敛；改动集中在单个类 |
| 仅日志降级/节流 | 不采用 | 调用量与 401 风险仍在，只是隐藏了日志；SRE 诉求是清理冗余调用 |
| 进程内日志节流（同键 10 分钟一条） | 不采用 | 门控后失败日志已大幅减少，额外引入状态组件收益低、复杂度高 |
| 修改鉴权/令牌逻辑或加 429 退避 | 不采用 | 超出本期范围，且 429 是 401 高频重试的次生结果，门控后自然缓解 |

### 1.5 非目标

- 不修改 design 服务的鉴权协议、令牌获取/解密逻辑。
- 不新增 Feign fallback、重试、退避。
- 不调整 `application.yaml` 中 design 客户端的超时配置。
- 不修改对外接口出入参与字段语义。

## 2. 实现逻辑设计

### 2.1 update 链路时序

```text
1. updateRepoInfo 校验并构建 updateEntity（仅含本次提交字段）
2. repoInfoMapper.updateRepo(updateEntity) 落库
3. executePostUpdateActions:
   3.1 同步用户、异步同步分支、设置规则集（保持现状）
   3.2 designEntity = mergeDesignSyncEntity(dataEntity, updateEntity)
   3.3 查询项目旧名称（用于项目名比较与 payload 补全）
   3.4 designSyncRequired = isDesignSyncRequired(dataEntity, designEntity, repoDTO, projectInfo)
   3.5 required = true  → syncDesignProject(designEntity, projectInfo, accessToken, "update")
       required = false → logger.debug("syncDesignProject skipped, ...")
```

### 2.2 字段比较规则

| 字段 | 旧值来源 | 新值来源（有效值） | 比较方式 |
|---|---|---|---|
| repoUrl | `dataEntity.repoUrl` | `updateEntity.repoUrl != null ? updateEntity.repoUrl : 旧值` | `Objects.equals` |
| platform | `dataEntity.platform` | 同上 | `Objects.equals` |
| repoName | `dataEntity.repoName` | `updateEntity.repoName != null ? ... : 旧值` | `Objects.equals` |
| repoLanguage | `dataEntity.repoLanguage` | `updateEntity.repoLanguage != null ? ... : 旧值`（保留空串清空语义） | `Objects.equals` |
| projectId | `dataEntity.projectId` | `updateEntity.projectId != null ? ... : 旧值` | `Objects.equals` |
| projectName | `projectInfoMapper.queryById(旧 projectId).projectName` | `repoDTO.projectName` 非空则用之，否则取项目旧名称 | `Objects.equals` |
| platformOwner | `dataEntity.platformOwner` | `updateEntity.platformOwner != null ? ... : 旧值` | `Objects.equals` |
| autoTriggerDesignScan | `dataEntity.autoTriggerDesignScan` | `updateEntity.autoTriggerDesignScan != null ? ... : 旧值` | `Objects.equals` |
| accessToken | — | `repoDTO.isEditAccessToken == true` | 为 true 即视为变更（含清空令牌） |

说明：

- 只要任一字段变化即调用 design；全部未变化才跳过。
- `projectId` 变化时直接判定为变更，不再比较项目名。
- `createBy`、`gitBranch`（固定 `master`）、`createTime` 不参与比较：前者 update 不可改，后者每次调用都取当前时间。

### 2.3 日志规则

| 场景 | 级别 | 输出字段 |
|---|---|---|
| update 判定无需同步 | DEBUG | repoId、projectId |
| Feign 返回 401 / 403 / 429 | WARN | repoId、projectId、type、status、截断后的 message（经 `LogSanitizer`） |
| Feign 返回其他状态码 | ERROR | repoId、projectId、type、status、异常堆栈 |
| 非 Feign 异常 | ERROR | repoId、projectId、type、异常堆栈 |
| add/update 正常调用 | 不新增日志 | — |

message 截断长度 500 字符，避免 design 返回大段响应体污染日志；`LogSanitizer.sanitize` 用于防 CRLF 日志注入。

### 2.4 关键伪代码

```java
// executePostUpdateActions 内替换原无条件调用
RepoInfoEntity designEntity = mergeDesignSyncEntity(dataEntity, updateEntity);
ProjectInfoEntity designProject = buildDesignProjectInfo(designEntity, repoDTO);
if (isDesignSyncRequired(dataEntity, designEntity, repoDTO, designProject)) {
  syncDesignProject(designEntity, designProject, repoDTO.getAccessToken(), "update");
} else {
  logger.debug(
      "syncDesignProject skipped, no design-related field changed, repoId:{}, projectId:{}",
      designEntity.getRepoId(),
      designEntity.getProjectId());
}

// syncDesignProject 内日志分支
} catch (FeignException e) {
  int status = e.status();
  if (status == 401 || status == 403 || status == 429) {
    logger.warn(
        "syncDesignProject auth/limit failed, repoId:{}, projectId:{}, type:{}, status:{}, msg:{}",
        repoId, projectId, type, status, abbreviate(sanitize(e.getMessage())));
  } else {
    logger.error(
        "syncDesignProject failed, repoId:{}, projectId:{}, type:{}, status:{}",
        repoId, projectId, type, status, e);
  }
} catch (Exception e) {
  logger.error(
      "syncDesignProject failed, repoId:{}, projectId:{}, type:{}",
      repoId, projectId, type, e);
}
```

### 2.5 验证与测试点

| 用例 | 预期 |
|---|---|
| 仅修改备注等非设计字段 | `isDesignSyncRequired` 返回 false，不调用 `designInterface.updateRope` |
| 修改 repoUrl / platform / repoName / repoLanguage / projectId / platformOwner / autoTriggerDesignScan 任一字段 | 返回 true，调用 `updateRope` |
| 勾选编辑 accessToken（含清空） | 返回 true，调用 `updateRope` |
| 项目名变化、projectId 不变 | 返回 true |
| `syncDesignProject` 遇 401/403/429 | 输出 WARN，含 repoId/projectId/type/status，不输出堆栈 |
| `syncDesignProject` 遇 500 或非 Feign 异常 | 输出 ERROR，含堆栈 |
| add 链路 | 仍无条件调用 `addRope` |

## 3. 类设计

| 类 / 方法 | 变更类型 | 说明 |
|---|---|---|
| `RepoServiceImpl#executePostUpdateActions` | 修改 | 调用 `syncDesignProject` 前增加门控；移除原先对 `updateEntity` 无条件回填 repoUrl/platform/projectId 的写法，改由合并实体承载 |
| `RepoServiceImpl#syncDesignProject` | 修改 | catch 拆分 `FeignException` / `Exception`，按状态分级并补充定位字段；新增 `feign.FeignException` import |
| `RepoServiceImpl#mergeDesignSyncEntity` | 新增（包级可见） | 以旧实体为底，用本次非 null 值覆盖，得到设计同步有效值实体 |
| `RepoServiceImpl#buildDesignProjectInfo` | 新增（包级可见） | 构造 `ProjectInfoEntity`，projectName 为空时回填库中项目名 |
| `RepoServiceImpl#isDesignSyncRequired` | 新增（包级可见） | 执行 2.2 的字段比较，返回是否需要调用 design |
| `DesignInterface` | 不变 | 内部 Feign 契约不变，addRope/updateRope 签名不变 |

方法使用包级可见（无修饰符）是为了让同包单测直接覆盖比较逻辑，避免反射；不改变 `RepoService` 接口。

## 4. 数据模型设计

不适用。本期不新增/修改表结构、字段、索引与缓存，仅调整内存中的比较与日志。

## 5. 性能设计

- 每次 update 增加一次内存字段比较，开销可忽略。
- 项目名比较需要一次 `projectInfoMapper.queryById(projectId)` 主键查询；仅当项目名相关判断需要时执行，单次主键查询成本低。
- 命中门控时直接跳过一次跨服务 Feign 调用（含序列化、网络与 design 侧处理），对 1 次/分钟的周期性调用是净收益。
- 不引入锁、缓存或异步线程，无并发行为变化。

## 6. API接口设计

不适用（对外接口不变）。

说明：update 链路调用 design 内部接口 `/project/update-repo` 时，payload 由「仅本次提交字段」改为「库中旧值 + 本次提交字段」的完整有效值，字段集合与含义不变，属于内部数据补全，不构成接口契约变更。

## 7. 安全设计

- 日志不输出 accessToken、加密令牌或请求体；仅输出 repoId、projectId、type、HTTP 状态码与截断后的响应摘要。
- `LogSanitizer.sanitize` 处理外部返回内容，防止 CRLF 日志注入。
- 不改变鉴权协议、令牌获取/解密流程与权限校验。
- 401/403/429 降为 WARN 不改变控制流：仍吞掉异常、不阻断仓库编辑主流程，与现状一致。
- 门控仅影响是否发起 design 调用，不影响仓库数据落库与用户可见结果。
