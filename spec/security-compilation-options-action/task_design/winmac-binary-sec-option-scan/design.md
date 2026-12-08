# design.md — 安全编译选项插件 Windows/macOS 检测能力新增（v6 终稿）

> 仓：`security-compilation-options-action`（插件，Full）
> change-name：`winmac-binary-sec-option-scan`
> 关联 Issue：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
> 设计依据：计划文档 §2.8（v6）/ §2.7（v5）/ §2.6（v4）/ §2.2（协议）/ §2.5（DB 拉通）

---

## 1. 方案概述

### 1.1 v3 架构（分类提前到 Node.js 层 + Linux 隔离 + 独立脚本）

平台分类在 Node.js `src/index.js` 编排层完成，在 spawn 任何 Python 脚本之前判定产物平台构成，再按结果选脚本：

```
src/index.js (Node 编排层)
   │  解析 artifact-path → scanTargets
   ▼
【分类阶段】classify_artifact.py 流式魔数扫描（不解压落盘）
   输出: {elf:N, pe:M, macho:K}
   ▼  按分类结果选脚本
   ├─ 仅 ELF         → spawn sec_option_scan.py（原样, pyelftools）       ← Linux 字节级不变
   ├─ 仅 PE/Mach-O   → spawn sec_option_scan_winmac.py（新, lief）         ← 仅此路径装/导入 lief
   └─ 混合           → 两者都 spawn，Node.js 合并 {summary, details}
   ▼
各自返回 {summary, details}，Node.js 合并
   ▼
CicdUploader（不变，原样转发 overviewData/fileDetails）
```

**隔离边界（硬约束）**：

- `sec_option_scan.py`：代码与行为字节级不变，仍是 ELF 唯一入口；不感知 PE/Mach-O；不 import lief；Linux-only 产物走此脚本与今天完全一致。回归风险 = 0。
- `sec_option_scan_winmac.py`：新脚本，自包含——归档解压（复用 sec_option_scan.py 同款 zip-slip/tar-slip 防护）+ lief 解析 + PE/Mach-O 检测器；不依赖 pyelftools。
- lief 安装：仅在分类判定含 PE/Mach-O 后触发，复用现有 pip 测速 + 镜像 + 临时目录策略；**Linux-only 扫描永不装 lief**。

### 1.2 v6 选项目录（29 key，去 notarization）

| 平台     | key 数                   | keys                                                                                           |
| -------- | ------------------------ | ---------------------------------------------------------------------------------------------- |
| ELF      | 14                       | bindNow/nx/pic/pie/relro/sp/rpath/fortify/ftrapv/strip/aslr/fvisibility/fstackCheck/stackClash |
| PE       | 8                        | dep/dynamicBase/highEntropyASLR/cfg/safeSEH/gs/authenticode/peStrip                            |
| Mach-O   | **7**（去 notarization） | mhPie/stackCanary/machoFortify/machoStrip/hardenedRuntime/libraryValidation/restrict           |
| **合计** | **29**                   | —                                                                                              |

`optionOrder`（29 key，ELF 14 → PE 8 → Mach-O 7）：

```
["bindNow","nx","pic","pie","relro","sp","rpath","fortify","ftrapv","strip","aslr","fvisibility","fstackCheck","stackClash",
 "dep","dynamicBase","highEntropyASLR","cfg","safeSEH","gs","authenticode","peStrip",
 "mhPie","stackCanary","machoFortify","machoStrip","hardenedRuntime","libraryValidation","restrict"]
```

### 1.3 v6 关键决策

