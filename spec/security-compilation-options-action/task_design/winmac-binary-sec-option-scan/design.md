# design.md — winmac-binary-sec-option-scan

> FE 需求：安全编译选项插件支持windows和macos的二进制扫描
> 目标仓：`security-compilation-options-action`（插件开发）
> 设计分析文档（定稿）：`/home/xuezh1679/.opencode/plan/sec-option-windows-macos-analysis.md`
> 本文引用计划文档章节时标注「详见设计分析文档 §x」，并给摘要，不整段复制。
> 契约锚点：设计分析文档 §2.2（插件→后端 = 后端→前端，自描述、同构）。

---

## 1. 方案设计

### 1.1 v3 目标架构（详见设计分析文档 §2.1、§7.4、§7.5）

平台分类提前到 Node.js 层，在 spawn 任何 Python 脚本之前判定产物平台构成，再按结果选脚本：

```
src/index.js (Node 编排层)
   │  解析 artifact-path → scanTargets
   ▼
【新增·分类阶段】spawn classify_artifact.py（机制 A，流式魔数扫描）
   输出: {elf:N, pe:M, macho:K}（不解压落盘、无 zip-slip 风险）
   ▼  按分类结果选脚本
   ├─ 仅 ELF         → spawn sec_option_scan.py（原样, pyelftools）       ← Linux 字节级不变
   ├─ 仅 PE/Mach-O   → spawn sec_option_scan_winmac.py（新, lief）         ← 仅此路径装/导入 lief
   └─ 混合           → 两者都 spawn，Node.js 合并 {summary,details}
   ▼
各自返回 {summary, details}，Node.js 合并 + 写 optionOrder + per-key 累加
   ▼
CicdUploader（不变，原样转发 overviewData/fileDetails，payload 含 optionOrder + 自描述字段）
```

**隔离边界（硬约束，详见设计分析文档 §2.1）**：

- `sec_option_scan.py`：**代码与行为字节级不变**，仍是 ELF 唯一入口；不感知 PE/Mach-O；不 import lief；Linux-only 产物走此脚本与今天完全一致，回归风险=0。
- `sec_option_scan_winmac.py`：**新脚本，自包含**——自己的归档解压（复用 `sec_option_scan.py` 同款 zip-slip/tar-slip 安全防护逻辑）+ lief 解析 + PE/Mach-O 检测器；不依赖 pyelftools。
- lief 安装：仅在分类判定含 PE/Mach-O 后触发，复用现有 pip 测速+镜像+临时空目录策略（防模块遮蔽）；**Linux-only 扫描永不装 lief、永不 import lief**。

### 1.2 检测库选型（详见设计分析文档 §2 row #2）

`lief` 统一处理 PE + Mach-O（驳回原 pefile + 自解析 Mach-O 方案）。lief 此前因 C++ 大 wheel 被否，现通过 §1.1 的「路径隔离安装」化解：lief 仅在分类判定含 PE/Mach-O 后才安装/导入，权重只在 Windows/macOS 路径付出。`pefile` 不再使用（lief 统一覆盖 PE+Mach-O，减少依赖数量）。

### 1.3 完整选项目录（详见设计分析文档 §2.3）

22 key = ELF 14 + PE 8（4 复用 + 4 专属）+ Mach-O 8（4 复用 + 4 专属），语义复用 + 平台扩展：

- **ELF 14 项**（platform="elf"，现有不变）：`bindNow`/`nx`/`pic`/`pie`/`relro`/`sp`/`rpath`/`fortify`/`ftrapv`/`strip`/`aslr`/`fvisibility`/`fstackCheck`/`stackClash`
- **PE 8 项**（platform="pe"）：复用 `nx`（DEP）/`pie`（DYNAMICBASE）/`sp`（/GS）/`strip`（调试信息剥离）+ 专属 `cfg`/`safeSEH`/`highEntropyASLR`/`authenticode`
- **Mach-O 8 项**（platform="macho"）：复用 `pie`（MH_PIE）/`sp`（`__stack_chk_fail`）/`fortify`（`_chk`）/`strip`（nlist 剥离）+ 专属 `hardenedRuntime`/`libraryValidation`/`restrict`/`notarization`

