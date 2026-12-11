# design：清理冗余接口调用、异常日志

- 需求名称（逐字）：`【openlibing】SRE-清理冗余接口调用、异常日志`
- 目标仓：`openlibing/openlibing-coderepo`
- 关联 Issue：openlibing/openlibing-coderepo#336（原始需求）；openlibing/openlibing-docs#224（本仓设计归档）
- 变更目录：`redundant-design-sync-log-cleanup`
- 源码行号基线：git `a6963d00`（实施分支 fix-sig-sync-retry 基于的 `upstream/master`；分析报告与初稿核对基线为 6e5acbc，行号漂移已按 a6963d00 重核，方法名与异常文案定位规则不变）
- 需求依据：APM 近 7 天（2026-12-02 ~ 12-09）21 类 error 日志 54,202 条的清理分析报告；2026-12-11 用户终裁：本期唯一动代码项为 **#11（仅重试逻辑）**，其余 20 项不动代码（终态裁决记录见 proposal 第二节）

## 1. 方案设计

### 1.1 目标

1. **#11（本期唯一实施项）**：REPO_IMPORT（SIG 仓库录入）子任务的确定性业务失败不再空转重试——单次失败直接进终态（进度/批次按失败登记 + 终态 error 日志），消除每次失败 3 次执行与 10s/60s 两次延迟重投（对应 APM `retry exhausted` 350 条）。
2. **闭环陪跑（不动代码）**：#3 bug 转 issue #349、#13 bug 专人修复（#347）、#1 设计服务白名单责任备注、其余 17 项标记清除——记录于 proposal 终态裁决记录，无代码变更。

### 1.2 现状与证据

链路：XxlJob / SIG 同步发布批次 → RabbitMQ 子任务队列 → `RepoSyncTaskConsumer`（消费并发 4，onMessage :78）→ `RepoSyncSubtaskExecutor` 按 subtaskType 分派（REPO_IMPORT → `importSigRepoForTask`，:57-60）。REPO_IMPORT 消息唯一生产入口为 RepoServiceImpl.java:4592-4603（`importTask.setByJob(byJob)` :4601，byJob 取自同步触发参数，定时/手动两类）。

> **基线切换说明（2026-12-11）**：初稿与 PR #1520 检视修正（1100705d）的抛点证据按 6e5acbc 核对；实施分支基于 a6963d00，同步模块行号有漂移但抛点结构不变（仍为两条分支各一处），下表行号已按 a6963d00 重核。另按新基线取证发现 DataResult 非 ok 混入少量平台瞬时成分（见本节末段），已随实施一并裁决。

| 现状                                                                                                                                                                                                                                                                                           | 证据                                                                                                                                                                                                                                    |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| SIG 仓库录入业务失败抛 `IllegalStateException`，两条分支均会抛且同属确定性失败（入库返回非 ok：仓库已存在双写竞态、参数非法、别名冲突等，重试必败同因）：非 byJob 分支 `addRepoInfo` 非 ok 抛「sig 仓库录入失败」；byJob 分支低层入库 `createAndSaveRepoInfo` 非 ok 抛「sig 仓库低层入库失败」 | RepoServiceImpl.java:5413（`importSigRepoForTask` :5354 的非 byJob 分支）；RepoServiceImpl.java:4713（`importSigRepoByJob` :4705 内，由消费侧 :5401-5408 byJob 分支调用）。6e5acbc 基线同位置为 :4836 / :4183                           |
| 消费侧对全部异常无差别计数重试：`handleFailure` 中 `attempt+1`，未达 `MAX_ATTEMPTS=3` 即重投延迟队列（第一次 10s、第二次 60s），耗尽后才按失败终态登记并打终态 error                                                                                                                           | RepoSyncTaskConsumer.java:235-280（handleFailure）、:49（MAX_ATTEMPTS）、:301-315（logExhausted，非 REPO_USER 子任务打 ERROR）；RepoSyncTaskProducer.java:46/:49（delay10s / delay60s 队列声明）、:118（sendToRetryQueue 按档位选队列） |
| APM 近 7 天 `retry exhausted` 350 条，即约 350 次确定性失败各空转 2 次重投、累计约 700 次无效消费与 10s+60s 延迟等待                                                                                                                                                                           | 分析报告 §4 G4、APM app_id 3811053                                                                                                                                                                                                      |

判定可靠性的边界证据（`importSigRepoForTask` / `importSigRepoByJob` 全路径核对，基线 `a6963d00`）：