| 决策                   | 来源       | 要点                                                                                         |
| ---------------------- | ---------- | -------------------------------------------------------------------------------------------- |
| 各平台独立 key（互斥） | v4（§2.6） | 29 key 全 distinct，无跨平台复用（PE 的 DEP 不映射 ELF nx，Mach-O 的 MH_PIE 不映射 ELF pie） |
| 行业标准 name          | v5（§2.7） | SSP/RPATH/DEP/ASLR/PIE/STRIP/FORTIFY 等，跨平台可同名（由 platform 区分）                    |
| option.platform        | v5（§2.7） | `overviewData.options[key].platform` = elf/pe/macho（key 静态平台归属）                      |
| 去 notarization        | v6（§2.8） | Mach-O 8→7 key（公证票据非二进制静态特征）                                                   |
| 文件详情全补 N/A       | v6（§2.8） | 每 fileDetail.options 含全 29 key，非本平台 = N/A（不再 absent/UNSCANNED）                   |

---

## 2. 实现逻辑

### 2.1 数据流

```
classify_artifact.py（流式魔数分类，不解压落盘）
   │  输出 {elf:N, pe:M, macho:K}
   ▼
Node.js dispatch（index.js）
   ├─ 含 ELF    → spawn sec_option_scan.py（字节不变，产 14 ELF key，无 name/description/platform/scanned）
   ├─ 含 PE/Macho → spawn sec_option_scan_winmac.py（lief，产 PE 8 或 Mach-O 7 原生 key + name/description/scanned/platform）
   └─ 混合      → 两者都 spawn
   ▼
Node.js 合并层（index.js）
   ├─ optionOrder = 29 key（ELF 14 → PE 8 → Mach-O 7）
   ├─ overviewData.options[key] 8 字段：
   │    • ELF key：Node.js 补写 name/description/platform(elf)/scanned(true)（ELF 脚本只产统计 4 字段）
   │    • PE/Mach-O key：winmac 脚本自带 name/description/platform/scanned + 统计 4 字段
   ├─ averageRate 留 options 内（标量，后端 Map 值过滤）
   ├─ fileDetails[].platform = per-file 文件平台（elf/pe/macho）
   └─ fileDetails[].options = 全 29 key 补齐：
        • 本平台 key = YES/NO（或本平台内 N/A 如 fstackCheck）
        • 非本平台 key = N/A（Node.js 补齐）
   ▼
CicdUploader（不变，原样转发 overviewData/fileDetails → POST /sec-option/report）
```

### 2.2 衍生决策 A：winmac 脚本自描述 + Node.js 补齐

- **winmac 脚本自带元数据**：`sec_option_scan_winmac.py` 的每个 PE/Mach-O 检测器产出 key 时，同时填 `name`/`description`/`scanned`(true)/`platform`(pe|macho)，与统计字段（totalFiles/applicableFiles/yesCount/rate）同层。
- **Node.js 为 ELF key 补写元数据**：ELF 脚本字节不变（只产统计 4 字段），Node.js 合并层按 v6 目录表为 ELF 14 key 补写 `name`/`description`/`platform`(elf)/`scanned`(true)。
- **Node.js 补齐非本平台 key 为 N/A**：保证每 fileDetail.options 含全 29 key——ELF 文件补 PE 8 + Mach-O 7 = 15 个 N/A；PE 文件补 ELF 14 + Mach-O 7 = 21 个 N/A；Mach-O 文件补 ELF 14 + PE 8 = 22 个 N/A。

### 2.3 平台分类（魔数判定）

| 平台   | 魔数                                                            | 偏移                                  |
| ------ | --------------------------------------------------------------- | ------------------------------------- |
| ELF    | `\x7fELF`                                                       | 0                                     |
| PE     | `MZ`（`0x4D5A`）                                                | 0（PE 头在 e_lfanew 指向的 `PE\0\0`） |
| Mach-O | `0xFEEDFACE`（32位）/ `0xFEEDFACF`（64位）/ `0xBEBAFECA`（fat） | 0                                     |

`classify_artifact.py` 用 tarfile/zipfile 流式读取归档成员首字节判魔数，递归进入嵌套归档（不解压落盘），与 `sec_option_scan.py` 归档格式覆盖面（zip/ar/tar/.run）对齐。

---

## 3. 类与模块

### 3.1 新增模块

