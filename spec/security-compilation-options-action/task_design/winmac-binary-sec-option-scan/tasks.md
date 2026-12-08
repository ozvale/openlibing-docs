# tasks.md — winmac-binary-sec-option-scan

> FE 需求：安全编译选项插件支持windows和macos的二进制扫描
> 目标仓：`security-compilation-options-action`（插件开发）
> 按 P2 编码顺序编排；每步完成后勾选。增量行覆盖率门槛 ≥100%（Action 插件仓）。
> 设计依据：设计分析文档 `/home/xuezh1679/.opencode/plan/sec-option-windows-macos-analysis.md`

---

## P2 编码任务

### 阶段 1：分类器 classify_artifact.py

- [ ] 1.1 新增 `src/bin/classify_artifact.py`：函数式，`classify_archive(path)` 流式遍历归档成员（tarfile/zipfile）读首 4 字节判魔数，递归嵌套归档，**不解压落盘**；`classify_raw(path)` 裸二进制魔数判定（ELF `\x7fELF` / PE `MZ` `0x4D5A` / Mach-O `0xFEEDFACE`/`0xFEEDFACF`/`0xBEBAFECA`）。
- [ ] 1.2 归档格式覆盖面与 `sec_option_scan.py` 对齐：zip 类（`.jar`/`.war`/`.ear`/`.whl`/`.zip`）、ar 类（`.a`/`.deb`）、tar 类（`.tar`/`.tar.gz`/`.tar.bz2`/`.tar.xz`）、`.run` 自解压包。
- [ ] 1.3 zip-slip/tar-slip 防护：成员名校验（拒绝 `..`/绝对路径），与 `sec_option_scan.py` 同款逻辑。
- [ ] 1.4 输出 JSON：`{ "<artifact-path>": {"elf": N, "pe": M, "macho": K} }`。
- [ ] 1.5 单测：各归档格式 + 嵌套归档 + 裸二进制三平台魔数 + 恶意成员名（zip-slip 样本）。

### 阶段 2：sec_option_scan_winmac.py（lief 解析 PE/Mach-O）

- [ ] 2.1 新增 `src/bin/sec_option_scan_winmac.py`：自包含归档解压（复用 `sec_option_scan.py` 同款 zip-slip/tar-slip 防护 + 临时目录扫描后清理）。
- [ ] 2.2 lief 路径隔离安装：脚本入口延迟 `import lief`，由 Node.js 在 spawn 前完成 `pip install --target=<tmpdir> lief` + `PYTHONPATH=<tmpdir>` 注入（Linux-only 链路永不触发）。
- [ ] 2.3 `analyze_pe_single(filepath)`：`lief.PE.Binary.parse` 取 `DllCharacteristics` flags（nx/pie/highEntropyASLR/cfg）+ Load Config（safeSEH）+ `__security_cookie` 符号（sp）+ `IMAGE_DEBUG_DIRECTORY` 缺失（strip）+ `WIN_CERTIFICATE`（authenticode）。每项 YES/NO/N/A。
- [ ] 2.4 `analyze_macho_single(filepath)`：`lief.MachO.FatBinary` 逐 slice 取 `MachO.Binary`；MH_PIE（pie）+ `__stack_chk_fail`/`__stack_chk_guard`（sp）+ `_chk` 函数（fortify）+ `LC_SYMTAB` nlist 剥离（strip）+ `LC_CODE_SIGNATURE` 带 CS_RUNTIME（hardenedRuntime）+ CS_LIBRARY_VALIDATION（libraryValidation）+ `__RESTRICT` segment（restrict）+ 公证票据（notarization）。FAT 多 slice 合并（任一 slice YES 则该文件 YES）。
- [ ] 2.5 `compute_summary(details)`：镜像 ELF `compute_summary` 结构——`options[key]={name,description,scanned:true,totalFiles,applicableFiles,yesCount,rate}` + `averageRate`（留 options 内）+ `totalScannedFiles`/`failedCount`/`failedFiles`。`name`/`description` 取自 §2.3 catalog。
- [ ] 2.6 输出 JSON：`{summary, details:[{filePath,fileName,platform:"pe"|"macho",options:{key:YES/NO/N/A}}]}`。
- [ ] 2.7 absent vs N/A 语义：本平台不产出的 key 不进 `options`（absent=未扫描）；检测器运行但不适用返回 N/A（`rate=-1`）。
- [ ] 2.8 单测：纯函数（PE/Mach-O 检测器各 flag 判定）+ 契约（产出 JSON 结构对齐 §2.4.2）+ FAT 多 slice 合并。

### 阶段 3：index.js 多脚本调度 + 自描述补写

