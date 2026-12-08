# tasks.md — P2 编码实现步骤（v4：30 key 无复用）

> FE 需求名称：`安全编译选项插件支持windows和macos的二进制扫描`
> 关联 Issue：Refs openlibing/security-compilation-options-action#76
> 仓：`security-compilation-options-action`（插件开发，Full 模式）
> change-name：`winmac-binary-sec-option-scan`
> 设计权威：计划文档 §2.6（v4 目录）、§2.1（v3 架构）、§2.2（协议）、§7.4（分类机制 A）、§7.5（scanned A 方案）

---

## P2 编码 9 阶段

### 阶段 1：classify_artifact.py（流式魔数分类，机制 A）

- [ ] 1.1 新增 `src/bin/classify_artifact.py`：输入 artifact-path，流式魔数扫描（tarfile/zipfile 成员首字节），递归嵌套归档（不解压落盘），输出 `{elf:N, pe:M, macho:K}` 计数 JSON。
- [ ] 1.2 魔数判定：ELF `\x7fELF`、PE `MZ`（`0x4D5A`，进一步读 PE header 确认）、Mach-O `0xFEEDFACE`/`0xFEEDFACF`（32/64 位）、`0xBEBAFECA`（fat）。
- [ ] 1.3 归档格式覆盖面与 `sec_option_scan.py` 对齐：zip/ar/tar/.run。
- [ ] 1.4 安全：流式访问，无 zip-slip 落盘风险；成员路径校验镜像 `sec_option_scan.py` 同款防护。
- [ ] 1.5 单测：覆盖 ELF/PE/Mach-O/混合/嵌套归档/空归档/非二进制归档。

### 阶段 2：sec_option_scan_winmac.py（PE 8 + Mach-O 8 原生 key，lief）

- [ ] 2.1 新增 `src/bin/sec_option_scan_winmac.py`：自包含归档解压（复用 `sec_option_scan.py` 同款 zip-slip/tar-slip 防护）+ lief 解析 + PE/Mach-O 检测器 + `compute_summary`（镜像 ELF 结构，`averageRate` 放 `options` 内）。
- [ ] 2.2 **PE 检测器（PEDetector）产出 8 原生 key**（不复用 ELF）：
  - `dep`：`IMAGE_DLLCHARACTERISTICS_NX_COMPAT`（DEP）。
  - `dynamicBase`：`IMAGE_DLLCHARACTERISTICS_DYNAMIC_BASE`（DYNAMICBASE）。
  - `highEntropyASLR`：`IMAGE_DLLCHARACTERISTICS_HIGH_ENTROPY_VA`。
  - `cfg`：`IMAGE_DLLCHARACTERISTICS_GUARD_CF`（Control Flow Guard）。
  - `safeSEH`：Load Config `SEHandlerTable`/`SEHandlerCount`（SafeSEH）。
  - `gs`：`__security_cookie` 符号（/GS Stack Cookie）。
  - `authenticode`：`WIN_CERTIFICATE`（Authenticode 签名）。
  - `peStrip`：无 `IMAGE_DEBUG_DIRECTORY`（调试信息剥离）。
- [ ] 2.3 **Mach-O 检测器（MachODetector）产出 8 原生 key**（不复用 ELF）：
  - `mhPie`：`MH_PIE` flag。
  - `stackCanary`：`__stack_chk_fail`/`__stack_chk_guard` 符号。
  - `machoFortify`：`_FORTIFY_SOURCE`（`_chk` 函数）。
  - `machoStrip`：`LC_SYMTAB` nlist 剥离（`n_strx=0`/符号表空）。
  - `hardenedRuntime`：`LC_CODE_SIGNATURE` 带 `CS_RUNTIME`。
  - `libraryValidation`：Hardened Runtime `CS_VALID|CS_LIBRARY_VALIDATION` 标志。
  - `restrict`：`__RESTRICT` segment 存在。
  - `notarization`：公证票据 stapled。
- [ ] 2.4 **winmac 脚本自带元数据**（衍生决策 A）：每个检测器在 `overviewData.options[key]` 内联 `name`/`description`/`scanned:true`（与统计字段同层）。
- [ ] 2.5 `analyze_single(file)` → `{filePath, fileName, platform:'pe'|'macho', options}`；`compute_summary(details)` → `overviewData`（含 `optionOrder` 16 key、`averageRate` 在 options 内）。
- [ ] 2.6 lief 安装：仅在脚本启动且检测到 PE/Mach-O 后触发（复用现有 pip 测速+镜像+临时目录策略）；Linux-only 不装。
- [ ] 2.7 单测：每个 PE 检测器、每个 Mach-O 检测器、`compute_summary`、归档解压防护（zip-slip/tar-slip）。

### 阶段 3：index.js 多脚本调度 + optionOrder（30 key）+ ELF 补写自描述

- [ ] 3.1 `src/index.js` `SecOptionScanner.scan()` 扩展：
  - spawn `classify_artifact.py` → `{elf,pe,macho}`。
  - 按分类选脚本：仅 ELF → `sec_option_scan.py`；仅 PE/Mach-O → `sec_option_scan_winmac.py`；混合 → 两者都 spawn。