- `RepoServiceImpl` 全文 `IllegalStateException` 抛点共 3 处，逐一判定：:5413（非 byJob 分支 `addRepoInfo` 非 ok）与 :4713（`importSigRepoByJob` 低层入库 `createAndSaveRepoInfo` 非 ok）均在 REPO_IMPORT 消费链路内且同为确定性业务失败——一并纳入判定范围，既有 `instanceof` 判定天然同时覆盖两处、口径无需调整；:4812（`buildSigRepoUrl` default「不支持的功能平台」）仅被 `syncSigRepos`（公有入口 :4346 / 私有实现 :4350）的 SIG 全集快照与导入消息发布循环调用（调用点 :4466/:4514/:4579），不在消费链路内、异常不会进入 handleFailure，不纳入。
- byJob=true 真实存在：`XxlJobHandler.java:795` 置 `taskTemplate.setByJob(true)`（注释明示「byJob=true 使消费端录入走低层入库」），经 `RepoSyncTaskProducer.java:84` 透传进模板消息、`RepoServiceImpl.java:4243`（同步模板）与 :4601（SIG 录入消息）透传，消费侧 :5401-5408 走低层入库分支。
- 其余失败点均不抛 `IllegalStateException`：非法坐标直接 return（:5363-5368，error 留痕后跳过）；幂等命中（URL 全串或坐标兜底）直接 return（:5374-5378）；byJob 分支低层入库命中已存在时幂等跳过（`importSigRepoByJob` :4706-4707 返回 false → :5404-5408 INFO 留痕后 return）；平台详情补齐失败降级 `orElse(null)` 不抛（:5386-5398）；低层入库后异步分支提交失败仅记 error 不抛（:4726-4727）。
- 未被软化的 `RateLimitException` 在消费入口已单独 catch（:148-151 → handleRateLimit），不进入 handleFailure，不受本改动影响。

瞬时成分与用户裁决（2026-12-11，a6963d00 取证）：

- `createAndSaveRepoInfo` 前置 `checkRepoAccess`（:2257-2266，命中即返回 `DataResult.failureMessage`）。平台侧瞬时故障会被软化为用户可读提示后按非 ok 返回，最终在消费路径上以 ISE 形态到达 `handleFailure`：
  - 平台 429：`fetchRepoDetailWithRetry` 内部退避 3 次仍 429 时主动上抛 `RateLimitException`（:7393），被 `checkRepoAccess` catch（:6805/:6826/:6847）转为 `manualRateLimitHint`（:6860，「平台接口限流，请稍后重试」；该软化在 6e5acbc 已存在）→ DataResult 非 ok → ISE。
  - 平台 5xx / 未获得响应：`isTransientServerFailure` → `transientFailureHint`（:6872，调用点 :7201/:7419/:7554，**a6963d00 新增**）；GitHub 403 secondary rate limit 同样软化（:7546）→ DataResult 非 ok → ISE。
- **裁决（2026-12-11 用户口径）**：接受瞬时尾巴按当轮终态处理，判定不细分。理由：SIG 同步是周期任务，当轮终态失败的仓库未入库，下轮周期重新发现并重发 REPO_IMPORT 消息（幂等查库不命中）自愈；瞬时成分须先穿透 `fetchRepoDetailWithRetry` 的 3 次内部退避才可能到达软化点，实际占比极小，为它在消费侧细分判定条件的复杂度不划算。判定保持「子任务类型 + 异常类型」两条件不变，`RepoServiceImpl` 软化链路一律不动（守住终裁「仅动重试逻辑」边界）。

### 1.3 方案

`RepoSyncTaskConsumer#handleFailure` 入口增加确定性业务失败判定：**REPO_IMPORT 子任务 && 异常为 `IllegalStateException`** → 直接复用与「重试耗尽」完全一致的终态路径（`incrProgressQuietly(task, true)` → `markBatchTaskDoneQuietly(batchId, true)` → `logExhausted`），不递增 attempt、不投递重试队列。判定未命中时原逻辑逐字不变。日志级别、文案、告警标识一律不动。

### 1.4 取舍与备选方案

| 方案                                                                        | 结论   | 原因                                                                                            |
| --------------------------------------------------------------------------- | ------ | ----------------------------------------------------------------------------------------------- |
| 消费侧按异常类型判定（REPO_IMPORT && instanceof IllegalStateException）     | 采用   | 改动收敛在重试决策点单方法内；REPO_IMPORT 链路该异常来源收敛（1.2）；不动生产者 / 执行器 / 日志 |
| 按异常消息前缀（"sig 仓库录入失败"）判定                                    | 不采用 | 字符串耦合，文案调整即失效；类型判定已够用                                                      |
| 新增专用异常类型（如 DeterministicBizException）并改 RepoServiceImpl 抛出点 | 不采用 | 语义最清晰但改动跨类，超出终裁「仅对重试部分动」的最小口径；列为长期改进建议                    |
| 全部子任务类型通用判定                                                      | 不采用 | 证据链仅覆盖 REPO_IMPORT；REPO_USER 等子任务失败语义未取证，保守限定，业务评审后再扩展          |
| 降低终态日志级别（error → warn）以清零 APM                                  | 不采用 | 终裁明确日志级别一律不动、终态仍打 error；error 条数不降，收益是消除空转                        |

