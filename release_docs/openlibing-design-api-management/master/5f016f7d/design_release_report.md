# openlibing-design-api-management 发布报告（2026-12-29）

- 分支：master
- HEAD：`5f016f7d`（基于 `89e9fa66`/!348 SpotBugs 白名单合入之后的快进）
- 数据库变更：同日已线上执行 `ADD INDEX idx_compat_pr (compatibility_type, pr_id)`（看板慢 SQL 优化，非本代码提交内容，运维侧完成）

## 变更清单

| 变更                                                                                                                                       | 类型 | 责任人    |
| ------------------------------------------------------------------------------------------------------------------------------------------ | ---- | --------- |
| 接口导出 Content-Disposition 按 RFC 6266/5987 双文件名编码，修复中文文件名导致 Tomcat 丢弃响应头（浏览器下载文件名丢失）；gitName 斜杠替换 | fix  | eamon_xue |
| generateTemplate 模板用例在无系统字体环境（CI 容器）Assumption 跳过，恢复 UT 通过与 JaCoCo 覆盖率报告产出                                  | test | eamon_xue |
| 新增导出文件名 2 个单测（RFC 5987 格式断言 / 空参数 400）                                                                                  | test | eamon_xue |

## 验证结果

- 单元测试：`mvn test` 相关模块 31 用例全绿（Spotless 格式化后复测）
- 质量门禁：pre-commit（gitleaks/Spotless/CheckStyle/PMD）+ 远端 hooks PASSED
- 生产问题对应：`Content-Disposition ... has been removed` WARN 消除（部署后生效）；CI 覆盖率报告恢复

## 风险与回滚

- 兼容性：`filename*=UTF-8''` 为现代浏览器标准，`filename=` 兜底为编码 ASCII；极老客户端显示编码串，不影响下载。
- 回滚：revert `5f016f7d` 单提交即可。
- 待部署验证：导出下载文件名显示 `接口导出_<owner>_<repo>_<时间戳>.xlsx`。
