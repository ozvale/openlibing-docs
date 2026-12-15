# DM 扫描项目级 License 声明继承 — 技术设计

## 1. 方案概述

打通「**补拷项目级声明文件 → license-scanner 聚合项目级 license → Java 解析 → 就近继承兜底 → 条目级来源落库 / 继承回填**」链路：项目级 license 的提取收敛到 license-scanner（单一事实来源），Java 侧只在既有 license 规则告警、且文件自身无 license 检出时，按就近原则用项目级 license 做一次完全匹配兜底，并把来源文件写进备注和 `localLicenses`；同时修复 scancode 32.x 兼容与布尔 `approve_status` 导致的批次静默跳过。

```text
PR 扫描  prDownLoadSenceFromGitcode
           ├─ processAndCopyFiles            # 仅 diff 变更文件（既有）
           ├─ copyProjectLevelFiles          # F1 补拷项目级声明文件（新增，wfp 之前）
           └─ wfp → scanoss → scancode
版本扫描  整仓克隆，声明文件天然在工作区（无需补拷）

license-scanner  sourceAnalyze.getSourceData   # F2/F3
           └─ 顶层 project_license: [{name, source_file}]   # 窄口径、去重、剥扫描根前缀

Java 解析
           ├─ parseProjectLicenses            # F4  source=license_file, sourceFile=声明文件
           ├─ parseProjectEntries             # F11 版本扫描解析一次 → DTO.projectEntries
           └─ anlysisLicenseAndCopyright      # 每个 issue
                ├─ checkLicenseMatch          # 既有规则（含 100% && 非 copyleft → 放行）
                ├─ 继承兜底（仅 !isLicMatch && 无自身 license && 有就近声明）   # F5
                ├─ localLicenses 保存（自身条目记 sourceFile / 继承条目副本）   # F6
                └─ copyright：100% && license 通过 → 直接放行                 # F7

结果继承  resultInheritV3 → backfillInheritedSourceFile   # F10 仅补展示字段
```

## 2. 架构决策

| #   | 决策                                                                                    | 原因                                                                                                                                                                                                                                                                         |
| --- | --------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| D1  | 项目级 license 聚合由 license-scanner 输出 `project_license`，Java 仅解析（`9f1afd71`） | 初版在 Java 侧按路径自行派生项目级 license，与 Python 侧 `checkRepoLicense` 规则重复且易漂移；收敛后规则只有一份                                                                                                                                                             |
| D2  | **补拷用宽口径，聚合用窄口径**                                                          | 补拷必须包含 `readme` / `notice` / `third_party_open_source_software_notice` 等载体，否则 scancode 检不出其中的 license；但这些载体常罗列数十个第三方组件 license，若当作项目 license 会污染继承集合，因此聚合只取 `license` / `copying` / `copyright` 关键词或 `.spec` 后缀 |
| D3  | **就近原则**（#415，`f60b3ba5`）替代 #414 的全量集合继承                                | 全量集合会把 `{根目录, 子目录}` 合并后的声明套给每个文件：`third_party/libfoo` 下的文件继承根目录声明、根目录文件继承 `third_party` 声明，精确匹配兜底会「该失败的放行、该通过的失败」                                                                                       |
| D4  | 继承兜底只在既有规则告警之后触发（`57c39775`）                                          | 不改变既有规则的结论与备注；兜底只负责把「无自身 license」导致的误报救回来                                                                                                                                                                                                   |
| D5  | 完全匹配 = 归一化后集合相等；开源侧无 license 名称时放行                                | 继承是兜底语义，集合相等可避免「部分重叠即放行」；开源侧为空时无比对依据，沿用宽松口径                                                                                                                                                                                       |
| D6  | source 复用 `license_file`，新增 `LocalLicense.sourceFile` 字段                         | 不引入新的接口契约值；`sourceFile` 只做展示与回填，不参与判定                                                                                                                                                                                                                |
| D7  | 继承条目逐 issue 生成副本（`99e2026f`）                                                 | `compareLicenseAndCopyright` 按分片并发执行，共享同一批可变 `LocalLicense` 会被 `backfillInheritedSourceFile` 等后续逻辑跨 issue 串改                                                                                                                                        |
| D8  | 版本扫描中 `project_license` 解析一次随 DTO 传递（`99e2026f`）                          | `copyrightAndLicense` 可达 MB 级，放在每批回调里解析会被批次数放大                                                                                                                                                                                                           |
| D9  | `WITH` 例外子句在两处归一化点统一剥离                                                   | `GPL-2.0-only WITH Classpath-exception-2.0` 与 `GPL-2.0-only` 若不剥离则永远不相等；`replaceSpecialChars`（比对侧）与 `normalizeLicense`（别名归一侧）必须同口径                                                                                                             |
| D10 | `approve_status` 用 `String.valueOf(obj.get(...))` 读取                                 | 注入值是 Python 布尔透传，`getString` 严格类型校验抛异常会导致整个批次被静默跳过                                                                                                                                                                                             |
| D11 | 文件级 license / copyright 不做同名去重（`eed1834f`）                                   | 对齐 master 解析行为，避免与既有展示 / 统计口径不一致                                                                                                                                                                                                                        |
| D12 | copyright 不继承项目级；改为 100% + license 干净时自动放行（`a53ea967` / `c62eca84`）   | 项目级 copyright 声明与文件版权并非同一主体，继承会误放行；100% 匹配意味着文件与开源文件一致，license 又干净时 copyright 无需再比对                                                                                                                                          |
| D13 | 补拷为尽力而为（`99e2026f`）：`walkFileTree` + `.git` 剪枝 + 单文件失败跳过             | `Files.walk` + filter 仍会枚举 `.git/objects` 下海量对象文件；补充步骤失败不应拖垮整个 PR 文件下载                                                                                                                                                                           |

