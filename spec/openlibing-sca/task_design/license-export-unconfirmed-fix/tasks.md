# license-export-unconfirmed-fix — 实现任务

## 进度: 5/5 complete

- [x] Task 1: LicenseServiceImpl.exportUnconfirmed 三个空数据分支（无扫描记录 / 无有效 scanIds / 无待确认数据）收敛到 writeEmptyUnconfirmedWorkbook，生成仅含表头的空 Excel（commit 487780f9）
- [x] Task 2: LicenseController.exportUnconfirmed 新增可选参数 projectId，异步导出前同步校验 verifyProjectMemberPermission，PermissionException 以 403 语义返回（commit df204d10）
- [x] Task 3: 兄弟导出接口 getScanIssueQuery1 接入同一权限门禁（可选 projectId + 前置校验 + PermissionException 捕获）
- [x] Task 4: ConfirmReviewServceImpl DEFAULT_AUTO_CONFIRM_KEYWORD 改为 "/sca-review-pass"，javadoc 同步（commit 5a6e6272）
- [x] Task 5: 单测——LicenseControllerTest 新增 403 拒绝 / 放行 / 带 projectId 用例；LicenseServiceImplTest 新增三个空数据分支用例；ConfirmReviewServceImplTest 关键词同步

## 交付记录

- PR：openlibing/openlibing-sca#406（ms_export → master，已合并，标签 ai-assisted / lgtm / approved）
- 变更规模：+243 -18，6 文件
