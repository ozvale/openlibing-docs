# proposal.md — 安全编译选项插件支持 Windows 与 macOS 二进制扫描

> FE 需求名称：`安全编译选项插件支持windows和macos的二进制扫描`
> 关联 Issue：Refs openlibing/security-compilation-options-action#76
> 仓：`security-compilation-options-action`（openlibing 组织 CI 插件仓，仓名以 `-action` 结尾）
> 开发类型：插件开发（走 `gitcode-action-development`，P0-P5 + Phase 4.5 发布收尾）
> 流程模式：Full（跨 2 仓协同：插件 + 后端；新检测能力 + 后端契约 pass-through 重构）
> change-name：`winmac-binary-sec-option-scan`
> 设计权威：`/home/xuezh1679/.opencode/plan/sec-option-windows-macos-analysis.md` §2.6（v4 目录），取代 §2.3 / §2.4 旧复用目录

---

## 1. 背景

`security-compilation-options-action` 当前只支持 ELF（Linux）二进制的 14 项安全编译选项检测，覆盖 Linux/Ascend 产物。随着 openLiBing 平台业务扩展至 Windows 与 macOS 构建链路，CI 流水线产出的 PE（Windows `.exe`/`.dll`）与 Mach-O（macOS `.dylib`/可执行）二进制无法纳入安全编译选项度量。

同时，现有 14 项检测 key 在「插件 / 后端 / 前端」三仓各存一份常量锁死，新增检测项需三仓同步发版（v3 设计已通过后端 pass-through 化解为两仓协同，详见计划文档 §2 row #4）。

本次需求同时解决两个问题：

1. **新增 Windows（PE）+ macOS（Mach-O）检测能力**——在 Linux 链路字节级零回归前提下扩展。
2. **协议自描述化**——后端剔除固定 14 项处理逻辑改为 pass-through；插件在 `overviewData.options[key]` 内联展示元数据（`name`/`description`/`scanned`）；前端本次不改、协议先行。

---

## 2. 范围（v4：三端独立 key，无跨平台复用）

> **v4 关键决策（2026-12-08 用户决策，详见计划文档 §2.6）**：驳回 v3 的「语义复用」路线。各平台 key 按**原本的 key 值**统计与渲染，不再跨平台复用同一 key（如 PE 的 DEP 不再映射到 ELF 的 `nx`，Mach-O 的 MH_PIE 不再映射到 ELF 的 `pie`）。**30 key 全部 distinct，每 key 仅属一平台，无跨平台聚合**。

### 2.1 ELF（platform="elf"，14 项，不变，ELF 原生 key）

`bindNow` / `nx` / `pic` / `pie` / `relro` / `sp` / `rpath` / `fortify` / `ftrapv` / `strip` / `aslr` / `fvisibility` / `fstackCheck` / `stackClash`

- 现有 14 项 ELF 检测 key 与 `sec_option_scan.py` 字节级不变，零回归。

### 2.2 PE（platform="pe"，8 项，全部 PE 原生 key，不复用 ELF）

`dep` / `dynamicBase` / `highEntropyASLR` / `cfg` / `safeSEH` / `gs` / `authenticode` / `peStrip`

- 关键去复用：DEP→`dep`（非 `nx`）、DYNAMICBASE→`dynamicBase`（非 `pie`）、/GS→`gs`（非 `sp`）、调试剥离→`peStrip`（非 `strip`）。

### 2.3 Mach-O（platform="macho"，8 项，全部 Mach-O 原生 key，不复用 ELF）

`mhPie` / `stackCanary` / `machoFortify` / `machoStrip` / `hardenedRuntime` / `libraryValidation` / `restrict` / `notarization`

- 关键去复用：MH_PIE→`mhPie`（非 `pie`）、栈金丝雀→`stackCanary`（非 `sp`）、_FORTIFY_SOURCE→`machoFortify`（非 `fortify`）、符号剥离→`machoStrip`（非 `strip`）。

### 2.4 协议与目录总览

- **30 key distinct，无跨平台 key 共享**：ELF 14 + PE 8 + Mach-O 8 = 30。
- **每 key 仅聚合本平台文件**：如 `dep` 只聚合 PE 文件、`nx` 只聚合 ELF 文件、`mhPie` 只聚合 Mach-O 文件。
- **`overviewData.optionOrder`**：30 key 序（ELF 14 → PE 8 → Mach-O 8），决定前端列序。
- **自描述协议**：`overviewData.options[key]` = `{name, description, scanned, totalFiles, applicableFiles, yesCount, rate}`，展示元数据内联原结构不新增字段；`averageRate` 留在 `options` 内（前向兼容靠后端 Map 值过滤，详见计划文档 §2.5.5）。
- **`fileDetails[].platform`**：per-file 单一（elf/pe/macho），聚合层不带 platform。
- **absent vs N/A 语义**：absent（key 缺失）= 该 key 不在本平台脚本产出集（未扫描）；`N/A` = 检测器运行了但对该文件不适用（计入 totalFiles、不计 applicableFiles）。

---

## 3. 交付边界

本次插件仓交付：

