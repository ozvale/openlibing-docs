# 交付归档：安全编译选项产物详情页平台字段显示与列表滚动优化

> Phase 5 最终归档（Light 模式缺陷修复）

## 需求锚点

- **业务 Issue**：https://gitcode.com/openlibing/openlibing-cicd-web/issues/180 （[缺陷]:安全编译选项产物详情页前端展示问题，已随 PR #225 合入自动关闭）
- **业务 PR**：https://gitcode.com/openlibing/openlibing-cicd-web/merge_requests/225 （merged at 2026-12-24 12:06:27）
- **业务仓**：openlibing-cicd-web（前端子应用仓）
- **模式**：Light（纯 UI 改动，无 spec 五件套）

## Issue #180 三点诉求与实现

| Issue 要求                                | 实现                                                                                                           |
| ----------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| 1. 平台改为 Windows、Mac、Linux           | 三处「平台」列（产物详情汇总表、备案项列表、文件扫描结果弹窗）由原始 `elf/pe/macho` 映射为 `Linux/Windows/Mac` |
| 2. 安全编译选项后的括号里保持文件类型不变 | `getOptionLabel` 的 `(elf/pe/macho)` 后缀未动（仅平台列套 `displayPlatform`）                                  |
| 3. 右侧滚动条优化，不再遮挡               | package-detail 页禁止滚动（`overflow:hidden` 贯通），表格表体内部滚动（`height:100%` + flex 高度链）           |

## 交付记录

### 业务 PR 提交链（head `fb8dc43`）

| commit    | 说明                                                                                   |
| --------- | -------------------------------------------------------------------------------------- |
| `0c29ed6` | fix(sec-option): 平台字段显示 + 列表滚动（原始改动，5 文件）                           |
| `bf0e11d` | Merge upstream/master 进分支对齐（含 v6 前端 PR #217、nightly 病毒扫描 #218 等）       |
| `2399ca6` | style(sec-option): pre-commit prettier 格式化（3 文件）                                |
| `fb8dc43` | fix(sec-option): 补 `linux:'elf'`/`mac:'macho'` 反向别名（修 atomgit-bot P3 检视意见） |

### 变更文件（5 个，+70/-19）

| 文件                                              | 改动                                                                                                                 |
| ------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `src/views/SecurityOptions/constants.ts`          | 新增 `displayPlatform()`（elf→Linux/pe→Windows/macho→Mac）+ 补 `linux:'elf'`/`mac:'macho'` 反向别名                  |
| `src/views/SecurityOptions/PackageDetailPage.vue` | 页面 + subview-body 禁止滚动；subview-body 补 `display:flex` 打通 flex 高度链                                        |
| `src/views/SecurityOptions/PackageDetailView.vue` | 平台列套 `displayPlatform`；汇总表 `height:100%`；容器 `overflow:hidden`；summary-wrap flex 撑满                     |
| `src/views/SecurityOptions/FilingListView.vue`    | 平台列套 `displayPlatform`；备案表 `height:100%` + `filing-table` flex；容器 `overflow:hidden`；分页 `flex-shrink:0` |
| `src/views/SecurityOptions/FileDetailDialog.vue`  | 平台列套 `displayPlatform`（弹窗滚动未动）                                                                           |

## 验证结论

| 项                 | 结果                                                                                                   |
| ------------------ | ------------------------------------------------------------------------------------------------------ |
| ESLint（5 文件）   | 0 错误（2 个既有 `eqeqeq` warning 非本次引入）                                                         |
| pre-commit         | 全部 Passed（trailing-whitespace / end-of-file / gitleaks / detect-private-key / Prettier / ESLint）   |
| CI（gitcode 平台） | 6/6 全绿（pre-commit / build / ut / sca-pr-scan / malicious-code-pr-scan / oss-pr-scan）               |
| 合规检视           | yanzhaohong 合规检视通过                                                                               |
| 用户自测           | 平台列显示 Linux/Windows/Mac；汇总表/备案表表头固定、表体滚轮滚动；页面不滚动；选项名后缀仍 `(elf)` 等 |
| 接口变动检测       | 无接口变更（纯前端展示 + CSS）                                                                         |

## 设计偏差

无。实现与 Issue #180 三点诉求一致，无偏离。

## 守卫轮次（atomgit-pr-fix-watch）

| 轮次 | 信号                                                              | outcome                        |
| ---- | ----------------------------------------------------------------- | ------------------------------ |
| 1    | atomgit-bot P3（displayPlatform 反向别名缺失）                    | fixed（补 linux/mac 反向别名） |
| 2-3  | ci_failed（CI-running 误报，watch.py 无法区分 running 与 failed） | nochange                       |
| 4    | yanzhaohong 合规检视 ❌CI运行中                                   | nochange                       |
| 终态 | pr_merged                                                         | —                              |

## 已知限制（watch.py）

watch.py 的 eventKey `ci` 字段是 `ciFailed` 布尔（0/1），不含失败 check 数量。导致同一 head 上「CI 还在跑的误报」与「CI 真失败」eventKey 相同，once 去重后真失败不会被自动检测到——需 CI 跑完后 `resume` 重置 lastEventKey 再核实。本次 CI 全绿未触发该问题，但记录备查。

## 关联

- 业务 Issue：https://gitcode.com/openlibing/openlibing-cicd-web/issues/180
- 业务 PR：https://gitcode.com/openlibing/openlibing-cicd-web/merge_requests/225
