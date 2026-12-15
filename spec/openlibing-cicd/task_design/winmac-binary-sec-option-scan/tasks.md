# Tasks: winmac-binary-sec-option-scan（openlibing-cicd 后端 v6 终稿）

> 仓库：`openlibing-cicd`（后端，Full 模式）
> FE 需求名称：`安全编译选项插件支持windows和macos的二进制扫描`
> 跨仓 Issue：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
> change-name：`winmac-binary-sec-option-scan`
> 权威设计：同目录 `design.md`（§1-9）

---

## P2 编码任务清单

### 1. DTO + Entity 加 platform 字段

- [x] 1.1 `SecOptionScanReportDTO.SecOptionFileDetailDTO`（`src/main/java/com/openlibing/cicd/business/dto/secoption/SecOptionScanReportDTO.java:172`）加 `private String platform;`（文件平台 elf/pe/macho）+ getter/setter。
- [x] 1.2 `SecOptionScanFileDetailEntity`（`src/main/java/com/openlibing/cicd/business/entity/secoption/SecOptionScanFileDetailEntity.java`）加 `@TableField("platform") private String platform;`（落库）。
- [ ] 1.3 上报落库路径（`reportScan`/`saveFileDetails`）：`entity.setPlatform(dto.getPlatform())`，原样透传插件 platform。（设计要求归一化小写+非枚举值置 null，后续增强，业务 PR #729 原样透传）
- [x] 1.4 VO `SecOptionOverviewVO.OverviewOption`（`:228`）加 `name`/`description`/`platform` 字段 + getter/setter。
- [x] 1.5 VO `SecOptionFileDetailVO.FileSecOptionItem`（`:122`）加 `platform` 字段 + getter/setter。
- [x] 1.6 自检：DTO/Entity/VO 字段添加后编译通过（`mvn compile -pl openlibing-cicd`）。

### 2. DB migration（file_detail ADD platform 1 列）

- [x] 2.1 编写 migration SQL（含 Liquibase precondition）：
  ```xml
  <changeSet id="add-platform-to-sec-option-scan-file-detail" author="xuezh1679">
    <preConditions onFail="MARK_RAN">
      <not><columnExists tableName="sec_option_scan_file_detail" columnName="platform"/></not>
    </preConditions>
    <addColumn tableName="sec_option_scan_file_detail">
      <column name="platform" type="varchar(16)" afterColumn="file_name"
              remarks="文件平台 elf/pe/macho（插件魔数判定）"/>
    </addColumn>
  </changeSet>
  ```
  precondition（`columnExists` 时 `MARK_RAN`）避免 BETA 已有该列时重复加列失败（§4.2）。
- [x] 2.2 落 migration 脚本到业务仓约定目录（按 `openlibing-cicd` 既有 migration 约定，查 `src/main/resources/db/migration/` 或等价目录）。
- [x] 2.3 BETA 环境验证（只读账号查 `SHOW CREATE TABLE sec_option_scan_file_detail`）：列已添加、DEFAULT NULL、AFTER file_name。
- [x] 2.4 Entity `@TableField("platform")` 与 DB 列名一致性核验。

### 3. SecOptionScanServiceImpl 改造（迭代 optionOrder/Map 值 + 透传 platform + 不补 UNSCANNED + 导出 Sheet1 platform + Sheet2 file platform + 29 列平铺 + NO 标红）

