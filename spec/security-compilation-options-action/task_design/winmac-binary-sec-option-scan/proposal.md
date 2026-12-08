# proposal.md — winmac-binary-sec-option-scan

> FE 需求名称：`安全编译选项插件支持windows和macos的二进制扫描`
> 目标仓：`security-compilation-options-action`（openlibing 组织插件仓）
> 关联 Issue：Refs openlibing/security-compilation-options-action#76
> 流程模式：Full（跨仓：插件仓 + 后端仓 `openlibing-cicd`）
> 开发类型：插件开发（走 `gitcode-action-development` 入口，P0-P5 + Phase 4.5 发布收尾）
> 设计分析文档（定稿）：`/home/xuezh1679/.opencode/plan/sec-option-windows-macos-analysis.md`

---

## 1. 需求背景

### 1.1 现状

`security-compilation-options-action` 当前仅支持 ELF 二进制（Linux 产物）的 14 项安全编译选项扫描，检测链路为 `sec_option_scan.py`（pyelftools）→ `src/index.js` 编排 → `CicdUploader` 上报后端。跨平台编译产物——Windows PE（`.exe`/`.dll`）与 macOS Mach-O（`.dylib`/可执行体）——无法扫描，安全编译选项覆盖不完整，跨平台构建产物的安全基线存在盲区。

### 1.2 问题根因（详见设计分析文档 §3）

ELF 14 项检测 key 在「插件仓 / 后端仓 / 前端仓」三仓各存一份常量（`ALL_OPTION_KEYS` / `SecOptionConstants.ALL_OPTION_KEYS` / `SEC_OPTIONS`），渲染、导出、备案白名单全部迭代这份固定常量，新平台 key 无法上线——形成「三仓锁死」。任何新 key（PE 专属 `cfg`/`safeSEH`/`highEntropyASLR`/`authenticode`、Mach-O 专属 `hardenedRuntime`/`libraryValidation`/`restrict`/`notarization`）都需要三仓同步发版才能端到端可见可用。

### 1.3 范围（本插件仓交付边界）

本提案为**插件仓**交付，配套后端仓 `openlibing-cicd` 的 pass-through 重构（后端仓另出 spec）。两仓同批交付（v3 用户决策，详见设计分析文档 §7.1），前端仓本次不改、协议先行。

**插件仓交付内容**：

1. **新增 PE / Mach-O 检测能力**：引入 `lief` 作为统一 PE/Mach-O 解析库（路径隔离安装，Linux-only 链路永不装），新增独立脚本 `sec_option_scan_winmac.py`，与 ELF 脚本 `sec_option_scan.py` 物理隔离。
2. **Linux ELF 链路字节级不变**：`sec_option_scan.py` 代码与行为零改动，存量 ELF 扫描零回归（硬约束，详见设计分析文档 §2.1 隔离边界）。
3. **平台分类提前到 Node.js 层**：新增 `classify_artifact.py` 流式魔数扫描（ELF/PE/Mach-O 全部变体，不解压落盘、无 zip-slip 风险），Node.js 据分类结果选脚本（机制 A，详见设计分析文档 §7.4）。
4. **上报协议自描述化**：`overviewData.options[key]` 内联展示元数据 `name`/`description`/`scanned`（与统计字段同层，不新增独立字段）+ 新增 `optionOrder` 数组（解决 MySQL `json` 列不保序）+ `averageRate` 留在 `options` 内（前向兼容靠后端 Map 值过滤，详见设计分析文档 §2.5.5）；`fileDetails[]` 新增 `platform`（elf/pe/macho per-file 单一）。
5. **22 key 完整选项目录**：ELF 14 + PE 8（4 复用 + 4 专属）+ Mach-O 8（4 复用 + 4 专属），详见设计分析文档 §2.3。
6. **README 同步更新**三端扫描能力说明。

### 1.4 非目标

- 不改前端仓 `openlibing-cicd-web`（协议先行，前端后续按 `overviewData.options.keySet()` 迭代）。
- 不改后端仓的存储 schema（`overview_data` json 列自动吸收新字段；`sec_option_scan_file_detail` 仅加 `platform` 一列，属后端仓 Full 模式 schema 迁移，不在本插件仓 spec 范围）。
- 不重构 ELF 检测器、不引入新的归档解压格式（沿用 `sec_option_scan.py` 既有 zip/ar/tar/.run 解压能力，`classify_artifact.py` 与之对齐）。

