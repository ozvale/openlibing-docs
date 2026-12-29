# Proposal: 接口导出文件名编码修复 + 无字体环境 UT 规避

## 背景

两个生产/CI 实测问题（2026-12-29）：

1. **导出文件名丢失（生产日志实锤）**：`InterfaceManagementController#exportInterfaces` 把中文文件名（`接口导出_<owner>/<repo>_<时间戳>.xlsx`）直接写入 `Content-Disposition` 响应头。HTTP header 值仅支持 ISO-8859-1，Tomcat 序列化时抛 `UnmappableCharacterException` 并按规范**整个丢弃该 header**（日志：`has been removed from the response because it is invalid`，5 次/每次导出）。浏览器下载成功但文件名丢失（变随机串/URL 尾段）。次要问题：`GitUtil.getGitNameByUrl()` 返回 `owner/repo` 形态，斜杠拼入文件名属非法字符。
2. **CI UT 构建失败导致覆盖率报告缺失**：`ImportExportServiceImplTest.generateTemplate_shouldReturnValidExcel` 走 POI `autoSizeColumn`（依赖 AWT 字体），CI runner 容器无 fontconfig 抛 `Fontconfig head is null`；552 用例 1 Error → BUILD FAILURE → JaCoCo 覆盖率报告中断（第一阶段 report 因缺 jacoco.exec skipped，第二阶段因失败不执行）。

## 目标

1. 导出接口按 RFC 6266/5987 输出双文件名（`filename="<URL编码ASCII>"` + `filename*=UTF-8''<URL编码值>`），恢复浏览器正确显示中文原名；`owner/repo` 斜杠替换为 `_`。
2. `generateTemplate` 用例在无系统字体环境跳过（Assumption → Skipped 而非 Error），恢复 CI 的 UT 通过与覆盖率产出；有字体环境（本地/生产）行为不变。

## 非目标

- 不改 `ImportExportServiceImpl` 的 `autoSizeColumn` 逻辑（生产容器实测有字体、模板导出正常，仅 CI runner 裸奔）。
- 不统一 `tbl_prs.id`(bigint) 与 `tbl_pr_interfaces.pr_id`(varchar) 的类型债（另行跟进）。

## 影响面

- `InterfaceManagementController.java`：`exportInterfaces` 文件名构造与 header 输出。
- `ImportExportServiceImplTest.java`：新增 `systemFontsAvailable()` 前置假设。
- `InterfaceManagementControllerTest.java`：新增 2 用例（RFC 5987 头格式断言、空参数 400）。

## 风险

- 低。`filename*=UTF-8''` 为现代浏览器标准（RFC 5987），`filename=` 兜底为编码 ASCII；极老客户端仅显示编码串，不影响下载。