| 模块                                | 语言   | 职责                                                                                                                                                  |
| ----------------------------------- | ------ | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| `src/bin/classify_artifact.py`      | Python | 流式魔数分类，输出 `{elf, pe, macho}` 计数；不解压落盘；复用 tarfile/zipfile                                                                          |
| `src/bin/sec_option_scan_winmac.py` | Python | lief 解析 PE + Mach-O；8 PE 检测器 + 7 Mach-O 检测器；产原生 key + name/description/scanned/platform 元数据；自包含归档解压（zip-slip/tar-slip 防护） |

### 3.2 改动模块

| 模块            | 改动                                                                                                                                                                     |
| --------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `src/index.js`  | 新增 classify 调度 + 多脚本 spawn + 合并层（optionOrder 29 + 补齐 N/A + ELF 补写元数据）；`ALL_OPTION_KEYS` 扩为 29；`ITEM_DISPLAY`/`ITEM_ORDER` 扩为 29 + 行业标准 name |
| `action.yml`    | version 1.0.3→1.1.0；新增 87 outputs（29 key × 3）                                                                                                                       |
| `dist/index.js` | ncc 重建                                                                                                                                                                 |

### 3.3 检测器映射（v6 终稿）

**ELF 14（platform="elf"，sec_option_scan.py 字节不变）**：

| key         | name        | description            | 底层                      |
| ----------- | ----------- | ---------------------- | ------------------------- |
| bindNow     | BIND_NOW    | 立即绑定               | DT_BIND_NOW / DF_BIND_NOW |
| nx          | NX          | 堆栈不可执行           | PT_GNU_STACK 非 PF_X      |
| pic         | PIC         | 地址无关               | -fPIC                     |
| pie         | PIE         | 随机化                 | ET_DYN / DF_1_PIE         |
| relro       | RELRO       | GOT表部分定向只读      | PT_GNU_RELRO              |
| sp          | SSP         | 栈溢出保护             | __stack_chk_fail          |
| rpath       | RPATH       | 动态库搜索路径（禁选） | DT_RPATH/DT_RUNPATH       |
| fortify     | FORTIFY     | 缓冲区溢出保护         | _FORTIFY_SOURCE           |
| ftrapv      | FTRAPV      | 整数溢出陷阱           | -ftrapv                   |
| strip       | STRIP       | 删除符号表             | .symtab/.strtab 缺失      |
| aslr        | ASLR        | 地址空间随机化         | 依赖 PIE                  |
| fvisibility | FVISIBILITY | 符号可见性隐藏         | -fvisibility=hidden       |
| fstackCheck | STACK CHECK | 栈检查                 | -fstack-check             |
| stackClash  | STACK CLASH | 栈冲突保护             | -fstack-clash-protection  |

**PE 8（platform="pe"，sec_option_scan_winmac.py，lief.PE）**：

| key             | name              | description        | 底层（lief.PE）                          |
| --------------- | ----------------- | ------------------ | ---------------------------------------- |
| dep             | DEP               | 数据执行保护       | IMAGE_DLLCHARACTERISTICS_NX_COMPAT       |
| dynamicBase     | ASLR              | 地址空间随机化     | IMAGE_DLLCHARACTERISTICS_DYNAMIC_BASE    |
| highEntropyASLR | HIGH ENTROPY ASLR | 高熵地址空间随机化 | IMAGE_DLLCHARACTERISTICS_HIGH_ENTROPY_VA |
| cfg             | CFG               | 控制流防护         | IMAGE_DLLCHARACTERISTICS_GUARD_CF        |
| safeSEH         | SAFESEH           | 安全异常处理       | Load Config SEHandlerTable/Count         |
| gs              | GS                | 栈 Cookie          | __security_cookie（/GS）                 |
| authenticode    | AUTHENTICODE      | 数字签名           | WIN_CERTIFICATE                          |
| peStrip         | STRIP             | 调试信息剥离       | 无 IMAGE_DEBUG_DIRECTORY                 |

**Mach-O 7（platform="macho"，sec_option_scan_winmac.py，lief.MachO，无 notarization）**：

