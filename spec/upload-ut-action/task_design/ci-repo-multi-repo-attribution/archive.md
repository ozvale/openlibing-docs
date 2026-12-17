# archive：upload-ut-action 多仓归因与 ref 口径（交付归档）

## 1. 交付物

| 项         | 内容                                                                                                                  |
| ---------- | --------------------------------------------------------------------------------------------------------------------- |
| 业务 PR    | [openlibing/upload-ut-action#27](https://gitcode.com/openlibing/upload-ut-action/pull/27)（merged，2026-12-11 09:30） |
| 合并提交   | `a126039`（`!27 merge feat-multi-repo-attribution into main`）                                                        |
| 版本       | `action.yml` / `package.json`：`1.0.2` → `1.0.3`                                                                      |
| 发布 tag   | 附注 tag `v1.0.3`（指向 `a126039`）                                                                                   |
| 关联 Issue | [#37](https://gitcode.com/openlibing/upload-ut-action/issues/37)                                                      |
| 代码规模   | 新增 `attribution.js` / `refKind.js` / `gitRun.js` / `repository.js`；删除 `branchResolver.js`（586 行）              |

## 2. 关键实现决策

| 决策                          | 结论                                         | 理由                                                                               |
| ----------------------------- | -------------------------------------------- | ---------------------------------------------------------------------------------- |
| ref 是否解析 tag/sha 所属分支 | **不解析**：tag / commitId / 未知 → 跳过上报 | 与 `code-metrics-action` v1.0.7 对齐；同一提交可属多分支、浅克隆候选不全、需要网络 |
| 多仓 OBS 键                   | `runId` 后追加 owner 段                      | 矩阵共享 runId + 对象名固定 + 仓名只取末段 → 不同 owner 同名仓会撞键               |
| 产物模式 ref                  | 按声明值 best-effort 上报 + WARN             | 无目标仓工作副本时本地清单不可信，不能据此判定 unknown                             |
| `report_path` 相对路径        | 工作目录扫不到时按扫描根重扫                 | `path` 指向子目录时报告相对扫描根，runner cwd 永远是 workspace                     |
| 跳过时 `result`               | `success`                                    | 流水线不应因 ref 形态失败（与 sarif 的 `skipped` 差异待对齐）                      |

## 3. 验证结论

| 项           | 结果                                                                                                                                 |
| ------------ | ------------------------------------------------------------------------------------------------------------------------------------ |
| 单测         | 163 tests / 0 fail                                                                                                                   |
| 增量行覆盖率 | 1115/1115 = 100%                                                                                                                     |
| pre-commit   | 全 Passed                                                                                                                            |
| 本地预检视   | 三轮收敛（R1 12 条 → R2 5 条 → R3 零新增）                                                                                           |
| E2E          | 场景已建：2 条流水线（`e2e-ut-single` / `e2e-ut-multi`）共 10 场景，引用固定 `@v1.0.3`；执行结果待回填，见 `self-test.md` 第 3、5 节 |

## 4. 检视意见处理记录

| 意见                                 | 处置                                                                                                |
| ------------------------------------ | --------------------------------------------------------------------------------------------------- |
| 口径与 code-metrics v1.0.7 相反      | 收敛：删除 branchResolver，改为只接受分支名 + 跳过上报                                              |
| git 报错携带 remote 凭证             | 仓库 URL 走 `extractCleanGitUrl` + `describeRepoRef`，日志与错误回显走 `scrub` / `logSafe` 统一脱敏 |
| `findGitRoot` 不向上、不按身份挑候选 | 向上回溯到 workspace 边界 + 同层按 remote 身份排序                                                  |
| `uploadAndNotify` 注释缺 `owner`     | 已补                                                                                                |
| `describe --tags --exact-match` 多行 | 实测驳回（恒单行）                                                                                  |
| 跳过上报未真正扫描                   | 跳过判定移到扫描/汇总之后，用例断言「扫描已完成」                                                   |
| 产物模式误用 CI 仓清单               | 只在 target/platform 关系下读清单，其余 best-effort + WARN                                          |
| `report_path` 按 cwd 解析找不到报告  | 改为「工作目录 → 扫描根」回退扫描                                                                   |
| 用例重复粘贴 / 回退判定用 existsSync | 去重（163 条）；改为按扫描结果回退                                                                  |
| 提交信息笔误                         | PR 描述已注明正确语义                                                                               |

## 5. 设计偏差与遗留

| 项            | 说明                                                                                               |
| ------------- | -------------------------------------------------------------------------------------------------- |
| `result` 语义 | UT `success` vs SARIF `skipped`，后续版本对齐                                                      |
| E2E 回填      | E2E 场景已建（2 条流水线 / 10 场景），执行结果待人工回填 `self-test.md` 第 3 节（平台无 runs API） |
| docs 版本引用 | 本仓模板已用 `@v1.0.3`；其它仓引用随各自发版推进                                                   |