---

## 2. 验收标准

> 增量行覆盖率门槛：Action 插件仓 ≥100%（仓名以 `-action` 结尾，详见 AGENTS.md 硬规则 D）。

- [ ] **ELF 链路零回归**：`sec_option_scan.py` + pyelftools 字节级不变，存量 ELF 扫描结果与改动前逐字段一致（`overviewData.options[key]` 仍含 `totalFiles/applicableFiles/yesCount/rate` + `averageRate` 在 options 内；ELF 脚本不产 `name/description/scanned/optionOrder`，由 Node.js 合并层补写以保证 ELF-only 产物也自描述）。
- [ ] **PE 8 项正确检出**：`nx`（DEP）/`pie`（DYNAMICBASE）/`sp`（/GS）/`strip`（调试信息剥离）复用语义对齐 + `cfg`（Control Flow Guard）/`safeSEH`（SafeSEH）/`highEntropyASLR`（HighEntropyVA）/`authenticode`（数字签名）专属检测；`lief` 仅在 winmac 路径装/导入。
- [ ] **Mach-O 8 项正确检出**：`pie`（MH_PIE）/`sp`（`__stack_chk_fail`）/`fortify`（`_chk` 函数）/`strip`（nlist 剥离）复用 + `hardenedRuntime`（CS_RUNTIME）/`libraryValidation`/`restrict`（`__RESTRICT` 段）/`notarization`（公证票据）专属；FAT/universal 多 slice 逐个扫描并合并。
- [ ] **classify_artifact.py 流式魔数识别**：ELF（`\x7fELF`）/PE（`MZ` = `0x4D5A`）/Mach-O（`0xFEEDFACE`/`0xFEEDFACF`/`0xBEBAFECA` fat）全部变体，tarfile/zipfile 成员流式读取、递归嵌套归档、**不解压落盘、无 zip-slip/tar-slip 风险**；Node.js 据此选脚本。
- [ ] **overviewData.options[key] 自描述**：每个产出的 key 内联 `{name, description, scanned, totalFiles, applicableFiles, yesCount, rate}`；新增 `overviewData.optionOrder: [key...]` 数组（22 key 期望展示序）；`averageRate` 留在 `options` 内（标量，后端 Map 值过滤容忍）；保留 `failedCount`/`failedFiles`/`totalScannedFiles`。
- [ ] **fileDetails[] 含 platform**：每个文件项 `{filePath, fileName, platform, options}`，platform ∈ {`elf`,`pe`,`macho`} per-file 单一；每文件 `options` 只含本平台产出 key（absent = 未扫描，非 N/A）。
- [ ] **absent vs N/A 语义正确**：`N/A` = 检测器运行但不适用（如同平台 `fstackCheck` 无记录段，计入 totalFiles、不计 applicableFiles）；absent = key 不在本平台脚本产出集（如 elf 文件无 `cfg`）。
- [ ] **增量行覆盖率 ≥100%**（Action 插件仓门槛，`.agents/scripts/incremental_coverage.py` 实测，附 JSON 证据）。
- [ ] **双平台 E2E 验证**：GitCode（`openlibing-test`/`openlibing-cicd-test` 自测仓）+ GitHub（`openlibing-test` 组织）回归通过，上报的 `overviewData`/`fileDetails` 含三端 key。
- [ ] **README 同步更新**：三端扫描能力说明 + 新输入（如有）+ 22 key 选项目录。
- [ ] **dist 一致性重建**（ncc）：`src/` 改动同步重建 `dist/index.js`，src 与 dist 一致。
- [ ] **关联 Issue**：Refs openlibing/security-compilation-options-action#76

---

## 3. 关联资源

- 设计分析文档（定稿，含全部设计决策与证据）：`/home/xuezh1679/.opencode/plan/sec-option-windows-macos-analysis.md`
- 配套后端仓 spec：`openlibing-cicd` 仓 `spec/openlibing-cicd/task_design/winmac-binary-sec-option-passthrough/`（后端 Full 模式，另出）
- 契约锚点：设计分析文档 §2.2（插件→后端 = 后端→前端，自描述、同构）
- 现有插件实现：`repos/security-compilation-options-action/`（`sec_option_scan.py` ELF 链路 + `src/index.js` 编排 + `CicdUploader.js` 上报）
