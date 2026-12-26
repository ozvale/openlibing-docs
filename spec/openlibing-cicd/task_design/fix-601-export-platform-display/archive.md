# 交付归档：修复安全编译选项导出Excel平台字段显示

> Phase 5 最终归档（Light 模式缺陷修复）

## 需求锚点

- **业务 Issue**：https://gitcode.com/openlibing/openlibing-cicd/issues/601 （修复安全编译选项导出Excel平台字段显示，已随 PR #765 合入自动关闭）
- **业务 PR**：https://gitcode.com/openlibing/openlibing-cicd/merge_requests/765 （merged at 2026-12-25 15:53:23）
- **业务仓**：openlibing-cicd（后端 Java 服务）
- **模式**：Light（纯导出渲染映射，无 spec 五件套）
- **关联前端修复**：https://gitcode.com/openlibing/openlibing-cicd-web/issues/180 （前端 PR #225 已合入）

## 需求与实现

导出 Excel 的「平台」列由原始 `elf/pe/macho` 映射为 `Linux/Windows/Mac`，与前端 openlibing-cicd-web 保持前后端展示一致。

| 改动点                         | 实现                                                                                                                                                                        |
| ------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Sheet1「扫描概览」选项行平台列 | `buildOptionRows` 套 `row.setPlatform(displayPlatform(option.getPlatform()))`                                                                                               |
| Sheet2「文件扫描结果」平台列   | `buildFileResultRowsDynamic` 套 `row.add(detail.getPlatform() != null ? displayPlatform(detail.getPlatform()) : "--")`                                                      |
| `displayPlatform(String)` 方法 | 新增（package-private 便于测试）：elf→Linux / pe→Windows / macho→Mac + 别名（mach-o/macos/windows/linux 等）；null/blank→null；未知值 `toLowerCase(Locale.ROOT)` 后原样返回 |
| API 响应 VO                    | **不变**——`SecOptionOverviewVO` / `SecOptionFileDetailVO` 的 platform 仍返回原始 elf/pe/macho（前端已 map），避免双 map                                                     |

## 交付记录

### 业务 PR 提交链（head `4a0ff819`）

| commit     | 说明                                                                                                                                                                                                      |
| ---------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `776328ac` | fix(sec-option): 原始改动——新增 displayPlatform + Sheet1 buildOptionRows 套用 + 17 个单测                                                                                                                 |
| `4a0ff819` | fix(sec-option): apply displayPlatform to Sheet2 + Locale.ROOT + export test——修 atomgit-bot 3 条检视意见：Sheet2 buildFileResultRowsDynamic 套 displayPlatform + toLowerCase(Locale.ROOT) + 导出回读测试 |

### 变更文件（2 个）

| 文件                                | 改动                                                                                                                                                                      |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `SecOptionScanServiceImpl.java`     | 新增 `displayPlatform(String)`（elf→Linux/pe→Windows/macho→Mac + 别名；Locale.ROOT）；`buildOptionRows`（Sheet1）+ `buildFileResultRowsDynamic`（Sheet2）两处套用         |
| `SecOptionScanServiceImplTest.java` | `@ParameterizedTest @CsvSource`（16 组映射）+ 空值测试 + 导出回读测试 `doAsyncExportDetail_sheet2PlatformCellAppliesDisplayPlatform`；既有 2 条 Sheet2 平台断言 elf→Linux |

## 验证结论

| 项                                             | 结果                                                                                      |
| ---------------------------------------------- | ----------------------------------------------------------------------------------------- |
| `mvn test-compile`                             | 通过                                                                                      |
| `mvn test -Dtest=SecOptionScanServiceImplTest` | 128/128 passed（含 18 个 displayPlatform 相关测试，无回归）                               |
| pre-commit                                     | 全 Passed（Spotless Apply / CheckStyle / SpotBugs / PMD / gitleaks / detect-private-key） |
| CI（gitcode 平台）                             | 全绿                                                                                      |
| 接口变动检测                                   | 无接口变更（Excel 导出渲染，非 HTTP 接口契约；API VO 结构不变）                           |

## 设计偏差

无。实现与 Issue #601 需求一致（导出 Excel 平台列映射为 Linux/Windows/Mac，前后端一致），无偏离。

## 守卫轮次（atomgit-pr-fix-watch）

| 轮次 | 信号                                    | outcome                                                                     |
| ---- | --------------------------------------- | --------------------------------------------------------------------------- |
| 1    | ci_failed（CI 刚触发）                  | nochange（CI-running 误报）                                                 |
| 2    | unresolved_discussions:3（atomgit-bot） | fixed（Sheet2 + Locale.ROOT + 导出回读测试；3 条 diff_comment 全 resolved） |
| 3-4  | ci_failed（CI 重跑）                    | nochange（CI-running 误报）                                                 |
| 终态 | pr_merged                               | —                                                                           |

## 已知限制（watch.py）

同 cicd-web #225 归档记录：watch.py eventKey 的 `ci` 字段是 ciFailed 布尔，同 head 上「CI-running 误报」与「CI 真失败」eventKey 相同，once 去重后真失败不会被自动检测到——需 CI 跑完后 `resume` 重置 lastEventKey 再核实。本次 CI 全绿未触发该问题，记录备查。

## 关联

- 业务 Issue：https://gitcode.com/openlibing/openlibing-cicd/issues/601
- 业务 PR：https://gitcode.com/openlibing/openlibing-cicd/merge_requests/765
- 关联前端修复：https://gitcode.com/openlibing/openlibing-cicd-web/issues/180 （PR #225）