### 1.5 非目标

- 其余 20 项（#1 #2 #3 #4~#10 #12~#21）一律不动代码、业务逻辑（终态裁决记录见 proposal 第二节）。
- 不修改 `MAX_ATTEMPTS=3`、延迟队列拓扑（delay10s / delay60s）、消费并发、批次/进度 Redis 计数结构。
- 不修改 `importSigRepoForTask` 及 SIG 录入业务逻辑；不修改 REPO_USER / 限流 / 代次取消等消费路径。
- 不修改任何日志级别、文案与告警标识（终态仍按现状打 error）。

## 2. 实现逻辑设计

### 2.1 现链路与新链路

```text
现链路（确定性业务失败仍空转）：
execute → executor(REPO_IMPORT) → importSigRepoForTask
  →（非 byJob）addRepoInfo 非 ok /（byJob）importSigRepoByJob 低层入库非 ok
  → IllegalStateException → 兜底 catch → handleFailure
  → attempt=1 <3 → 重投 delay10s（10s）→ 再次执行 → 必败同因
  → attempt=2 <3 → 重投 delay60s（60s）→ 再次执行 → 必败同因
  → attempt=3 ≥3 → 终态：进度/批次 failed 登记 + logExhausted(ERROR)

新链路（仅对确定性失败短路，其余逐字不变）：
execute → executor(REPO_IMPORT) → … → IllegalStateException → handleFailure
  → isDeterministicBizFailure(task, cause) == true
  → 直接终态：进度/批次 failed 登记 + logExhausted(ERROR)   // 与耗尽终态完全一致
```

### 2.2 判定规则

```java
private static boolean isDeterministicBizFailure(RepoSyncTaskMessage task, Exception cause) {
  return task.getSubtaskType() == RepoSyncSubtaskType.REPO_IMPORT
      && cause instanceof IllegalStateException;
}
```

- **子任务类型限定 REPO_IMPORT**：证据链（1.2）仅覆盖 SIG 仓库录入；REPO_USER 等其他子任务抛 IllegalStateException 时维持原重试路径（保守口径，业务评审后可扩展）。
- **异常类型取 IllegalStateException**：REPO_IMPORT 消费链路内该异常抛点收敛为两处确定性业务失败——非 byJob 分支 RepoServiceImpl.java:5413（`addRepoInfo` 非 ok）与 byJob 分支 :4713（`importSigRepoByJob` 低层入库 `createAndSaveRepoInfo` 非 ok），两处重试均必败同因，既有 `instanceof` 判定天然同时覆盖；`buildSigRepoUrl` :4812 仅在发布侧、不在消费链路（见 1.2）。含少量被访问权校验软化为 ISE 的平台瞬时成分（429/5xx，详见 1.2），2026-12-11 已裁决按当轮终态处理、下轮 SIG 周期自愈。
- **每次失败独立判定**：若第一次失败为非确定性（网络异常，正常重试）、第二次转为 IllegalStateException，则在第二次失败时短路进终态——判定天然覆盖。

### 2.3 终态登记与日志口径（一律不动）

- 终态登记与「重试耗尽」完全一致：`incrProgressQuietly(task, true)` → `markBatchTaskDoneQuietly(task.getBatchId(), true)`（先推进进度、再登记批次完成数，保持既有顺序约束）→ `logExhausted(task, cause)`。
- 终态日志复用 `logExhausted` 原方法：非 REPO_USER 子任务仍打 `ERROR + SyncLogTag.ERROR + "exhausted {} attempts"`，级别、文案、告警标识不变——error 条数不因本改动下降（终裁口径）。
- attempt 不递增：消息直接按终态登记后丢弃，无后续消费，attempt 字段无需更新（日志 describe 中 attempt 保持原值，与「exhausted 3 attempts」文案存在表述差异，列业务评审确认点，见 2.6）。

### 2.4 关键伪代码

```java
private void handleFailure(RepoSyncTaskMessage task, Exception cause) {
  if (isDeterministicBizFailure(task, cause)) {
    // 确定性业务失败：重试必败同因，直接按失败终态登记（与重试耗尽路径完全一致），
    // 不递增 attempt、不投递延迟重试队列；终态日志仍走 logExhausted（级别/文案不变）
    incrProgressQuietly(task, true);
    markBatchTaskDoneQuietly(task.getBatchId(), true);
    logExhausted(task, cause);
    return;
  }
  // —— 以下原逻辑逐字不变 ——
  int failedAttempts = task.getAttempt() + 1;
  …
}
```

### 2.5 验证与测试点