> 复用 key 的 `name`/`description` 跨平台一致（同一安全概念）。`aslr`/`fortify`/`ftrapv` 等 ELF 项不做 PE 复用——PE 的 ASLR 即 DYNAMICBASE（已映射到 `pie`），`/GS` 已映射到 `sp`，强制复用会产生同 key 重复语义。`nx` 不做 Mach-O 复用：macOS 硬件 DEP 经 `VM_PROT_EXECUTE` 强制开启，检测恒为 YES 无信息量。详见设计分析文档 §2.3.3/§2.3.4 复用语义对齐说明。

### 1.4 端序与魔数识别（详见设计分析文档 §7.3）

端序由 lief 处理（PE/Mach-O 均支持大小端解析）；`classify_artifact.py` 魔数比字节覆盖全部 Mach-O 变体：ELF `\x7fELF`、PE `MZ`（`0x4D5A`）、Mach-O `0xFEEDFACE`（32 位）/`0xFEEDFACF`（64 位）/`0xBEBAFECA`（FAT/universal）。魔数识别不依赖文件后缀，与现有「魔数识别归档」哲学一致。

### 1.5 后端契约配套（详见设计分析文档 §2.2、§2.5）

后端剔除固定 14 项处理逻辑，改为 pass-through（属后端仓 `openlibing-cicd` Full 模式，另出 spec）。插件→后端协议 = 后端→前端协议（自描述、同构）：插件在 `overviewData.options[key]` 内直接并入展示元数据；后端不再迭代 `SecOptionConstants.ALL_OPTION_KEYS`，改为迭代 `overviewData.options.keySet()`（Map 值过滤，容忍标量 `averageRate`）；备案白名单从「全局 14」改为「按 record 的 `overviewData.options.keySet()` 校验」（per-record、server-side 权威）。本次交付边界：插件仓 + 后端仓两仓同批（v3 用户决策，详见 §7.1）。

---

## 2. 实现逻辑设计

### 2.1 classify_artifact.py 流式魔数扫描（详见设计分析文档 §2.1、§7.4 机制 A）

函数式脚本，输入产物路径列表，输出每个产物的平台构成计数 `{elf, pe, macho}`：

1. 用 `tarfile`/`zipfile` 流式读取归档成员内容首 4 字节判魔数（递归进入嵌套归档，**不解压落盘**）。
2. 归档格式覆盖面与 `sec_option_scan.py` 对齐：zip 类（`.jar`/`.war`/`.ear`/`.whl`/`.zip`）、ar 类（`.a`/`.deb`）、tar 类（`.tar`/`.tar.gz`/`.tar.bz2`/`.tar.xz`）、`.run` 自解压包。
3. 裸二进制（非归档）直接读首字节判魔数。
4. 输出 JSON：`{ "<artifact-path>": {"elf": N, "pe": M, "macho": K} }`。
5. 不解压落盘 → 无 zip-slip/tar-slip 风险（成员名校验在流式读取时做，与 `sec_option_scan.py` 同款防护逻辑）。

### 2.2 Node.js dispatch（src/index.js 编排层）

1. 解析 `artifact-path`（支持多行多产物）→ `scanTargets`。
2. spawn `classify_artifact.py` 取每个产物的平台构成。
3. 按分类结果选脚本：
   - 仅 ELF → spawn `sec_option_scan.py`（原样调用，参数与今天一致）。
   - 仅 PE/Mach-O → spawn `sec_option_scan_winmac.py`（前缀：触发 lief 路径隔离安装）。
   - 混合 → 两者都 spawn。
4. 合并多脚本结果：`fileDetails` 按 file 合并；`overviewData.options` 按 key 累加 `yesCount`/`applicableFiles`/`totalFiles`，重算 `rate`；补写 `optionOrder`（按 ELF 14 → PE 专属 → Mach-O 专属 的固定展示序 union）。
5. **ELF-only 产物也须自描述**：ELF 脚本字节不变（不产 `name/description/scanned/optionOrder`），由 Node.js 合并层为 ELF 产出的 key 补写 `name`/`description`/`scanned:true` 与 `optionOrder`——保证协议自描述在 ELF-only 场景也成立，且 ELF 脚本字节级零改动。

### 2.3 sec_option_scan.py（ELF，字节不变）

