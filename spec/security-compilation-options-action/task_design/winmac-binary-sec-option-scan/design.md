# design.md — 安全编译选项插件支持 Windows 与 macOS 二进制扫描（v4：驳回复用 key）

> FE 需求名称：`安全编译选项插件支持windows和macos的二进制扫描`
> 关联 Issue：Refs openlibing/security-compilation-options-action#76
> 仓：`security-compilation-options-action`（插件开发，Full 模式）
> change-name：`winmac-binary-sec-option-scan`
> 设计权威：`/home/xuezh1679/.opencode/plan/sec-option-windows-macos-analysis.md`
>
> - §2.6（v4 目录，**权威**，取代 §2.3 / §2.4 旧复用目录）
> - §2.2（自描述协议）、§2.5（DB 拉通）、§2.5.5（averageRate 兼容）、§2.1（v3 架构）、§7.4（分类机制 A）、§7.5（scanned 归属 A）

---

## 0. v4 关键决策摘要（驳回复用 key）

**用户决策（2026-12-08，详见计划文档 §2.6）**：驳回 v3 的「语义复用 + 平台扩展」中的**复用**部分。各平台 key 按**原本的 key 值**统计与渲染，不再跨平台复用同一 key。

- **30 key 全部 distinct，每 key 仅属一平台，无跨平台聚合**。
- ELF 14（不变，ELF 原生 key）+ PE 8（全部 PE 原生 key）+ Mach-O 8（全部 Mach-O 原生 key）。
- 关键去复用映射：PE 的 DEP→`dep`（非 `nx`）、DYNAMICBASE→`dynamicBase`（非 `pie`）、/GS→`gs`（非 `sp`）、调试剥离→`peStrip`（非 `strip`）；Mach-O 的 MH_PIE→`mhPie`（非 `pie`）、栈金丝雀→`stackCanary`（非 `sp`）、_FORTIFY_SOURCE→`machoFortify`（非 `fortify`）、符号剥离→`machoStrip`（非 `strip`）。
- 其余 v3 设计不变：架构（Node.js 分类提前 + ELF 字节不变 + winmac 脚本 + lief）、协议（自描述）、DB 拉通、averageRate 兼容、分类机制 A、scanned A 方案。

---

## 第 1 章 方案设计

### 1.1 v3 架构（不变）

平台分类在 Node.js `src/index.js` 编排层完成，**在 spawn 任何 Python 脚本之前**判定产物平台构成，再按结果选脚本：

```
src/index.js (Node 编排层)
   │  解析 artifact-path → scanTargets
   ▼
【分类阶段·新增】classify_artifact.py 流式魔数扫描（机制 A）
   输出: {elf:N, pe:M, macho:K}
   ▼  按分类结果选脚本
   ├─ 仅 ELF         → spawn sec_option_scan.py（原样, pyelftools）       ← Linux 字节级不变
   ├─ 仅 PE/Mach-O   → spawn sec_option_scan_winmac.py（新, lief）         ← 仅此路径装/导入 lief
   └─ 混合           → 两者都 spawn，Node.js 合并 {summary,details}
   ▼
各自返回 {summary, details}（含 platform 字段），Node.js 合并
   ▼
CicdUploader（不变，原样转发 overviewData/fileDetails）
```

**隔离边界（硬约束）**：

- `sec_option_scan.py`：代码与行为字节级不变，仍是 ELF 唯一入口；不感知 PE/Mach-O；不 import lief；Linux-only 产物走此脚本与今天完全一致。回归风险=0。
- `sec_option_scan_winmac.py`：新脚本，自包含——归档解压（复用 `sec_option_scan.py` 同款 zip-slip/tar-slip 安全防护）+ lief 解析 + PE/Mach-O 检测器；不依赖 pyelftools。
- lief 安装：仅在分类判定含 PE/Mach-O 后触发，复用现有 pip 测速+镜像+临时目录策略；**Linux-only 扫描永不装 lief**。

### 1.2 v4 目录（30 key 无复用，权威，取代 §2.3）

**ELF 14（platform="elf"，不变，ELF 原生 key）**：