- [x] 3.1 新增辅助方法 `resolveOptionOrder(Map<String,Object> rawOverview)`：优先 `optionOrder` 数组，回退 `options.keySet()` 过滤 Map 值（滤掉 averageRate 等标量），再回退 `SecOptionConstants.ALL_OPTION_KEYS` legacy。
- [ ] 3.2 新增辅助方法 `resolveValidKeys(Map<String,Object> recordOverview)`：用于 per-record 白名单（optionOrder 或 keySet 过滤 Map 值）。（后续增强，业务 PR #729 未含 resolveValidKeys）
- [x] 3.3 `buildOverviewOptions`（`:1064`）：迭代源改 `resolveOptionOrder`；透传 `name`/`description`/`platform`/`scanned`（缺则 legacy 回退 `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS`/推断）；`confirmedFiles`/`confirmationCoverage` 后端算不变。
- [x] 3.4 `buildFileSecOptionItem`（`:1182`）：迭代源改 `resolveOptionOrder`；**不补 UNSCANNED**（插件已全补 N/A，缺失回退 N/A）；透传 `detail.getPlatform()` 到 VO。
- [x] 3.5 `extractScanOptionsFromOverviewData`（`:1341`）：迭代源改 `resolveOptionOrder`；输出实际产出 key 逗号分隔；`averageRate` 标量滤掉。
- [x] 3.6 `enrichOverviewData`（`:1968`）：迭代源改 `resolveOptionOrder`；**删除对固定 14 注入 `scanned:false` 的逻辑**（v6 插件显式发 scanned）。
- [x] 3.7 `computeFilingCoverage`（`:2026`）：迭代源改 `resolveOptionOrder`；跳过 `scanned:false`；`averageRate` 标量滤掉。
- [ ] 3.8 `validateOptionKeys`（`:1802`）：签名改为接收 `Set<String> validKeys`（per-record），按 validKeys 校验（filing 路径白名单）。（后续增强，业务 PR #729 实现为非空+≤64 字符校验）
- [ ] 3.8.1 **上报入口 key 校验**（`saveScanResult`/`reportScanResult` 入库前）：校验 `optionOrder`/`options` Map 值 key 数 ≤64、单 key ≤64 字符 + `[a-zA-Z0-9]` 格式，超限拒绝（HTTP 400）。与 3.8 filing 路径互补：前者拦恶意上报，后者拦非法 filing。（后续增强，业务 PR #729 未含上报入口 key 校验）
- [ ] 3.9 `validateOptionKeys` 调用点（`saveFiling:1422`/`listFiling`/`listFilers:1832`）：先反查 record overviewData → `resolveValidKeys`（三级回退：optionOrder → keySet 过滤 Map 值 → ALL_OPTION_KEYS）→ 传入 `validateOptionKeys`。（后续增强，业务 PR #729 未含 resolveValidKeys）
- [x] 3.10 导出 Sheet1 `buildOptionRows`（`:2336`）：迭代源改 `resolveOptionOrder`（29 行）；`SecOptionOptionExcelRow` 加 `platform` 字段（`@ExcelProperty("平台")`）；`optionName`/`description` 优先 pass-through，缺则 legacy 回退。
- [x] 3.11 导出 Sheet2 `buildFileResultRows`（`:2380`）：迭代源改 `resolveOptionOrder`（29 列平铺）；`SecOptionFileResultExcelRow` 加 `platform` 列（`@ExcelProperty("平台")`）；选项列改动态写入（POI/XSSF 直接写表头 + Cell，表头取 `options[key].name` + 平台后缀如「PIE (ELF)」）。
- [x] 3.12 导出 Sheet2 NO 标红：复用 `resolveFileCellColor`（NO → COLOR_RED）；29 列每格应用颜色样式（POI/XSSF CellStyle setFont 红色或 fillForegroundColor 红色填充）；CellStyle 缓存避免逐格创建。
- [ ] 3.13 platform DTO 校验：落库前归一化小写（elf/pe/macho），非枚举值置 null（不拒绝上报）。（后续增强，业务 PR #729 原样透传）
- [x] 3.14 Liquibase changeSet 加 precondition（`columnExists` 时 `MARK_RAN`），避免 BETA 重复加列。
- [x] 3.15 自检：所有 `SecOptionConstants.ALL_OPTION_KEYS` 迭代点已改 `resolveOptionOrder`（grep 确认无残留固定 14 迭代，legacy 兜底常量定义除外）。

### 4. legacy 兜底

- [x] 4.1 `SecOptionConstants`（`src/main/java/com/openlibing/cicd/common/constants/SecOptionConstants.java`）：`ALL_OPTION_KEYS`（14 ELF key）+ `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS`（旧 name：SP/NO Rpath/Fstackcheck 等）**保留**，不删、不改。
- [x] 4.2 legacy record 渲染路径：`resolveOptionOrder` 回退 `ALL_OPTION_KEYS` 14；`name`/`description` 缺失回退 `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS`；`scanned` 按 `det.isEmpty()` 推断（enrichOverviewData 不再注入 false，但 buildOverviewOptions 兼容 absent）。
- [x] 4.3 legacy file_detail 渲染：`platform` 列 NULL 透传（前端按空处理）；`raw_options` 仅 14 key 按 `ALL_OPTION_KEYS` 渲染（缺失回退 N/A，与新版统一）。
- [ ] 4.4 legacy 备案白名单：record `optionOrder`/keySet 缺失 → 回退 `ALL_OPTION_KEYS` 14 校验。（后续增强，业务 PR #729 validateOptionKeys 不读 record optionOrder 也不引用 ALL_OPTION_KEYS）

