# tasks：清理冗余接口调用、异常日志

- 需求名称（逐字）：`【openlibing】SRE-清理冗余接口调用、异常日志`
- 关联 Issue：openlibing/openlibing-coderepo#336；openlibing/openlibing-docs#224
- 开发分支：`fix-sig-sync-retry`（基于 `upstream/master`；旧分支 `fix-redundant-design-sync-log` 上的 #1 门控改动按终裁不再提交）
- 变更目录：`redundant-design-sync-log-cleanup`
- 本期范围：#11 SIG 同步子任务重试逻辑改造（2026-12-11 终裁唯一动代码项，仅重试部分）；其余 20 项不动代码（终态裁决记录见 proposal 第二节）

## 1. #11 确定性业务失败短路终态（RepoSyncTaskConsumer）

- [x] 1.1 新增私有静态判定 `isDeterministicBizFailure(task, cause)`：`subtaskType == REPO_IMPORT && cause instanceof IllegalStateException`（design.md 2.2）
- [x] 1.2 `handleFailure` 入口接入判定：命中 → 与「重试耗尽」完全一致的终态路径（`incrProgressQuietly(true)` → `markBatchTaskDoneQuietly(true)` → `logExhausted`），不递增 attempt、不投重试队列；未命中 → 原逻辑逐字不变（design.md 2.4）
- [x] 1.3 自查：不改动 `logExhausted` / `handleRateLimit` / `deferForProjectRateLimit` / 消费主流程 / `MAX_ATTEMPTS` / 队列拓扑 / 任何日志级别与文案（design.md 1.5 非目标）

## 2. #11 单元测试（RepoSyncTaskConsumerTest 增补）

- [x] 2.1 REPO_IMPORT + IllegalStateException：不投重试队列（verify never）、进度与批次按失败登记、终态 ERROR + exhausted 文案
- [x] 2.2 REPO_IMPORT + 其他 RuntimeException：原重试路径（attempt+1、投 delay10s、WARN 留痕）
- [x] 2.3 第一次网络异常 + 第二次 IllegalStateException：第二次即短路终态，不再投 delay60s
- [x] 2.4 attempt=2 第三次非确定性失败：原耗尽路径回归（进度/批次 failed + logExhausted）
- [x] 2.5 REPO_USER + IllegalStateException：判定不适用，维持原重试路径（INFO 留痕）
- [x] 2.6 RateLimitException：仍走项目熔断 + 不耗 attempt 的 60s 重投（回归）
- [x] 2.7 代次取消 / 空消息 / 慢任务告警等既有用例全部保持通过（回归）

## 3. 验证与收尾

- [x] 3.1 `mvn -q -DskipTests compile` 编译通过（2026-12-11）
- [x] 3.2 `mvn test -Dtest=RepoSyncTaskConsumerTest` 全部通过（25 用例全绿，2026-12-11）
- [x] 3.3 `pre-commit run --files <变更文件>` 全 Passed（2026-12-11 实测：spotless/checkstyle/spotbugs/PMD/gitleaks 全钩子通过，最终态连续两次运行稳定 Passed）
- [x] 3.4 增量行覆盖率达标（全量 clean test 2486 用例全绿；本地脚本 --ignore-absent 6/6 行 100%，CI 同口径 diff-cover 对 upstream/master 100%（0 missing），2026-12-11 实测）
- [ ] 3.5 联调：构造 SIG 录入确定性失败（如仓库别名冲突），确认单次执行即终态、无 10s/60s 重投、终态 error 留痕；构造瞬时异常确认重试自愈不受影响（本地无 RabbitMQ/Redis/DB 中间件环境，2026-12-11 判定不可行；场景并入 3.7 用户自测覆盖验证）
- [x] 3.6 本地预检视（多子代理并发、连续多轮至收敛，末轮零新增意见）（2026-12-11 收敛：5 轮 4 视角，新意见 5→4→2→1→0，末轮零新增；台账 12 条全部处置闭环——10 条修复、2 条驳回（REPO_IMPORT+RateLimitException 组合：类型不相交且 catch 顺序编译器强制；Quietly 组合：既有用例已覆盖方法级静默语义且设计未列该测试点）；配套单类 25 用例全绿 + pre-commit 全钩子 Passed）
- [ ] 3.7 用户自测通过后提交 commit、创建业务 PR（标题含 FE 名称，关联 #336 / docs #224）
- [ ] 3.8 合入后观察 APM：`retry exhausted` 类 error 条数不变（终裁口径），按 traceId 检索单条失败不再出现 attempt=2/3 重复消费；#349 / #347 修复合入后对应类别另行清零

## 4. 闭环陪跑记录（不动代码，非实现步骤）

- #3 → bug issue openlibing/openlibing-coderepo#349（负责人待指定，防撞车提醒）
- #13 → bug issue openlibing/openlibing-coderepo#347（专人修复中）
- #1 → 不修复 · 备注：设计服务侧将 `/project/add-repo`、`/project/update-repo` 加入 JWT 白名单后自愈
- 其余 17 项 → 标记清除（终态裁决记录见 proposal 第二节；APM 巡检复发再逐项重开）
