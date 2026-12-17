# proposal — pr-sync-action 对齐黄蓝协同 cancel 终态与 msgId 精查

FE 需求：优化黄蓝协同安全问题
目标仓：`openlibing/pr-sync-action`（GitCode Action 插件仓）
流程模式：Light（单仓、单模块、无新增输入）

## 1. 需求背景

`openlibing-cicd_new` 侧黄蓝协同状态机已演进，插件侧未跟随，线上存在两处缺陷：

| #   | 问题                   | 影响                                                                                                                                     |
| --- | ---------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | 插件不认 `cancel` 终态 | merge 事件的 job 会一直轮询到 `poll_timeout_seconds`（默认 3600s）超时才结束，最终按 `TIMEOUT` 落 SC-FAIL，期间 PR 长时间残留 SC-RUNNING |
| 2   | 插件轮询不带 `msgId`   | 同一 PR 并发触发时，后端按 PR 取"最新一条"任务，后触发的 job 可能读到别人任务的状态（串读），结论归属错乱                                |

## 2. 后端已上线契约（事实依据，本次不改后端）

| 契约点                          | 事实                                                                                                                        | 证据（`openlibing-cicd_new`）                                   |
| ------------------------------- | --------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| cancel 是终态                   | `PipelineStatus.CANCEL = "cancel"`，已列入 `BLUE_TERMINAL_STATUSES`                                                         | `PipelineStatusConverter`（L38-42）                             |
| merge 事件落 cancel             | 插入任务时即写 `status=cancel`、`endTime=now`、`failReason="merge 事件不产生门禁结论"`；黄区不回调                          | `CrossRegionServiceImpl#buildTaskEntity`（L1970-1996）          |
| ABORT 也映射 cancel             | 黄区 `ABORT`（手动中止）回调映射为 `cancel`，此时 `pipelineStatus` 带回 `"ABORT"`                                           | `PipelineStatusConverter`（L67）                                |
| 终态 pipelineStatus 可能为 null | 映射结果与最终状态不一致时返回 null，避免 `cancel + WAIT_START` 自相矛盾                                                    | `CrossRegionServiceImpl#resolvePipelineStatus`（L2105-2118）    |
| 查询支持 msgId                  | `/cross-region/v1/pipelineInfo` 新增可选 `msgId`：传了按唯一键精查（注释称"v2 插件链路"），不传按 PR 取最新（兼容存量插件） | `ExternalPipelineInfoReqDTO`、`getPipelineStatus`（L2552-2572） |
| 触发必返回 msgId                | 空 msgId 不落库；幂等命中返回既有 msgId                                                                                     | `CrossRegionServiceImplTest` 幂等/空 msgId 用例                 |

**关键推论**：merge 与"流水线被中止"共用 `cancel`，且 `pipelineStatus` **不可靠**（build 侧 ABORT 时同样为空）。插件判据 = ① 本次触发事件为 merge ② 终态记录可归属本次运行（有 msgId、未降级）③ 非明确 ABORT；三者同时满足才归一为 SUCCESS，其余一律 CANCEL 判失败。

## 3. 功能描述

### 3.1 输入

**无新增输入、无默认值变化。**

### 3.2 输出

| 通道                             | 变化                                                                                        |
| -------------------------------- | ------------------------------------------------------------------------------------------- |
| `steps.<id>.outputs.sync_status` | merge 场景输出 `SUCCESS`（原为超时后的 `TIMEOUT`）；未归一的 cancel 输出 `CANCEL`（新取值） |
| 环境变量 `PR_SYNC_STATUS`        | 同上                                                                                        |
| 结果页「结果」                   | merge → `成功`（日志注明已合入、无需同步）；未归一的 cancel → `已取消`                      |
| PR 标签                          | merge → `success_label`（SC-SUCC）；未归一的 cancel → `failure_label`（SC-FAIL）            |
| 步骤退出状态                     | merge 成功退出；未归一的 cancel 判失败（`ignore_failure=true` 时降级为成功）                |

向下兼容说明（C44）：`SUCCESS` / `FAILURE` / `TIMEOUT` / `NO_RECORD` / `SKIPPED` 语义与文案不变；仅在枚举尾部新增 `CANCEL`；不传 `msgId` 时请求体与 1.0.2 完全一致。

### 3.3 打印格式（执行日志）