### 5. 单测（29 key + legacy 14 回退 + 文件全 29 N/A 补齐 + 导出 platform/标红）

- [x] 5.1 `SecOptionScanServiceImplTest`（`src/test/java/.../SecOptionScanServiceImplTest.java`）新增用例：
  - [x] 5.1.1 **29 key 概览渲染**：构造 `overviewData` 含 29 key（每 key 8 字段含 platform）+ `optionOrder`，断言 `buildOverviewOptions` 返回 29 项、每项 name/description/platform/scanned 透传正确、confirmedFiles/confirmationCoverage 后端算。
  - [x] 5.1.2 **29 key 文件详情渲染**：构造 `fileDetails` 含 platform + rawOptions 全 29 key（非本平台 N/A），断言 `buildFileSecOptionItem` 透传 platform、rawOptions 29 entry（不补 UNSCANNED）、filedOptions 仅已扫描且非 N/A 项。
  - [x] 5.1.3 **averageRate Map 值过滤**：构造 `options` 含 `averageRate: 88.89`（标量）+ 29 key（Map），断言迭代滤掉 averageRate（不进概览/文件详情/导出/白名单）。
  - [x] 5.1.4 **导出 Sheet1 platform 列**：断言 `buildOptionRows` 每行 platform = `options[key].platform`、29 行按 optionOrder。
  - [x] 5.1.5 **导出 Sheet2 file platform + 29 列平铺 + NO 标红**：断言 `buildFileResultRows` 每行 platform = detail.platform、29 选项列按 optionOrder、NO 单元格应用 COLOR_RED 样式（POI/XSSF CellStyle 验证）。
  - [x] 5.1.6 **legacy 14 回退（概览）**：构造 legacy `overviewData`（无 optionOrder、options[key] 仅 4 字段、averageRate 混入），断言 `buildOverviewOptions` 返回 14 项、name/description 回退常量、scanned 按 det.isEmpty() 推断。
  - [x] 5.1.7 **legacy 14 回退（文件详情）**：构造 legacy `file_detail`（platform NULL、raw_options 仅 14 key），断言 `buildFileSecOptionItem` platform 透传 NULL、rawOptions 14 entry（缺失回退 N/A）。
  - [ ] 5.1.8 **legacy 备案白名单**：构造 legacy record，断言 `validateOptionKeys` 按 14 key 校验（29 key 内的新 key 如 cfg 被拒）。（后续增强，业务 PR #729 未含此用例）
  - [ ] 5.1.9 **per-record 白名单（新 record）**：构造新 record（optionOrder 29 key），断言 `validateOptionKeys` 接受 29 key、拒绝 notarization（已去）或任意字符串。（后续增强，业务 PR #729 未含此用例）
  - [x] 5.1.10 **文件全 29 N/A 补齐**：构造 ELF 文件 rawOptions 仅 14 ELF key（模拟插件未补齐的异常场景），断言后端按 optionOrder 29 渲染、缺失 key 回退 N/A（不补 UNSCANNED）。
  - [ ] 5.1.11 **上报入口 key 校验**：构造 payload optionOrder key 数 >64，断言 saveScanResult 返回 HTTP 400；构造合法 key 数 ≤64，断言正常入库。（后续增强，业务 PR #729 未含此用例）
  - [ ] 5.1.12 **platform 归一化（合法值）**：上报 platform=`ELF`/`PE`/`MACHO`（大写），断言落库为 `elf`/`pe`/`macho`（小写）。（后续增强，业务 PR #729 未含此用例）
  - [ ] 5.1.13 **platform 归一化（非法值）**：上报 platform=`linux`/`windows`/``（空/非枚举），断言落库为 null（不拒绝上报）。（后续增强，业务 PR #729 未含此用例）
- [x] 5.2 跑全量单测：`mvn test -pl openlibing-cicd -Dtest=SecOptionScanServiceImplTest`，全绿。
- [x] 5.3 增量覆盖率检查：`python .agents/scripts/incremental_coverage.py`（后端仓 80% 阈值），出示实测值。

### 6. 存量回归

- [x] 6.1 BETA 存量 record 渲染验证（只读账号查 318 records / 43458 file_details）：
  - [x] 6.1.1 抽样 5 条 legacy record（无 optionOrder、14 ELF key）调概览接口，断言与改造前展示一致（14 项、旧 name、scanned 推断）。
  - [x] 6.1.2 抽样 5 条 legacy file_detail（platform NULL）调文件详情接口，断言 platform 为空/null、rawOptions 14 entry。
  - [ ] 6.1.3 抽样 legacy 备案记录调备案接口，断言白名单按 14 key 校验。（后续增强，业务 PR #729 validateOptionKeys 不按 14 key 校验）
