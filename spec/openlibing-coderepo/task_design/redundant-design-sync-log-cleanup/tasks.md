# tasks：清理冗余接口调用、异常日志

- 需求名称（逐字）：`【openlibing】SRE-清理冗余接口调用、异常日志`
- 关联 Issue：openlibing/openlibing-coderepo#336
- 开发分支：`fix-redundant-design-sync-log`（基于 `upstream/master`）
- 变更目录：`redundant-design-sync-log-cleanup`

## 1. 代码改造（RepoServiceImpl）

- [ ] 1.1 补充 `feign.FeignException` import（如项目未间接引入，确认依赖可用）
- [ ] 1.2 新增 `mergeDesignSyncEntity(RepoInfoEntity oldEntity, RepoInfoEntity updateEntity)`：以旧实体为底，用本次非 null 值覆盖 repoUrl、platform、repoName、repoLanguage、projectId、platformOwner、autoTriggerDesignScan
- [ ] 1.3 新增 `buildDesignProjectInfo(RepoInfoEntity designEntity, RepoDTO repoDTO)`：projectName 为空时用 `projectInfoMapper.queryById` 回填库中项目名
- [ ] 1.4 新增 `isDesignSyncRequired(...)`：按 design.md 2.2 比较字段，任一变化返回 true；`isEditAccessToken=true` 返回 true
- [ ] 1.5 修改 `executePostUpdateActions`：移除对 `updateEntity` 无条件回填 repoUrl/platform/projectId 的写法，改为合并实体 + 门控；跳过时输出 DEBUG 日志
- [ ] 1.6 修改 `syncDesignProject` catch：拆分 `FeignException` / `Exception`；401/403/429 → WARN（含 repoId/projectId/type/status/截断 message，经 `LogSanitizer`），其他 → ERROR（含堆栈）

## 2. 单元测试

- [ ] 2.1 仅修改非设计字段：`isDesignSyncRequired` 返回 false
- [ ] 2.2 逐字段变化（repoUrl / platform / repoName / repoLanguage / projectId / platformOwner / autoTriggerDesignScan）：返回 true
- [ ] 2.3 `isEditAccessToken=true`（含 accessToken 为空）：返回 true
- [ ] 2.4 项目名变化、projectId 不变：返回 true
- [ ] 2.5 合并逻辑：未提交字段回退旧值，已提交字段覆盖旧值
- [ ] 2.6 add 链路仍调用 `addRope`（回归）

## 3. 本地验证

- [ ] 3.1 `mvn -q -DskipTests compile` 编译通过
- [ ] 3.2 `mvn test -Dtest=RepoServiceImpl*Test` 相关单测通过
- [ ] 3.3 `pre-commit run --files <变更文件>` 全 Passed（spotless / checkstyle / spotbugs / pmd / gitleaks）
- [ ] 3.4 增量行覆盖率达标（业务仓 ≥80%，按 `gitcode-dev-quality` 口径实测）

## 4. 联调与证据

- [ ] 4.1 本地/测试环境：仅修改备注字段，确认不产生 design `update-repo` 调用
- [ ] 4.2 修改 repoUrl（或 platform）后，确认触发一次 design `update-repo` 调用
- [ ] 4.3 构造 401/429 响应，确认日志为 WARN 且含 repoId/projectId/type/status
- [ ] 4.4 构造 500 响应，确认日志为 ERROR 且含堆栈
- [ ] 4.5 add-repo 链路回归，确认 `add-repo` 调用仍正常

## 5. 收尾（用户触发）

- [ ] 5.1 用户本地自测通过后，按用户指令提交 commit
- [ ] 5.2 用户明确指令后创建业务 PR（标题含 FE 名称，关联 #336）
- [ ] 5.3 用户要求归档时，补 `design-review.html`/`tasks.md` 到 docs PR（Phase 5）