- [ ] 3.2 合并 `overviewData.options[key]`：每 key 仅本平台文件聚合（v4 无跨平台聚合）；`averageRate` 留 `options` 内。
- [ ] 3.3 注入 `optionOrder`（30 key 静态数组，ELF 14 → PE 8 → Mach-O 8）。
- [ ] 3.4 **衍生决策 A：ELF 补写自描述**：ELF 脚本字节不变不发自描述字段，Node.js 按 `ELF_OPTION_META`（14 项 `name`/`description`）补写 `overviewData.options[key].name/description/scanned:true`；PE/Mach-O 元数据由 winmac 脚本自带，Node.js 直接透传。
- [ ] 3.5 `fileDetails[].platform` 标签：合并时按脚本来源打 elf/pe/macho（per-file 单一）。
- [ ] 3.6 `setOutput` 30 key 各 `rate`/`total-files`/`yes-count`；`stackClash` 输出名改写为 `cIash`（`key.replace(/clash/gi, 'cIash')`，沿用 `src/index.js:406` 逻辑）。
- [ ] 3.7 `ATOMGIT_OUTPUT` 概览：按 `optionOrder`（30 key）输出，仅实际扫描到的项；兜底输出未列入 `ITEM_ORDER` 的扫描项（沿用现有逻辑）。
- [ ] 3.8 单测：分类分发逻辑、optionOrder 注入、ELF 元数据补写、setOutput 30 key、cIash 改写。

### 阶段 4：dist 重建

- [ ] 4.1 `npm run build`（rollup/ncc）重建 `dist/index.js`，确保 `src/` 与 `dist/` 一致（AGENTS.md 硬规则：JS Action 仓改动必须同步重建 dist）。
- [ ] 4.2 验证 `dist/index.js` 含新增 `classify_artifact.py` 调度、`sec_option_scan_winmac.py` 调度、`optionOrder` 30 key、ELF 补写逻辑。
- [ ] 4.3 `git diff dist/index.js` 确认无意外删除/篡改。

### 阶段 5：单测

- [ ] 5.1 `classify_artifact.py` 单测（阶段 1.5）。
- [ ] 5.2 `sec_option_scan_winmac.py` 单测（阶段 2.7）。
- [ ] 5.3 `src/index.js` 单测（阶段 3.8）。
- [ ] 5.4 增量行覆盖率 ≥100%（Action 插件仓，AGENTS.md 硬规则 D）：`python .agents/scripts/incremental_coverage.py` 实测，附 JSON 证据。
- [ ] 5.5 既有 ELF 单测全过（零回归）。

### 阶段 6：smoke test

- [ ] 6.1 本地 smoke：构造 ELF + PE + Mach-O 混合测试产物，运行插件，确认三端 key 全部上报。
- [ ] 6.2 验证 `overviewData.options[key]` 自描述字段（`name`/`description`/`scanned`）正确。
- [ ] 6.3 验证 `optionOrder` 30 key 序正确。
- [ ] 6.4 验证 `fileDetails[].platform` per-file 单一。
- [ ] 6.5 验证 absent vs N/A 语义：跨平台 key 在不适用平台脚本 absent；同平台内不适用项返回 N/A。

### 阶段 7：E2E（双平台）

- [ ] 7.1 GitCode E2E：`openlibing-test/openlibing-cicd-test` 自测仓 workflow，构造 ELF+PE+Mach-O 测试产物 → 扫描 → 断言三端上报（PE 的 `dep`/`dynamicBase`、Mach-O 的 `mhPie`/`hardenedRuntime` 等 v4 key 命中）。
- [ ] 7.2 GitHub E2E：`openlibing-test` 组织下测试仓 workflow，双平台回归（`github-action-onboarding` skill）。
- [ ] 7.3 验证 OIDC 联邦认证（`permissions: id-token: write`）+ APIG 签名（AKSK 模式）双通道正常。
- [ ] 7.4 验证上报到 BETA 后端，`overviewData`/`fileDetails` 落库正确（含 `platform` 列，后端仓协同）。

### 阶段 8：README

- [ ] 8.1 更新 `README.md`：v4 30 key 目录（ELF 14 + PE 8 + Mach-O 8，无复用）。
- [ ] 8.2 新增 PE 8 项检测说明（`dep`/`dynamicBase`/`highEntropyASLR`/`cfg`/`safeSEH`/`gs`/`authenticode`/`peStrip`）。
- [ ] 8.3 新增 Mach-O 8 项检测说明（`mhPie`/`stackCanary`/`machoFortify`/`machoStrip`/`hardenedRuntime`/`libraryValidation`/`restrict`/`notarization`）。
- [ ] 8.4 更新 inputs/outputs 表（30 key outputs，`stackClash`→`cIash`）。
- [ ] 8.5 更新 version `1.0.3` → `1.1.0`。

### 阶段 9：pre-commit + Phase 4.5 发布收尾

- [ ] 9.1 `pre-commit run --files <变更文件...>` 全部 Passed（AGENTS.md 硬规则 D）。
- [ ] 9.2 **Phase 4.5 三件事确认**（`gitcode-action-development` §1.5）：
  - README 更新（阶段 8）✓。
  - GitHub 环境验证（阶段 7.2）✓。
  - 升级版本号 `1.0.3` → `1.1.0`（`action.yml` + `package.json`）✓。
- [ ] 9.3 tag：附注 tag `v1.1.0`（`git tag -a -F <msg-file>`，msg 文件先过 `secret_scan.py`）；浮标 tag `v1` 指向 `v1.1.0`。
- [ ] 9.4 `docs` PR：升级版本号时同步 `docs` 引用（业务仓 README/示例 workflow 中的 `uses: openlibing/security-compilation-options-action@v1.1.0`）。
- [ ] 9.5 发布后核对：`gitcode` 平台插件市场版本号、`dist` 一致性、tag/release 可达。

---

## 验收对齐

- 阶段 1-3：v4 30 key 全部 distinct，无 v3 复用 key 残留（`nx` 用于 PE、`pie` 用于 Mach-O 等都是错的）。
- 阶段 4：dist 与 src 一致。
- 阶段 5：增量覆盖率 ≥100%。
- 阶段 6-7：双平台 E2E 通过。
- 阶段 8-9：README + Phase 4.5 发布收尾完整。

详见 `proposal.md` 验收标准 11 条。
