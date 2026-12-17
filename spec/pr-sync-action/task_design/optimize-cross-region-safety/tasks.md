# tasks — cancel 终态、merge 归一成功与 msgId 精查

> 说明：本清单为 Phase 1 计划快照，实际执行与验证证据见同目录 `archive.md`。

## 阶段 1 文档包评审（P1 闸门，未签核不得进入编码）

- [x] 产出 7 份评审材料（proposal / design / design-review.html / tasks / 契约 yml / 接入示例 yml / 内嵌实现 yml）
- [x] 落盘 `openlibing-docs/spec/pr-sync-action/task_design/optimize-cross-region-safety/`（随 docs 仓 PR 提交）
- [x] 按用户口径修订：merge 场景归一为 SUCCESS（原方案为打 SC-FAIL，已废弃）
- [ ] 向用户展示修订后的状态表与 D2 风险
- [ ] 取得用户明确签核（"通过 / 同意 / 按此实现"）
- [ ] 确认 Issue 关联方式（新建 / 关联已有 / 暂不关联）与分支基线

## 阶段 2 编码（签核后）

- [ ] `git fetch upstream` 并基于 `upstream/master` 建分支（分支名待用户确认，禁含 `/`）
- [ ] `src/status-analyzer.ts`：`FINAL_STATUSES` 收敛为纯大写（含 `CANCEL`），`isStatusFinal` 统一 `toUpperCase()` 判定
- [ ] `src/status-analyzer.ts`：`FINAL_STATUS_DISPLAY` 增 `CANCEL: 已取消`；cancel 展示文案由 `CANCEL_ABORT_TEXT` / `CANCEL_NEUTRAL_TEXT` 承担（**不往 `STATUS_DISPLAY` 加 cancel 键**，R1 判为死代码）
- [ ] `src/status-analyzer.ts`：`analyzeStatus` 按 `(pipelineStatus ?? "").trim().toUpperCase() === "ABORT"` 细分文案，`severity=warning`
- [ ] `src/poller.ts`：`PollerResult` 增 `finalPipelineStatus`，终态时回传（空串归一为 `undefined`）
- [ ] `src/apig-client.ts`：`getPipelineInfo` 入参增可选 `msgId`，非空才写入请求体
- [ ] `src/services/pr-sync-service.ts`：保存 `trigger.msgId` 并注入 `queryFn`，打印是否携带
- [ ] `src/services/pr-sync-service.ts`：终态归一（事件=merge + 记录可归属本次运行 + 非明确 ABORT → SUCCESS）并输出归一日志
- [ ] `src/services/pr-sync-service.ts`：`onStatusChange` 终态不写标签，避免 SC-FAIL → SC-SUCC 抖动
- [ ] `src/labels/shared.ts`：`CANCEL` 归 failure 槽位（覆盖全部未归一 cancel，不止 ABORT）
- [ ] `src/main.ts`：`isFailure` 纳入 `CANCEL`，`finalDisplay` 输出「已取消: <原因>」，无原因用中性兜底
- [ ] `test/local/mock-apig-server.ts`：支持 `force=cancel` / `force=abort` 与 msgId 记录键
- [ ] `test/unit/status-analyzer.test.ts`：新建，覆盖大小写终态、两种文案、severity、展示名
- [ ] `test/unit/apig-client.test.ts`：msgId 传/不传的请求体断言
- [ ] `test/unit/services/pr-sync-service.test.ts`：msgId 透传、merge 归一 SUCCESS + SC-SUCC、ABORT 保持 CANCEL + SC-FAIL
- [ ] `test/unit/main.test.ts`：ABORT（CANCEL）判失败、无日志重复
- [ ] `action.yml` outputs 描述补 `CANCEL` 与 merge 归一说明
- [ ] `README.md` 4.2 状态表、4.4 写明 merge→SUCCESS 的语义边界（≠ 构建通过）

## 阶段 3 验证（P2 出口 → P3）

- [ ] `npm test` 全绿
- [ ] `npm run build` 重建 `dist/`（禁止手改产物，C21）
- [ ] `node -c dist/index.js` 语法通过
- [ ] 增量覆盖率实测 ≥100%（-action 仓口径，C64），出示数值
- [ ] mock 冒烟：`force=cancel` 首轮成功、`force=abort` 判失败；双 msgId 任务互不串读
- [ ] 回归：success / failure / timeout / no_record / skipped 五态行为不变
- [ ] pre-commit `run --files <变更文件>` 全部 Passed
- [ ] 本地预检视（多轮收敛，末轮零新增意见）

## 阶段 4 用户自测与 PR

- [ ] 交付变更清单给用户本地自测（不自动 commit）
- [ ] 用户确认后进行 commit（单轮单 commit，含 Co-authored-by / Generated-by trailer）
- [ ] 用户指定业务 PR 目标分支与标题（标题须含 FE 名称「优化黄蓝协同安全问题」）
- [ ] 创建 PR 并补 `ai-assisted` 标签、关联 Issue

## 阶段 5 发布收尾（Phase 4.5，需单独授权）

- [ ] 三件事确认：README 更新 / GitHub 环境验证 / 是否升级版本号
- [ ] 升级则 1.0.2 → 1.0.3，打 annotated tag（tag 消息先过 `secret_scan.py`）
- [ ] 同步 GitCode `openlibing/docs` 仓版本引用与功能描述（走 fork PR）

## 阶段 6 归档

- [ ] 交付归档：`archive.md` + 设计增量，docs 仓 PR（关联 FE 唯一 Issue）
- [ ] 经验沉淀到 `spec/pr-sync-action/ai_memory.md`（黄蓝状态机口径：cancel 两源判别、merge 归一）
