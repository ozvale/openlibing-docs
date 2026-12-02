# 代码仓 Tag 管理能力 — 后端实现任务

> FE 需求名称：【openLiBing-coderepo】代码仓管理新增 Tag 管理能力
> 实现范围：仅 `openlibing-coderepo`；前端页面由前端负责人依据 `design.md`、`design-review.html` 的“页面效果演示”模式和 API 契约另行实现。

## 进度：0/17 complete

## Task 1：数据模型与 Liquibase

- [ ] 新增 `repo_tag` 表 changeSet 和 rollback：雪花主键、`repo_id + tag_name` 唯一约束、创建时间分页索引，字段长度与空值口径遵循 `design.md`。
- [ ] 将新 changeSet 纳入 `src/main/resources/db/changelog/db.changelog.xml`。
- [ ] 增加 Liquibase 迁移测试，验证重复执行安全、唯一约束和 rollback。

## Task 2：Tag 领域对象

- [ ] 新增 `RepoTagInfoEntity`、`RepoTagDTO/VO`、`QueryProjectTagDTO`、`TagSyncResultDTO`。
- [ ] ID 出入参使用字符串；`pageSize <= 100`；排序方向使用枚举白名单。
- [ ] 对 Tag 名称、Commit SHA、说明、创建人设置长度上限并拒绝非法控制字符。

## Task 3：Mapper 与查询契约

- [ ] 新增 `RepoTagInfoMapper` 与 XML：批量 upsert、按仓删除差集、按唯一键幂等删除、权限范围内分页查询和 count。
- [ ] 查询使用稳定排序：`platform_create_time IS NULL`、`platform_create_time`、`id`；空值始终置底。
- [ ] 为列表和导出复用同一条件构造，避免权限和筛选口径漂移。

## Task 4：三平台 Tag API 适配

- [ ] 定义统一 `RepoTagPlatformAdapter` 契约和标准化模型。
- [ ] 实现 GitCode、Gitee、GitHub Tag 分页拉取与详情补全；明确附注/轻量 Tag 判定和字段回退边界。
- [ ] 覆盖分页终止、重复记录、空响应、限流、超时、5xx 和异常字段。

## Task 5：全量同步核心服务

- [ ] 新增 `RepoTagSyncService`：解析服务端令牌、完整拉取、内存去重、批量 upsert、成功后差集删除。
- [ ] 同仓并发同步复用现有分布式任务/锁语义；重复触发返回正在处理中或复用任务，不并行写同一仓。
- [ ] 单仓失败隔离，返回成功数、失败数和脱敏失败摘要；日志包含 traceId、repoId、平台，不记录令牌。

## Task 6：项目维度列表接口

- [ ] 新增 `POST /repo/tag/list`，由网关注入 `userId`。
- [ ] 复用现有项目/仓库权限解析，生成可访问 `repoIds`，同一范围用于列表和 count。
- [ ] 支持平台、代码仓、Tag 名称、创建人组合筛选，增加分页上限、排序白名单、空值置底和统一无权限/不存在错误口径测试。
- [ ] 新增 `POST /repo/tag/filter-meta`：白名单维度 `platform/repoId/platformCreateBy`，按需返回 `value/label/count` 和 `truncated`；当前维度排除自身已选值，其他筛选条件参与计数。
- [ ] Mapper 使用 SQL `GROUP BY + LIMIT` 查询候选项和数量，创建人排除空值，单维度最多 100 项；验证授权范围与列表一致、组合筛选计数、截断和稳定排序。

## Task 7：手动同步接口

- [ ] 新增 `POST /project-repo/sync-repo-tag`，支持项目范围及可选指定仓库范围。
- [ ] 使用独立写权限锚点，不复用 Tag 查询权限；校验所有目标仓库均在用户可操作范围内。
- [ ] 返回全成功、部分成功、全部失败三类摘要；不得回显令牌或平台原始敏感异常。

## Task 8：Webhook 增量同步

