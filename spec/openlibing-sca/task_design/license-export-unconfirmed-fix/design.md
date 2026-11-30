# license-export-unconfirmed-fix — 技术设计

## 方案概述

两个独立修复合入同一 PR：

1. **空数据导出**：`LicenseServiceImpl.exportUnconfirmed` 三个空数据分支收敛到新私有方法 `writeEmptyUnconfirmedWorkbook(community)`——复用既有 `createWorkbook` / `createHeaderStyle` / `setupSheetDefaults` / `writeWorkbookToFile` 链路，生成仅含表头（仓库 / 文件路径 / 分析结果 / 是否兼容）的空 Excel，正常走本地写出 + OBS 上传 + 下载表记录，保证 `TblExportData` 字段完整（status=1）。
2. **导出权限门禁**：Controller 层复用既有 `CommonService.verifyProjectMemberPermission(userId, projectId)`，在写入下载表与触发异步导出任务**之前**同步执行，保证 403 能直接返回调用方且不产生脏下载记录。

## 关键决策

1. **门禁位置在 Controller 而非 Service**：导出任务经 `Schedule.addOnceTask` 异步执行，若在 Service 异步分支内鉴权，403 无法同步返回调用方；Controller 在创建下载记录前同步校验，失败路径零副作用。
2. **覆盖兄弟接口 `getScanIssueQuery1`**：社区导出接口与 `/export/unconfirmed` 同为 license 导出链路，若仅改一个接口会留下绕过新门禁的旁路，两个接口统一接入。
3. **`projectId` 可选、为空时仅全局角色放行**：与 verifyProjectMemberPermission 既有语义一致（`project_id = NULL` 不匹配项目成员行）；未传 `projectId` 时仅 `admin` / `platform_operater` 可通过，普通用户须携带 `projectId`，相对原「无门禁」行为属预期收紧（见「风险 & 缓解」）。
4. **`PermissionException` 捕获顺序**：在 `ScaException` 之前、`Exception` 之前捕获，返回 `ResponseEntity.failure(e.getCode(), e.getErrorMessage())`（403 语义），与 manual-version-scan-auth 模式一致。
5. **空 Excel 复用既有写文件链路而非特判**：三个空分支统一收敛到 `writeEmptyUnconfirmedWorkbook`，不改变下载表 / OBS 的既有交互，各分支补充 warn 日志便于定位。
6. **自动确认关键词默认值**：`DEFAULT_AUTO_CONFIRM_KEYWORD` 由 `sca-review-pass` 改为 `/sca-review-pass`，与 sca-action 实际评论格式对齐（斜杠前缀），注释同步更新为引用常量而非硬编码字面量；配置项 `sca.auto.confirm.keyword` 优先级不变。

## 涉及文件

| 文件                                               | 操作 | 说明                                                                                                                                                        |
| -------------------------------------------------- | ---- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| analysis/controller/LicenseController.java         | 修改 | 注入 CommonService；getScanIssueQuery1 / exportUnconfirmed 新增可选 projectId 参数；两接口前置 verifyProjectMemberPermission；新增 PermissionException 捕获 |
| analysis/service/impl/LicenseServiceImpl.java      | 修改 | exportUnconfirmed 三个空分支改走 writeEmptyUnconfirmedWorkbook；新增私有方法（仅含表头空 Excel）+ 各分支 warn 日志                                          |
| analysis/service/impl/ConfirmReviewServceImpl.java | 修改 | DEFAULT_AUTO_CONFIRM_KEYWORD 改为 "/sca-review-pass"，javadoc 引用常量                                                                                      |
| src/test/.../LicenseControllerTest.java            | 修改 | @Mock CommonService；新增 403 拒绝用例（getScanIssueQuery1 / exportUnconfirmed）、exportUnconfirmed 成功与带 projectId 用例；既有用例签名适配               |
| src/test/.../ConfirmReviewServceImplTest.java      | 修改 | mock 评论关键词同步为 "/sca-review-pass"                                                                                                                    |
| src/test/.../LicenseServiceImplTest.java           | 修改 | 新增三个空数据分支用例（NoScanRecords / NoValidScanIds / NoUnconfirmedIssues），导出结果断言 fileName / community                                           |

## 权限口径（沿用 manual-version-scan-auth）

- 项目成员：`user_role_info` 存在 `project_id = projectId AND perm_group_id = 0` 的任意项目级角色行；
- 全局放行：`role = 'admin'` 或 `role = 'platform_operater'`；
- `projectId` 为空时仅全局角色可通过。

## 风险 & 缓解

- 存量调用方未传 `projectId`：原全局用户（admin / platform_operater）行为不变；普通用户原本可导出（无门禁），现在若不传 projectId 会被拒——属预期收紧，发布说明标注前端/调用方需按需携带 projectId。
- 空 Excel 与正常导出共用 `writeWorkbookToFile`：文件写出失败路径不变（既有异常处理），无新增风险。
- 关键词默认值变更：两端约定（sca-action / sca）需同步；服务端配置 `sca.auto.confirm.keyword` 已配置的环境不受默认值影响。

## 跨仓影响

无代码跨仓影响；本 spec 归档到 openlibing-docs 仓（docs PR 提交）。
