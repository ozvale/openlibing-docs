# proposal.md — 安全编译选项插件支持 Windows 与 macOS 二进制扫描

> 仓：`security-compilation-options-action`（openlibing 组织 CI 插件仓，仓名以 `-action` 结尾）
> 开发类型：插件开发（走 `gitcode-action-development`，P0-P5 + Phase 4.5 发布收尾）
> 流程模式：Full（跨平台检测能力新增 + 插件协议自描述重构）
> FE 需求：`安全编译选项插件支持windows和macos的二进制扫描`
> Issue：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
> change-name：`winmac-binary-sec-option-scan`
> 关联：Refs openlibing/security-compilation-options-action#76

---

## 1. 背景

`security-compilation-options-action` 当前仅支持 ELF（Linux）二进制安全编译选项扫描，固定 14 项 key（`bindNow/nx/pic/pie/relro/sp/rpath/fortify/ftrapv/strip/aslr/fvisibility/fstackCheck/stackClash`），由 `sec_option_scan.py`（pyelftools）产出。Windows（PE）与 macOS（Mach-O）二进制无检测能力，无法满足跨平台构建产物的安全编译选项审计需求。

三仓（插件 / 后端 / 前端）各自硬编码同一份 14 项常量，新 key 上线需三仓锁步。经设计定稿（v3 架构）：后端剔除固定 14 项处理逻辑改 pass-through，插件→后端协议 = 后端→前端协议（自描述、同构），本次只改插件仓 + 后端仓，前端协议先行不改。本提案聚焦**插件仓**交付。

## 2. v6 范围（终稿，累积 v4 + v5 + v6）

### 2.1 检测能力扩展

在 ELF 14 项零回归前提下，新增 PE 8 项 + Mach-O 7 项检测能力，合计 **29 key 全 distinct（互斥，无跨平台复用）**：

| 平台     | key 数                   | keys                                                                                           |
| -------- | ------------------------ | ---------------------------------------------------------------------------------------------- |
| ELF      | 14                       | bindNow/nx/pic/pie/relro/sp/rpath/fortify/ftrapv/strip/aslr/fvisibility/fstackCheck/stackClash |
| PE       | 8                        | dep/dynamicBase/highEntropyASLR/cfg/safeSEH/gs/authenticode/peStrip                            |
| Mach-O   | **7**（去 notarization） | mhPie/stackCanary/machoFortify/machoStrip/hardenedRuntime/libraryValidation/restrict           |
| **合计** | **29**                   | —                                                                                              |

> v6 决策：去除 Mach-O 的 `notarization`（公证票据检测依赖外部票据查询，不在二进制静态特征范围内）。Mach-O 由 8→7 key。

### 2.2 行业标准 name（v5）

所有 key 的 `name` 用行业标准命名（非自创名），跨平台可同名（由 `platform` 区分）：

- SSP（非 SP）/ RPATH（非 NO Rpath）/ DEP / ASLR（pe.dynamicBase 的 name）/ PIE / STRIP / FORTIFY / CFG / SAFESEH / GS / AUTHENTICODE / HARDENED RUNTIME / STACK CANARY / NX / BIND_NOW / RELRO / FVISIBILITY / FTRAPV / STACK CHECK / STACK CLASH / LIBRARY VALIDATION / RESTRICT / HIGH ENTROPY ASLR / PIC

### 2.3 option.platform（v5）

`overviewData.options[key]` 新增 `platform` 字段（elf/pe/macho），是 key 的静态平台归属。v4 互斥保证每 key 仅属一平台，`platform` 由插件按产出检测器填入。

### 2.4 协议自描述（8 字段）

`overviewData.options[key]` = **8 字段**：`{name, description, platform, scanned, totalFiles, applicableFiles, yesCount, rate}`。展示元数据（name/description/platform/scanned）与统计字段（totalFiles/applicableFiles/yesCount/rate）同层，后端 pass-through 透传。

### 2.5 optionOrder（29 key）

`overviewData.optionOrder` = 29 key 数组（ELF 14 → PE 8 → Mach-O 7），决定展示列序（MySQL json 列不保序，由 optionOrder 兜底）。

### 2.6 文件详情全 29 key 补齐 N/A（v6）