| key         | name        | description            | 底层                      |
| ----------- | ----------- | ---------------------- | ------------------------- |
| bindNow     | BIND_NOW    | 立即绑定               | DT_BIND_NOW / DF_BIND_NOW |
| nx          | NX          | 堆栈不可执行           | PT_GNU_STACK 非 PF_X      |
| pic         | PIC         | 地址无关               | -fPIC                     |
| pie         | PIE         | 随机化                 | ET_DYN / DF_1_PIE         |
| relro       | RELRO       | GOT表部分定向只读      | PT_GNU_RELRO              |
| sp          | SP          | 栈保护                 | __stack_chk_fail          |
| rpath       | NO Rpath    | 动态库搜索路径（禁选） | DT_RPATH/DT_RUNPATH       |
| fortify     | FS          | 缓冲区溢出保护         | _FORTIFY_SOURCE           |
| ftrapv      | Ftrapv      | 整数溢出陷阱           | -ftrapv                   |
| strip       | Strip       | 删除符号表             | .symtab/.strtab 缺失      |
| aslr        | ASLR        | 地址空间随机化         | 依赖 PIE                  |
| fvisibility | Fvisibility | 符号可见性隐藏         | -fvisibility=hidden       |
| fstackCheck | Fstackcheck | 栈检查                 | -fstack-check             |
| stackClash  | Fstackclash | 栈冲突保护             | -fstack-clash-protection  |

**PE 8（platform="pe"，全部 PE 原生 key，不复用 ELF）**：

| key             | name            | description        | 底层（lief.PE）                          |
| --------------- | --------------- | ------------------ | ---------------------------------------- |
| dep             | DEP             | 数据执行保护       | IMAGE_DLLCHARACTERISTICS_NX_COMPAT       |
| dynamicBase     | DynamicBase     | 动态基址（ASLR）   | IMAGE_DLLCHARACTERISTICS_DYNAMIC_BASE    |
| highEntropyASLR | HighEntropyASLR | 高熵地址空间随机化 | IMAGE_DLLCHARACTERISTICS_HIGH_ENTROPY_VA |
| cfg             | CFG             | 控制流防护         | IMAGE_DLLCHARACTERISTICS_GUARD_CF        |
| safeSEH         | SafeSEH         | 安全异常处理       | Load Config SEHandlerTable/Count         |
| gs              | GS              | 栈 Cookie（/GS）   | __security_cookie 符号                   |
| authenticode    | Authenticode    | 数字签名           | WIN_CERTIFICATE                          |
| peStrip         | PE Strip        | 调试信息剥离       | 无 IMAGE_DEBUG_DIRECTORY                 |

**Mach-O 8（platform="macho"，全部 Mach-O 原生 key，不复用 ELF）**：

| key               | name              | description    | 底层（lief.MachO）                 |
| ----------------- | ----------------- | -------------- | ---------------------------------- |
| mhPie             | MH PIE            | 位置无关可执行 | MH_PIE flag                        |
| stackCanary       | Stack Canary      | 栈金丝雀       | __stack_chk_fail/__stack_chk_guard |
| machoFortify      | Fortify           | 缓冲区溢出保护 | _FORTIFY_SOURCE（_chk 函数）       |
| machoStrip        | Strip             | 符号表剥离     | LC_SYMTAB nlist 剥离               |
| hardenedRuntime   | HardenedRuntime   | 硬化运行时     | LC_CODE_SIGNATURE CS_RUNTIME       |
| libraryValidation | LibraryValidation | 库验证         | CS_LIBRARY_VALIDATION              |
| restrict          | Restrict          | 限制段         | __RESTRICT segment                 |
| notarization      | Notarization      | 公证           | 公证票据                           |

> 30 key 全部 distinct。每 key 仅属一平台，无跨平台聚合。详见计划文档 §2.6.1。

### 1.3 v4 对协议/实现的影响（相对 v3）

| 维度                             | v3（复用）                        | v4（独立 key）                            |
| -------------------------------- | --------------------------------- | ----------------------------------------- |
| key 总数                         | 22（含 5 复用）                   | **30**（无复用）                          |
| `overviewData.options[key]` 聚合 | 复用 key 跨平台聚合               | **每 key 仅聚合本平台文件**               |
| `optionOrder`                    | 22 key 序                         | **30 key 序**（ELF 14 → PE 8 → Mach-O 8） |
| `fileDetails[].options`          | 本平台子集（复用 key 多平台出现） | 本平台子集（**每 key 仅一平台产出**）     |
| 后端 pass-through                | 迭代 optionOrder/Map 值           | **不变**（数据驱动，迭代任意 key 集）     |
| 后端 schema                      | file_detail ADD platform          | **不变**（净 1 列）                       |
| 插件 winmac 脚本                 | 产复用 key + 专属                 | **产 PE 原生 key + Mach-O 原生 key**      |
| 插件 ELF 脚本                    | 字节不变                          | **字节不变**                              |

