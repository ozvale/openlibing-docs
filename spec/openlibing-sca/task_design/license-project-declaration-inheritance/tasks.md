# DM 扫描项目级 License 声明继承 — 实现任务

## 进度: 7/7 complete

- [x] T1: PR 扫描补拷项目级声明文件 — `DownLoadFilesUtils.copyProjectLevelFiles` / `isProjectLevelPath`，在 `prDownLoadSenceFromGitcode` 的 `processAndCopyFiles` 之后、wfp 生成之前调用；检视加固为 `walkFileTree` + `.git` 剪枝 + 尽力而为语义（`a9268dc2`、`99e2026f`）
- [x] T2: license-scanner 聚合项目级 license — `getSourceData` 新增顶层 `project_license`（窄口径 `checkProjectLicenseSource`、`(name, path)` 去重、剥扫描根前缀），兼容 scancode 31.x / 32.x，路径分隔符加固（`9f1afd71`、`9ed99f93`、`bb2dde21`、`f91dce6d`、`250cf49c`）
- [x] T3: Java 解析与条目模型 — `parseProjectLicenses`（`source=license_file`、`sourceFile` 归一化与去重兜底）、`LocalLicense.sourceFile`、`DMContastName` 三个新常量；文件自身条目记录所在文件路径（`9de25ac9`、`3a6959a6`、`173063c2`）
- [x] T4: 继承兜底判定 — 既有规则告警后触发、`exactLicenseMatch` 完全匹配、继承条目写入 `localLicenses`、备注附来源文件；copyright 不继承项目级，改为 100% + license 干净自动放行；文件级条目不去重对齐 master（`1dd52512`、`57c39775`、`c62eca84`、`a53ea967`、`0250822e`、`bfac9b83` → `eed1834f` 回调）
- [x] T5: 就近原则 — `groupProjectEntriesByDir` / `nearestProjectEntries` / `parentDir`，子目录覆盖根目录、逐级向上、无声明不继承、缺 `sourceFile` 退回全量；备注、保存替换、回填均按就近条目匹配（`f60b3ba5`）
- [x] T6: 健壮性与性能修复 — 布尔 `approve_status` 容错 `String.valueOf`；`project_license` 每扫描解析一次随 `ProcessVersionBatchIssuesDto` 传递；继承条目逐 issue 副本；`WITH` 例外子句在 `replaceSpecialChars` / `normalizeLicense` 两处剥离；继承链路 `backfillInheritedSourceFile` 回填（`0b6e18bd`、`99e2026f`、`4222342b`）
- [x] T7: 测试与交付 — Java 新增 31 个用例（`OpenPersonDMScanDMServiceImplTest` 27、`DownLoadFilesUtilsTest` 3、`IntegrationApiServiceImplTest` 1），Python 新增 10 个用例；#414、#415 通过 CI 并合入 master

## 验证记录

| 验证项                                                                                           | 结果                                                                                                         |
| ------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------ |
| `OpenPersonDMScanDMServiceImplTest` / `DownLoadFilesUtilsTest` / `IntegrationApiServiceImplTest` | 通过（#414、#415 测试计划勾选）                                                                              |
| `tools/license-scanner/tests/test_sourceAnalyze.py`                                              | 通过                                                                                                         |
| CI（pre-commit + Build + license 扫描）                                                          | #414 `ci-pipeline-passed`，2026-12-10 合入；#415 `ci-pipeline-passed` + `lgtm` / `approved`，2026-12-11 合入 |

## 交付记录

| 提交       | 说明                                                                                                              | 所属 PR |
| ---------- | ----------------------------------------------------------------------------------------------------------------- | ------- |
| `a9268dc2` | feat(pr-scan): copy project-level license files into scan workspace                                               | #414    |
| `1dd52512` | feat(license): inherit project license only on exact match                                                        | #414    |
| `bfac9b83` | fix(dm): dedup local licenses and copyrights by name（已被 `eed1834f` 回调）                                      | #414    |
| `9de25ac9` | feat(license): write inherited project entries into local fields                                                  | #414    |
| `3a6959a6` | fix(license): mark inherited entries with license_file source                                                     | #414    |
| `6b9b692a` | fix(license): restrict 100% shortcut pass to files with own license（后续回调，净改动未触及 `checkLicenseMatch`） | #414    |
| `0250822e` | fix(license): keep 100% default-pass rule after project license inherit                                           | #414    |
| `c62eca84` | feat(license): auto-pass copyright when 100% matched and license clean                                            | #414    |
| `a53ea967` | refactor(license): drop project-level copyright inheritance                                                       | #414    |
| `57c39775` | fix(license): inherit project license only after base rules alert                                                 | #414    |
| `9ed99f93` | feat(license): record source file for project-level license entries                                               | #414    |
| `bb2dde21` | fix(license): keep all project license entries with source file                                                   | #414    |
| `eed1834f` | fix(license): drop dedup to align with master parse behavior                                                      | #414    |
| `173063c2` | feat(license): fill source file with own path for file-level entries                                              | #414    |
| `9f1afd71` | refactor(license): move project license extraction to license-scanner                                             | #414    |
| `4222342b` | feat(license): backfill sourceFile for inherited license entries                                                  | #414    |
| `f91dce6d` | fix(license-scanner): support scancode 32.x output in getSourceData                                               | #414    |
| `0b6e18bd` | fix(license): tolerate boolean approve_status from license-scanner                                                | #414    |
| `99e2026f` | fix(license): address AI review findings on project license inheritance                                           | #414    |
| `f60b3ba5` | fix(license): inherit nearest project license declarations per file                                               | #415    |
| `250cf49c` | fix(license): harden project license path handling per PR review                                                  | #415    |

- [openlibing/openlibing-sca#414](https://gitcode.com/openlibing/openlibing-sca/merge_requests/414)（合入提交 `189d752b`，2026-12-10）
- [openlibing/openlibing-sca#415](https://gitcode.com/openlibing/openlibing-sca/merge_requests/415)（合入提交 `e8ff81d9`，2026-12-11）
