# review-list-login-filter — 实现任务

## 进度: 5/5 complete

- [x] Task 1: reviewList 移除必填 userName 请求参数，ConfirmReviewServce.selectAll 与 ConfirmReviewServceImpl 签名同步收敛为两参
- [x] Task 2: configureReviewQueryPo confirm 分支透传 reviewUserLogin、review 分支透传 applyUserLogin（isNotBlank 判空后才设置）
- [x] Task 3: configureHistoryQuery 删除未传条件时默认填入 userName 的分支，history 仅按显式条件 + loginId 查询
- [x] Task 4: TblConfirmReviewMapper.xml 为 applyFindByParam / applyFindByParamCount / reviewFindByParam / reviewFindByParamCount / reviewFindByParamHistory / reviewFindByParamCountHistory 6 个语句新增登录名模糊条件（JOIN 别名 LIKE 或 user_basic_info 子查询）
- [x] Task 5: 单测——ConfirmReviewServceImplTest 新增 6 个用例（ReviewType / ConfirmType / HistoryType 筛选透传、NoUserLoginFilter_KeepsLegacyBehavior、HistoryType_NoDefaultLoginFilter），ConfirmReviewControllerTest 与既有用例签名适配

## 交付记录

- PR：openlibing/openlibing-sca#405（ms_apply → master，已合并，标签 ai-assisted / lgtm / approved）
- 变更规模：+153 -23，6 文件（3 commits）