---

## 第 2 章 实现逻辑设计

### 2.1 总体流程

```
artifact-path (zip/tar/ar/.run 归档或裸 PE/Mach-O)
   │
   ▼ ① classify_artifact.py（流式魔数扫描，机制 A，不解压落盘）
   {elf:N, pe:M, macho:K}
   │
   ▼ ② Node.js src/index.js 按分类结果选脚本
   ├─ elf>0    → spawn sec_option_scan.py（ELF 14 key，字节不变）
   ├─ pe>0||macho>0 → spawn sec_option_scan_winmac.py（PE 8 + Mach-O 8 原生 key，lief）
   └─ 混合     → 两者都 spawn
   │
   ▼ ③ Node.js 合并多脚本结果
   ├─ overviewData.options[key] 合并：每 key 仅本平台文件聚合
   ├─ overviewData.optionOrder：30 key 序（ELF 14 → PE 8 → Mach-O 8）
   ├─ overviewData.averageRate：留 options 内（不迁顶层，§2.5.5）
   ├─ fileDetails[].platform：elf/pe/macho per-file 单一
   └─ 衍生决策 A：winmac 脚本自带 PE/Mach-O 元数据（name/description/scanned）；
      Node.js 补 ELF 元数据（ELF 脚本字节不变，不发自描述字段 → Node.js 按静态表补写）
   │
   ▼ ④ CicdUploader 原样转发（不变）
   POST /sec-option/report
```

### 2.2 classify_artifact.py（新增，机制 A）

- 输入：artifact-path（归档路径或裸二进制）。
- 实现：tarfile/zipfile 流式读取成员内容首字节判魔数，递归进入嵌套归档（**不解压落盘**），输出 `{elf:N, pe:M, macho:K}` 计数。
- 魔数：ELF `\x7fELF`、PE `MZ`（`0x4D5A`，进一步读 PE header 确认）、Mach-O `0xFEEDFACE/0xFEEDFACF`（32/64 位）、`0xBEBAFECA`（fat）。
- 归档格式覆盖面：zip/ar/tar/.run，与 `sec_option_scan.py` 对齐。
- 安全：流式访问，无 zip-slip 落盘风险（与 `sec_option_scan.py` 同款防护逻辑镜像）。

### 2.3 sec_option_scan.py（ELF，字节不变）

- 代码与行为字节级不变，仍是 ELF 唯一入口。
- 不感知 PE/Mach-O；不 import lief。
- 产出 14 ELF 原生 key：`bindNow`/`nx`/`pic`/`pie`/`relro`/`sp`/`rpath`/`fortify`/`ftrapv`/`strip`/`aslr`/`fvisibility`/`fstackCheck`/`stackClash`。
- `compute_summary` 结构不变（`averageRate` 仍放 `options` 内）；**不发自描述字段**（`name`/`description`/`scanned` 由 Node.js 按衍生决策 A 补写）。

### 2.4 sec_option_scan_winmac.py（新增，v4 原生 key）

- 自包含：归档解压（复用 `sec_option_scan.py` 同款 zip-slip/tar-slip 防护）+ lief 解析 + PE/Mach-O 检测器 + `compute_summary`（镜像 ELF 结构，`averageRate` 放 `options` 内）。
- **PE 检测器产出 8 原生 key**（不复用 ELF）：
  - `dep`：`IMAGE_DLLCHARACTERISTICS_NX_COMPAT`（DEP）。
  - `dynamicBase`：`IMAGE_DLLCHARACTERISTICS_DYNAMIC_BASE`（DYNAMICBASE）。
  - `highEntropyASLR`：`IMAGE_DLLCHARACTERISTICS_HIGH_ENTROPY_VA`。
  - `cfg`：`IMAGE_DLLCHARACTERISTICS_GUARD_CF`（Control Flow Guard）。
  - `safeSEH`：Load Config `SEHandlerTable`/`SEHandlerCount`（SafeSEH）。
  - `gs`：`__security_cookie` 符号（/GS Stack Cookie）。
  - `authenticode`：`WIN_CERTIFICATE`（Authenticode 签名）。
  - `peStrip`：无 `IMAGE_DEBUG_DIRECTORY`（调试信息剥离）。
