# tasks：清理冗余接口调用、异常日志

- 需求名称（逐字）：`【openlibing】SRE-清理冗余接口调用、异常日志`
- 关联 Issue：openlibing/openlibing-coderepo#336；openlibing/openlibing-docs#224
- 开发分支：`fix-redundant-design-sync-log`（基于 `upstream/master`）
- 变更目录：`redundant-design-sync-log-cleanup`
- 本期范围：第一批（P0：#1 #3 #13）；P1/P2 见第 6 节概要

## 1. #1 设计同步门控与日志分级（RepoServiceImpl）

- [ ] 1.1 补充 `feign.FeignException` import（确认依赖可用）
- [ ] 1.2 新增 `mergeDesignSyncEntity(dataEntity, updateEntity)`：按 design.md 2.1.2 语义合并——可清空字段（repoUrl/repoName/repoLanguage/platformOwner/projectName）null/空串视为清空；不可清空字段（platform/projectId/autoTriggerDesignScan）null 回退旧值
- [ ] 1.3 新增 `isDesignSyncRequired(dataEntity, designEntity, repoDTO, projectInfo)`：第 4 参为旧项目实体（可为 null）；projectName 旧值取 `dataEntity.projectName`（repo 表保存名），新值取有效项目名；projectInfo 为 null 时项目名按未变化处理
- [ ] 1.4 新增 `buildDesignProjectInfo(designEntity, repoDTO, projectInfo)`：复用传入 projectInfo（不再查询）；projectName 为空且 projectInfo 非 null 时回填
- [ ] 1.5 修改 `executePostUpdateActions`：项目查询唯一一次（`designEntity.projectId == null` 时跳过查询），结果显式传给 1.3/1.4；门控跳过时输出 DEBUG（含 repoId/projectId）
- [ ] 1.6 修改 `syncDesignProject` catch：拆分 `FeignException` / `Exception`；401/403/429 → WARN（repoId/projectId/type/status/截断 message 经 `LogSanitizer`），其他 → ERROR（含堆栈）

## 2. #1 单元测试（RepoServiceImplDesignSyncTest）

- [ ] 2.1 仅修改非设计字段：`isDesignSyncRequired` 返回 false
- [ ] 2.2 逐字段变化（8 个设计相关字段）：返回 true
- [ ] 2.3 可清空字段提交 null / 空串：视为清空，返回 true 且 payload 该字段为空
- [ ] 2.4 不可清空字段提交 null：回退旧值，其余不变时不触发
- [ ] 2.5 `isEditAccessToken=true`（含 accessToken 为空）：返回 true
- [ ] 2.6 项目名变化（repo 表旧名 ≠ 有效新名）、projectId 不变：返回 true
- [ ] 2.7 projectId 为 null / `queryById` 返回 null：不抛异常，项目名按未变化处理
- [ ] 2.8 合并逻辑：未提交字段回退旧值，已提交字段覆盖旧值
- [ ] 2.9 项目查询次数：单次 update 至多一次 `queryById`（verify mock 次数）
- [ ] 2.10 add 链路仍调用 `addRope`（回归）

## 3. #3 通知配置事件坐标兜底（NotifyConfigEventHandler）

- [ ] 3.1 `getAccessToken` 查询改为 `repoCoordinateResolver.resolveByCoordinate`（对齐 MergeRequestEventHandler 实现），命中后逻辑不变
- [ ] 3.2 未命中（含事件缺坐标）：降 WARN，复用既有 3 分钟/仓 Redis 限流键去重，行为（返回 null）与原 miss 一致
- [ ] 3.3 单测：URL 域名差异 / `.git` 后缀差异命中；真未接入仓 WARN 去重（同仓两次仅一条）

## 4. #13 令牌过期时间格式统一（XxlJobHandler / RepoInfoMapper）

- [ ] 4.1 `XxlJobHandler` token 保存处归一化：Github 响应头原串 / GitCode ISO_INSTANT → `yyyy-MM-dd HH:mm:ss`（UTC）；解析失败置 null + WARN（仅 repo 标识）
- [ ] 4.2 `RepoInfoMapper.xml` TokenChange UPDATE 加格式白名单（正则校验 + `STR_TO_DATE`），脏格式行跳过并输出跳过计数 WARN
- [ ] 4.3 存量清洗 SQL（一次性 UPDATE，两种历史格式归一化），随发布执行并留存执行记录
- [ ] 4.4 单测：两种格式归一化；白名单跳过脏行不抛 1292；统一格式行可正常置 `token_status='invalid'`

## 5. 验证与收尾

- [ ] 5.1 `mvn -q -DskipTests compile` 编译通过
- [ ] 5.2 `mvn test -Dtest=RepoServiceImpl*Test,NotifyConfigEventHandler*Test,XxlJobHandler*Test` 相关单测通过
- [ ] 5.3 `pre-commit run --files <变更文件>` 全 Passed（spotless / checkstyle / spotbugs / pmd / gitleaks）
- [ ] 5.4 增量行覆盖率达标（业务仓 ≥80%，按 `gitcode-dev-quality` 口径实测）
- [ ] 5.5 联调：仅改备注字段不产生 design `update-repo` 调用；改 repoUrl 触发一次调用；构造 401/429 确认 WARN 分级；webhook 域名差异场景命中；TokenChange 任务无 1292
- [ ] 5.6 用户本地自测通过后按指令提交 commit、创建业务 PR（标题含 FE 名称，关联 #336 / docs #224）
- [ ] 5.7 合入后观察 APM：`syncDesignProject 401` / `NotifyConfigEventHandler No repoInfo found` / `TokenChange SQL 1292` 三类清零

## 6. 后续批次概要（不在本期）

- 第二批（P1，21,373 条）：#2 global token 令牌桶/池化 + 限流降 warn；#4 外部仓 miss 降 warn；#5 Gitee 404 降 warn + 仓库级 token 配置；#6 `fetchRepoDetail` 补状态码；#7 ubmc 418 先清缓存重试一次；#10/#17/#18/#20/#21 GlobalExceptionHandler 兜底按业务映射分级（一次清 5 项 419 条）
- 第三批（P2，1,840 条）：#8/#9 宽 catch 拆分补状态码；#11 SIG 确定性失败终态化不空转重试；#12 webhook body 脱敏留痕；#14 降 warn + 计数摘要；#15 批次分片/动态等待窗口；#16 与 #15 合并留痕；#19 豁免观察