不做任何改动。继续产出 `{summary:{options:{key:{totalFiles,applicableFiles,yesCount,rate},averageRate},totalScannedFiles,failedCount,failedFiles}, details:[{filePath,fileName,options:{key:YES/NO/N/A}}]}`。`name/description/scanned/optionOrder/platform` 由 Node.js 合并层补写。

### 2.4 sec_option_scan_winmac.py（新增，lief 解析 PE/Mach-O）

自包含脚本，结构与 `sec_option_scan.py` 镜像：

1. **归档解压**：复用 `sec_option_scan.py` 同款 zip-slip/tar-slip 安全防护逻辑（成员名校验、路径归一化），解压到临时目录扫描后清理。
2. **lief 导入**：脚本入口延迟 `import lief`（仅在 winmac 路径触发，Linux-only 链路永不走到此脚本）。
3. **`analyze_pe_single(filepath)`**：用 `lief.PE.Binary.parse(filepath)` 取 `DllCharacteristics` flags（`IMAGE_DLLCHARACTERISTICS_NX_COMPAT`→nx、`IMAGE_DLLCHARACTERISTICS_DYNAMIC_BASE`→pie、`IMAGE_DLLCHARACTERISTICS_HIGH_ENTROPY_VA`→highEntropyASLR、`IMAGE_DLLCHARACTERISTICS_GUARD_CF`→cfg）、Load Config（`SEHandlerTable`/`SEHandlerCount`→safeSEH）、`__security_cookie` 符号（→sp）、`IMAGE_DEBUG_DIRECTORY` 缺失（→strip）、`WIN_CERTIFICATE`（→authenticode）。每项返回 YES/NO/N/A。
4. **`analyze_macho_single(filepath)`**：用 `lief.MachO.Binary` 处理 FAT/universal（`lief.MachO.FatBinary` 逐 slice 取 `MachO.Binary`）；取 `MH_PIE` flag（→pie）、`__stack_chk_fail`/`__stack_chk_guard` 符号（→sp）、`_chk` 函数（→fortify）、`LC_SYMTAB` nlist 剥离（→strip）、`LC_CODE_SIGNATURE` 带 `CS_RUNTIME`（→hardenedRuntime）、`CS_VALID|CS_LIBRARY_VALIDATION`（→libraryValidation）、`__RESTRICT` segment（→restrict）、公证票据（→notarization）。FAT 多 slice 逐个扫描，结果按 slice 合并（任一 slice YES 则该文件 YES）。
5. **`compute_summary(details)`**：镜像 ELF `compute_summary` 结构——`options[key]={name,description,scanned:true,totalFiles,applicableFiles,yesCount,rate}` + `averageRate`（留 options 内）+ `totalScannedFiles`/`failedCount`/`failedFiles`。`name`/`description` 取自设计分析文档 §2.3 catalog。
6. 输出 JSON：`{summary, details:[{filePath,fileName,platform:"pe"|"macho",options:{key:YES/NO/N/A}}]}`。

### 2.5 absent vs N/A 语义（详见设计分析文档 §2.3.5）

- **`N/A`**：检测器运行了但对该文件不适用（如同平台内 `fstackCheck` 无 `.GCC.command.line` 记录段）。计入 `totalFiles`、不计 `applicableFiles`，`rate=-1`。
- **absent（key 缺失）**：该 key 不在本平台脚本产出集（如 elf 文件无 `cfg`、macho 文件无 `nx`）= 未扫描。后端渲染时按 `optionOrder`（或 legacy `ALL_OPTION_KEYS`）补 `UNSCANNED` 统一列。

### 2.6 CicdUploader（不变）

`CicdUploader.upload()` 原样转发 `overviewData`/`fileDetails`（payload 同设计分析文档 §2.4.2）。OIDC 路径 `/action-api/build-artifact/sec-option/report`，AKSK 路径 `/openlibing-cicd/build-artifact/sec-option/report`，鉴权通道不变。

---

## 3. 类设计

### 3.1 SecOptionScanner（src/scanner.js 或 src/index.js，已有，扩展多脚本调度）

- 现有职责：解析 `artifact-path` → spawn `sec_option_scan.py` → 取结果 → setOutput。
- **扩展**：在 spawn 之前先 spawn `classify_artifact.py` 取平台构成；按分类结果选脚本（ELF / winmac / 两者）；合并多脚本结果；为 ELF-only 产出补写自描述字段与 `optionOrder`。
- 不改 `CicdUploader`（payload 原样转发）。