- **Mach-O 检测器产出 8 原生 key**（不复用 ELF）：
  - `mhPie`：`MH_PIE` flag。
  - `stackCanary`：`__stack_chk_fail`/`__stack_chk_guard` 符号。
  - `machoFortify`：`_FORTIFY_SOURCE`（`_chk` 函数，clang 编译）。
  - `machoStrip`：`LC_SYMTAB` nlist 剥离（`n_strx=0`/符号表空）。
  - `hardenedRuntime`：`LC_CODE_SIGNATURE` 带 `CS_RUNTIME`。
  - `libraryValidation`：Hardened Runtime `CS_VALID|CS_LIBRARY_VALIDATION` 标志。
  - `restrict`：`__RESTRICT` segment 存在。
  - `notarization`：公证票据 stapled。
- **winmac 脚本自带元数据**（衍生决策 A）：每个检测器在 `overviewData.options[key]` 内联 `name`/`description`/`scanned:true`（与统计字段同层），避免 Node.js 维护 PE/Mach-O 静态表。
- lief API：PE 检测取 `lief.PE.Binary`（DllCharacteristics flags、load config CFG、`.load_config` 目录、`__security_cookie` 符号、`WIN_CERTIFICATE`、`IMAGE_DEBUG_DIRECTORY`）；Mach-O 检测取 `lief.MachO.Binary`（segments 权限、`LC_CODE_SIGNATURE`、`LC_LOAD_DYLIB` rpath、`__TEXT` 段 hardened runtime / `CS_RUNTIME` 标志、`LC_SYMTAB` nlist、`__RESTRICT` segment）。

### 2.5 Node.js 编排层（src/index.js）

- 分类提前：spawn `classify_artifact.py` 后按 `{elf,pe,macho}` 选脚本。
- 多脚本调度：仅 ELF → `sec_option_scan.py`；仅 PE/Mach-O → `sec_option_scan_winmac.py`；混合 → 两者都 spawn。
- 合并 `overviewData.options[key]`：每 key 仅本平台文件聚合（v4 无跨平台聚合）；`averageRate` 留 `options` 内。
- **`optionOrder` 30 key**：按 `ELF 14 → PE 8 → Mach-O 8` 顺序输出（静态数组，含 stackClash 原名）。
- **衍生决策 A：ELF 补写自描述**：ELF 脚本字节不变不发自描述字段，Node.js 按静态 ELF 元数据表（14 项 `name`/`description`）补写 `overviewData.options[key].name/description/scanned`；PE/Mach-O 元数据由 winmac 脚本自带，Node.js 直接透传。
- `fileDetails[].platform`：合并时按脚本来源打 elf/pe/macho 标签（per-file 单一）。
- `setOutput`：30 key 各 `rate`/`total-files`/`yes-count`；`stackClash` 输出名改写为 `cIash` 规避 CI 日志违禁词（`key.replace(/clash/gi, 'cIash')`，沿用现有逻辑）。
- `ATOMGIT_OUTPUT` 概览：按 `optionOrder`（30 key）输出，仅实际扫描到的项。

---

## 第 3 章 类设计

### 3.1 Node.js 编排层（src/index.js）

```
class SecOptionScanner {
  // 现有类，扩展 scan() 方法
  + scan({ sourceDir, output, ... }) {
      1. spawn classify_artifact.py → {elf,pe,macho}
      2. 按分类选脚本：
         - elf>0 → spawn sec_option_scan.py（ELF 14 key）
         - pe>0||macho>0 → spawn sec_option_scan_winmac.py（PE 8 + Mach-O 8 原生 key）
         - 混合 → 两者都 spawn
      3. 合并 overviewData.options（每 key 仅本平台聚合）
      4. 注入 optionOrder（30 key 静态数组）
      5. 衍生决策 A：ELF 补写 name/description/scanned（静态表）
      6. fileDetails[].platform 标签
      7. setOutput 30 key（stackClash→cIash）
    }
}

// v4 静态常量
const ELF_OPTION_META = { bindNow:{name:'BIND_NOW',description:'立即绑定'}, ... 14 项 };
const PE_OPTION_META  = { dep:{name:'DEP',description:'数据执行保护'}, ... 8 项 };   // winmac 脚本自带，此表仅参考
const MACHO_OPTION_META = { mhPie:{name:'MH PIE',description:'位置无关可执行'}, ... 8 项 };  // winmac 脚本自带
const OPTION_ORDER_30 = ['bindNow','nx','pic','pie','relro','sp','rpath','fortify','ftrapv','strip',
                         'aslr','fvisibility','fstackCheck','stackClash',
                         'dep','dynamicBase','highEntropyASLR','cfg','safeSEH','gs','authenticode','peStrip',
                         'mhPie','stackCanary','machoFortify','machoStrip','hardenedRuntime','libraryValidation','restrict','notarization'];
```

