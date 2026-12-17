# design — cancel 终态识别、merge 归一成功与 msgId 精查

## 1. 方案概述

不改后端、不新增输入，插件侧补齐三件事：

1. **终态集合补齐**：`cancel` 纳入终态判定（**大小写不敏感**：字典只存大写，判定前统一 `toUpperCase()`），首轮即结束轮询。
2. **merge 归一为成功**：仅当①触发事件为 merge、②终态记录可归属本次运行（有 msgId 且未降级）、③非明确 ABORT 时，终态归一为 `SUCCESS`（PR 已合入、按设计无需同步），打 SC-SUCC、步骤成功；其余 `cancel` 一律保持 CANCEL 并判失败（fail-closed）。
3. **查询携带 msgId**：触发成功后把 `trigger.msgId` 透传到 `pipelineInfo` 请求体；无 msgId 时请求体与旧版逐字一致。

`cancel + ABORT`（黄区手动中止）保留 `CANCEL` 语义：打 SC-FAIL、步骤失败。

## 2. 逻辑概述

```text
事件 → 组装触发请求 → APIG trigger → 得到 msgId
                                   ├─ 非空 → 注入 queryFn（后端按唯一键精查）
                                   └─ 空   → 不写请求体（旧行为）
                                   ↓
                   Poller.run(queryFn)  ── 终态额外回传 finalPipelineStatus（展示 + 排除明确 ABORT）
                                   ↓
        analyzeStatus(status, pipelineStatus, failReason)
            ├─ isFinal=false → 继续轮询（写 RUNNING 标签）
            └─ isFinal=true  → 结束轮询
                                   ↓
              终态归一：事件=merge + 记录可归属本次运行 + 非明确 ABORT → SUCCESS
                        （任一不满足 → 保持 CANCEL 判失败）
                                   ↓
        标签（SUCCESS / FAILURE） → 输出 → 退出码（未归一的 CANCEL 判失败）
```

## 3. 处理步骤

1. **`status-analyzer.ts`**
   - `FINAL_STATUSES` 收敛为纯大写（`SUCCESS/FAILURE/TIMEOUT/CANCEL`），`isStatusFinal` 统一 `toUpperCase()`；
   - cancel 展示文案改由常量 `CANCEL_ABORT_TEXT` / `CANCEL_NEUTRAL_TEXT` 承担（**不再往 `STATUS_DISPLAY` 加 cancel 键**——R1 判定为死代码）；
   - `analyzeStatus` 对 cancel 细分文案：`isAbortCancel` 按 `(pipelineStatus ?? "").trim().toUpperCase() === "ABORT"` 判定 → 「…（流水线被手动中止）」；否则 → 「…（未产生同步结论）」；两者都会拼上后端 `failReason`（若有）；`severity = warning`。
2. **`poller.ts`**
   - `PollerResult` 增 `finalPipelineStatus?: string`（终态那一条的 `pipelineStatus`，空串归一为 `undefined`）：用于展示文案，并作为归一第三条件排除「明确 ABORT」；不能反推 cancel 来源；
   - 循环逻辑不变。
3. **`services/pr-sync-service.ts`**
   - 触发成功后保存 `trigger.msgId`，`queryFn` 带上（空则不传），并打印是否携带；
   - `onStatusChange` 只对**非终态**写 RUNNING 标签，避免终态标签抖动；
   - 降级策略：带 msgId 精查未命中时，本次运行内**只降级一次**并固定走 PR 维度（避免每轮双请求、告警刷屏、跨轮拼接两个任务的轨迹）；
   - 终态归一：① `ctx.prEventType === "MERGED"`、② 记录可归属本次运行（`triggerMsgId` 非空且未降级）、③ 非明确 ABORT 三者同时满足 → 归一为 `SUCCESS`；否则保持原状态并打日志（区分「明确 ABORT」与「无法归因」）；随后统一 `writeLabel(归一后的终态)`；
   - 归一为 SUCCESS 时返回 `failReason: null`（输出契约：成功时为空），原始值写进 info 日志。