### 3.2 classify_artifact.py（新增，函数式）

无类，纯函数模块：

- `classify_archive(path) -> {"elf":N,"pe":M,"macho":K}`：流式遍历归档成员，递归嵌套，读首 4 字节判魔数，不解压落盘。
- `classify_raw(path) -> "elf"|"pe"|"macho"|None`：裸二进制魔数判定。
- `main()`：读 argv 产物路径列表，输出 JSON。

### 3.3 sec_option_scan_winmac.py（新增）

- `analyze_pe_single(filepath) -> dict[key, "YES"|"NO"|"N/A"]`
- `analyze_macho_single(filepath) -> dict[key, "YES"|"NO"|"N/A"]`（含 FAT 多 slice 合并）
- `compute_summary(details) -> dict`（镜像 ELF `compute_summary` 结构 + `name`/`description`/`scanned`/`optionOrder`）
- `main()`：解压归档（复用 ELF 脚本同款防护）→ 逐文件 `analyze_*_single` → `compute_summary` → 输出 JSON。

### 3.4 CicdUploader（src/uploaders/CicdUploader.js，不变）

payload 构造与上报逻辑不变，`overviewData`（含 `optionOrder` + 自描述字段）/`fileDetails`（含 `platform`）原样转发。

### 3.5 选项目录常量（新增于 sec_option_scan_winmac.py / Node.js 合并层）

`OPTION_CATALOG: { key: {name, description, platforms:["elf"|"pe"|"macho"]} }`，22 key 完整定义（详见设计分析文档 §2.3.1 主目录）。ELF 14 项的 `name`/`description` 以后端 `SecOptionConstants.OPTION_DISPLAY_NAMES/DESCRIPTIONS`（与前端 `constants.ts SEC_OPTIONS` 已同步）为准；PE/Mach-O 新增项为本目录定义。

---

## 4. 数据模型设计

### 4.1 插件产出 JSON（详见设计分析文档 §2.4.2 设计后 JSON）

**overviewData 结构**：

```
overviewData: {
  totalScannedFiles: number,
  failedCount: number,
  failedFiles: string[],
  optionOrder: string[],                    // 新增：22 key 期望展示序（解决 MySQL json 不保序）
  options: {
    [key]: {                                // 每个 key 自描述（7 字段）
      name: string,                         // 新增：展示名
      description: string,                  // 新增：描述
      scanned: boolean,                     // 新增：true=检测器实际运行（插件显式声明，§7.5 A 方案）
      totalFiles: number,
      applicableFiles: number,              // N/A 计 totalFiles 不计 applicableFiles
      yesCount: number,
      rate: number                          // -1 表 N/A（applicableFiles=0）
    },
    averageRate: number                     // 留在 options 内（标量，后端 Map 值过滤容忍，§2.5.5）
  }
}
```

**fileDetails 结构**：

```
fileDetails: [
  {
    filePath: string,
    fileName: string,
    platform: "elf"|"pe"|"macho",          // 新增：per-file 单一（魔数判定）
    options: { [key]: "YES"|"NO"|"N/A" }   // 只含本平台产出 key（absent=未扫描，非 N/A）
  }
]
```

### 4.2 设计前后字段级 diff（详见设计分析文档 §2.4.3）

| 维度                                 | 设计前                                          | 设计后                                 | 变更                               |
| ------------------------------------ | ----------------------------------------------- | -------------------------------------- | ---------------------------------- |
| `overviewData.options[key]` 字段     | `totalFiles/applicableFiles/yesCount/rate`（4） | + `name/description/scanned`（7）      | ✅ 新增 3 字段                     |
| `overviewData.options[key].platform` | —                                               | **无**（platform 在 fileDetails）      | —                                  |
| key 集合                             | ELF 14                                          | ELF 14 + PE 8 + Mach-O 8 = 22（union） | ✅ 新增 8 key                      |
| `overviewData.optionOrder`           | —                                               | 新增（数组，展示序）                   | ✅ 新增                            |
| `overviewData.averageRate`           | 在 `options` 内（混排）                         | **仍在 `options` 内**（不迁移）        | 无（前向兼容靠 §2.5.5 Map 值过滤） |
| `fileDetails[]` 字段                 | `filePath/fileName/options`                     | + `platform`                           | ✅ 新增 `platform`                 |
| `fileDetails[].options` key          | 全 14（每文件同集）                             | 本平台子集（absent=未扫描）            | ✅ per-platform 子集               |
| `scanned` 来源                       | 后端推断                                        | 插件显式声明                           | ✅ 迁移（§7.5）                    |