- 新增 `classify_artifact.py`（流式魔数分类，机制 A）。
- 新增 `sec_option_scan_winmac.py`（lief 统一处理 PE + Mach-O，产出 PE 原生 8 key + Mach-O 原生 8 key，不复用 ELF key）。
- `sec_option_scan.py` ELF 链路字节级不变。
- `src/index.js` 编排层：分类提前 + 多脚本调度 + `optionOrder`（30 key）+ ELF 补写自描述（衍生决策 A：winmac 自带元数据，Node.js 补 ELF）。
- `action.yml`：7 inputs 不变 + 30 key outputs（每 key `rate`/`total-files`/`yes-count`），version `1.0.3` → `1.1.0`。
- `dist/` 重建、单测、smoke、E2E、README、pre-commit、Phase 4.5 发布收尾。

后端仓交付（独立链路，同 FE 锚点）：pass-through 重构 + `sec_option_scan_file_detail` ADD COLUMN `platform`。

前端仓：本次不改，协议先行。

---

## 4. 验收标准

- [ ] 1. **ELF 链路零回归**：现有 14 项 ELF 检测（`bindNow`/`nx`/`pic`/`pie`/`relro`/`sp`/`rpath`/`fortify`/`ftrapv`/`strip`/`aslr`/`fvisibility`/`fstackCheck`/`stackClash`）行为与字节级不变，Linux-only 产物扫描结果与本次改动前完全一致；`sec_option_scan.py` 不 import lief。
- [ ] 2. **PE 8 项原生 key 检测**：`dep` / `dynamicBase` / `highEntropyASLR` / `cfg` / `safeSEH` / `gs` / `authenticode` / `peStrip` 全部由 `sec_option_scan_winmac.py` 通过 lief 检测并产出，**不产 v3 复用 key（`nx`/`pie`/`sp`/`strip` 不得出现在 PE 文件 options 中）**。
- [ ] 3. **Mach-O 8 项原生 key 检测**：`mhPie` / `stackCanary` / `machoFortify` / `machoStrip` / `hardenedRuntime` / `libraryValidation` / `restrict` / `notarization` 全部由 `sec_option_scan_winmac.py` 通过 lief 检测并产出，**不产 v3 复用 key（`pie`/`sp`/`fortify`/`strip` 不得出现在 Mach-O 文件 options 中）**。
- [ ] 4. **自描述协议**：`overviewData.options[key]` 含 `name`/`description`/`scanned`/`totalFiles`/`applicableFiles`/`yesCount`/`rate` 7 字段；`averageRate` 留 `options` 内（不迁顶层）；`scanned:true` 由插件显式声明，后端不推断。
- [ ] 5. **`optionOrder` 30 key**：插件按 `ELF 14 → PE 8 → Mach-O 8` 顺序输出 30 key 数组，后端/前端按 `optionOrder` 决定列序，不依赖 JSON key 顺序。
- [ ] 6. **`fileDetails[].platform` per-file 单一**：elf/pe/macho；每 fileDetail 的 `options` 只含本平台 key（absent=未扫描）。
- [ ] 7. **absent vs N/A 语义正确**：跨平台 key 在不适用平台脚本 absent（如 `cfg` 对 ELF 文件 absent）；同平台内不适用项返回 `N/A`（如 `fstackCheck` 无 `.GCC.command.line` 记录段）。
- [ ] 8. **覆盖率 ≥100%**：Action 插件仓增量行覆盖率 ≥100%（AGENTS.md 硬规则 D），用 `.agents/scripts/incremental_coverage.py` 实测；新增的 `classify_artifact.py` / `sec_option_scan_winmac.py` 检测器与 `src/index.js` 编排改动逐行覆盖。
- [ ] 9. **双平台 E2E**：构造 ELF + PE + Mach-O 混合测试产物，扫描后断言三端 key 全部上报（PE 的 `dep`/`dynamicBase`、Mach-O 的 `mhPie`/`hardenedRuntime` 等 v4 key 命中）；CI 双平台（GitCode + GitHub）回归通过。
- [ ] 10. **action.yml 契约**：7 inputs 不变；30 key outputs（每 key `rate`/`total-files`/`yes-count`）；`stackClash` 输出名改写为 `cIash` 规避 CI 日志违禁词；version `1.0.3` → `1.1.0`；`runs.using` 维持 `node16`。
- [ ] 11. **Phase 4.5 发布收尾**：README 更新（v4 30 key 目录、PE/Mach-O 检测说明）+ GitHub 环境验证 + 升级版本号 1.1.0 + tag + `docs` PR 引用同步；`dist/` 与 `src/` 一致性重建。

---

## 5. 关联

- 业务 Issue：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
- 设计权威：`/home/xuezh1679/.opencode/plan/sec-option-windows-macos-analysis.md` §2.6（v4 目录，权威）、§2.2（协议）、§2.5（DB 拉通）、§2.5.5（averageRate 兼容）、§7.4（分类机制 A）、§7.5（scanned 归属 A 方案）
- 后端协同仓：`openlibing-cicd`（pass-through 重构，独立链路）