| 用例                                                      | 预期                                                                                              |
| --------------------------------------------------------- | ------------------------------------------------------------------------------------------------- |
| REPO_IMPORT 子任务抛 IllegalStateException                | 不投递重试队列（never sendToRetryQueue）；进度与批次按失败登记；终态日志为 ERROR + exhausted 文案 |
| REPO_IMPORT 子任务抛其他 RuntimeException（模拟网络异常） | 原重试行为：attempt+1、投 delay10s 队列、WARN 留痕                                                |
| 第一次网络异常 + 第二次 IllegalStateException             | 第二次失败即短路进终态，不再投 delay60s 队列                                                      |
| attempt=2 的第三次非确定性失败                            | 原耗尽路径回归：进度/批次 failed 登记 + logExhausted                                              |
| REPO_USER 子任务抛 IllegalStateException                  | 判定不适用，维持原重试路径（INFO 留痕）                                                           |
| RateLimitException                                        | 仍走 handleRateLimit：项目熔断 + 不耗 attempt 的 60s 重投，不受影响                               |
| 代次取消 / 空消息 / 慢任务告警等既有路径                  | 行为不变（回归）                                                                                  |

### 2.6 业务评审确认点（已裁决闭环）

1. `instanceof IllegalStateException` 在 REPO_IMPORT 链路的收敛性：**已重核并裁决（2026-12-11）**。初稿按 6e5acbc 非 byJob 分支核对为唯一抛点，经 PR #1520 检视意见（1100705d）修正为两分支两抛点（6e5acbc :4836/:4183）；实施基线 a6963d00 重核为 :5413/:4713，第 3 处 :4812（`buildSigRepoUrl`）仅在发布侧（1.2 已列）。另发现 DataResult 非 ok 混入平台瞬时成分（429 → `manualRateLimitHint`、5xx → `transientFailureHint`，详见 1.2）。用户裁决：判定不细分，接受瞬时尾巴按当轮终态处理、下轮 SIG 周期自愈；`RepoServiceImpl` 软化链路一律不动（守住「仅动重试逻辑」终裁边界）。
2. 终态复用 `exhausted 3 attempts` 文案但实际仅执行 1 次：**维持不动**（不动文案为终裁硬口径），表述差异留痕于本节，不再另行微调。

## 3. 类设计

| 类 / 方法                                                              | 变更类型         | 说明                                                                             |
| ---------------------------------------------------------------------- | ---------------- | -------------------------------------------------------------------------------- |
| `RepoSyncTaskConsumer#handleFailure`                                   | 修改             | 入口新增确定性失败短路分支；其余逻辑逐字不变                                     |
| `RepoSyncTaskConsumer#isDeterministicBizFailure`                       | 新增（私有静态） | 判定：REPO_IMPORT && instanceof IllegalStateException                            |
| `RepoSyncTaskConsumer` 其余方法                                        | 不变             | logExhausted / handleRateLimit / deferForProjectRateLimit / 消费主流程等一律不动 |
| `RepoSyncTaskProducer` / `RepoSyncSubtaskExecutor` / `RepoServiceImpl` | 不变             | 重试队列拓扑、SIG 录入业务逻辑均不动                                             |

## 4. 数据模型设计

不适用。无表结构、字段、索引、缓存与 MQ 消息结构变更：判定仅消费既有 `RepoSyncTaskMessage` 字段（subtaskType、attempt、projectId、batchId），不新增消息字段；进度/批次 Redis 计数沿用既有结构，终态登记路径与耗尽路径相同。

## 5. 性能设计

- 确定性失败从 3 次执行收敛为 1 次：每条消除 2 次无效消费（网络/DB/平台调用）与 10s+60s 延迟等待；近 7 天 350 条 → 约省 700 次无效执行。批次整体完成时间相应缩短（待完成数提前归零）。
- 判定开销为一次枚举比较 + 一次 instanceof，可忽略；不引入锁、缓存、新线程与远程调用。
- 非确定性失败重试节奏不变（10s/60s 双延迟），瞬时故障自愈能力不受影响；消费并发 4 不变。

## 6. API 接口设计

不适用。无对外接口（HTTP / Feign / MQ 消息契约）变更：消费入口方法签名不变，REPO_IMPORT 消息生产与投递拓扑不变，仅消费侧失败处置顺序内部调整。

## 7. 安全设计

- 不新增任何日志输出、字段或外部调用；终态日志复用既有 `logExhausted`，其内容（describe 含 traceId / instance / projectId / repoId / type / attempt）为既有字段，不含令牌与敏感信息。
- 判定仅依赖消息内既有字段（subtaskType）与异常类型，不引入新的输入面，无注入面。
- 不改变代次校验、限流熔断、幂等与权限逻辑；确定性失败提前终态不改变消息生命周期（任一失败分支均由容器 ack 后丢弃或重投，无重放风险差异）。