### 3.2 Python 脚本

```
classify_artifact.py
  + main(artifact_path) → print(json({elf,pe,macho}))
  - 流式魔数扫描，递归嵌套归档，不解压落盘

sec_option_scan_winmac.py
  class PEDetector:
    + detect(lief.PE.Binary) → {dep,dynamicBase,highEntropyASLR,cfg,safeSEH,gs,authenticode,peStrip}  # YES/NO/N/A
  class MachODetector:
    + detect(lief.MachO.Binary) → {mhPie,stackCanary,machoFortify,machoStrip,hardenedRuntime,libraryValidation,restrict,notarization}
  + analyze_single(file) → {filePath,fileName,platform,options}  # platform='pe'|'macho'
  + compute_summary(details) → overviewData（含 optionOrder 16 key、averageRate 在 options 内、自描述 name/description/scanned）

sec_option_scan.py  # 字节不变
```

### 3.3 CicdUploader（不变）

原样转发 `overviewData`/`fileDetails`，不感知 key 集合。

---

## 第 4 章 数据模型设计

### 4.1 overviewData.options[key]（自描述，v4 30 key）

```jsonc
"overviewData": {
  "totalScannedFiles": 3, "failedCount": 0, "failedFiles": [],
  "optionOrder": ["bindNow","nx","pic","pie","relro","sp","rpath","fortify","ftrapv","strip",
                  "aslr","fvisibility","fstackCheck","stackClash",
                  "dep","dynamicBase","highEntropyASLR","cfg","safeSEH","gs","authenticode","peStrip",
                  "mhPie","stackCanary","machoFortify","machoStrip","hardenedRuntime","libraryValidation","restrict","notarization"],
  "options": {
    "nx":   {"name":"NX","description":"堆栈不可执行","scanned":true,"totalFiles":1,"applicableFiles":1,"yesCount":1,"rate":100.0},
    "pie":  {"name":"PIE","description":"随机化","scanned":true,"totalFiles":1,"applicableFiles":1,"yesCount":1,"rate":100.0},
    "dep":  {"name":"DEP","description":"数据执行保护","scanned":true,"totalFiles":1,"applicableFiles":1,"yesCount":1,"rate":100.0},
    "dynamicBase": {"name":"DynamicBase","description":"动态基址（ASLR）","scanned":true,"totalFiles":1,"applicableFiles":1,"yesCount":1,"rate":100.0},
    "mhPie": {"name":"MH PIE","description":"位置无关可执行","scanned":true,"totalFiles":1,"applicableFiles":1,"yesCount":1,"rate":100.0},
    "hardenedRuntime": {"name":"HardenedRuntime","description":"硬化运行时","scanned":true,"totalFiles":1,"applicableFiles":1,"yesCount":1,"rate":100.0},
    "averageRate": 88.89
    // ...（仅本 record 实际产出的 key 出现；未扫描 key absent）
  }
}
```

- `overviewData.options[key]` = `{name, description, scanned, totalFiles, applicableFiles, yesCount, rate}`（7 字段，自描述）。
- `averageRate` 留 `options` 内（number，不迁顶层）——前向兼容靠后端 Map 值过滤（§2.5.5）。
- `optionOrder` 30 key 序——决定列序，不依赖 JSON key 顺序（MySQL `json` 列不保序，§2.5.3 ①）。
- 每 key 仅聚合本平台文件（v4 无跨平台聚合）：`nx` 只聚合 ELF、`dep` 只聚合 PE、`mhPie` 只聚合 Mach-O。

### 4.2 fileDetails[]（per-file platform）