4. **`labels/shared.ts`**：`CANCEL` 归入 failure 槽位（覆盖全部未归一 cancel：非 merge 事件、无法归因的 merge 记录、明确 ABORT）。
5. **`main.ts`**：`isFailure` 纳入全部 `CANCEL`；`finalDisplay` 对 CANCEL 输出「已取消: <原因>」，无原因时用中性兜底「未返回失败原因」。merge 已在服务层归一为 SUCCESS，不经过此分支。
6. **文档与 mock**：`action.yml` outputs 描述、`README.md` 4.2/4.4、`test/local/mock-apig-server.ts`（`force=cancel`、`force=abort`、msgId 记录键）。

## 4. 状态与退出码

| 后端 status         | 附加条件                                                              | 终态 | 结果页                     | PR 标签    | 步骤退出                             |
| ------------------- | --------------------------------------------------------------------- | ---- | -------------------------- | ---------- | ------------------------------------ |
| `start` / `running` | —                                                                     | 否   | —                          | SC-RUNNING | —                                    |
| `success`           | —                                                                     | 是   | 成功                       | SC-SUCC    | 成功                                 |
| `failure`           | —                                                                     | 是   | 失败                       | SC-FAIL    | 失败（`ignore_failure=true` 时成功） |
| `cancel`            | 触发事件 = merge 且记录可归属本次运行（有 msgId、未降级）且非明确中止 | 是   | **成功**（日志注明已合入） | SC-SUCC    | 成功                                 |
| `cancel`            | 其余情况（非 merge 事件、纯轮询/降级读到上一轮任务、明确 ABORT）      | 是   | 已取消                     | SC-FAIL    | 失败（`ignore_failure=true` 时成功） |
| 本地轮询超时        | —                                                                     | 是   | 超时                       | SC-FAIL    | 失败（同上）                         |
| 无流水线记录        | —                                                                     | 是   | 无记录                     | 不打标     | 成功                                 |
| 事件不处理          | —                                                                     | 是   | 跳过                       | —          | 成功                                 |

退出码语义（`PR_SYNC_STATUS`）：可归属的 merge → `SUCCESS`；其余 cancel（含明确 ABORT、无法归因的 merge）→ `CANCEL` 并判失败。

## 5. 匹配语义

1. **查询定位优先级**：`msgId` 非空 → 后端按唯一键精查；`msgId` 空 → 后端按 `idx_pr` 取最新（存量兼容）。插件只负责"有就传"。
2. **状态匹配大小写不敏感**：APIG 可能返回小写；终态字典只存大写，输入侧统一 `toUpperCase()` 后判定，展示表仅保留大写键，输出前同样 `toUpperCase()`。`pipelineStatus` 与 `status` 一样先 `trim().toUpperCase()` 再判定（如 `abort`、带空白也视为 `ABORT`）。
3. **cancel 两种来源的判别（R1 修正）**：**不能用 `pipelineStatus` 反推**——后端 `computeCompositeStatus`（`CrossRegionServiceImpl` L2560-2571）在 build 侧或 MR 侧任一映射为 CANCEL 时都返回 cancel，而 `resolvePipelineStatus` 只在 `mapStatus(mrStatus) == status` 时才回传该字段，因此 **build 侧 ABORT 时 `pipelineStatus` 同样为 null**，与 merge 记录完全同形。唯一可靠判据是**插件本地已知的触发事件**：`ctx.prEventType === "MERGED"` 才归一为 SUCCESS，其余一律 fail-closed 保持 CANCEL。`pipelineStatus` 经 `trim().toUpperCase()` 归一后只用于展示文案（`ABORT` → 手动中止；其余 → 中性文案「未产生同步结论」，不臆断来源），并作为三重门控中「明确 ABORT」的判定输入。
4. **归一方向不可逆**：merge 归一为 `SUCCESS` 时**清空 `failReason`**（输出契约：成功/跳过时为空），原始值只写进 info 日志；因此下游不能靠 `PR_SYNC_REASON` 区分 merge 场景。
5. **msgId 生命周期**：只在单次 job 内使用，不落盘。