- 触发成功：`PR 同步已触发: msgId=<id>, sendStatus=<status>`（保留既有格式）
- 每次查询：新增一行说明本次是否携带 `msgId`，便于排查串读（实现为轮询开始前打印一次，避免 60s 间隔刷屏）
- 终态：`状态变更: cancel (代码仓同步已取消（流水线被手动中止）（原因: <failReason>）)` 或
  `状态变更: cancel (代码仓同步已取消（未产生同步结论）（原因: <failReason>）)`——文案**不反推来源**，只据 `pipelineStatus` 是否为 `ABORT` 选择措辞，两者都可带后端原因
- 归一提示：`merge 事件：终态 CANCEL 归一为 SUCCESS（PR 已合入，无需同步；原始 failReason=<值>）`
- 不归一提示：`merge 事件：<明确 ABORT / 终态记录无法归属本次运行（triggerMsgId=…，已降级=…）>，按 fail-closed 保持 CANCEL 判失败`
- 终态汇总：merge → `完成: 成功`；未归一的 cancel → `已取消: <原因或未返回失败原因>`

### 3.4 场景口径（本次定稿）

| 后端 status | pipelineStatus                                                      | 语义                  | 插件结论                                   |
| ----------- | ------------------------------------------------------------------- | --------------------- | ------------------------------------------ |
| `cancel`    | 触发事件 = merge，且记录可归属本次运行、非明确 ABORT                | merge 事件，PR 已合入 | **归一为 `SUCCESS`**，打 SC-SUCC，步骤成功 |
| `cancel`    | 其余情况（非 merge 事件 / 纯轮询或降级读到上一轮任务 / 明确 ABORT） | 未产生同步结论        | 保留 `CANCEL`，打 SC-FAIL，步骤失败        |

## 4. 非目标（不做）

1. 不新增 `cancel_label` 输入。
2. 不修改后端任何代码。
3. 不消费 `send-fail-email-action`：用户确认该插件不存在，`action.yml` / README 中对它的引用属误提交。本次**既不依赖也不删除**——删除文档内容属移除行为，需单独确认后另起变更。
4. 不改轮询间隔 / 超时的默认值与下限。
5. 不新增 PR 评论展示形态。
6. 不做事件入口裁剪（merge 事件仍由 workflow 的 `on` 配置决定是否触发）。

## 5. 验收标准（可判定）

1. **merge 事件**：触发后首轮（约 2s 延时 + 一次查询）即结束，不出现 3600s 超时；结果页显示「成功」；PR 不残留 SC-RUNNING，落 SC-SUCC；步骤成功退出。
2. **ABORT 场景**：立即结束，结果页「已取消」，`PR_SYNC_STATUS=CANCEL`，PR 落 SC-FAIL，步骤失败（`ignore_failure=true` 时成功）。
3. **同 PR 并发**：两个 job 各自携带自己的 `msgId`；mock 双任务场景下互不串读。
4. **纯轮询模式**（`trigger_enabled=false` 或 payload 缺 PR 全局 id）：**请求体**不含 `msgId`，与 1.0.2 完全一致；但 cancel 终态由原来的 `TIMEOUT` 变为 `CANCEL`（新取值，消费方需识别）。
5. **回归**：`SUCCESS` / `FAILURE` / `TIMEOUT` / `NO_RECORD` / `SKIPPED` 的结果文案、标签、退出状态均不变。
6. **工程质量**：`src/` 与 `dist/` 一致（`dist` 由 build 生成，不手改）；`npm test` 全绿；`-action` 仓增量覆盖率 100%。

## 6. 影响范围

| 维度     | 内容                                                                                                                                                                                      |
| -------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 代码     | `src/status-analyzer.ts`、`src/poller.ts`（终态管道状态透出）、`src/services/pr-sync-service.ts`（msgId 透传 + merge 归一）、`src/labels/shared.ts`、`src/main.ts`（CANCEL 判失败与文案） |
| 契约     | outputs / 环境变量新增 `CANCEL` 取值；merge 场景由 `TIMEOUT` 变为 `SUCCESS`                                                                                                               |
| 文档     | `action.yml`（outputs 描述）、`README.md`（4.2 状态表、4.4 失败语义）、`test/local/mock-apig-server.ts`                                                                                   |
| 不受影响 | workflow 触发配置、OIDC 认证链路、标签输入契约、轮询参数默认值                                                                                                                            |