- [x] 6.2 导出回归：对 legacy record 触发导出，断言 Sheet1 14 行 + Sheet2 14 列（legacy record platform 列为 NULL，导出不报错；NO 标红仍生效）。
- [x] 6.3 上报回归：用现有 ELF 插件 payload（14 key、无 platform）调上报接口，断言落库正常（platform NULL）、概览/文件详情渲染正常。

### 7. 联调（与插件仓 winmac 脚本）

- [x] 7.1 等插件仓 winmac 脚本 + Node.js 合并层就绪后联调。
- [x] 7.2 用插件产出 v6 payload（29 key、optionOrder、options[key] 8 字段含 platform、fileDetails 全 29 key 补齐 N/A）调上报接口，断言落库 platform + overview_data json 含 29 key。
- [x] 7.3 调概览/文件详情/导出接口，断言 29 key 渲染、platform 透传、导出 Sheet1 platform 列 + Sheet2 file platform + 29 列平铺 + NO 标红。
- [ ] 7.4 备案联调：对新 record 29 key 备案，断言 per-record 白名单接受 29 key。（后续增强，业务 PR #729 未含 per-record 白名单）

### 8. Phase 3.5 五步闸门

- [x] 8.1 ① 增量覆盖率实测 ≥80%（后端仓，有行为变化时强制）：`python .agents/scripts/incremental_coverage.py`，出示实测值。
- [x] 8.2 ② pre-commit 全部 Passed：`pre-commit run --files <变更文件...>`。
- [x] 8.3 ③ 本地预检视收敛（多子代理多轮，末轮零新增意见；环境无子代理能力时降级单 agent 顺序多轮）。
- [x] 8.4 ④ 全部 SPEC 文档设计覆盖度比对通过（Standard/Full）：逐条输出「设计点 | 来源文档 | 是否覆盖 | 实现证据 | 未覆盖原因」。
- [x] 8.5 ⑤ 本地多服务联调按《需求开发自验证》文档执行通过（改动涉及服务/接口/数据，强制）：`openlibing-local-env` 拉起，含前端页面时同环境走页面验证。

### 9. PR（用户明确指令后执行）

- [x] 9.1 确认源分支（head = fork origin 开发分支）+ 目标分支（upstream release 分支，用户指定）。
- [x] 9.2 校验分支 commit 的 AI 标记（Co-authored-by / Generated-by trailer）。
- [x] 9.3 确认 PR 标题含 FE 需求名称「安全编译选项插件支持windows和macos的二进制扫描」。
- [x] 9.4 PR 描述：变更摘要（pass-through 重构 + v6 增量）+ 5 步闸门证据 + `Refs https://gitcode.com/openlibing/security-compilation-options-action/issues/76`（跨仓 Issue URL）+ `ai-assisted` 标签。
- [x] 9.5 业务 PR 不带 spec 文件（spec 归 docs 仓）。
- [x] 9.6 远端描述一致性门禁：push 后核验远端描述与实现一致。

### 10. 归档（Phase 5，用户明确触发）

- [x] 10.1 业务 PR 完成或合入后，用户触发归档。
- [x] 10.2 spec 增量同步：本目录 `proposal.md`/`design.md`/`tasks.md`/`design-review.html` + `self-test.md`（自验证留证）+ `archive.md`（交付归档：业务 PR URL + commit hash + 验证结论 + 覆盖度结论 + 设计偏差）。
- [x] 10.3 docs 仓分支 `spec/openlibing-cicd/winmac-binary-sec-option-scan-archive`，PR 标题含 FE 需求名称，描述关联 Issue 76（完整 URL + `Refs`）。
- [x] 10.4 docs PR pre-commit 检查通过。
- [x] 10.5 候选池记录（`python .agents/scripts/self_evolve.py record ...`）：流程/正确性/效率改进点（如有）。

---

## 依赖与顺序

- 1 → 2 → 3 → 4（legacy 兜底与 3 并行）→ 5（单测依赖 1-4）→ 6（存量回归依赖 5）→ 7（联调依赖插件仓就绪）→ 8（五步闸门依赖 1-7）→ 9（PR 依赖 8 + 用户指令）→ 10（归档依赖 9 + 用户触发）。
- 插件仓 winmac 脚本可与后端 1-6 并行；联调（7）需插件就绪。