## 6. 模块职责

| 模块                          | 职责                                      | 本次改动                               |
| ----------------------------- | ----------------------------------------- | -------------------------------------- |
| `apig-client.ts`              | APIG 契约边界（字段转换、请求体组装）     | 接收并透传 `msgId`                     |
| `services/pr-sync-service.ts` | 业务流程编排（触发 → 轮询 → 归一 → 标签） | msgId 注入、终态归一、终态标签避免抖动 |
| `status-analyzer.ts`          | 状态 → 终态判定 + 展示文案                | 补 cancel 三处表与细分文案             |
| `poller.ts`                   | 轮询循环、重试、超时                      | 终态管道状态透出                       |
| `labels/shared.ts`            | 状态 → 标签槽位                           | cancel 归 failure 槽                   |
| `main.ts`                     | 输入校验、输出落盘、退出码                | CANCEL 判失败与文案                    |

## 7. 关键决策

### D1 轮询终止：补终态字典，不改循环

- **选择**：`FINAL_STATUSES` 增 `cancel`。
- **理由**：`poller` 已是"`isFinal` 即结束"的通用结构，缺陷在字典。
- **取舍**：后端将来新增终态仍需同步字典（口径：蓝区终态 = `success/failure/cancel`）。

### D2 merge 归一为 SUCCESS（判据 = 触发事件 + 记录归因，R1/R2 修正）

- **选择**：仅当 ① `ctx.prEventType === "MERGED"`、② 终态记录可归属本次运行（`triggerMsgId` 非空且未降级到 PR 维度）、③ 非明确 ABORT 时，终态归一 `SUCCESS`（打 success 槽、步骤成功、**清空 failReason**）。
- **理由**：merge 事件不产生同步结论，对使用者就是"无需同步"。原设计用"pipelineStatus≠ABORT"作判据，经 R1 证伪（build 侧中止同样落 cancel 且该字段为空，会 fail-open 成成功）；R2 又指出仅看本地事件不够——trigger 关闭时读到的是上一轮其它事件的任务，必须同时要求可归因。
- **取舍**：纯轮询 / 触发未返回 msgId 的 merge 场景不再归一，宁可判失败（可 `ignore_failure` 放行）；不归一分支会打 warning 留痕，避免与"真被中止"混淆。

### D3 非 merge 的 cancel 保留 CANCEL 并判失败

- **选择**：触发事件非 merge 的 `cancel`（含 build 侧 / MR 侧被中止）→ 终态 `CANCEL`，标签 failure 槽，步骤失败（`ignore_failure` 可放行）。
- **理由**：同步未完成，门禁不应视为通过；与 merge 场景按事件天然区分开。
- **取舍**：需要 `poller` 透出终态 `pipelineStatus`（用于展示文案区分「手动中止」，并作为归一第三条件排除「明确 ABORT」），比纯字典改动略大；判别职责已移到事件（见 D2）。

### D4 msgId 有则传、无则不带，未命中先降级

- **选择**：`trigger.msgId` 非空才写入请求体；带 msgId 查询返回 null 时，**先降级按 PR 维度再查一次**，仍为空才判 `NO_RECORD`。
- **理由**：纯轮询 / 触发回退路径没有 msgId，必须与旧请求体逐字一致（C44）；而"带 msgId 查不到"若直接判 `NO_RECORD`（终态且步骤成功），会把键不一致静默变成"无记录"，排障信息全丢。
- **取舍**：降级查询会读回"同 PR 最新任务"，存在串读可能，但只在精查未命中时发生一次，且日志显式告警。

### D5 终态标签只在终态写一次

