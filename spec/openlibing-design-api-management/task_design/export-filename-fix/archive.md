# Archive: 导出文件名编码修复 + UT 字体规避

## 最终结果

已合入 openlibing-design-api-management master（2026-12-29，提交 `5f016f7d`，3 文件 +67/-1）。

## 设计偏差记录

1. 提交流程：经 PR !350（fork 中转）完成评审提交，fix/export-filename-fontguard 分支合入 master。
2. UT 规避方案在 A/B/C 三案中选 C（Assumption 跳过）而非环境治本（CI 镜像装字体）或去 AWT 依赖（定宽列）——依据是生产容器实测有字体、模板导出正常，仅 CI runner 裸奔；风险最小且不动业务代码。

## 验证方式

- 31 用例全绿（Spotless 自动格式化后复测）；pre-commit 四钩子过；本地/远端 push hooks PASSED。
- 待部署验证项记录于 tasks.md（导出文件名实际效果）。

## 可复用经验

- 中文文件名进 HTTP header 必须 RFC 6266/5987 双文件名编码；`URLEncoder` 的 `+` 需替换为 `%20`。
- POI `autoSizeColumn` 依赖 AWT 字体：无 fontconfig 容器（CI/精简镜像）会 `Fontconfig head is null`；依赖字体的用例用 `GraphicsEnvironment.getAvailableFontFamilyNames()` 探测做 Assumption 跳过。
- GitCode CLI 跨仓 PR：fork 与官方同名时 `--head owner:branch`；**fork 改名**（如 `_development` 后缀）必须用 `--fork owner/fork-repo`，且 CLI 可能报 404 误报（服务端实际已建，用 `pr list` 核实）。
- Tomcat 对非法 header 的行为是移除该 header 并继续响应，不中断请求——下载类问题看响应头是否被剥。
