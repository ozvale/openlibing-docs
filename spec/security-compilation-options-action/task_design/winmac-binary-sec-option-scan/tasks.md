# tasks.md — winmac-binary-sec-option-scan 实现步骤（P2 编码，9 阶段）

> 仓：`security-compilation-options-action`（插件，Full）
> change-name：`winmac-binary-sec-option-scan`

- [ ] 阶段 1：classify_artifact.py（流式魔数分类）
- [ ] 阶段 2：sec_option_scan_winmac.py（PE 8 + Mach-O 7 检测器，无 notarization）
- [ ] 阶段 3：index.js（多脚本调度 + optionOrder 29 + 补齐 N/A + ELF 补写元数据）
- [ ] 阶段 4：dist 重建
- [ ] 阶段 5：单测
- [ ] 阶段 6：smoke test
- [ ] 阶段 7：E2E
- [ ] 阶段 8：README
- [ ] 阶段 9：pre-commit + Phase 4.5 发布收尾

---

## 阶段 1：classify_artifact.py（流式魔数分类）

- [ ] 新建 `src/bin/classify_artifact.py`
- [ ] 流式读取归档成员首字节判魔数（不解压落盘）：
  - ELF：`\x7fELF`（偏移 0）
  - PE：`MZ`（`0x4D5A`，偏移 0；PE 头在 e_lfanew 指向的 `PE\0\0`）
  - Mach-O：`0xFEEDFACE`（32位）/ `0xFEEDFACF`（64位）/ `0xBEBAFECA`（fat）
- [ ] 递归进入嵌套归档（tarfile/zipfile 流式成员访问）
- [ ] 归档格式覆盖面与 `sec_option_scan.py` 对齐（zip/ar/tar/.run）
- [ ] 输出 JSON `{elf:N, pe:M, macho:K}` 计数到 stdout
- [ ] 不 import lief、不 import pyelftools（纯标准库 tarfile/zipfile + struct）
- [ ] 单测：ELF-only 归档 / PE-only 归档 / Mach-O-only 归档 / 混合归档 / 嵌套归档 / 空归档

## 阶段 2：sec_option_scan_winmac.py（PE 8 + Mach-O 7 检测器）

- [ ] 新建 `src/bin/sec_option_scan_winmac.py`
- [ ] 自包含归档解压（复用 `sec_option_scan.py` 同款 zip-slip/tar-slip 防护逻辑）
- [ ] lief 安装：复用现有 pip 测速 + 镜像 + 临时目录策略；仅在含 PE/Mach-O 时触发
- [ ] **PE 8 检测器**（lief.PE，platform="pe"）：
  - [ ] `dep`（DEP）：`IMAGE_DLLCHARACTERISTICS_NX_COMPAT`
  - [ ] `dynamicBase`（ASLR）：`IMAGE_DLLCHARACTERISTICS_DYNAMIC_BASE`
  - [ ] `highEntropyASLR`（HIGH ENTROPY ASLR）：`IMAGE_DLLCHARACTERISTICS_HIGH_ENTROPY_VA`
  - [ ] `cfg`（CFG）：`IMAGE_DLLCHARACTERISTICS_GUARD_CF`
  - [ ] `safeSEH`（SAFESEH）：Load Config `SEHandlerTable`/`SEHandlerCount`
  - [ ] `gs`（GS）：`__security_cookie` 符号（/GS）
  - [ ] `authenticode`（AUTHENTICODE）：`WIN_CERTIFICATE`
  - [ ] `peStrip`（STRIP）：无 `IMAGE_DEBUG_DIRECTORY`
- [ ] **Mach-O 7 检测器**（lief.MachO，platform="macho"，**无 notarization**）：
  - [ ] `mhPie`（PIE）：`MH_PIE` flag
  - [ ] `stackCanary`（STACK CANARY）：`__stack_chk_fail`/`__stack_chk_guard` 符号
  - [ ] `machoFortify`（FORTIFY）：`_FORTIFY_SOURCE`（`_chk` 函数）
  - [ ] `machoStrip`（STRIP）：`LC_SYMTAB` nlist 剥离
  - [ ] `hardenedRuntime`（HARDENED RUNTIME）：`LC_CODE_SIGNATURE` 带 `CS_RUNTIME`
  - [ ] `libraryValidation`（LIBRARY VALIDATION）：`CS_LIBRARY_VALIDATION` 标志
  - [ ] `restrict`（RESTRICT）：`__RESTRICT` segment 存在
- [ ] 每检测器产出 key 时同时填 `name`/`description`/`scanned`(true)/`platform`（衍生决策 A：winmac 脚本自描述）
- [ ] compute_summary 镜像 ELF 脚本结构（options[key] 含统计 4 字段 + 元数据 + averageRate 留 options 内）
- [ ] 单测：PE 检测器逐项 / Mach-O 检测器逐项 / 归档解压安全（zip-slip 拒绝）

## 阶段 3：index.js（多脚本调度 + 合并层）

