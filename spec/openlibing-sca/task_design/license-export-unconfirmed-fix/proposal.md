# license-export-unconfirmed-fix

## 需求

修复 license 待确认数据导出链路（`/export/unconfirmed`）的两个问题，并同步修复兄弟导出接口的门禁缺口：

1. **空数据导出异常**：无扫描记录 / 无有效 scanIds / 无待确认数据时，`exportUnconfirmed` 返回空 `TblExportData`（仅含 id 等默认字段），导致文件下载表产生异常记录——文件名为空、fileUrl 为空、status 不为 1，前端下载记录列表出现不可用的下载项。
2. **导出接口缺少项目级权限校验**：`exportUnconfirmed` 及兄弟导出接口 `getScanIssueQuery1`（社区导出）均未做项目级鉴权，任意 userId 均可触发导出，存在越权风险。

业务 Issue：暂不关联（用户确认）。

交付 PR：openlibing/openlibing-sca#406（已合并，ms_export → master）。

## 背景

- manual-version-scan-auth（本仓 spec 已归档）为版本扫描接口建立了 `CommonService.verifyProjectMemberPermission` 项目成员鉴权能力（项目成员 / 全局 admin / 全局 platform_operater 放行），但 license 导出接口未接入该门禁。
- `exportUnconfirmed` 在三个空数据分支直接 `return new TblExportData()`，未生成文件、未走 OBS 上传，但 Controller 已先写入下载表记录，形成脏数据。

## 验收标准

- [x] 无扫描记录 / 无有效 scanIds / 无待确认数据三个分支均生成仅含表头的空 Excel，返回正常 `TblExportData`（文件名、fileUrl 正常，status=1）
- [x] `exportUnconfirmed` 新增可选参数 `projectId`，异步导出任务前同步校验项目成员权限，非成员且非全局角色返回 403（PermissionException 语义）
- [x] 兄弟导出接口 `getScanIssueQuery1`（社区导出）接入同一门禁，防止绕过新导出门禁
- [x] `projectId` 未传时仅全局 admin / platform_operater 可导出，普通用户须携带 `projectId`（相对原「无门禁」行为属预期收紧，见 design.md「风险 & 缓解」）
- [x] 鉴权失败时不创建下载记录、不触发导出任务、不执行导出
- [x] `LicenseControllerTest` 覆盖 403 拒绝与放行场景；`LicenseServiceImplTest` 覆盖三个空数据分支导出仅含表头文件
- [x] 自动确认触发关键词默认值与 sca-action 实际评论格式对齐（`/sca-review-pass`）

## 影响范围

- openlibing-sca 仓：analysis 模块 LicenseController / LicenseServiceImpl / ConfirmReviewServceImpl 及对应测试
- 接口契约变化：两个导出接口新增**可选**参数 `projectId`；不传时仅全局 admin / platform_operater 可导出，普通用户调用方须同步携带 `projectId`，否则 403（前端需适配传参）