- [ ] 3.1 `src/index.js`（或 `src/scanner.js`）：解析 `artifact-path` → spawn `classify_artifact.py` 取平台构成。
- [ ] 3.2 按分类结果选脚本：仅 ELF → `sec_option_scan.py`（原样）；仅 PE/Mach-O → `sec_option_scan_winmac.py`（先装 lief）；混合 → 两者都 spawn。
- [ ] 3.3 lief 路径隔离安装触发：仅在分类含 PE/Mach-O 时 `pip install --target=<tmpdir> lief`（复用既有 pip 测速+镜像+临时空目录），`PYTHONPATH=<tmpdir>` 注入 winmac 脚本进程。
- [ ] 3.4 合并多脚本结果：`fileDetails` 按 file 合并；`overviewData.options` 按 key 累加 `yesCount`/`applicableFiles`/`totalFiles`，重算 `rate`。
- [ ] 3.5 补写 `optionOrder`：按 ELF 14 → PE 专属 → Mach-O 专属 的固定展示序 union（22 key 全集或本次产出 key 子集）。
- [ ] 3.6 ELF-only 产物自描述补写：为 ELF 脚本产出的 key 补写 `name`/`description`/`scanned:true`（ELF 脚本字节不变，由合并层补），保证 ELF-only 场景协议自描述成立。
- [ ] 3.7 `setOutput`：22 key 全集的 `<key>-rate`/`<key>-total-files`/`<key>-yes-count`（沿用 `stackClash`→`cIash` 命名规则）。
- [ ] 3.8 `ATOMGIT_OUTPUT`：概览表（按 `optionOrder` 迭代，展示名取 `options[key].name`）+ 平台详情链接（每包 1 行，链接行 key 以 `url` 结尾）。
- [ ] 3.9 单测：契约（合并后 overviewData/fileDetails 结构对齐 §2.4.2）+ ELF-only 自描述补写 + 混合产物合并累加 + optionOrder 顺序。

### 阶段 4：dist 重建

- [ ] 4.1 `npm run build`（ncc）重建 `dist/index.js`，确认 src 与 dist 一致（`gitcode-action-release` 子能力 dist 一致性校验）。
- [ ] 4.2 确认 `classify_artifact.py`/`sec_option_scan_winmac.py` 随 `dist/` 一同打包（Python 脚本不走 ncc，需确认 action 包内路径可达）。

### 阶段 5：单测（纯函数 / 契约 / 产物兼容）

- [ ] 5.1 纯函数单测：`classify_artifact.py` 魔数判定 + `sec_option_scan_winmac.py` 各检测器 flag 判定。
- [ ] 5.2 契约单测：产出 JSON 结构对齐设计分析文档 §2.4.2（`overviewData.options[key]` 7 字段 + `optionOrder` + `averageRate` 在 options + `fileDetails[].platform`）。
- [ ] 5.3 产物兼容单测：ELF-only 产物产出与改动前逐字段一致（ELF 链路零回归验证）。
- [ ] 5.4 增量行覆盖率实测 ≥100%（`.agents/scripts/incremental_coverage.py`，附 JSON 证据）。

### 阶段 6：本地 smoke（模拟 CI）

- [ ] 6.1 准备测试产物：ELF（gcc `-fPIE -pie -fstack-protector-strong`）+ PE（mingw-w64 `--nxcompat --dynamicbase --high-entropy-va --guard-cf /GS`）+ Mach-O（minimal Mach-O 64 header with MH_PIE / FAT 多 slice 样本）。
- [ ] 6.2 `node src/index.js` 模拟 CI：传入 `artifact-path`/`artifact-download-url`，验证 `sec-option-result.json` 含三端 key + `platform` 字段。
- [ ] 6.3 验证 `ATOMGIT_OUTPUT` 概览表 + 详情链接输出格式。

### 阶段 7：双平台 E2E

- [ ] 7.1 GitCode 端：`openlibing-test`/`openlibing-cicd-test` 自测仓触发 supplement workflow（见 `security-compilation-options-action-workflow-supplement.yml`），验证上报 overviewData/fileDetails 含三端 key。
- [ ] 7.2 GitHub 端：`openlibing-test` 组织测试仓触发同一 workflow 的 GitHub 适配版，回归通过。
- [ ] 7.3 验证后端（配套 pass-through 重构）接收并存储三端 key + `platform`，概览/导出降级可见（raw key 名 → 友好名）。

### 阶段 8：README 同步

- [ ] 8.1 更新功能说明：三端（ELF/PE/Mach-O）扫描能力 + 22 key 选项目录（ELF 14 / PE 8 / Mach-O 8，标注复用与专属）。
- [ ] 8.2 更新 `scan-options` input 说明：22 key 全集 + 默认全集语义（ELF-only 产物仍 14 项）。
- [ ] 8.3 补充 PE/Mach-O 检测项的底层特征说明（CFG/SafeSEH/HardenedRuntime 等）。
- [ ] 8.4 更新版本号（action.yml `version` + package.json），附注 tag 发版（Phase 4.5）。

### 阶段 9：pre-commit + 提交前检查

- [ ] 9.1 `pre-commit run --files <变更文件...>` 全部 Passed（钩子自动修复的格式改动一并纳入 commit）。
- [ ] 9.2 `python -m unittest discover -s .agents/scripts`（改动 `.agents/scripts/` 下脚本时，本次不涉及可跳过）。
- [ ] 9.3 命名规范校验：`python .agents/scripts/test_naming_convention.py`（产品名 openLiBing 写法）。
- [ ] 9.4 CLI 最低版本自检：`python .agents/scripts/cli_requirement.py`（远端写操作前）。

---

## Phase 4.5 发布收尾（插件开发专属）

- [ ] 10.1 三件事确认：README 更新 ✓ / GitHub 环境验证 ✓ / 升级版本号（action.yml + package.json）。
- [ ] 10.2 附注 tag（`git tag -a -F <msg-file>`，tag 消息先过 `secret_scan.py`）+ 浮标 tag。
- [ ] 10.3 `docs` 引用同步：业务仓 workflow 中 `uses: openlibing/security-compilation-options-action@<tag>` 升级到新版本号（如有业务仓引用，提 docs/配置 PR）。