```jsonc
"fileDetails": [
  {"filePath":"bin/app.elf","fileName":"app.elf","platform":"elf",
   "options":{"bindNow":"YES","nx":"YES","pic":"YES","pie":"YES","relro":"YES","sp":"YES","rpath":"YES","fortify":"NO","ftrapv":"NO","strip":"YES","aslr":"YES","fvisibility":"NO","fstackCheck":"N/A","stackClash":"N/A"}},
  {"filePath":"bin/app.exe","fileName":"app.exe","platform":"pe",
   "options":{"dep":"YES","dynamicBase":"YES","highEntropyASLR":"YES","cfg":"YES","safeSEH":"YES","gs":"YES","authenticode":"NO","peStrip":"NO"}},
  {"filePath":"bin/app.dylib","fileName":"app.dylib","platform":"macho",
   "options":{"mhPie":"YES","stackCanary":"NO","machoFortify":"NO","machoStrip":"NO","hardenedRuntime":"YES","libraryValidation":"YES","restrict":"NO","notarization":"NO"}}
]
```

- `platform`：elf/pe/macho，per-file 单一。
- 每 fileDetail 的 `options` 只含**本平台 key**（absent=未扫描，非 N/A）。
- `rate=-1`（`applicableFiles=0`）仍表 N/A（如 `fstackCheck` 无记录段）。

### 4.3 absent vs N/A 语义

- **absent（key 缺失）**：该 key 不在本平台脚本产出集（如 elf 脚本不产 `cfg`、macho 脚本不产 `nx`）。= 未扫描。后端渲染时按 `optionOrder`（或 legacy `ALL_OPTION_KEYS`）补 `UNSCANNED` 统一列。
- **`N/A`**：检测器运行了但对该文件不适用（如同平台内 `fstackCheck` 无 `.GCC.command.line` 记录段）。计入 `totalFiles`、不计 `applicableFiles`。

### 4.4 与后端 DB 的对齐（详见计划文档 §2.5）

- `overview_data` MySQL `json` 列：零 schema 变化（json 自动吸收新字段）。
- `sec_option_scan_file_detail`：**ADD COLUMN `platform` varchar(16)**（净 1 列迁移，属后端仓）。
- `sec_option_filing`：零 schema 改动（`option_key` varchar(64) + `filing_key_hash` 天然支持任意 key）。
- legacy 兜底：历史 record 无 `optionOrder`/`name`/`description`/`scanned` → 后端回退 `SecOptionConstants.ALL_OPTION_KEYS`（14 ELF key）+ `OPTION_DISPLAY_NAMES/DESCRIPTIONS`，Map 值过滤滤掉 `averageRate`。

---

## 第 5 章 性能设计

### 5.1 分类阶段开销

- `classify_artifact.py` 流式魔数扫描：仅读成员首字节，不解压落盘；嵌套归档递归流式访问。
- Linux-only 产物：多一次轻量流式扫描（不计 lief 安装/导入），开销可忽略。
- 归档格式覆盖面与 `sec_option_scan.py` 对齐（zip/ar/tar/.run）。

### 5.2 lief 安装与导入隔离

- 仅在分类判定含 PE/Mach-O 后触发 lief 安装：复用现有 pip 测速+镜像+临时目录策略。
- **Linux-only 扫描永不装 lief、永不 import lief**——权重只在 Windows/macOS 路径付出。
- lief 是 C++ wheel（体积大），通过 §2.1 架构的路径隔离化解。

### 5.3 多脚本并行

- 混合产物：`sec_option_scan.py` 与 `sec_option_scan_winmac.py` 可并行 spawn（无共享状态）。
- Node.js 合并：按 fileDetails 合并、summary 按 key 累加（v4 每 key 仅本平台聚合，无跨平台累加）。

### 5.4 大规模产物

- 现有 `sec_option_scan.py` 已处理大归档（实测 318 records / 43458 file_details）。
- winmac 脚本镜像 `sec_option_scan.py` 的归档解压与流式处理模式，性能特征一致。

---

## 第 6 章 API 接口设计

### 6.1 action.yml 契约（version 1.0.3 → 1.1.0）