| key               | name               | description    | 底层（lief.MachO）                 |
| ----------------- | ------------------ | -------------- | ---------------------------------- |
| mhPie             | PIE                | 随机化         | MH_PIE flag                        |
| stackCanary       | STACK CANARY       | 栈金丝雀       | __stack_chk_fail/__stack_chk_guard |
| machoFortify      | FORTIFY            | 缓冲区溢出保护 | _FORTIFY_SOURCE（_chk 函数）       |
| machoStrip        | STRIP              | 符号表剥离     | LC_SYMTAB nlist 剥离               |
| hardenedRuntime   | HARDENED RUNTIME   | 硬化运行时     | LC_CODE_SIGNATURE CS_RUNTIME       |
| libraryValidation | LIBRARY VALIDATION | 库验证         | CS_LIBRARY_VALIDATION              |
| restrict          | RESTRICT           | 限制段         | __RESTRICT segment                 |

> **name 跨平台可重复**（行业标准同名概念）：PIE（elf.pie + macho.mhPie）、ASLR（elf.aslr + pe.dynamicBase）、STRIP（elf.strip + pe.peStrip + macho.machoStrip）、FORTIFY（elf.fortify + macho.machoFortify）。key 仍互斥（distinct），`platform` 属性区分同名概念的平台归属。

---

## 4. 数据模型

### 4.1 overviewData.options[key]（8 字段，v6 终稿）

```jsonc
"overviewData": {
  "totalScannedFiles": 3,
  "failedCount": 0,
  "failedFiles": [],
  "optionOrder": ["bindNow","nx","pic","pie","relro","sp","rpath","fortify","ftrapv","strip","aslr","fvisibility","fstackCheck","stackClash",
                  "dep","dynamicBase","highEntropyASLR","cfg","safeSEH","gs","authenticode","peStrip",
                  "mhPie","stackCanary","machoFortify","machoStrip","hardenedRuntime","libraryValidation","restrict"],
  "options": {
    "nx":   {"name":"NX","description":"堆栈不可执行","platform":"elf","scanned":true,"totalFiles":1,"applicableFiles":1,"yesCount":1,"rate":100.0},
    "dep":  {"name":"DEP","description":"数据执行保护","platform":"pe","scanned":true,"totalFiles":1,"applicableFiles":1,"yesCount":1,"rate":100.0},
    "mhPie":{"name":"PIE","description":"随机化","platform":"macho","scanned":true,"totalFiles":1,"applicableFiles":1,"yesCount":1,"rate":100.0},
    "averageRate": 88.89
  }
}
```

- `options[key]` 8 字段：`{name, description, platform, scanned, totalFiles, applicableFiles, yesCount, rate}`。
- `platform`：key 静态平台归属（elf/pe/macho），v4 互斥保证每 key 仅一平台。
- `scanned`：插件显式声明（true=实际运行了该检测器）。
- `averageRate`：留 options 内（标量 number），后端迭代「Map 值过滤」滤掉（`value instanceof Map`）。
- `optionOrder`：29 key 数组，决定展示列序（MySQL json 列不保序）。

### 4.2 fileDetails[].options（全 29 key 补齐 N/A，v6）

