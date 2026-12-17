# cross-region-row-picking — 需求开发自验证

> 说明：本次为缺陷修复，未走需求管理平台，无 FE 需求名称；以下用例覆盖 `design.md` 的主要功能点与边界，未覆盖项见第五节。

## 一、验证环境

| 项       | 值                                                                                          |
| -------- | ------------------------------------------------------------------------------------------- |
| 代码     | `fix-cross-region-log-level` @ `49cde834a`（基线 `master @ 0d14df31e`）                     |
| 构建     | `mvn clean test`（与本仓 CI `ut.yml` 的 ut 步骤同命令）                                     |
| 覆盖率   | `diff-cover target/site/jacoco/jacoco.xml --compare-branch upstream/master --fail-under 80` |
| 静态检查 | `pre-commit run --files <变更文件>`（13 钩子）                                              |

## 二、功能点与用例

| #   | 功能点                                                      | 验证方式                                                                                                                                                     | 结果    |
| --- | ----------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------- |
| 1   | 多行 token 不一致时按排序确定性择优（不再整体 fail-closed） | `CrossRegionServiceImplTest#testGetRepoAccessToken_MultiRowConflictingTokens_PicksDeterministicRow`                                                          | ✅ 通过 |
| 2   | `token_status=invalid` 行不参与择优                         | `#testGetRepoAccessToken_InvalidTokenStatusSkipped`                                                                                                          | ✅ 通过 |
| 3   | `is_deleted=1` 行不参与择优                                 | `#testGetRepoAccessToken_DeletedRowSkipped`                                                                                                                  | ✅ 通过 |
| 4   | `status=not_exist` 行不参与择优                             | `#testGetRepoAccessToken_NotExistRowSkipped`                                                                                                                 | ✅ 通过 |
| 5   | `token_status=unsupported`（Gitee）令牌照常使用             | `#testGetRepoAccessToken_UnsupportedTokenUsable`                                                                                                             | ✅ 通过 |
| 6   | `update_at` 最新行优先                                      | `#testGetRepoAccessToken_LatestUpdateAtWins`                                                                                                                 | ✅ 通过 |
| 7   | 全部行不可用时回退项目公共账号                              | `#testGetRepoAccessToken_AllRowsInactive_FallsBackToProjectAccount`                                                                                          | ✅ 通过 |
| 8   | 多行 token 冲突时打 WARN 且不含明文、含 projectId           | `#testGetRepoAccessToken_ConflictingTokens_WarnsWithoutPlaintext`（Logback ListAppender 断言）                                                               | ✅ 通过 |
| 9   | autoTrigger 与凭据共用候选集，多行不再导致静默不触发        | `#testHandleGitCodeHooksPrCommentDetail_Merge_Create_AutoTrigger`、`#..._AutoTriggerConflicting_TakesPicked`、`#..._AutoTriggerMixedBlank_UsesConfiguredRow` | ✅ 通过 |
| 10  | 门控命中后走评论/回写链路不重复反查                         | `#testHandleGiteeHooksPrCommentDetail_AutoTriggerWithLock_ProceedsToCreateComment`                                                                           | ✅ 通过 |
| 11  | 同坐标多行 `updatePrLinkUrl` 取首行并更新                   | `#testUpdatePrLinkUrl_DuplicateRowsTakesFirst`                                                                                                               | ✅ 通过 |
| 12  | 平台返回 4xx 时返回失败（不再 NFE）                         | `#testUpdatePrLinkUrl_PlatformRejected_ReturnsFailure`                                                                                                       | ✅ 通过 |
| 13  | 平台返回非法 PR 主键时返回可读失败                          | `#testUpdatePrLinkUrl_InvalidPlatformPrId_ReturnsFailure`                                                                                                    | ✅ 通过 |
| 14  | 平台返回正常时插入新行                                      | `#testUpdatePrLinkUrl_NewRowFromPlatform_Inserts`                                                                                                            | ✅ 通过 |
| 15  | MQS 空响应兜底为非空 DTO（不再 NPE）                        | `#testHandleGiteeHooks_EmptyMqsResponse_ReturnsFailure`                                                                                                      | ✅ 通过 |
| 16  | 内部用户多行不一致时保守拒绝                                | `PrControllerTest#testGetPipelineInfo_DuplicatedUserRowsInconsistent_NotAllowed`                                                                             | ✅ 通过 |
| 17  | `getRepo` 多行取首行 / URL 形态非法返回空                   | `PrServiceImplTest#testGetRepo_DuplicateRowsTakesFirst`、`#testGetRepo_InvalidUrlShapes_ReturnEmpty`                                                         | ✅ 通过 |

## 三、边界与回归

| #   | 边界             | 验证方式                                                | 结果             |
| --- | ---------------- | ------------------------------------------------------- | ---------------- |
| 1   | `url` 为空       | `getRepoAccessToken(null/空)` 返回 null（多个用例覆盖） | ✅               |
| 2   | 反查结果为空     | 回退全局公共账号                                        | ✅               |
| 3   | `projectId` 为空 | 跳过项目账号层，直接全局账号                            | ✅               |
| 4   | `update_at` 为空 | `nullsLast` 不 NPE，退化为 projectId/repoId 兜底        | ✅               |
| 5   | 全量回归         | `mvn clean test` 2215 用例                              | ✅ 0 失败 0 错误 |

## 四、执行留证

```
$ mvn -B -ntp clean test
[INFO] Tests run: 2215, Failures: 0, Errors: 0, Skipped: 4
[INFO] BUILD SUCCESS

$ diff-cover target/site/jacoco/jacoco.xml --compare-branch upstream/master --fail-under 80
Total: 142 lines / Missing: 5 lines / Coverage: 96%   （阈值 80%）

$ pre-commit run --files <7 个变更文件>
13 个钩子全部 Passed（gitleaks / spotless / checkstyle / spotbugs / pmd）
```

## 五、未覆盖项与说明

- 慢 SQL 索引、并发双插唯一约束依赖 DBA 与数据侧改造，不在本次改动范围；
- 跨租户凭据选行属数据形态问题，本次以 WARN 留痕 + 确定性择优缓解，根治需数据去重；
- `head/base` 为空时按空分支写入（`sourceBranch` / `targetBranch` 置 null，仍正常 insert/update）暂无对应用例；平台返回非 JSON 响应体当前未被兜底（`sendMqsMessage` 只在空串 / null 响应时返回 `PARSE_FAILED` DTO，fastjson2 对空白 / HTML 等非 JSON 文本会抛 `JSONException` 向上传播），属于未补齐的防御与未覆盖项，需业务侧另立修复；
- 平台返回非 2xx 的用例 `#testUpdatePrLinkUrl_PlatformRejected_ReturnsFailure` 当前仅构造 4xx（404），未单独覆盖 5xx；判定逻辑按 `response.isOk()`（非 2xx）实现，与 design.md 口径一致，5xx 分支待补测。