- **选择**：`onStatusChange` 在终态时跳过写标签，由归一后的终态统一写。
- **理由**：否则 cancel 会先写 SC-FAIL，再被归一的 SC-SUCC 覆盖，产生标签抖动与 API 浪费。
- **取舍**：`lastWrittenLabel` 去重逻辑保留，行为不变。

## 8. 涉及文件

| 文件                                                                                                    | 改动性质                                  |
| ------------------------------------------------------------------------------------------------------- | ----------------------------------------- |
| `src/status-analyzer.ts`                                                                                | 状态字典与文案                            |
| `src/poller.ts`                                                                                         | `PollerResult.finalPipelineStatus`        |
| `src/apig-client.ts`                                                                                    | 查询入参 `msgId`                          |
| `src/services/pr-sync-service.ts`                                                                       | msgId 透传 + 终态归一 + 标签时机          |
| `src/labels/shared.ts`                                                                                  | cancel → failure 槽                       |
| `src/main.ts`                                                                                           | CANCEL 判失败与文案                       |
| `action.yml`                                                                                            | outputs 描述                              |
| `README.md`                                                                                             | 4.2 状态表、4.4 语义与 D2 风险提示        |
| `test/local/mock-apig-server.ts`                                                                        | `force=cancel` / `force=abort` / msgId 键 |
| `test/unit/status-analyzer.test.ts`                                                                     | **新建**                                  |
| `test/unit/apig-client.test.ts`、`test/unit/services/pr-sync-service.test.ts`、`test/unit/main.test.ts` | 补用例                                    |
| `dist/index.js`                                                                                         | build 产物（禁止手改）                    |
| `package.json` / `action.yml` version                                                                   | 1.0.2 → 1.0.3（发布阶段）                 |

## 9. 验证计划

| 层级      | 手段                                           | 判定                                                                         |
| --------- | ---------------------------------------------- | ---------------------------------------------------------------------------- |
| 单测      | `npm test`                                     | cancel 大小写终态、merge→SUCCESS 归一、ABORT→CANCEL、msgId 传/不传、标签槽位 |
| 构建      | `npm run build` + `node -c dist/index.js`      | dist 与 src 一致（C21）                                                      |
| 覆盖率    | 增量覆盖率（-action 仓 100%）                  | 改动行全覆盖                                                                 |
| mock 冒烟 | `force=cancel` 与 `force=abort`、双 msgId 任务 | merge 首轮成功；ABORT 失败；互不串读                                         |
| 回归      | 存量 5 态                                      | 文案、标签、退出码不变                                                       |
| 端到端    | 测试仓 merge 事件                              | 首轮结束、结果页「成功」（P3，需确认是否执行）                               |

## 10. 风险与回滚

| 风险                   | 影响                                                                           | 缓解                                                                                                                                                  |
| ---------------------- | ------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| merge 场景输出 SUCCESS | 若下游/门禁按 SC-SUCC 或 `PR_SYNC_STATUS=SUCCESS` 判定"构建通过"，会误读       | README 4.2/4.4 与 action.yml 已显式写明「merge 的 SUCCESS = 已合入、无需同步」；`PR_SYNC_REASON` 在归一后清空，不能用于区分；用户已确认无邮件类消费方 |
| 误判风险（R1 修正）    | 原设计用 `pipelineStatus` 判别，经证伪会把 build 侧中止判成 merge（fail-open） | 已改为按触发事件判别，非 merge 一律 fail-closed；残留风险仅「merge 事件本身又被人为中止」，且此时 PR 已合入                                           |
| 终态标签时机调整       | 若归一逻辑抛错，可能少写一次标签                                               | 归一为纯函数式判定，不涉及 IO；单测覆盖                                                                                                               |
| 后端调整 msgId 语义    | 精查失效                                                                       | 插件只透传不解析                                                                                                                                      |

**回滚方案**：`git revert` → `npm run build` 重建 dist → 发布补丁版本（版本 tag 不移动）。改动不新增输入，回滚无需修改 workflow 配置。