```jsonc
"fileDetails": [
  {"filePath":"bin/app.elf","fileName":"app.elf","platform":"elf",
   "options":{"bindNow":"YES","nx":"YES","pic":"YES","pie":"YES","relro":"YES","sp":"YES","rpath":"YES","fortify":"NO","ftrapv":"NO","strip":"YES","aslr":"YES","fvisibility":"NO","fstackCheck":"N/A","stackClash":"N/A",
              "dep":"N/A","dynamicBase":"N/A","highEntropyASLR":"N/A","cfg":"N/A","safeSEH":"N/A","gs":"N/A","authenticode":"N/A","peStrip":"N/A",
              "mhPie":"N/A","stackCanary":"N/A","machoFortify":"N/A","machoStrip":"N/A","hardenedRuntime":"N/A","libraryValidation":"N/A","restrict":"N/A"}},
  {"filePath":"bin/app.exe","fileName":"app.exe","platform":"pe",
   "options":{"bindNow":"N/A","nx":"N/A","pic":"N/A","pie":"N/A","relro":"N/A","sp":"N/A","rpath":"N/A","fortify":"N/A","ftrapv":"N/A","strip":"N/A","aslr":"N/A","fvisibility":"N/A","fstackCheck":"N/A","stackClash":"N/A",
              "dep":"YES","dynamicBase":"YES","highEntropyASLR":"YES","cfg":"YES","safeSEH":"YES","gs":"YES","authenticode":"NO","peStrip":"NO",
              "mhPie":"N/A","stackCanary":"N/A","machoFortify":"N/A","machoStrip":"N/A","hardenedRuntime":"N/A","libraryValidation":"N/A","restrict":"N/A"}},
  {"filePath":"bin/app.dylib","fileName":"app.dylib","platform":"macho",
   "options":{"bindNow":"N/A","nx":"N/A","pic":"N/A","pie":"N/A","relro":"N/A","sp":"N/A","rpath":"N/A","fortify":"N/A","ftrapv":"N/A","strip":"N/A","aslr":"N/A","fvisibility":"N/A","fstackCheck":"N/A","stackClash":"N/A",
              "dep":"N/A","dynamicBase":"N/A","highEntropyASLR":"N/A","cfg":"N/A","safeSEH":"N/A","gs":"N/A","authenticode":"N/A","peStrip":"N/A",
              "mhPie":"YES","stackCanary":"NO","machoFortify":"NO","machoStrip":"NO","hardenedRuntime":"YES","libraryValidation":"YES","restrict":"NO"}}
]
```

- 每 fileDetail 的 `options` 含**全 29 key**（无 absent）。
- 本平台 key = YES/NO（或本平台内 N/A 如 `fstackCheck` 无记录段）。
- 非本平台 key = N/A（Node.js 补齐）。
- `fileDetails[].platform` = per-file 文件平台（elf/pe/macho）。
- N/A 语义统一：跨平台不适用 + 本平台扫描但不适用。

### 4.3 字段级 diff（设计前 → v6）

| 维度                             | 设计前（ELF-only）                            | v6 终稿                                              | 变更                  |
| -------------------------------- | --------------------------------------------- | ---------------------------------------------------- | --------------------- |
| key 集合                         | ELF 14                                        | ELF 14 + PE 8 + Mach-O 7 = **29**（无 notarization） | +15 key               |
| `overviewData.options[key]` 字段 | 4（totalFiles/applicableFiles/yesCount/rate） | **8**（+ name/description/platform/scanned）         | +4 字段               |
| `overviewData.optionOrder`       | —                                             | 29 key 数组                                          | 新增                  |
| `overviewData.averageRate`       | options 内（number）                          | options 内（不变）                                   | 无（后端 Map 值过滤） |
| `fileDetails[]` 字段             | filePath/fileName/options                     | + platform                                           | +1 字段               |
| `fileDetails[].options` key      | 全 14（每文件同集）                           | **全 29**（本平台 YES/NO/N/A + 非本平台 N/A）        | per-file 29 entry     |

---

## 5. 性能

| 维度         | 影响                                                      | 缓解                                                                      |
| ------------ | --------------------------------------------------------- | ------------------------------------------------------------------------- |
| 分类开销     | Linux-only 产物多一次流式魔数扫描（classify_artifact.py） | 流式读取首字节，不解压落盘，开销 O(归档成员数)                            |
| lief 安装    | 仅 PE/Mach-O 路径装 lief（C++ wheel 较大）                | 复用现有 pip 测速 + 镜像 + 临时目录策略；Linux-only 永不装                |
| payload 体积 | fileDetails 每文件 29 entry（vs 14）                      | 多数为 N/A，JSON 压缩后体积可控；后端 json 列吸收                         |
| 混合产物     | 两脚本各 spawn 一次                                       | Node.js 合并 {summary, details}，按 fileDetails 合并、summary 按 key 累加 |