### 4.3 BETA DB schema 核实结论（详见设计分析文档 §2.5）

- `sec_option_scan_record.overview_data`：MySQL 原生 `json` 类型，新增 `name`/`description`/`scanned`/`optionOrder` 全是 JSON 结构变化，json 列自动吸收，**零 schema 改动**。
- `sec_option_scan_file_detail`：**无 `platform` 列** → 需 schema 迁移 1 列（`ADD COLUMN platform varchar(16)`，属后端仓 Full 模式，不在本插件 spec 范围）。`options`/`raw_options` 两列不变（仍纯 key→value，platform 不塞进 raw_options 以免污染数据驱动迭代）。
- `sec_option_filing`：`option_key` varchar(64) + `filing_key_hash`（SHA-256）天然支持任意 key，**零 schema 改动**；白名单改「按 record `optionOrder/keySet(Map 值)` 校验」= 纯应用层。
- MySQL `json` 列不保序（实测推翻「解析保序」假设）→ 新增 `optionOrder` 数组解决列序；legacy record 无 `optionOrder` → 后端回退 `SecOptionConstants.ALL_OPTION_KEYS` 顺序（legacy 兜底常量保留，不删）。

### 4.4 averageRate 前向兼容（详见设计分析文档 §2.5.5）

`averageRate` 留在 `options` 内（不迁顶层，与 ELF 脚本字节不变一致）。后端数据驱动迭代过滤规则：迭代 `overviewData.options` 作 option 项时只取 `value instanceof Map`（对象）的 key；标量值（`averageRate` number）自动滤掉。一行判定，四象限兼容（legacy/新 record × 旧/新后端）。

---

## 5. 性能设计

- **classify 流式不落盘**：`classify_artifact.py` 用 tarfile/zipfile 成员流式访问，只读首 4 字节判魔数，不解压落盘，开销轻（仅多一次流式扫描）。
- **lief 仅 winmac 路径装**：Linux-only 产物走 `sec_option_scan.py`，永不装 lief、永不 import lief，无 C++ wheel 下载/导入开销。lief 安装复用现有 pip 测速+镜像+临时空目录策略（防模块遮蔽）。
- **多产物逐个扫描**：既有 `sec_option_scan.py` 多产物循环不变；winmac 脚本同样逐产物处理。
- **FAT 多 slice 逐个扫**：`lief.MachO.FatBinary` 逐 slice 取 `MachO.Binary` 扫描并合并，单文件内多 slice 开销线性。
- **无新增常驻进程/缓存**：插件运行即起即退，与现状一致。

---

## 6. API 接口设计

### 6.1 action.yml inputs（详见配套 `security-compilation-options-action.yml` 契约视图）

| input                   | required | default                  | 变更     | 说明                                                                                          |
| ----------------------- | -------- | ------------------------ | -------- | --------------------------------------------------------------------------------------------- |
| `artifact-path`         | true     | —                        | 不变     | 构建产物路径，支持多行多个                                                                    |
| `output`                | false    | `sec-option-result.json` | 不变     | 结果输出文件路径                                                                              |
| `package-name`          | false    | `""`                     | 不变     | 构建产物压缩包名，不传则自动推断                                                              |
| `artifact-download-url` | false    | `""`                     | 不变     | 产物下载链接（前缀或完整 URL）                                                                |
| `scan-options`          | false    | `""`                     | 描述更新 | 扫描项列表（逗号分隔），描述扩展为 22 key 全集；不传表示扫描默认全集（ELF-only 产物仍 14 项） |
| `apig-app-key`          | false    | `""`                     | 废弃保留 | APIG AK，OIDC 模式无需；保留向后兼容                                                          |
| `apig-app-secret`       | false    | `""`                     | 废弃保留 | APIG SK，OIDC 模式无需；保留向后兼容                                                          |

`runs: using: "node16", main: "dist/index.js"`（不变）。

### 6.2 action.yml outputs