- [ ] `ALL_OPTION_KEYS` 扩为 29（ELF 14 + PE 8 + Mach-O 7）
- [ ] `ITEM_DISPLAY` 扩为 29 + 行业标准 name（SSP/RPATH/DEP/ASLR/PIE/STRIP/FORTIFY 等）
- [ ] `ITEM_ORDER` 扩为 29（ELF 14 → PE 8 → Mach-O 7）
- [ ] 新增 classify 调度：spawn `classify_artifact.py` → 读 `{elf, pe, macho}` 计数
- [ ] 按分类结果选脚本：
  - 含 ELF → spawn `sec_option_scan.py`（字节不变）
  - 含 PE/Mach-O → spawn `sec_option_scan_winmac.py`（装 lief）
  - 混合 → 两者都 spawn
- [ ] Node.js 合并层：
  - [ ] `optionOrder` = 29 key 数组
  - [ ] **ELF key 补写元数据**：为 ELF 14 key 补 name/description/platform(elf)/scanned(true)（ELF 脚本只产统计 4 字段）
  - [ ] PE/Mach-O key 元数据由 winmac 脚本自带，Node.js 透传
  - [ ] **补齐非本平台 key 为 N/A**：保证每 fileDetail.options 含全 29 key
    - ELF 文件：补 PE 8 + Mach-O 7 = 15 N/A
    - PE 文件：补 ELF 14 + Mach-O 7 = 21 N/A
    - Mach-O 文件：补 ELF 14 + PE 8 = 22 N/A
  - [ ] `fileDetails[].platform` = per-file 文件平台（elf/pe/macho）
  - [ ] summary 按 key 累加 yes/applicable（每 key 仅聚合本平台文件）
  - [ ] `averageRate` 留 options 内（标量）
- [ ] setOutput：29 key × 3（rate/total-files/yes-count），`stackClash` → `stackcIash`（`key.replace(/clash/gi, 'cIash')`）
- [ ] 单测：合并层逻辑（ELF-only / PE-only / Mach-O-only / 混合）/ N/A 补齐 / optionOrder 序 / ELF 元数据补写

## 阶段 4：dist 重建

- [ ] `npm run build`（ncc 打包 src/index.js → dist/index.js）
- [ ] 确认 dist/index.js 含 classify 调度 + 合并层 + 29 key 逻辑
- [ ] dist 与 src 一致性核对（git diff dist/）

## 阶段 5：单测

- [ ] classify_artifact.py 单测（阶段 1 已列）
- [ ] sec_option_scan_winmac.py 单测（阶段 2 已列）
- [ ] index.js 合并层单测（阶段 3 已列）
- [ ] 增量行覆盖率 ≥100%（Action 插件仓，`.agents/scripts/incremental_coverage.py`）
- [ ] `python -m unittest discover -s .agents/scripts`（共享脚本回归）

## 阶段 6：smoke test

- [ ] 构造 ELF 单文件归档 → 扫描 → 断言 ELF 14 key YES/NO + 非 ELF 15 key N/A
- [ ] 构造 PE 单文件归档 → 扫描 → 断言 PE 8 key YES/NO + 非 PE 21 key N/A
- [ ] 构造 Mach-O 单文件归档 → 扫描 → 断言 Mach-O 7 key YES/NO + 非 Mach-O 22 key N/A
- [ ] 断言无 notarization key
- [ ] 断言 option.platform 正确（elf/pe/macho）
- [ ] 断言 fileDetails.platform 正确

## 阶段 7：E2E

- [ ] 构造 ELF + PE + Mach-O 混合归档 → 扫描
- [ ] 断言 overviewData.optionOrder = 29 key（ELF 14 → PE 8 → Mach-O 7）
- [ ] 断言 overviewData.options[key] 含 8 字段（name/description/platform/scanned/totalFiles/applicableFiles/yesCount/rate）
- [ ] 断言 fileDetails 每文件 options 含全 29 key（无 absent）
- [ ] 断言 N/A 语义统一（跨平台 + 本平台不适用）
- [ ] 断言 averageRate 在 options 内（标量）
- [ ] 断言 setOutput 87 个（29 × 3），stackClash → stackcIash
- [ ] workflow-supplement.yml 内嵌实现跑通

## 阶段 8：README

- [ ] 更新检测项列表：ELF 14 + PE 8 + Mach-O 7 = 29（去 notarization）
- [ ] 更新 name 行业标准表（SSP/RPATH/DEP/ASLR/PIE/STRIP/FORTIFY 等，跨平台可同名）
- [ ] 更新 scan-options 可选 key 列表（29 key）
- [ ] 更新 outputs 列表（87 = 29 × 3，stackcIash 标注）
- [ ] 更新 platform 字段说明（option.platform + fileDetails.platform）
- [ ] 更新版本号 1.1.0

## 阶段 9：pre-commit + Phase 4.5 发布收尾

- [ ] `pre-commit run --files <变更文件>` 全部 Passed
- [ ] action.yml version 1.0.3 → 1.1.0
- [ ] package.json version 同步
- [ ] Phase 4.5 三件事：
  - [ ] README 更新（阶段 8 已完成）
  - [ ] GitHub 环境验证（如适用）
  - [ ] 升级版本号 1.1.0（已同步）
- [ ] 附注 tag `v1.1.0`（`git tag -a -F <msg-file>`，msg-file 先过 secret_scan.py）
- [ ] docs 引用同步（如有 docs PR）