`fileDetails[].options` 每文件含**全 29 key**：本平台 key = YES/NO（或本平台内 N/A 如 `fstackCheck`），**非本平台 key = N/A**（不再 absent/UNSCANNED）。N/A 语义统一（跨平台不适用 + 本平台扫描但不适用）。`fileDetails[].platform` = per-file 文件平台（elf/pe/macho）。

### 2.7 averageRate 前向兼容

`averageRate` 留在 `options` 内（标量，与 ELF 脚本字节不变一致），后端迭代「Map 值过滤」滤掉标量。

### 2.8 架构 v3

- **classify_artifact.py**：Node.js 层流式魔数分类（不解压落盘），输出 `{elf, pe, macho}` 计数。
- **sec_option_scan.py**：ELF 唯一入口，**字节级不变**（pyelftools），零回归。
- **sec_option_scan_winmac.py**：新脚本（lief 统一 PE + Mach-O），路径隔离——仅在分类判定含 PE/Mach-O 后才装/导入 lief；Linux-only 扫描永不装 lief。
- **Node.js 合并层**（index.js）：多脚本调度 + optionOrder(29) + **补齐非本平台 key 为 N/A**（保证每 fileDetail.options 含全 29 key）+ ELF key 补写 name/description/scanned/platform 元数据。

## 3. 验收标准

- [ ] 1. **ELF 14 项零回归**：`sec_option_scan.py` 字节级不变，Linux-only 产物扫描结果与改动前完全一致（pyelftools，不 import lief）。
- [ ] 2. **PE 8 项检出**：`sec_option_scan_winmac.py` 产出 `dep/dynamicBase/highEntropyASLR/cfg/safeSEH/gs/authenticode/peStrip` 全 8 key，值 YES/NO。
- [ ] 3. **Mach-O 7 项检出**（无 notarization）：产出 `mhPie/stackCanary/machoFortify/machoStrip/hardenedRuntime/libraryValidation/restrict` 全 7 key，值 YES/NO。
- [ ] 4. **optionOrder 含全 29 key**：`overviewData.optionOrder` = ELF 14 → PE 8 → Mach-O 7，序正确。
- [ ] 5. **fileDetails 全 29 key 补齐 N/A**：每个 fileDetail 的 `options` 含全 29 entry，本平台 key = YES/NO/N/A，非本平台 key = N/A，无 absent。
- [ ] 6. **option.platform**：`overviewData.options[key].platform` = elf/pe/macho（key 静态平台归属，v4 互斥保证每 key 仅一平台）。
- [ ] 7. **fileDetails.platform**：`fileDetails[].platform` = elf/pe/macho（per-file 文件平台）。
- [ ] 8. **overviewData.options[key] 含 8 字段**：`{name, description, platform, scanned, totalFiles, applicableFiles, yesCount, rate}`。
- [ ] 9. **行业标准 name**：SSP/RPATH/DEP/ASLR/PIE/STRIP/FORTIFY 等（跨平台可同名，由 platform 区分）。
- [ ] 10. **增量行覆盖率 ≥100%**（Action 插件仓，`-action` 结尾）。
- [ ] 11. **双平台 E2E**：ELF + PE + Mach-O 混合产物扫描通过，`overviewData` + `fileDetails` 结构符合 v6 协议。

## 4. 交付边界

- **本提案范围**：插件仓 `security-compilation-options-action`（classify_artifact.py + sec_option_scan_winmac.py + index.js 编排层 + dist 重建 + action.yml 契约升级 + README）。
- **后端仓**（`openlibing-cicd`）：pass-through 重构 + schema 迁移（file_detail ADD platform）属独立后端 Full 模式交付链路，不在本提案范围。
- **前端仓**（`openlibing-cicd-web`）：本次不改，协议先行。
- 两仓共用 FE 需求锚点，PR / 验证 / 发布分别执行。

## 5. 设计依据

- 计划文档 `/home/xuezh1679/.opencode/plan/sec-option-windows-macos-analysis.md`：
  - §2.8（v6）：去 notarization + 文件详情补齐全平台 N/A + 导出平台属性
  - §2.7（v5）：行业标准 name + option 内联 platform
  - §2.6（v4）：驳回复用 key，各平台独立 key（30 key）
  - §2.2：交互协议（自描述、同构）
  - §2.5：BETA DB schema 核实 + 四端拉通
