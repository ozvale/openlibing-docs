# DM 扫描项目级 License 声明继承 — 需求提案

> 本文为合入后补录的 spec（补录日期 2026-12-15）。代码已通过 openlibing/openlibing-sca#414、openlibing/openlibing-sca#415 合入 master，本文按 Full 模式产物要求回填 proposal / design / tasks，用于追溯与复用。

## 1. 需求背景

DM 扫描（PR 门禁扫描 / 版本扫描）用 scancode 对工作区内每个文件做本地 license / copyright 检出，再与 scanoss 匹配到的开源组件 license / copyright 比对，得出兼容结论。实际仓库中大量源文件**自身没有文件头 license 声明**，license 由仓库根目录（或子目录）的 `LICENSE` / `COPYING` / `README` 等项目级声明文件承载，由此产生三类问题：

- **误报告警**：文件自身 license 检出为空时，既有规则必然判定 license 不匹配，运营需逐条人工确认，且结论依赖个人经验、不一致。
- **PR 扫描拿不到项目级声明**：PR 扫描工作区只包含 diff 变更文件，项目级声明文件未被 PR 修改时根本不在扫描范围内，即便想做继承也无数据来源。
- **两个阻断性缺陷**（随本需求一并修复）：
  - license-scanner 的 `getSourceData` 只读 scancode 31.x 的 `files[*].licenses` / `spdx_license_key`，升级到 scancode 32.x 后字段变为 `license_detections` / `license_expression_spdx`，文件 license 全部丢失；
  - license-scanner 向检出条目注入的 `approve_status` 是 Python 布尔（JSON `true/false`），Java 侧用严格类型的 `getString` 读取时抛异常，被 `analyzeUnConfirmedIssues` 捕获后**整个 analysisVersion 批次被静默跳过**。

## 2. 需求目标

1. 项目级声明文件进入 PR 扫描范围：PR 扫描在生成 scanoss wfp 之前，把 PR head 文件树中的项目级声明文件补拷进扫描工作区。
2. license-scanner 输出顶层 `project_license` 聚合（`[{name, source_file}]`），作为项目级 license 的单一事实来源；Java 侧只解析、不自行派生。
3. DM 解析继承：文件无自身 license 检出、且既有规则判定为告警时，按**就近原则**继承项目级 license 与开源 license 做完全匹配兜底，并在备注与 `localLicenses` 中标注来源文件。
4. 文件与开源组件匹配度 100% 且 license 无告警时，copyright 直接放行。
5. 兼容 scancode 32.x 输出；容错布尔型 `approve_status`，消除批次静默跳过。
6. 结果继承链路（第二次扫描继承第一次的确认结论）为历史条目回填 `sourceFile`。

## 3. 功能描述

### 做什么

| #   | 能力                               | 说明                                                                                                                                                                                                            |
| --- | ---------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| F1  | PR 扫描补拷项目级声明文件          | `DownLoadFilesUtils.copyProjectLevelFiles`：遍历 pr-repo 文件树（`.git` 子树剪枝），按与 license-scanner `checkRepoLicense` 同源的宽口径规则补拷到扫描工作区，复用 `copySingleFile` 的软链接 / 路径穿越防护     |
| F2  | license-scanner 聚合项目级 license | `sourceAnalyze.getSourceData`：新增顶层 `project_license`，窄口径（`license` / `copying` / `copyright` 关键词或 `.spec` 后缀，深度 ≤3），条目携带 `source_file`（仓内相对路径），按 `(name, path)` 去重         |
| F3  | scancode 31.x / 32.x 双版本兼容    | 同时读取 `licenses` + `spdx_license_key` 与 `license_detections` + `license_expression_spdx`                                                                                                                    |
| F4  | Java 解析项目级条目                | `OpenPersonDMScanDMServiceImpl.parseProjectLicenses`：`source=license_file`、`sourceFile=声明文件路径`（反斜杠归一化、`(name, source_file)` 去重兜底）                                                          |
| F5  | 就近原则继承兜底                   | `anlysisLicenseAndCopyright`：既有规则告警 + 文件无自身 license + 存在就近声明 → 继承最近一层声明目录内的全部条目做完全匹配；备注 `LICENSE_INHERIT_MATCH` / `LICENSE_INHERIT_NOT_MATCH` 并附「（来源文件: …）」 |
| F6  | 条目级来源落库                     | `LocalLicense.sourceFile`：文件自身检出条目记录所在文件路径；无自身 license 时以就近项目级条目副本（逐 issue 复制，避免并发串改）替换保存                                                                       |
| F7  | copyright 100% 自动放行            | `matched=100%` 且 `licenseStatus=SUCCESS` → copyright 直接通过，备注 `COPYRIGHT_100_LICENSE_MATCH`                                                                                                              |
| F8  | SPDX `WITH` 例外子句剥离           | `replaceSpecialChars` 与 `IntegrationApiServiceImpl.normalizeLicense` 两处归一化点统一剥离 `X WITH Y` 的 `WITH Y`，仅比对主 license                                                                             |
| F9  | 布尔 `approve_status` 容错         | `parseLicenses` 改用 `String.valueOf(obj.get(...))`，与 licenseVersion 路径口径一致                                                                                                                             |
| F10 | 继承链路回填 `sourceFile`          | `resultInheritV3.backfillInheritedSourceFile`：继承条目缺 `sourceFile` 时，`license_file` 条目按名称匹配就近项目级条目回填，`scancode` 条目回填当前文件路径；仅补展示字段                                       |
| F11 | 项目级条目按扫描解析一次           | `IntegrationApiServiceImpl.parseProjectEntries` 解析一次后随 `ProcessVersionBatchIssuesDto.projectEntries` 传递，避免每个 issue 批次重复解析 MB 级 JSON                                                         |