每个扫描 key 输出三项（22 key 全集声明，详见契约视图文件）：

- `<key>-rate`：该 key 累计通过率（百分比，`applicableFiles=0` 时 0）
- `<key>-total-files`：该 key 适用文件数
- `<key>-yes-count`：该 key 通过文件数

> key 命名沿用既有规则：`stackClash` → `cIash`（规避 CI 日志违禁词，见 `src/index.js:405-412`）。

`ATOMGIT_OUTPUT`（环境变量通道，非 declared output）：写入概览结果表 + 平台详情链接（每包 1 行，链接行 key 以 `url` 结尾渲染为可点击链接），与现状一致。

### 6.3 上报协议（详见设计分析文档 §2.2、§2.4.2）

- **路径**：OIDC 模式 `POST /action-api/build-artifact/sec-option/report`；AKSK 模式 `POST /openlibing-cicd/build-artifact/sec-option/report`。
- **鉴权**：OIDC 联邦认证（`permissions: id-token: write`，`@openlibing/huaweicloud-oidc-client`）或 APIG SDK-HMAC-SHA256 签名（存量过渡）。
- **payload**：同设计分析文档 §2.4.2 设计后 JSON（`overviewData` 含 `optionOrder` + 自描述字段，`fileDetails` 含 `platform`）。
- **字段**：`gitUrl`/`pipelineRunId`/`runNumber`/`packageName`/`packagePath`/`pipelineName`/`status`/`errorMessage`/`detectionStartedAt`/`detectionCompletedAt`/`artifactDownloadUrl`（既有，不变）+ `overviewData`（自描述化）+ `fileDetails`（含 platform）。
- **时区**：CST（`detectionStartedAt`/`detectionCompletedAt` ISO8601）。
- **HTTP 超时**：沿用既有 CicdUploader 超时配置。

---

## 7. 安全设计

### 7.1 lief 安装隔离（防模块遮蔽）

lief 安装走既有 pip 测速+镜像+临时空目录策略：在临时空目录 `pip install --target=<tmpdir> lief`，通过 `sys.path.insert(0, <tmpdir>)` 隔离导入，避免污染 Runner 全局 Python 环境与既有 `sec_option_scan.py` 的依赖。Linux-only 链路（`sec_option_scan.py`）永不触发此安装、永不 import lief。

### 7.2 classify_artifact.py 不解压落盘（无 zip-slip/tar-slip 风险）

流式魔数扫描用 tarfile/zipfile 成员流式访问，只读首 4 字节，**不解压落盘** → 无 zip-slip/tar-slip 风险。成员名校验在流式读取时做（与 `sec_option_scan.py` 同款防护逻辑：拒绝 `..`/绝对路径成员名）。`sec_option_scan_winmac.py` 的归档解压复用 `sec_option_scan.py` 同款 zip-slip/tar-slip 安全防护逻辑（成员名校验、路径归一化、临时目录扫描后清理）。

### 7.3 魔数识别不依赖文件后缀

MZ/FEEDFACE 魔数识别按内容首字节判定，不依赖文件后缀——防止攻击者通过改后缀绕过平台分类（如把 PE 改名 `.elf` 诱导走 ELF 脚本）。

### 7.4 日志 sanitize（既有）

沿用 `sec_option_scan.py` 既有日志脱敏（token/凭证在日志中掩码），`classify_artifact.py` 与 `sec_option_scan_winmac.py` 遵循同一 sanitize 规范，不打印文件内容、不打印敏感路径凭证。

### 7.5 选项 key 白名单校验移到后端 per-record（详见设计分析文档 §2.2）

插件不校验 key 集合（产出即合法，22 key 来自固定 catalog）；后端 `validateOptionKeys` 从「全局 14 白名单」改为「按 record 的 `overviewData.options.keySet()`（Map 值过滤）校验」（per-record、server-side 权威，SQL 安全不降级）。备案白名单同改。

### 7.6 lief 依赖固定

lief 安装版本固定（不拉可变 tag），复用既有 pip 依赖固定策略，避免供应链风险。

### 7.7 凭证传递（既有，不变）

`CicdUploader` 鉴权凭证（OIDC token / AKSK）不进命令行参数、不进 URL 查询参数（`GIT_ASKPASS`/Header 通道），沿用既有实现，本次不改鉴权通道。