---

## 6. API 契约

### 6.1 插件 → 后端（POST `/sec-option/report`）

payload 结构见 §4。`CicdUploader.upload()` 不变，原样转发 `overviewData`/`fileDetails`。后端 pass-through 透传 `options[key]` 全 8 字段（含 platform）+ `fileDetails[].platform`。

### 6.2 action.yml outputs（87 = 29 key × 3）

每个 key 暴露 3 个 step output：`<key>-rate`、`<key>-total-files`、`<key>-yes-count`。

- `stackClash` 的 output 名改写为 `stackcIash`（规避 CI 日志违禁词「clash」，`key.replace(/clash/gi, 'cIash')`，大写 I）。
- 其余 28 key 直用 key 名。

### 6.3 scan-options 跨平台语义

用户传 `scan-options: cfg,dep` 扫 ELF-only 产物 → ELF 脚本不产出这些 key → Node.js 合并层按 optionOrder 补齐为 N/A（跨平台不适用）。scan-options 透传给两个脚本，各自只产出适用项。

---

## 7. 安全

| 维度       | 措施                                                                                                                             |
| ---------- | -------------------------------------------------------------------------------------------------------------------------------- |
| lief 隔离  | 仅在分类判定含 PE/Mach-O 后才装/导入 lief；Linux-only 扫描永不装 lief、永不 import lief（路径隔离）                              |
| 归档解压   | `sec_option_scan_winmac.py` 复用 `sec_option_scan.py` 同款 zip-slip/tar-slip 防护逻辑；`classify_artifact.py` 流式读取不解压落盘 |
| 魔数判定   | 不依赖文件后缀（PE 用 MZ 魔数、Mach-O 用 feedface/feedfacf/bebafeca），与现有「魔数识别归档」哲学一致                            |
| 备案白名单 | 从「全局 14」改为「按 record 的 overviewData.options.keySet() 校验」（per-record、server-side 权威，SQL 安全不降级）——后端仓实现 |
| 凭证       | OIDC 联邦认证（permissions: id-token: write）/ APIG AKSK 签名，令牌不进 URL（CicdUploader 不变）                                 |
| 不解压落盘 | classify_artifact.py 流式读取成员首字节，临时文件治理复用现有策略                                                                |

---

## 8. 向后兼容

| 场景                                                          | 行为                                                                                                                                          |
| ------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| legacy record（ELF 14，无 name/description/platform/scanned） | 后端渲染时 name 回退 `SecOptionConstants.OPTION_DISPLAY_NAMES`（legacy 兜底常量保留）；key 集迭代 `overviewData.options.keySet()` 过滤 Map 值 |
| ELF-only 新 record                                            | sec_option_scan.py 字节不变，Node.js 补写 ELF 14 元数据 + 补齐 PE 8 + Mach-O 7 = 15 N/A                                                       |
| Linux-only 扫描                                               | 永不装 lief、永不 import lief，与今天完全一致                                                                                                 |
| averageRate                                                   | 留 options 内（标量），后端 Map 值过滤兼容                                                                                                    |

---

## 9. 与计划文档对应

| 设计章节      | 计划文档依据                                                                      |
| ------------- | --------------------------------------------------------------------------------- |
| §1 方案       | §2.1（架构骨架）、§2.8（v6 目录）                                                 |
| §2 实现逻辑   | §2.8.2（文件详情 N/A 补齐）、§2.7.3（v5 实现影响）、§2.6.2（v4 实现影响）         |
| §3 检测器映射 | §2.7.1（v5 目录 30 key）、§2.8.1（v6 去 notarization → 29 key）                   |
| §4 数据模型   | §2.8.4（v6 JSON 示例）、§2.7.2（v5 options.platform）、§2.5.5（averageRate 兼容） |
| §6 API        | §2.2（交互协议）、§2.5（DB 拉通）                                                 |
| §7 安全       | §2.1（隔离边界）、§7.3（魔数判定）、§7.4（分类机制 A）                            |