- [ ] 扩展 GitCode/Gitee Push 事件处理：识别 `refs/tags/`，新增/移动时查询平台详情后 upsert，删除时幂等删除。
- [ ] 扩展 GitHub `create/delete` 处理：仅处理 `ref_type=tag`，与分支处理逻辑隔离。
- [ ] 对同一远端仓库匹配到的全部 `repo_info` 逐条处理并按 repoId 去重；单行失败不阻断其余记录。
- [ ] 增加重投、乱序、同名强制移动、不同域名同仓坐标、多项目重复录入测试。

## Task 9：Webhook 订阅补齐

- [ ] GitCode/Gitee 新建 webhook 时启用 Tag push 事件；GitHub 维持并核对 `create/delete` 事件订阅。
- [ ] 扩展 `refreshWebhookHandler`，对存量 webhook 原地 PATCH 补齐 Tag 事件，保留原 URL、密钥和其他订阅。
- [ ] 保持 beta/local 跳过策略与现有行为一致，记录各环境运维配置要求。

## Task 10：定时全量对账

- [ ] 在现有同步任务编排中增加 Tag 全量同步子任务，或新增职责单一的 xxl-job handler（实现前按现有任务耗时与失败语义二选一）。
- [ ] 保证多实例只执行一次、单仓失败隔离、重试幂等，并设置单次仓库批量与平台请求并发上限。
- [ ] 增加空目标、部分失败、任务重试和完整拉取失败不差集删除测试。

## Task 11：Tag 导出

- [ ] 新增 `POST /repo/tag/export`，复用列表筛选、排序、授权范围。
- [ ] 使用现有流式 Excel 底座，列顺序与原型一致；文本字段做公式注入转义。
- [ ] 设置导出条数上限，超限明确失败，不静默截断；增加有值、空值、恶意公式前缀和越权测试。

## Task 12：权限与菜单数据

- [ ] 在 `openlibing-framework` 的 `menu_url_info` 交付清单中登记 Tag 列表、筛选元数据、导出、手动同步接口；查询/筛选元数据/导出为读权限，同步为写权限。
- [ ] 核对 gateway 现有 `/openlibing-coderepo/**` 路由、CSRF 和 `userId` 注入无需代码调整。
- [ ] 验证低权限角色可查询但不能同步、高权限角色按范围同步、跨项目 repoId 被拒绝。

## Task 13：性能与容量验证

- [ ] 对分页 SQL 执行 `EXPLAIN`，确认仓库范围和创建时间索引生效；记录 `%tagName%` 模糊搜索不能使用普通 B-Tree 的预期。
- [ ] 使用多仓/大量 Tag 数据验证分页稳定性、全量同步内存峰值、批量 upsert 大小和平台限流退避。
- [ ] 确认 coderepo HPA 最大 4 副本条件下，平台请求并发和任务队列不会无限放大。

## Task 14：后端测试

- [ ] 按 TDD 补齐 Mapper、Service、Controller、三平台适配、Webhook、xxl-job、导出测试。
- [ ] 覆盖 `proposal.md` 全部验收标准和 `design.md` 的异常矩阵。
- [ ] 行为变化代码增量行覆盖率实测不低于 80%。

## Task 15：本地质量闸门

- [ ] 运行受影响单元测试和全量构建。
- [ ] 对全部变更文件运行 `pre-commit run --files ...` 至全部 Passed。
- [ ] 按 Java `coding-standards` 自检，并完成多轮本地预检视至末轮零新增意见。

## Task 16：本地联调

- [ ] 按 `local-env/verify/tag-management-selftest.md` 对 GitCode、Gitee、GitHub 各执行附注 Tag、轻量 Tag、新建、删除、移动、手动/定时兜底场景。
- [ ] 核验列表、count、筛选元数据、导出和权限范围一致；保存截图、请求响应和日志证据路径。

## Task 17：交付前覆盖度比对

- [ ] 逐条比对 `proposal.md`、`design.md`、`design-review.html`、`tasks.md`，并分别检查 `design-review.html` 的页面原型与设计串讲职责，输出「设计点｜来源文档｜是否覆盖｜实现证据｜未覆盖原因」。
- [ ] 如实现偏离方案，先更新全部受影响 SPEC 并重新串讲确认，再交用户自测。
