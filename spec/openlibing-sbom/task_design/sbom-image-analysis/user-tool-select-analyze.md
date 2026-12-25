# 【openlibing-sbom】镜像成分分析 — 工具选型对比分析与结论

关联 Issue: https://gitcode.com/openlibing/openlibing-sbom/issues/212

对应设计: 同目录 `design.md` §1.3 D1（工具选型）、§2.4 P0-1；本文档 = D1 决策的**实证复核**：两个候选工具（trivy 定制版 / syft 官方版）对同一组镜像实际扫描结果对比。

> 实证脚本（`pull-image-save.ps1` / `scan-image.ps1` / `analyze-packages.js` / `analyze-r3.js`）已随本文归档于同目录 `scripts\`（入库版本已将本机绝对路径替换为相对路径 / 占位符）；全部 SPDX 产物与日志为本地过程数据，未入库。

## 1. 对比对象与测试样本

| 工具          | 版本                                                     | 来源                                           |
| ------------- | -------------------------------------------------------- | ---------------------------------------------- |
| trivy（定制） | v1.1.1 release tag（`--version` 显示 dev，未注入版本号） | trivy-sbom-tools gitcode release（现链路同源） |
| syft          | v1.58.0（2026-12-16 构建）                               | anchore/syft github release                    |

| 测试镜像                                                                    | 生态覆盖                                              | 来源                                      | 结果                |
| --------------------------------------------------------------------------- | ----------------------------------------------------- | ----------------------------------------- | ------------------- |
| alpine:3.19                                                                 | OS 包（apk）                                          | public.ecr.aws（docker library 官方镜像） | ✅ 双工具完成       |
| debian:bookworm-slim                                                        | OS 包（dpkg/apt）                                     | public.ecr.aws                            | ✅ 双工具完成       |
| python:3.12-slim                                                            | OS 包 + Python 语言包（pip）                          | public.ecr.aws                            | ✅ 双工具完成       |
| CANN 9.3.0-beta.2-310p（ubuntu22.04+py3.12，13.06GB tar）                   | OS 包 + Python 语言包 + 内嵌 Go 模块 + CANN 自研组件  | 昇腾 AscendHub（swr.cn-south-1）          | ✅ 双工具完成       |
| mindie:3.1.0（arm64，openEuler24.03+py3.11，19.03GB tar）                   | OS 包（**rpm**）+ Python 语言包                       | 昇腾 AscendHub（swr.cn-south-1）          | ✅ 双工具完成（R3） |
| mindie-motor:3.2.1（arm64，openEuler24.03+py3.12+vllm_ascend，25.85GB tar） | rpm + pypi + **cargo（Rust，9517）** + golang + maven | 昇腾 AscendHub（swr.cn-south-1）          | ✅ 双工具完成（R3） |

无 Docker 环境的镜像获取方式：自研 `pull-image-save.ps1`（registry 匿名 token + manifest + blob SHA256 校验 + docker-save 格式组装），已验证产出的 tar 可被两个工具正确解析；R3 起支持 `-Architecture arm64`（本次两个 mindie 样本即经该参数拉取）。扫描与统计已固化为 P0 归档脚本：`scripts/scan-image.ps1`（双工具基线命令+计时）与 `scripts/analyze-r3.js`（指标统计）。

## 2. 扫描结果对比（实测数据）

### 2.1 包检出能力（R1 首轮数据）

> 轮次口径：本节表格与行内数字均为 **R1 首轮**实测；与 design.md §2.1 的 R2 复核数据存在轮次差异（计数口径与基础镜像重发布漂移，如 syft python 95 vs 104、CANN 311 vs 312、共同检出 274 vs 272），属轮次间真实波动；选型结论以 design.md（R2/R3 复核）为准。

| 镜像                 | trivy 真实包数                         | syft 真实包数                                 | 差异                                                                                                                                                                                   |
| -------------------- | -------------------------------------- | --------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| alpine:3.19          | 16                                     | 16                                            | **完全一致**（同名同版本）                                                                                                                                                             |
| debian:bookworm-slim | 88                                     | 92                                            | syft 多 4 个：`bash/gzip/systemd/util-linux`（dpkg 库中已 deinstall/无文件残留条目）                                                                                                   |
| python:3.12-slim     | 88                                     | 95                                            | syft 多 7 个：同类 dpkg 残留条目 + `Simple Launcher@1.1.0.14`（binary 分类器检出，疑似噪声）                                                                                           |
| CANN 13.06GB         | **316**（deb=197, pypi=87, golang=32） | 311（deb=197, pypi=68, golang=32, generic=8） | 共同检出 274；trivy **多检出 19 个 PyPI 发行版**；包名规范化差异（trivy 保留 python 原名下划线，syft 转 hyphen；go 模块 trivy 取 module 版本，syft 取伪版本）；syft 另含 dpkg 残留条目 |

- **共同检出部分两工具完全一致**（同名同版本），pip 语言包均正确识别；CANN 大镜像上内嵌 Go 模块两工具均检出 32 个（能力对齐）。
- **CANN 实测 trivy 检出更全**：PyPI 87 vs 68（CANN 自研 python 组件 + 三方库），性能 23.2s vs 47.2s（13GB tar，trivy 快 2 倍）。
- trivy 对 dpkg 数据库做残留条目过滤（deinstall/config-files 状态）；syft 全量上报。**看板口径建议**：镜像成分列表关心"实际安装"的组件，trivy 的过滤口径更贴合业务；syft 全量口径含少量残留/噪声。
- syft 输出 8.8MB vs trivy 691KB（syft SPDX 含更重的文件级明细），上报体积与解析耗时随之上浮。

### 2.2 SPDX 2.3 输出质量

| 校验项         | trivy v1.1.1                                                     | syft v1.58.0                                                 | 对后端链路的影响                                                                                                            |
| -------------- | ---------------------------------------------------------------- | ------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------- |
| spdxVersion    | SPDX-2.3                                                         | SPDX-2.3（另支持 2.2/3.0）                                   | 一致；`SpdxReader` 现状兼容（与 `trivy fs` 源码扫描同源）                                                                   |
| purl           | 真实包全覆盖                                                     | 全覆盖（含根包）                                             | PURL 列数据等价                                                                                                             |
| license 字段   | `licenseConcluded` 与 `licenseDeclared` **双字段都填**（~85/85） | 只填 `licenseDeclared`（74~83），`licenseConcluded` 几乎为空 | 后端 `SpdxReader.java:246-247` 两字段都落库，**数据不丢**；但若看板/导出取 `licenseConcluded`，syft 数据将大面积显示为空 ⚠️ |
| creator 工具名 | `Tool: trivy-dev`（版本号未注入）                                | `Tool: syft-1.58.0`                                          | 「三方工具名称」导出列来源；trivy 建议定制构建注入版本号（非阻塞）                                                          |
| 根包语义       | tar 文件名作根包 + 发行版包                                      | tar 路径+digest 作根包                                       | 均不参与业务列                                                                                                              |

### 2.3 离线与运行特性（Windows 本机实测）

| 维度                    | trivy                                                                  | syft                                                             |
| ----------------------- | ---------------------------------------------------------------------- | ---------------------------------------------------------------- |
| docker-archive 离线解析 | ✅ `--input <tar>`                                                     | ✅ 直接传 tar                                                    |
| 额外数据依赖            | `--format spdx-json` 自动禁用安全扫描，**免漏洞库**（空缓存+断网实证） | 无                                                               |
| 阴性对照                | `--scanners vuln` 离线必然失败（禁止在插件中使用）                     | —                                                                |
| registry 引用扫描       | ✅ 出网可用（`trivy image <ref>`）                                     | ✅ 支持（`registry:` 源）                                        |
| 二进制获取              | gitcode release 直链（公司网络 <1 分钟）                               | github release（本机 11~~97 KB/s，约 3.5~~45 分钟，需 VPN/代理） |
| Windows 二进制大小      | 172MB                                                                  | ~30MB（zip）                                                     |

## 3. 工程集成维度（结合 design §1.1 现状）

| 维度             | trivy                                                                                                | syft                                                                          |
| ---------------- | ---------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------- |
| 下载链路         | **零改动**（复用 `TRIVY_RELEASE_BASE` + `pickTrivyAsset`，`sbom-action/src/index.js:21-25、94-113`） | 需新建工具发布仓 + 插件双工具下载/解压/调用链                                 |
| 输出与上报       | 仅新增 `trivy image` 子命令调用，SPDX JSON → `spdx_2.2_json_sbom` 上报契约**零改**                   | 需验证 syft SPDX 输出与 `SpdxReader` 的字段兼容性（license 字段口径已见差异） |
| 存量影响         | `scan-mode` 缺省 = source，存量 workflow 零影响                                                      | 同左（若选 syft 则 source 模式仍依赖 trivy，双工具并存）                      |
| license 数据口径 | 双字段齐全，无兼容风险                                                                               | 需后端确认展示字段口径（declared vs concluded）                               |

## 4. 选型结论

**维持 design D1：选 trivy。** 实证复核结论：

1. **检出能力 trivy 更优**：alpine/debian/python 上共同部分完全一致；CANN 真实业务镜像上 trivy 检出 316 vs 311（PyPI 多 19 个、耗时快 2 倍），syft 多出的条目为 dpkg 残留与疑似噪声，对看板业务口径反而是负担。
2. **license 质量trivy更稳**：双字段齐全，与后端任何取数口径兼容；syft 需后端适配或接受 concluded 列为空。
3. **离线能力实证达标**：`trivy image --input <tar> --format spdx-json --offline-scan` 空缓存断网可用，无需漏洞库，**P0-1 通过，无需升级 trivy-sbom-tools v1.1.2**。
4. **集成成本压倒性**：trivy 复用现有定制二进制与全链路，插件改动仅 `trivy image` 命令组装；syft 路线需新建发布仓 + 双工具并存 + 字段口径适配。
5. **网络可达性**：trivy 定制包托管在公司可达的 gitcode，syft 依赖 github（生产 runner 若同本机网络条件则是运维负担）。
6. **R3 补充（2026-12-21，arm64 MindIE 双镜像）**：mindie-motor:3.2.1 上 trivy 检出 **cargo（Rust）9517 个而 syft 为 0**（真实包 10261 vs 747，13.7 倍代差），检出能力优势从"略优"升级为数量级差异，见 §5。

**插件实现基线**（P0 实测得出）：

```text
trivy image --input <tar> --format spdx-json -o <out> --offline-scan --timeout 30m
```

- 禁止叠加 `--scanners vuln`（离线必然失败，实证）。
- `--timeout 30m` 为插件内置兜底（2026-12-24 实证：13GB devel 镜像扫描超 trivy 默认 5m 被 semaphore deadline 截断）；用户在 workflow env 显式配置 `TRIVY_TIMEOUT` 时，插件不注入该 flag，以用户配置为准。
- `--skip-db-update --skip-java-db-update` 可选叠加（稳健但非必需）。
- CANN 大镜像（4.4GB 单层）为后续压力验证项（§6）。

## 5. R3 三次执行补充实证（2026-12-21，arm64 MindIE 双镜像）

R2 之后新增两个真实业务镜像样本（昇腾 MindIE 链路、openEuler 24.03 底座），经 `pull-image-save.ps1 -Architecture arm64` 拉取（19.03GB / 25.85GB），`scan-image.ps1` 双工具扫描、`analyze-r3.js` 统计：

| 指标                                 | mindie:3.1.0 trivy                  | mindie:3.1.0 syft                                        | mindie-motor:3.2.1 trivy                                   | mindie-motor:3.2.1 syft                                                                 |
| ------------------------------------ | ----------------------------------- | -------------------------------------------------------- | ---------------------------------------------------------- | --------------------------------------------------------------------------------------- |
| 真实包数                             | 930                                 | 933                                                      | **10261**                                                  | 747                                                                                     |
| 生态分布                             | rpm 689 / pypi 237 / npm 4          | rpm 689 / pypi 236 / maven 1 / npm 4 / generic 2 / oci 1 | **cargo 9517** / rpm 370 / pypi 311 / golang 32 / maven 31 | rpm 370 / pypi 291 / golang 32 / maven 32 / other 16 / generic 4 / oci 1（**cargo 0**） |
| license 非空（concluded / declared） | 901 / 901                           | 29 / 867                                                 | 636 / 636                                                  | 27 / 615                                                                                |
| purl 覆盖                            | 930/930                             | 933/933                                                  | 10261/10261                                                | 730/746                                                                                 |
| 扫描耗时                             | 75.5s                               | 75.2s                                                    | 118.6s                                                     | 79.1s                                                                                   |
| SPDX 体积                            | 2.35MB                              | **64.3MB**                                               | 19.6MB                                                     | 37.2MB                                                                                  |
| 同名同版本交集                       | 888（trivy-only 37 / syft-only 41） |                                                          | 632（**trivy-only 2537** / syft-only 103）                 |                                                                                         |

R3 发现：

1. **Rust（cargo）生态检出为决定性差异**：mindie-motor 内嵌 `.cargo/registry` vendored crates（2432 个唯一 crate 多版本）与 `vllm-workspace/vllm/rust/Cargo.lock`（路径已抽查确认为真实来源），trivy 全量编目（9517），syft 对 `.cargo/registry` vendored 源目录不编目（0）——单镜像真实包数差 13.7 倍。除 cargo 外两工具其余生态完全对齐（rpm 370=370、golang 32=32），差异纯粹来自 Rust 生态覆盖。
2. **rpm 生态首次覆盖且两工具一致**：openEuler 24.03 底座 rpm 689 双工具完全一致（mindie）/ 370=370（motor），新增生态维度无分歧。
3. **license 口径结论继续成立**：trivy 双字段同步填充（filled=declared=concluded）；syft concluded 近乎全空（29/933、27/747）。**机制澄清（2026-12-21 实证）**：syft 的"空"= `NOASSERTION`（SPDX 无值占位符，非空串），且**两字段互斥、从未同时有值**（933 真实包中同时有值 0 个）——rpm/npm（RPM DB 元数据通道，sourceInfo 实证）只填 `licenseDeclared`；pypi（python manifest 通道）分裂为 175 个填 declared / 29 个填 concluded，故 concluded 有值者全部是 declared=NOASSERTION 的 pypi 包。根因：SPDX 语义中 concluded=「扫描工具分析后的结论」、declared=「包作者声明」，syft 按证据类型区分映射且对元数据证据保守不写结论；trivy 无此区分，包管理器元数据的 license 直接双写同值（如 Jinja2 双字段均为 BSD-3-Clause）。**新注意点**：cargo 条目两工具 license 双字段全空（Cargo.lock/vendored registry 检出不解析 crate license 元数据），Rust 大镜像 license 覆盖率天然受限（trivy 636/10261≈6%），平台导出报告需容忍 license 空值并注明来源生态。
4. **耗时口径修正**：大镜像上两工具同量级（75~119s），R1/R2 的"trivy 快 2 倍"不再普遍成立（motor 上 trivy 118.6s 反而慢于 syft 79.1s，源于 cargo 全量编目的额外开销）；选型依据以检出能力/license 质量/链路成本为主，耗时降级为次要项。
5. **体积新风险**：trivy 在 motor 上 SPDX 达 **19.6MB**（远超 CANN 的 691KB），syft 达 64.3MB——`addAndPublishProduct` 单请求上报原文的网关请求体上限需平台侧确认；缓解方向：上报前压缩 / 精简文件级明细（设计风险表已更新）。
6. purl：trivy 100% 全覆盖（含全部 cargo 条目），syft 有 16 条目无 purl（generic/other 分类）。

## 6. 遗留项（2026-12-21 更新）

- [ ] trivy 定制构建注入版本号（`--version` 现为 dev，影响「三方工具名称」列的可读性；trivy-sbom-tools 构建项，非本次阻塞）
- [ ] Linux 离线 runner 复测（生产平台对齐；本档结论基于 Windows 本机初筛 + design §2.4 的 runner 等价性论证）
- [ ] 后端看板/导出的 license 展示字段口径确认（declared vs concluded），如取 concluded 需在文档中注明 trivy 数据才完整
- [ ] **`addAndPublishProduct` 网关请求体上限确认**（R3 实测同镜像对比：mindie-motor trivy 19.6MB / syft 37.2MB，mindie:3.1.0 trivy 2.35MB / syft 64.3MB；超大镜像上报需压缩或精简策略）
- [ ] （可选）cargo 检出来源复核（syft 侧 `.cargo/registry` 编目行为确认，作为 syft Rust 漏检的证据补强）
- [ ] （可选）syft 的 binary 分类器对 `Simple Launcher` 检出的复核（如确认误报，可作为 syft 噪声的证据补充）
