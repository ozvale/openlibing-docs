# review-list-login-filter — 技术设计

## 方案概述

围绕审核列表查询链路做四件事：

1. **接口签名收敛**：ConfirmReviewController.reviewList 移除必填 userName 请求参数，ConfirmReviewServce.selectAll 同步去掉 userName 形参——userName 唯一用途是 history 视图的默认过滤，默认过滤被移除后该参数失去存在价值。
2. **confirm / review 视图接入登录名筛选**：configureReviewQueryPo 在 confirm 分支透传 reviewUserLogin、在 review 分支透传 applyUserLogin，StringUtils.isNotBlank 判空后才设置，保持"未传即不过滤"语义。
3. **SQL 层模糊匹配**：TblConfirmReviewMapper.xml 为 6 个语句（applyFindByParam / applyFindByParamCount / reviewFindByParam / reviewFindByParamCount / reviewFindByParamHistory / reviewFindByParamCountHistory）补充 reviewUserLogin / applyUserLogin 的 LIKE 条件，按各语句表结构分别用 JOIN 别名（se.user_name / us.user_name）或 user_basic_info 子查询（review_user_id / apply_user_id IN (...)）实现。
4. **history 默认过滤移除**：configureHistoryQuery 删除"两个登录名条件均为空时默认填入 userName"的分支，仅保留显式条件 + loginId（userId）约束。

## 关键决策

1. **移除 userName 而非保留复用**：userName 在旧逻辑中仅服务于 history 默认过滤；默认过滤被判定为不合理（对用户不可见、不可关、无法看全量历史）后，该参数无其余用途，保留只会误导调用方，故从 Controller / Service / Impl 三层签名一并删除。
2. **history 默认过滤改为全量**：旧逻辑把当前用户名同时填入 reviewUserLogin 与 applyUserLogin，等价于"我申请的 OR 我审核的"，语义隐式且不受控；筛选条件应显式由调用方传入。全量放开后仍保留 setLoginId(userId) 作为数据权限边界，避免越权。该行为变更在 PR 描述风险区显式声明，需调用方确认预期。
3. **模糊匹配按 SQL 结构分支实现**：applyFindByParam / reviewFindByParam 已 JOIN 用户表（别名 se / us），直接对 se.user_name / us.user_name 做 LIKE；applyFindByParamCount / reviewFindByParamCount 及两个 History 语句无对应 JOIN，改用 `review_user_id / apply_user_id IN (SELECT user_id FROM user_basic_info WHERE user_name LIKE ...)` 子查询，避免为 Count 引入 JOIN 开销、不动 History 既有 JOIN 结构。
4. **判空后才透传**：confirm / review 分支用 StringUtils.isNotBlank 包裹，ReviewQueryPo 字段保持 null 时 Mapper `<if>` 不拼条件，与 history 既有判空风格一致。
5. **测试以 ArgumentCaptor 验证透传**：新增用例不依赖 SQL 返回数据，而是捕获传给 Mapper 的 ReviewQueryPo，断言字段透传正确（confirm → reviewUserLogin、review → applyUserLogin、history 双字段），并用 NoUserLoginFilter_KeepsLegacyBehavior / HistoryType_NoDefaultLoginFilter 锁定"未传条件字段为 null"的行为。

## 涉及文件

| 文件                                                                                    | 操作 | 说明                                                                                                                                      |
| --------------------------------------------------------------------------------------- | ---- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| src/main/java/com/openlibing/sca/analysis/controller/ConfirmReviewController.java       | 修改 | reviewList 移除必填 userName 请求参数及 javadoc 行，selectAll 改两参调用                                                                  |
| src/main/java/com/openlibing/sca/analysis/service/ConfirmReviewServce.java              | 修改 | selectAll 接口签名去掉 userName 形参及 javadoc                                                                                            |
| src/main/java/com/openlibing/sca/analysis/service/impl/ConfirmReviewServceImpl.java     | 修改 | configureReviewQueryPo confirm/review 分支透传 reviewUserLogin / applyUserLogin；configureHistoryQuery 删除默认填 userName 分支；签名同步 |
| src/main/resources/mapper/dm/TblConfirmReviewMapper.xml                                 | 修改 | 6 个语句新增登录名模糊条件（JOIN 别名 LIKE 或 user_basic_info 子查询）                                                                    |
| src/test/java/com/openlibing/sca/analysis/controller/ConfirmReviewControllerTest.java   | 修改 | mock 与调用适配两参 selectAll                                                                                                             |
| src/test/java/com/openlibing/sca/analysis/service/impl/ConfirmReviewServceImplTest.java | 修改 | 新增 6 个筛选行为用例；既有用例签名适配                                                                                                   |

## 风险 & 缓解

- history 默认过滤行为变更：不传条件时从"仅当前用户名相关"变为全量，PR 描述已显式声明为风险项，需前端 / 调用方确认预期；数据权限仍受 loginId 约束。
- `'%xxx%'` 前后通配 LIKE 无法走普通索引：审核记录查询先按 review_user_id / apply_user_id / login_id 收敛数据集，user_basic_info 规模有限，子查询 + IN 可接受；若后续数据量增长再评估精确匹配或冗余登录名字段。
- 必填参数移除的兼容性：旧调用方若仍传 userName，多余请求参数会被 Spring 忽略，不会报错；调用方按新契约去参即可。

## 跨仓影响

无代码跨仓影响；本 spec 归档到 openlibing-docs 仓（docs PR 提交）。