## 3. 涉及文件

| 文件                                                                                  | 操作 | 说明                                                                                                                                                                                                                                                                                                                       |
| ------------------------------------------------------------------------------------- | ---- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `src/main/java/com/openlibing/sca/analysis/utils/security/DownLoadFilesUtils.java`    | 修改 | 新增 `copyProjectLevelFiles` / `isProjectLevelPath` 与路径关键词、深度常量；`prDownLoadSenceFromGitcode` 在 `processAndCopyFiles` 之后调用补拷                                                                                                                                                                             |
| `tools/license-scanner/src/reposca/sourceAnalyze.py`                                  | 修改 | `getSourceData` 兼容 scancode 32.x、剥扫描根前缀、输出 `project_license`；新增 `checkProjectLicenseSource`；移除 `jsonpath` 引用                                                                                                                                                                                           |
| `src/main/java/com/openlibing/sca/analysis/entity/LocalLicense.java`                  | 修改 | 新增 `sourceFile` 字段                                                                                                                                                                                                                                                                                                     |
| `src/main/java/com/openlibing/sca/common/enums/DMContastName.java`                    | 修改 | 新增 `COPYRIGHT_100_LICENSE_MATCH`、`LICENSE_INHERIT_MATCH`、`LICENSE_INHERIT_NOT_MATCH`                                                                                                                                                                                                                                   |
| `src/main/java/com/openlibing/sca/common/domain/ProcessVersionBatchIssuesDto.java`    | 修改 | 新增 `projectEntries`                                                                                                                                                                                                                                                                                                      |
| `src/main/java/com/openlibing/sca/dm/service/impl/IntegrationApiServiceImpl.java`     | 修改 | 新增 `parseProjectEntries`；`processVersionBatchIssues` 向 `resultInheritV3` 透传 `projectEntries`；`normalizeLicense` 剥离 `WITH`                                                                                                                                                                                         |
| `src/main/java/com/openlibing/sca/dm/service/impl/OpenPersonDMScanDMServiceImpl.java` | 修改 | 新增 `parseProjectLicenses`、`exactLicenseMatch`、`groupProjectEntriesByDir`、`nearestProjectEntries`、`parentDir`、`backfillInheritedSourceFile`；`compareLicenseAndCopyright` / `anlysisLicenseAndCopyright` / `resultInheritV3` 增加 `projectEntries` 参数；`parseLicenses` 布尔容错；`replaceSpecialChars` 剥离 `WITH` |
| `src/test/java/.../DownLoadFilesUtilsTest.java`                                       | 修改 | +3 用例                                                                                                                                                                                                                                                                                                                    |
| `src/test/java/.../IntegrationApiServiceImplTest.java`                                | 修改 | `normalizeLicense` 剥离 `WITH` 用例                                                                                                                                                                                                                                                                                        |
| `src/test/java/.../OpenPersonDMScanDMServiceImplTest.java`                            | 修改 | +27 用例（继承兜底、就近原则、100% 放行、回填、布尔容错、不去重等）                                                                                                                                                                                                                                                        |
| `tools/license-scanner/tests/test_sourceAnalyze.py`                                   | 修改 | +10 用例（`project_license` 聚合规则、32.x 兼容）                                                                                                                                                                                                                                                                          |

## 4. 关键规则细节

### 4.1 补拷规则（Java，`isProjectLevelPath`）

- 输入为仓内相对路径（正斜杠），小写匹配。
- 路径段数 ≤ `3`（对齐 `sourceAnalyze.checkRepoLicense` 的 `pathDepth=3`）。
- 路径包含 `license` / `readme` / `notice` / `copying` / `third_party_open_source_software_notice` / `copyright` 任一关键词，或以 `.spec` 结尾。
- 排除扩展名黑名单（与 diff 文件拷贝共用 `fileSuffix`）。
- 与 diff 文件重叠时内容来自同一棵 pr-repo 树，重复拷贝幂等。

### 4.2 聚合规则（Python，`checkProjectLicenseSource`）

