# review-list-login-filter

## 需求

审核列表（工作台）支持按登录名模糊筛选：confirm（我的申请）视图新增按当前审核人登录名（reviewUserLogin）模糊筛选，review（待我审核）视图新增按申请人登录名（applyUserLogin）模糊筛选，便于快速定位特定用户的审核记录；同时移除 history（历史记录）视图"未传筛选条件时默认填入当前用户名"的隐式过滤，仅按显式传入条件查询。

业务 Issue：PR 描述未关联业务 Issue（暂缺）。

交付 PR：openlibing/openlibing-sca#405（已合并，ms_apply → master）。

## 背景

- 旧版 `/analysis/confirmReview/list` 接口要求前端必传 `userName`（当前用户名），history 视图在 reviewUserLogin / applyUserLogin 均为空时把 userName 默认填入两个筛选条件，导致历史记录默认只展示与当前用户名匹配的记录，用户无法查看全量历史。
- confirm / review 两个视图没有任何按"对方角色"登录名筛选的能力：我的申请无法按审核人过滤、待我审核无法按申请人过滤，只能人工翻页定位。
- 按登录名模糊匹配需要关联 user_basic_info，原 Mapper SQL 只有按 userId 的精确条件，缺少按登录名的查询条件。

## 验收标准

- [x] confirm（我的申请）视图传入 reviewUserLogin 时，按审核人登录名模糊筛选（applyFindByParam / applyFindByParamCount 均生效）
- [x] review（待我审核）视图传入 applyUserLogin 时，按申请人登录名模糊筛选（reviewFindByParam / reviewFindByParamCount 均生效）
- [x] history（历史记录）视图支持按 reviewUserLogin / applyUserLogin 显式模糊筛选（reviewFindByParamHistory / reviewFindByParamCountHistory 均生效）
- [x] history 视图未传登录名条件时不再默认填入当前用户名，返回全量（仍受 loginId 数据权限约束）
- [x] `/list` 接口移除必填 userName 请求参数，Controller / Service / Impl 三层签名同步收敛
- [x] ConfirmReviewServceImplTest 新增 6 个用例，覆盖三类视图的筛选透传与"未传条件不拼条件"行为
- [x] ConfirmReviewControllerTest 及既有用例适配新签名

## 影响范围

- openlibing-sca 仓：analysis 模块 ConfirmReviewController / ConfirmReviewServce / ConfirmReviewServceImpl、src/main/resources/mapper/dm/TblConfirmReviewMapper.xml 及对应测试
- 接口契约变化：`/analysis/confirmReview/list` 移除必填请求参数 userName（前端需同步去参）；history 视图默认过滤行为变更——不传筛选条件时从"仅当前用户名相关"变为全量；reviewUserLogin / applyUserLogin（ReviewPo 既有字段）在 confirm / review 视图下生效