### 不做什么

- **不继承项目级 copyright**：无论文件头有无 copyright，copyright 均直接与开源侧比对（初版实现已在 `a53ea967` 移除）。
- 不新增 source 契约值：继承条目复用既有枚举 `license_file`，与 `/open/scan/scanIssue/query` 接口契约对齐。
- 不改动 `checkLicenseMatch` 既有规则（含 `100%` 且非 copyleft → `COMPLETELY_MATCH`）：继承只在既有规则告警之后作为兜底触发。
- 不对文件级 license / copyright 检出做同名去重（对齐 master 解析行为，`eed1834f`）。
- 不涉及前端改动、不涉及 scanoss 侧规则。

## 4. 验收标准

| #     | 验收项                     | 预期结果                                                                                                                                                                       | 证据                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| ----- | -------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| AC-1  | PR 扫描补拷项目级声明文件  | 根目录 `LICENSE` 等声明文件以仓内相对路径拷入工作区；深度 >3、黑名单扩展名、`.git` 内文件不拷贝；遍历 / 单文件拷贝失败仅告警不中断 PR 下载                                     | `DownLoadFilesUtilsTest`：`copyProjectLevelFiles_copiesRootLicenseWithRelativePath`、`copyProjectLevelFiles_skipsDeepUnmatchedGitAndBlacklisted`、`isProjectLevelPath_alignsWithCheckRepoLicense`                                                                                                                                                                                                                                                    |
| AC-2  | `project_license` 聚合     | 仅窄口径声明文件（`license` / `copying` / `copyright` / `.spec`）的条目进入聚合，`readme` / `notice` 不进入；`(name, path)` 去重；`source_file` 为剥掉扫描根前缀的仓内相对路径 | `test_sourceAnalyze.py`：`test_project_license_aggregated_for_declaration_file`、`test_project_license_excludes_non_declaration_files`、`test_project_license_dedups_same_name_and_path`、`test_project_license_spec_suffix`、`test_project_license_strips_scan_root_prefix`、`test_project_license_prefixed_depth3_declaration_aggregated`、`test_project_license_prefixed_depth4_excluded`、`test_project_license_empty_when_no_declaration_files` |
| AC-3  | scancode 32.x 兼容         | 仅有 `license_detections` / `license_expression_spdx` 的输出能正常解析出文件 license 与 `project_license`                                                                      | `test_project_license_scancode32_license_detections`                                                                                                                                                                                                                                                                                                                                                                                                 |
| AC-4  | 继承兜底触发条件           | 仅当既有规则告警、文件无自身 license 且存在就近声明时触发；文件有自身 license 时不继承                                                                                         | `testAnlysisLicenseAndCopyright_InheritLicense_ExactMatch`、`..._InheritLicense_NotMatch`、`..._HeaderLicensePresent_NoInherit`                                                                                                                                                                                                                                                                                                                      |
| AC-5  | 就近原则                   | 子目录声明覆盖根目录；逐级向上取最近一层；向上到根仍无声明不继承；同目录多声明文件全取；条目全缺 `sourceFile` 时退回全量                                                       | `testAnlysisLicenseAndCopyright_InheritNearest_SubdirDeclarationOverridesRoot`、`..._WalksUpToNearestLevel`、`..._NoDeclarationAbove_NoInherit`、`..._SameDirDeclarationsAllTaken`、`..._BlankSourceFileFallsBackToAll`                                                                                                                                                                                                                              |
| AC-6  | 完全匹配语义               | 两侧归一化（含 `WITH` 剥离、`LicenseRef-scancode-` 前缀剥离、别名归一）后集合相等才匹配；开源侧无 license 名称时放行                                                           | `..._InheritLicense_RemoteEmpty_Pass`、`..._WithClauseStripped_InheritFallbackMatch`、`testReplaceSpecialChars_StripsWithClause`、`testNormalizeLicenseStripsWithExceptionClause`                                                                                                                                                                                                                                                                    |
| AC-7  | 来源标注                   | 兜底备注附「（来源文件: …）」；`localLicenses` 中文件自身条目 `sourceFile=当前文件`，继承条目 `source=license_file` 且 `sourceFile=声明文件`                                   | `testParseProjectLicenses*`、`testAnlysisLicenseAndCopyright_*`                                                                                                                                                                                                                                                                                                                                                                                      |
| AC-8  | copyright 100% 自动放行    | `matched=100%` 且 license 通过时 copyright 直接通过并标注 `COPYRIGHT_100_LICENSE_MATCH`；文件头无 copyright 同样适用                                                           | `..._100PercentLicensePass_CopyrightAutoPass`、`..._100PercentHeaderlessCopyrightAutoPass`                                                                                                                                                                                                                                                                                                                                                           |
| AC-9  | 布尔 `approve_status` 容错 | 注入值为 JSON `true/false` 时解析为字符串 `"true"/"false"`，不抛异常、批次不跳过                                                                                               | `testGetLocalLicenseAndCopyright_BooleanApproveStatus`                                                                                                                                                                                                                                                                                                                                                                                               |
| AC-10 | 继承链路回填               | 继承的 `license_file` 条目缺 `sourceFile` 时按就近条目名称回填；`scancode` 条目回填当前文件；仅声明文件不在祖先链上时不误回填                                                  | `testResultInheritV3_BackfillsInheritedSourceFile`、`..._BackfillMatchesNearestDeclaration`、`..._BackfillSkipsDeclarationOnlyOutsideAncestorChain`                                                                                                                                                                                                                                                                                                  |
| AC-11 | 项目级条目按扫描解析一次   | `processVersionJsonFile` 解析一次 `project_license` 并随 DTO 传入各批次                                                                                                        | `IntegrationApiServiceImplTest`（`parseProjectEntries` 相关用例）                                                                                                                                                                                                                                                                                                                                                                                    |
| AC-12 | 不做同名去重               | 文件级 license / copyright 重复条目保留                                                                                                                                        | `testGetLocalLicenseAndCopyright_KeepsDuplicateLicensesAndCopyrights`、`testLicenseVersion_KeepsDuplicateLicenses`                                                                                                                                                                                                                                                                                                                                   |
| AC-13 | CI 流水线                  | pre-commit + Build + license 扫描通过                                                                                                                                          | #414、#415 均 `ci-pipeline-passed` 并合入 master                                                                                                                                                                                                                                                                                                                                                                                                     |