- 深度 ≤ 3（`lcsca` 类型）/ ≤ 4（`ref` 类型），与 `checkRepoLicense` 同源。
- 小写路径包含 `license` / `copying` / `copyright`，或以 `.spec` 结尾；**不含** `readme` / `notice` / `third_party_open_source_software_notice`。
- scancode 调用未加 `--strip-root`，输出路径首段为扫描根目录名：先统一为正斜杠，再剥掉首段得到仓内相对路径（`250cf49c` 加固：反斜杠路径先归一化再剥前缀，避免 `source_file` 被污染）。
- 仅对 `checkRepoLicense` 判定为项目级且 `checkProjectLicenseSource` 为真的文件聚合，按 `(name, relPath)` 去重，输出 `{'name': spdx_name, 'source_file': relPath}`。
- 名称沿用既有口径：`LicenseRef-scancode-public-domain-*` → `Public Domain`，其余剥 `LicenseRef-scancode-` 前缀。

### 4.3 继承判定（每个 issue）

```text
nearest = nearestProjectEntries(file)                 # 从文件所在目录逐级向上，取最近一层声明目录内全部条目
isLicMatch = checkLicenseMatch(localLics, remote, matched, hasCopyleft)   # 既有规则不变

if (!isLicMatch && localLics 为空 && nearest 非空):
    names = normalize(nearest[].name)                  # 惰性构建，仅兜底分支计算
    if names 非空:
        isLicMatch = exactLicenseMatch(names, remote)  # 归一化后集合相等；remote 无名称 → true
        fallback = true

licenseRemark = fallback ? (isLicMatch ? LICENSE_INHERIT_MATCH : LICENSE_INHERIT_NOT_MATCH)
                             + "（来源文件: a, b）"
                   : getLicRemark(...)                 # 既有备注不变

localLicenses = localLics 非空 ? localLics（每条 sourceFile = file）
                               : nearest 的逐 issue 副本（source = license_file, sourceFile = 声明文件）

copyrightAutoPass = matched == "100%" && licenseStatus == SUCCESS
isCopMatch = copyrightAutoPass || checkCopyrightMatch(localCops, remote) || 远端仅 huawei 版权
copyrightRemark = copyrightAutoPass ? COPYRIGHT_100_LICENSE_MATCH : 既有备注口径
```

### 4.4 就近选取（`nearestProjectEntries`）

- `groupProjectEntriesByDir`：按声明文件父目录分组，根目录为空串；缺 `sourceFile` 的条目不参与分组。
- 从当前文件父目录开始逐级向上，命中第一层即返回该目录全部条目；到根目录仍无 → 空列表（不继承）。
- 全部条目都缺 `sourceFile`（旧版 license-scanner 输出）→ 分组为空 → 退回全量条目，保持兜底可用。

### 4.5 继承回填（`backfillInheritedSourceFile`）

- 仅处理 `localLicenses` 中 `sourceFile` 为空的条目，且只在当前扫描解析出项目级条目时执行。
- `source=license_file`：按名称在就近条目中查找并回填声明文件路径（`putIfAbsent`，同名取首个）。
- `source=scancode`：回填当前 `scanFile`。
- 不改 `licenseStatus` / `licenseRemark` 等继承结论。

## 5. 风险 & 缓解

| 风险                                                                             | 缓解                                                                                    |
| -------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------- |
| 判定范围由全量改为就近（#415），此前被全量继承误放行的文件在新扫描中可能转为告警 | 属预期修正；存量扫描结果不受影响，仅新扫描生效                                          |
| 新扫描 license / copyright 条目数增加（继承条目 + 不去重）                       | 条目带 `source` / `sourceFile` 可区分来源；接口契约不变                                 |
| PR 扫描补拷遍历整棵 pr-repo 树                                                   | `.git` 子树 `SKIP_SUBTREE` 剪枝；单文件不可读跳过；整体失败降级为告警                   |
| 就近查找与惰性集合构建的开销                                                     | 分组为循环不变量，每批次计算一次；名称集合仅在兜底分支构建，有自身 license 的文件不计算 |
| MB 级 JSON 重复解析                                                              | 版本扫描解析一次随 DTO 传递；PR 扫描在 `getLocalLicenseAndCopyright` 内解析一次         |
| 并发分片共享可变 `LocalLicense`                                                  | 继承条目逐 issue 生成副本                                                               |
| 旧版 license-scanner 无 `project_license` / 条目无 `source_file`                 | `optJSONArray` 为 `null` → 空列表 → 不继承；条目全缺 `sourceFile` → 退回全量            |
| 路径分隔符不一致导致分组错位                                                     | Python 侧先归一化再剥根前缀；Java 侧 `parseProjectLicenses` 再做一次反斜杠归一化兜底    |
| 补拷引入路径穿越 / 软链接风险                                                    | 复用 `copySingleFile` 既有防护，不新增文件写入路径                                      |

## 6. 跨仓影响

无外部接口变化。内部契约变化：

- license-scanner → Java：输出新增顶层 `project_license`（可选字段，缺失即不继承）。
- Mongo `license_issue.localLicenses[]`：新增 `sourceFile` 字段（展示用途，`/open/scan/scanIssue/query` 契约不变）。

## 7. 验证方式

- Java 单测：`python scripts/run-mvn.py -Dtest=OpenPersonDMScanDMServiceImplTest,DownLoadFilesUtilsTest,IntegrationApiServiceImplTest test`
- Python 单测：`tools/license-scanner` 下运行 `tests/test_sourceAnalyze.py`
- CI：#414、#415 均通过 pre-commit + Build + license 扫描后合入。
