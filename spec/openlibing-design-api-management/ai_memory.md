# openlibing-design-api-management AI Memory

本仓 AI 开发记忆：沉淀跨需求验证过的可复用规则，来源见各需求 `archive.md`。

## 仓库定位

API 设计与管理后端（Java 21 / Spring Boot / MySQL / Liquibase / POI），见 [系统设计索引](system_design/系统设计索引.md)。

## 稳定规则

- 提交前：相关模块 `mvn test` 全绿；pre-commit（gitleaks/Spotless/CheckStyle/PMD）全过——Spotless 可能自动改格式，**格式化后必须复跑测试**再提交。
- 开发分支从最新 `upstream/master` 拉出，fork（`eamon_xue/openlibing-design-api-management_development`）中转，经 PR 评审合入。
- 涉及统计/看板口径一律按 `compatibility` 聚合，禁止用 `severity` 做兼容性计数。

## 常见 AI 错误与规避

| 错误模式                        | 规避规则                                                                                    | 来源需求            |
| ------------------------------- | ------------------------------------------------------------------------------------------- | ------------------- |
| 中文直接拼 HTTP header          | header 值仅 ISO-8859-1；文件名必须 RFC 6266/5987 双文件名编码（URLEncoder + `%20`）         | export-filename-fix |
| 依赖 AWT 字体的用例在 CI 炸     | POI autoSizeColumn 类逻辑先探测 `getAvailableFontFamilyNames()`，无字体环境 Assumption 跳过 | export-filename-fix |
| GitCode CLI 建 PR 报 404 就重试 | 改名 fork 必须用 `--fork`；404 可能是误报，先 `pr list` 核实再决定                          | export-filename-fix |
| pre-commit 自动修复直接丢弃     | 钩子自动格式化产生 diff 属正常，复测后随提交一起进；误丢弃后重跑钩子可再生                  | 2026-12-29（教训）  |

## 最佳实践

### 慢 SQL 排查

- 先 EXPLAIN 确认执行计划（物化/LooseScan/FirstMatch 路径不同，索引列序结论不同）：本仓看板统计最终采用 `(compatibility_type, pr_id)` 复合索引（LooseScan + 覆盖索引，零回表）。
- `filtered=10.00` + MATERIALIZED 全表扫描是"过滤列无索引"的典型信号。

### 上报链路排障

- APM `accessToken unavailable` → Project.accessToken 为空（DB 配置缺失）；`Report exception` + 401 → token 无权访问跨组织仓或失效。两者均为配置问题，代码侧仅日志文案可优化。
