# cross-region-row-picking — 归档

## 关联

| 类型            | 链接                                                                           |
| --------------- | ------------------------------------------------------------------------------ |
| FE 需求名称     | 无（缺陷修复，未走需求管理平台；依据：Issue #573 为静态分析驱动的清理/修复项） |
| 业务 Issue      | https://gitcode.com/openlibing/openlibing-cicd/issues/573                      |
| 业务 Issue 标题 | 清理冗余接口调用、异常日志                                                     |
| 业务 PR         | https://gitcode.com/openlibing/openlibing-cicd/merge_requests/726              |
| 业务 PR 标题    | fix(cross-region): deterministic repo-row picking and log stabilization        |
| 业务 PR 分支    | `cuishiying:fix-cross-region-log-level` → `openlibing/openlibing-cicd:master`  |
| 业务 PR 标签    | `ai-assisted`                                                                  |
| docs PR         | 本 PR                                                                          |
| docs PR 分支    | `spec-openlibing-cicd-cross-region-row-picking-archive` → `master`             |

## 需求背景

黄蓝协同链路对同坐标 `repo_info` / `gitee_pr_info` 记录做单行假设，线上出现三类问题：

1. 同坐标多行且 token 不一致时按 #541 fail-closed，整体跳过仓库级与项目级 token → 有权限的仓被逼到全局公共账号（401/403）；
2. 多行时 `selectOne` 抛 `TooManyResultsException` → 请求 500；
3. 平台 4xx/5xx 错误页被当成 JSON 解析成空 DTO → `Integer.parseInt(getId())` 抛 `NumberFormatException`。

## 交付历程

| commit      | 说明                                                                                                                                                                                                                                                                                                                                         |
| ----------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `72be98c7b` | 主体：凭据取用改确定性择优（过滤 deleted / not_exist，status→update_at→projectId 排序，token_status 仅排除 invalid）；autoTrigger 共用候选集；4 处 `selectOne` 改 `selectList`；`getPullByNumber` 状态码判定 + `parsePullId` + `head/base` 为空按空分支写入；`sendMqsMessage` 空响应兜底（非 JSON 未兜底，见遗留 6）；补测试到增量覆盖率达标 |
| `49cde834a` | 按评审意见补齐分歧告警：`activeRows` 对 autoTrigger / accessToken 各做一致性检测并 WARN（只带 projectId + token 指纹），javadoc 同步，新增断言告警不含明文的用例                                                                                                                                                                             |

改动体量：7 文件，约 +732 / −189 行（含测试）。

## 设计偏差

| 偏差                  | 说明                                                                                                                                                             |
| --------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 日志等级整改移出本 PR | 早期版本含 33 处 WARN→INFO 与日志文案补充，因 CI 增量覆盖率门禁（`ut.yml` diff-cover ≥80%）被拉低至 59%，按方案 B 回退日志改动、只保留行为修复；日志整改另行排期 |
| 分歧告警后补          | 第一版为压覆盖率移除了 `tokenFingerprint` / `warnIfTokenConflict`，但 javadoc 与 PR 描述仍承诺告警，评审指出后于 `49cde834a` 补齐（含单测）                      |

## 验证结论

| 项                                                                          | 结果                                               |
| --------------------------------------------------------------------------- | -------------------------------------------------- |
| `mvn clean test`（与 CI ut 步骤同命令）                                     | 2215 tests / 0 failures / 0 errors / 4 skipped     |
| 增量覆盖率 `diff-cover --fail-under 80`                                     | 96%                                                |
| pre-commit（13 钩子：gitleaks / spotless / checkstyle / spotbugs / pmd 等） | 全部 Passed                                        |
| 本地检视                                                                    | 四轮收敛：R1 22 → R2 9 → R3 7 → R4 0（末轮零新增） |
| 流水线                                                                      | PR #726 当前 head 全部成功                         |

## 遗留与后续

1. **跨租户残余风险**：择优键与租户归属无关，同坐标多行仍可能命中他项目凭据；已通过 WARN + projectId 留痕，需数据侧去重并加唯一约束（`repo_info`、`gitee_pr_info`）根治；
2. `updatePrLinkUrl` 的「查不到→insert」无锁无唯一键，并发/重投可能重复插入；
3. 同类 `selectOne` 未改齐：`PrServiceImpl#getDisallowSelfMerge`、`CrossRegionServiceImpl#updateMrLinkIfNeeded`；
4. 日志等级整改（原 33 处）待单独提交；
5. 慢 SQL 索引（`gitee_pr_info(org_name,repo_name,number)`、`yellow_region_pipeline(pr_id,start_time,id)`）待 DBA 评审。
6. 非 JSON 响应体未在 `sendMqsMessage` 内兜底：仅空串 / null 响应返回 `sendStatus=PARSE_FAILED` 非空 DTO，空白 / HTML 等非 JSON 文本会触发 fastjson2 `JSONException` 并向上传播，需业务侧另立修复（`head/base` 为空按空分支写入已实现，暂无对应用例）。
