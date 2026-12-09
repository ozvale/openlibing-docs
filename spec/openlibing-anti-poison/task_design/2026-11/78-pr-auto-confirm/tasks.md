# PR 评论触发机器人自动确认 — 实现任务

## 进度: 0/10 complete

- [ ] T1 新增 DTO/VO：`AutoConfirmPo`、`AutoConfirmResultVo`、`QueryCommitterInputDto`、`CommitterUserInfoDto`
- [ ] T2 扩展 `OpenlibingFrameworkClient`：新增 `/select/get-committer`；补 productId 反查（`RepoInfoMapper` → `ProjectInfoMapper`）
- [ ] T3 `PoisonTaskOperation` 新增 `queryLatestFinishedTaskByPrUrl`（`pr_url` 忽略大小写 + `execution_status=2` + `create_time` 倒序取 1）
- [ ] T4 `ScanResultDetailOperation` 新增 `getPRScanResultByScanIdAndStatus`
- [ ] T5 `ShieldResultDetailOperation` 新增按详情 ID 列表批量批复（`status=2`、`reviewerStatus=2`、审计字段、任务计数回写）
- [ ] T6 新增 `PlatformCommentUtil`：prUrl 白名单校验 + 分页反查 commentId 归属与评论人（最多 10 页）
- [ ] T7 `AutoConfirmServiceImpl`：实现 8 步门禁编排，配置项 `anti.poison.robot.apply.account` / `anti.poison.robot.audit.account` / `anti.poison.auto.confirm.keyword`
- [ ] T8 新增 `OpenReviewController`：`POST /open/review/auto-confirm`，异常统一转业务错误
- [ ] T9 单元测试：参数校验、非法 prUrl、无扫描、commentId 跨 PR、关键词不符、非 committer、正常全量确认、幂等（已确认不重复处理）
- [ ] T10 运行 `mvn test` 相关测试 + 构建验证，确认无回归

## 验证方式

- 单测：`mvn test -Dtest=AutoConfirmServiceImplTest,PlatformCommentUtilTest`
- 构建：`mvn -q compile`
- 手工：在测试环境构造一次 PR 扫描，评论 `anti-poison-review-pass` 后调用接口，核对 `scan_pr_result_details.status` 与任务计数

## 约束清单（编码前自检）

- [ ] 只改 `openlibing-anti-poison`；`openlibing-docs` 仅本 spec 目录
- [ ] 不硬编码机器人账号、token、关键词
- [ ] 外部输入（prUrl / commentId）全部校验后再使用
- [ ] 不打印 token、不把凭证写入日志或返回值
- [ ] 不修改页面端既有审批权限逻辑