## 5. 影响范围

- **后端（Java）**：`openlibing-sca` 的 PR 扫描下载链路、DM license/copyright 解析、结果继承链路；共 6 个源文件（+456 行左右）。
- **工具链（Python）**：`tools/license-scanner/src/reposca/sourceAnalyze.py`（+63 行），移除 `jsonpath` 依赖引用。
- **数据结构**：`LocalLicense` 新增 `sourceFile` 字段（随 Mongo `license_issue.localLicenses` 落库，展示用途）；license-scanner 输出新增顶层 `project_license`（内部契约）。
- **行为变化**：新扫描结果中 license/copyright 条目数可能增加；此前不存在继承兜底，无存量结论被改写。

## 6. 关联信息

- 业务仓 / 分支：`qq_39751731/openlibing-sca` `ms_scan` → `openlibing/openlibing-sca` `master`
- 代码区间：`e25ce315`（!408 合入点）.. `250cf49c`，共 21 个提交，11 个文件，+1569 / -40
- 交付 PR：
  - [openlibing/openlibing-sca#414](https://gitcode.com/openlibing/openlibing-sca/merge_requests/414) `feat(license): inherit project license and copyright in DM scan`（19 个提交，+1223 / -40，2026-12-10 合入，标签 `ai-assisted`）
  - [openlibing/openlibing-sca#415](https://gitcode.com/openlibing/openlibing-sca/merge_requests/415) `fix(license): inherit nearest project license declarations per file`（2 个提交，+385 / -39，2026-12-11 合入，标签 `ai-assisted` / `lgtm` / `approved`）
- 关联 Issue：两个 PR 的「关联 Issue」均留空；代码注释引用 `issue #414`（检视意见 #5，单次解析）与 `issue #185`（规则 3，`WITH` 剥离）。
- 同分支但不属于本 spec 的改动：#400 `perf(pr-scan): drop redundant full clone before PR head fetch` 合入时间早于分叉点，已由 `task_design/gitcode-pr-download-bandwidth/` 覆盖。
- 相关但不同的 spec：`task_design/license-file-inheritance/`（按文件内容 MD5 继承**人工分析结论**，PR #255），与本文的「项目级声明继承」是两套独立机制。