- **7 inputs（不变）**：`artifact-path`/`output`/`package-name`/`artifact-download-url`/`scan-options`/`apig-app-key`/`apig-app-secret`。
- **30 key outputs（每 key 三项）**：`<key>-rate`/`<key>-total-files`/`<key>-yes-count`。
  - ELF 14：`bindNow`/`nx`/`pic`/`pie`/`relro`/`sp`/`rpath`/`fortify`/`ftrapv`/`strip`/`aslr`/`fvisibility`/`fstackCheck`/`cIash`（原 `stackClash` 规避 CI 日志违禁词）。
  - PE 8：`dep`/`dynamicBase`/`highEntropyASLR`/`cfg`/`safeSEH`/`gs`/`authenticode`/`peStrip`。
  - Mach-O 8：`mhPie`/`stackCanary`/`machoFortify`/`machoStrip`/`hardenedRuntime`/`libraryValidation`/`restrict`/`notarization`。
- `runs.using`：维持 `node16`；`runs.main`：`dist/index.js`（重建）。

### 6.2 插件 → 后端协议（POST `/sec-option/report`，OIDC 路径 `/action-api/build-artifact/sec-option/report`）

详见计划文档 §2.2 与 §2.6.3。核心：

- `overviewData.options[key]` 自描述（`name`/`description`/`scanned` + 统计）+ `optionOrder`（30 key）+ `averageRate` 留 options。
- `fileDetails[].platform` per-file 单一。
- 后端 pass-through：迭代 `optionOrder`（或 `options.keySet()` 过滤 Map 值），插件字段原样转发；filing 衍生字段 `confirmedFiles`/`confirmationCoverage` 渲染时算。

### 6.3 setOutput 输出名映射

- 30 key 各 `rate`/`total-files`/`yes-count`。
- `stackClash` → `cIash-rate`/`cIash-total-files`/`cIash-yes-count`（`key.replace(/clash/gi, 'cIash')`，沿用现有 `src/index.js:406` 逻辑）。
- 其余 29 key 原名直出。

---

## 第 7 章 安全设计

### 7.1 lief 隔离

- lief 仅在分类判定含 PE/Mach-O 后安装/导入；Linux-only 扫描永不装 lief。
- 安装复用现有 pip 测速+镜像+临时目录策略；不引入新的网络信任面。

### 7.2 不解压落盘

- `classify_artifact.py` 流式魔数扫描，不解压归档成员到磁盘 → 无 zip-slip/tar-slip 落盘风险。
- `sec_option_scan_winmac.py` 归档解压复用 `sec_option_scan.py` 同款 zip-slip/tar-slip 安全防护逻辑（成员路径校验、禁止 `..` 越界）。

### 7.3 魔数判定不依赖后缀

- 文件平台判定一律以魔数为准（ELF `\x7fELF`、PE `MZ`、Mach-O `0xFEEDFACE/0xFEEDFACF/0xBEBAFECA`），不依赖文件后缀（`.exe`/`.dll`/`.dylib` 可被伪造）。
- 与现有「魔数识别归档」哲学一致。

### 7.4 白名单移后端

- 备案白名单从「全局 14」改为「按 record 的 `overviewData.options.keySet()` 校验」（per-record、server-side 权威，SQL 安全不降级）。
- 属后端仓改动，插件不维护白名单。

### 7.5 敏感信息

- 插件不处理凭证（OIDC 联邦认证 + APIG 签名由 `CicdUploader` 既有逻辑承载，本次不改）。
- `scan-options` 输入为 key 列表，不涉及敏感数据；输出 `ATOMGIT_OUTPUT` 概览按现有 `sanitize` 防换行注入。

### 7.6 依赖固定

- lief 版本固定（pin 到具体版本，不追 latest），避免供应链风险。
- pyelftools 版本不变（ELF 链路字节不变）。

---

## 8. 关联与引用

- 设计权威：`/home/xuezh1679/.opencode/plan/sec-option-windows-macos-analysis.md`
  - §2.6（v4 目录，**权威**）、§2.2（协议）、§2.5（DB 拉通）、§2.5.5（averageRate 兼容）、§2.1（v3 架构）、§7.4（分类机制 A）、§7.5（scanned A 方案）。
- 业务 Issue：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
- 后端协同仓：`openlibing-cicd`（pass-through 重构，独立链路）。
- AGENTS.md 硬规则：增量覆盖率 ≥100%（Action 插件仓）、Phase 4.5 发布收尾、`stackClash`→`cIash` 规避违禁词。
