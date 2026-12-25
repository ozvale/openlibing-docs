# 【openlibing】【sbom】镜像成分分析 — 技术设计

关联 Issue: https://gitcode.com/openlibing/openlibing-sbom/issues/212

关联文档: 同目录 `user-requirement-desc.md`（需求）、`user-tool-select-analyze.md`（工具选型实证复核）。

## 1. 方案概述

### 1.1 特性背景与价值

当前 sbom-action（v1.1.0）仅支持源码/制品目录扫描（`trivy fs`），openlibing-sbom 平台暂不支持容器镜像成分分析。本特性为插件新增**镜像扫描模式**，复用既有 SPDX → OIDC → `addAndPublishProduct` 上报链路，使镜像制品与源码制品归一到 openlibing-sbom 页面展示，并支持导出含三方工具名称、license、version、purl 的镜像成分分析报告。

### 1.2 总体方案

在 sbom-action 内新增 `scan-mode` 输入（`source` 默认 / `image`），image 模式调用 `trivy image` 子命令，**仅支持本地产物输入**（2026-12-21 领导评审对齐）：单一 **`image-path`** 输入自动探测两种形态——**docker-save tar 文件**与 **OCI image layout 目录**（file/dir 判定 + OCI 标记校验）；不提供 registry 引用模式——扫描步骤零网络、零凭据，镜像获取职责完全由构建侧/上游承担。SPDX 输出、上报契约、输出参数零变化。平台侧导出功能在既有数据链路上扩展报告列（SbomCreator / license / version / purl 均已落库）。

### 1.3 架构决策与取舍

1. **D1 工具选型：维持 trivy（定制版 v1.1.1，现网同源二进制），否决 syft**。三轮实证（R1 首轮 + R2 二次执行 2026-12-18 + R3 arm64 MindIE 双镜像 2026-12-21）结论一致：包检出能力 trivy 更优（CANN 镜像 PyPI 多检 19 个：87 vs 68；**R3 在 mindie-motor 上实证 Rust/cargo 生态检出代差——trivy 9517 个 vs syft 0，真实包 10261 vs 747**）、license 双字段齐全（syft concluded 大面积为空）、离线可用（空缓存 + 断网实证）、集成成本压倒性（复用 `TRIVY_RELEASE_BASE` 下载链路与上报契约，零改造）、gitcode 分发通道公司网络可达（syft 依赖 github，实测 11~~97 KB/s）。详见 §2.1。被否备选 = syft v1.58.0：需新建发布仓 + 双工具并存 + license 字段口径适配 + 输出体积 12~~27 倍，代价不成比例。
2. **D2 镜像获取（2026-12-21 领导评审对齐）：仅支持本地产物（docker-save tar / OCI layout 目录），否决 registry 引用直拉**。扫描步骤零网络、零凭据，彻底规避 registry 网络波动/限流/认证三类风险；镜像获取职责前移到构建侧与上游流水线。本地产物形态实测矩阵（P0 二进制实测，2026-12-21，alpine 样本）：docker-save tar = trivy/syft 双支持（R1~R3 全部数据基于此）；**OCI layout 目录 = trivy `--input` 原生支持**（Windows 绝对路径有盘符冒号 bug，相对路径/Linux 正常）/ syft `oci-dir` 支持（包数与 docker-archive 完全一致：alpine 16=16）；OCI archive tar = trivy 不支持（其 OCI 路径仅接受目录）、syft 支持——故 OCI layout 目录按目录形态直传，不做 tar 化。插件输入收敛为**单一 `image-path`**（`statSync().isDirectory()` 自动探测：file→tar / dir→OCI layout，业界先例 anchore scan-action `path` 与 syft 裸路径）。被否备选：① `image-ref` registry 直拉（原 D2 主方案，评审拍板否决：网络风险规避优先）；② 要求 runner 必须有 docker daemon（把插件能力绑死在 runner 运行时）；③ 插件自研 registry API 拉取组 tar（P0 调研的 `pull-image-save.ps1` 仅为无 docker 环境取证手段，产品化属重复造轮子）；④ OCI archive tar 输入（trivy 实测不支持）。
3. **D3 插件改造：单插件 `scan-mode` 开关，否决新建独立 sbom-image-action 插件仓**。下载/解压/校验、OIDC 认证、addAndPublishProduct 上报、输出面板四条链路完全复用，双插件仓意味着四链路双份维护；`scan-mode` 缺省 `source` 保证存量 workflow 零影响。
4. **D4 镜像模式零凭据：`image-path` 两种形态（tar 文件 / OCI layout 目录）均为本地产物解析，不接触 registry，无需任何认证配置**（无 `TRIVY_USERNAME`/`TRIVY_PASSWORD` 透传需求，插件不新增 secret 输入）；source 模式本就无认证需求。镜像侧的全部网络与凭据复杂度留在构建/获取环节（由构建侧 workflow 自行解决），扫描插件保持纯离线语义（P0-1 空缓存断网实证）。
5. **D5 上报契约零变化：SPDX 2.3 JSON 仍以 `spdx_2.2_json_sbom` contentType 上报**。trivy `--format spdx-json` 输出 SPDX-2.3（R2 实证），与 source 模式（现状一直在跑）同源，后端 `SpdxReader` 解析链路零改动；镜像成分与源码成分在平台侧同构落库，页面展示与导出自然归一。若平台后续需要严格 SPDX-2.2 语义再议专用 contentType，本轮不引入。

## 2. 实现设计

### 2.1 工具选型实证数据（R1 首轮 + R2 二次执行）

测试环境：Windows 11 本机（生产 runner 为 linux-amd，最终结论需 Linux 复测，见 §2.4）。测试样本：alpine:3.19（apk）、debian:bookworm-slim（dpkg）、python:3.12-slim（dpkg+pypi）、CANN 9.3.0-beta.2-310p ubuntu22.04+py3.12（13.06GB，deb+pypi+golang）。工具版本：trivy 定制版 v1.1.1（trivy-sbom-tools release tag，`--version` 显示 dev） / syft v1.58.0；注意与 sbom-action 插件版本（1.1.0 → 1.2.0）是两条独立版本线。

**R2 二次执行**（2026-12-18 16:01，8 组扫描全部成功，产物为本机扫描输出目录 `sbom-output-r2\`——过程产物未入库，复现脚本见 §2.5）：

| 镜像                 | trivy 真实包数 | syft 真实包数          | 共同检出（同名同版本） | trivy-only | syft-only |
| -------------------- | -------------- | ---------------------- | ---------------------- | ---------- | --------- |
| alpine:3.19          | 15             | 16（含 1 个 oci 根包） | 15                     | 0          | 1         |
| debian:bookworm-slim | 88             | 93                     | 88                     | 0          | 5         |
| python:3.12-slim     | 88             | 104                    | 88                     | 0          | 10        |
| CANN 13.06GB         | **316**        | 312                    | 272                    | 42*        | 35*       |

\* CANN 的 only 差异大部分为已知命名规范化口径差（python 包名下划线 vs hyphen、go 模块伪版本 vs 正式版本），非能力差；真实能力差 = **PyPI 87 vs 68（trivy 多检 19 个发行版）**，与 R1 完全一致。包数口径：全部含 externalRefs 的 SPDX 包（含 dpkg deinstall 残留、binary/generic 分类器条目），两工具同口径对比。syft-only 条目经 R1 抽查均为 dpkg 残留条目与 binary 分类器疑似噪声（`Simple Launcher@1.1.0.14` 等），对「实际安装组件」的业务口径是负担。

**license 字段覆盖（非 NOASSERTION 包数，R2；trivy 单元格为 concluded / declared 各自的非 NOASSERTION 计数，不是比例）**：

| 镜像                 | trivy licenseConcluded | trivy licenseDeclared | syft licenseConcluded | syft licenseDeclared |
| -------------------- | ---------------------- | --------------------- | --------------------- | -------------------- |
| alpine:3.19          | 15/15                  | 15/15                 | **0**                 | 15                   |
| debian:bookworm-slim | 85/85                  | 85/85                 | **14**                | 74                   |
| python:3.12-slim     | 84/84                  | 84/84                 | **5**                 | 83                   |
| CANN 13.06GB         | 196/196                | 196/196               | **99**                | 136                  |

trivy 双字段同步填充（有 license 元数据的包上 concluded / declared 一致）；按真实包口径 CANN：trivy 62%（196/316，concluded 与 declared 相同）vs syft concluded 32%（99/312）、declared 44%（136/312）——trivy 覆盖相对更优，但其余 120 个真实包同样无 license 元数据，导出报告需容忍空值。syft concluded 大面积为空（导出需求含 license 列，若取 concluded 则 syft 数据不可用；取 declared 则 trivy 同样占优 62% vs 44%）。

**性能与体积（R2）**：

| 维度                                  | trivy                             | syft                                                  |
| ------------------------------------- | --------------------------------- | ----------------------------------------------------- |
| 扫描耗时（alpine/debian/python/CANN） | 0.5s / 0.7s / 0.8s / **13.8s**    | 1.6s / 3.0s / 2.0s / **38.0s**（trivy 快 2.6~4.3 倍） |
| SPDX 输出体积                         | 33KB / 216KB / 205KB / **673KB**  | 91KB / 952KB / 1.04MB / **8.4MB**（12~27 倍）         |
| spdxVersion                           | SPDX-2.3                          | SPDX-2.3（一致，与后端 reader 同源）                  |
| creator                               | `Tool: trivy-dev`（版本号未注入） | `Tool: syft-1.58.0`                                   |
| purl 覆盖                             | 真实包全覆盖                      | 全覆盖（CANN 有 6 个 noise 条目无 purl）              |

**R1 vs R2 结论一致性**：两轮关键差异项完全一致（CANN PyPI 87 vs 68、trivy license 双字段齐全 / syft concluded 空、体积 691KB vs 8.8MB、trivy 快 2 倍以上）；R1/R2 包数波动全部来自计数口径（R1 手工剔除噪声）与基础镜像重发布漂移，不影响选型结论。

**R3 三次执行（2026-12-21，arm64 MindIE 双镜像——Rust 生态决定性实证）**：

新增两个真实业务镜像样本（昇腾 MindIE 链路、openEuler 24.03 底座，`pull-image-save.ps1 -Architecture arm64` 拉取 19.03GB / 25.85GB）：

| 指标                               | mindie:3.1.0 trivy | mindie:3.1.0 syft | mindie-motor:3.2.1 trivy | mindie-motor:3.2.1 syft |
| ---------------------------------- | ------------------ | ----------------- | ------------------------ | ----------------------- |
| 真实包数                           | 930                | 933               | **10261**（cargo 9517）  | 747（cargo 0）          |
| license 非空（concluded/declared） | 901/901            | 29/867            | 636/636                  | 27/615                  |
| 耗时 / SPDX 体积                   | 75.5s / 2.35MB     | 75.2s / 64.3MB    | 118.6s / 19.6MB          | 79.1s / 37.2MB          |

R3 关键结论：① **cargo（Rust）生态检出代差**——mindie-motor 内嵌 `.cargo/registry` vendored crates（2432 个唯一 crate）与 `vllm-workspace/vllm/rust/Cargo.lock`（路径抽查确认为真实来源），trivy 全量编目 9517 个、syft 为 0，真实包数差 13.7 倍；除 cargo 外其余生态完全对齐（rpm 370=370、golang 32=32）。② rpm 生态首次覆盖且两工具一致（689=689）。③ license 结论继续成立（trivy 双字段同步填充，syft concluded 近全空；cargo 元数据天然缺 license，导出报告需容忍空值）。④ 大镜像耗时同量级（75~119s），R1/R2 的"trivy 快 2 倍"不再普遍成立，降级为次要项。⑤ **大镜像 SPDX 体积按同镜像对比：mindie-motor trivy 19.6MB vs syft 37.2MB；mindie:3.1.0 trivy 2.35MB vs syft 64.3MB**，Rust 生态大镜像的 trivy 体积与 syft 的文件级明细体积均触发上报体积新风险（网关上限待确认，见 §6）。完整数据见 `user-tool-select-analyze.md` §5。

**选型基线命令（P0-1 实证，插件实现基线）**：

```text
trivy image --input <tar> --format spdx-json -o <out> --offline-scan --timeout 30m
```

- `--format spdx-json` 自动禁用安全扫描、免漏洞库，空缓存 + 断网可用（R1 Test A/B 实证 + R2 空缓存目录复验）。
- `--timeout 30m` 插件内置兜底（2026-12-24 实证：13GB devel 镜像扫描超 trivy 默认 5m，semaphore deadline 截断），大镜像耗时保护，用户无需配置；**用户在 workflow env 显式配置 `TRIVY_TIMEOUT` 时以用户配置为准**（插件检测到该 env 即不注入 flag，trivy env 绑定生效）。
- **禁止叠加 `--scanners vuln`**（离线必然失败，R1 Test C 实证）。
- registry 引用模式实证可用（R1 alpine-registry 扫描成功；`--offline-scan` 只影响漏洞库下载，不影响镜像拉取）。

### 2.2 镜像获取方案（2026-12-21 评审对齐：仅本地产物）

业界通行做法是 registry 引用直拉（下表），但**本设计按评审结论不采纳**：三类 registry 风险（网络波动/限流/私仓凭据）在扫描步骤全部消除，镜像获取职责归构建侧。

| 业界实践                                             | 镜像来源形态                                            | 私仓认证                                                  | docker 依赖                   |
| ---------------------------------------------------- | ------------------------------------------------------- | --------------------------------------------------------- | ----------------------------- |
| aquasecurity/trivy-action（GitHub Actions 事实标准） | `image-ref` 输入（registry 引用或本地 daemon tag）      | `TRIVY_USERNAME`/`TRIVY_PASSWORD` env；ECR/GCS 走 SDK env | 可选（trivy 可直连 registry） |
| anchore/scan-action                                  | `image`（registry 引用）或 `path`（docker archive tar） | registry 凭证 env                                         | 可选                          |
| GitLab Container Scanning                            | registry 引用                                           | `DOCKER_USER`/`DOCKER_PASSWORD`                           | 无（trivy 原生拉取）          |

**本地产物形态实测矩阵**（P0 二进制实测，2026-12-21，alpine 样本）：

| 本地产物形态                                                                  | trivy v1.1.1                                                                                          | syft v1.58.0      | 说明                                                              |
| ----------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- | ----------------- | ----------------------------------------------------------------- |
| docker-save tar（docker save / buildx `--output type=docker`）                | ✅ `--input`（R1~R3 三轮实证）                                                                        | ✅                | 主形态，R1~R3 全部数据基于此                                      |
| OCI image layout 目录（buildx `--output type=oci,dest=<dir>`、skopeo `oci:`） | ✅ `--input <dir>`（**Windows 绝对路径有盘符冒号 bug**：`C:\dir` 被按 `:` 分割；相对路径/Linux 正常） | ✅ `oci-dir:`     | syft 包数与 docker-archive 完全一致（alpine 16=16），解析同构实证 |
| OCI archive tar（layout 目录 tar 化）                                         | ❌（其 OCI 路径仅接受目录：拼 `<input>/index.json` 做 filesystem stat）                               | ✅ `oci-archive:` | trivy 不支持 → 不做 tar 化输入，OCI layout 按目录形态直传         |

插件取数约定：单一 `image-path`，`statSync().isDirectory()` 自动探测——file → docker-save tar（绝对路径直传，R1~R3 同款）；dir → 校验 `index.json`/`oci-layout` 标记后以**相对路径**传 trivy（`execFileSync` cwd 设为目录父级，规避 Windows 冒号 bug；生产 runner 为 linux-amd，路径无盘符天然不受影响）。

**通道 B 产物来源的现网约束（buildkit-dev 插件分析，2026-12-21）**：

现网镜像由 `pipelineascode/buildkit-dev`（GitCode Actions 自托管 runner + 远程 buildkitd，amd64×2/arm64×2）构建，**插件不归本团队维护**。其实际能力矩阵（`oidc/build-and-push.sh` v2.1.0）：

| 插件现状                       | 与本地产物扫描的关系                                                                                                                                                                                 |
| ------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `output_mode=registry`（默认） | 只推 SWR，无本地产物                                                                                                                                                                                 |
| `output_mode=obs/both`         | buildx `type=docker` 在 runner 客户端落盘单架构 docker-loadable tar（无需 daemon）→ 上传 OBS → **`rm -f` 删除本地 tar**（build-and-push.sh:755）；obs 模式强制 OBS endpoint/bucket/AK/SK（:486-489） |
| tar 落盘路径                   | `$RUNNER_TEMP/gitcode-build-<pid>/artifacts/`，路径不写 step outputs，下游不可寻址                                                                                                                   |

结论（评审对齐后）：image-ref 通道取消，buildkit-dev 构建镜像的本地产物来源两条，均不需要修改该插件：① **`output_mode=obs` + 下游 workflow 从 OBS 下载 tar**（obs 产物即 docker-loadable tar，可直接作 `image-path` 文件形态输入；代价 = 10GB 级 OBS 一跳 + OBS 凭据，由构建侧 workflow 编排）；② **workflow 内自备 docker `build + docker save`**（runner 需有 docker，绕开构建插件）。若产物以 OCI 形态产出（buildx `--output type=oci,dest=<dir>` 自备构建时），走 `image-path` 目录形态。

### 2.3 sbom-action 插件改造设计

**改造后执行流（image 模式，source 模式零改动）**：

```text
run()
 ├─ inputs 解析：+scan-mode、+image-path
 ├─ 校验分支：
 │   ├─ scan-mode=source（缺省）：现状逻辑，target-dir 必填 → trivy fs
 │   └─ scan-mode=image：
 │       ├─ image-path 必填（缺失 → 报错退出）；path.resolve 后 statSync 判定：
 │       ├─ file → tar 形态（R1~R3 同款，绝对路径直传）
 │       ├─ dir → OCI layout 形态（index.json / oci-layout 标记须存在，否则报错给指引）
 │       └─ target-dir 不再要求；analyze-all-python / analyze-dirs 非空 → core.warning 忽略（fs 专属参数）
 ├─ downloadTrivy（复用，零改动）
 ├─ buildScanArgs 分支：
 │   ├─ source: ['fs','--format','spdx-json','-o',out,'--offline-scan',(...fs 参数),target]
 │   └─ image: ['image','--format','spdx-json','-o',out,'--offline-scan',(...未设 TRIVY_TIMEOUT env 时追加 '--timeout','30m'),'--input',pathArg]
 │       （pathArg：tar=绝对路径；dir=相对名 + execFileSync cwd 设为目录父级，
 │         规避 trivy Windows 绝对路径盘符冒号 bug；Linux runner 天然不受影响）
 ├─ execFileSync(trivyBin, args)
 └─ 上报与输出（addAndPublishProduct / STEP_OUTPUT / ATOMGIT_OUTPUT / Step Summary：零改动）
```

**要点**：

1. 包数统计口径（externalRefs 过滤）与输出键（`task-id`/`sbom-file`/`detail-link`/`package-count`/`relationship-count`）不变，镜像模式自然复用。
2. `productName`、社区属性输入、`repository` 归因、`env`、`debug` 逻辑不变（镜像建品同样要求 attribute 至少一项，如 CANN 社区 `product-name`/`version`/`arch`）。
3. R2 实证 creator 为 `Tool: trivy-dev`（定制构建未注入版本号），平台导出「三方工具名称」列可读性受影响 → 列入 trivy-sbom-tools 构建遗留项（非阻塞，见 §6）。

### 2.4 P0 验证项清单

| #    | 验证项                                                                                                                    | 状态                                                                                                                   |
| ---- | ------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| P0-1 | trivy 定制版离线镜像扫描（`trivy image --input <tar> --format spdx-json --offline-scan` 空缓存断网可用；v1.1.1 无需升级） | ✅ 完成（R1 Test A/B/C + R2 空缓存复验）                                                                               |
| P0-2 | Linux 离线 runner 复测（生产平台对齐；R1/R2 基于 Windows 本机初筛 + runner 等价性论证）                                   | ⏳ 实现阶段执行                                                                                                        |
| P0-3 | 大镜像端到端联调（下载 → 扫描 → 上报 → 页面展示）                                                                         | ⏳ 实现阶段执行（本机实证：CANN 13.8s / 673KB；**mindie-motor 25.85GB 118.6s / 19.6MB**——上报体积需平台确认网关上限）  |
| P0-4 | OCI layout 目录 e2e（buildx `--output type=oci` → `image-path` 目录形态扫描上报；Linux runner 含相对路径实测）            | ⏳ 实现阶段执行（Windows 本机已实证：trivy `--input` 支持目录形态，相对路径规避盘符冒号 bug；syft `oci-dir` 对照一致） |

### 2.5 执行脚本清单（需求「列出具体执行脚本」，实证流水线已归档可复现）

全部实证（R1~R3）由以下脚本产出，脚本已随本文归档于同目录 `scripts\`（相对本文件路径；入库版本已将本机绝对路径替换为相对路径 / 占位符，扫描产物与日志为本地过程数据、未入库）：

| 脚本                                    | 职责                                                                                                                                                                                                                                                                                                                                             | 用法                                                                                                                                                   |
| --------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `pull-image-save.ps1`                   | registry 匿名拉取 → docker-save tar（层级断点续传；`-Architecture amd64/arm64`）                                                                                                                                                                                                                                                                 | `.\pull-image-save.ps1 -Registry swr.cn-south-1.myhuaweicloud.com -Repo ascendhub/mindie -Tag <tag> -Architecture arm64 -WorkDir <work> -OutTar <tar>` |
| `scan-image.ps1`                        | 双工具基线扫描：`trivy image --input <tar> --format spdx-json -o <out> --offline-scan --timeout 30m`（每样本独立空缓存；**禁止** `--scanners vuln`，P0 阴性对照实证；`--timeout 30m` 为内置兜底，调用方设置 `TRIVY_TIMEOUT` env 时不注入该 flag、以 env 为准）+ `syft <tar> -o spdx-json=<out>`，自动计时、产物入 `sbom-output\`、日志入 `logs\` | `.\scan-image.ps1 -Tar <tar> -Name <样本名> -P0Dir <p0-dir>`（`-P0Dir` 下需有 `trivy\trivy-win.exe` 与 `syft\syft.exe`）                               |
| `analyze-packages.js` / `analyze-r3.js` | SPDX 指标统计：真实包数（externalRefs 口径）/生态分布（purl 前缀）/license 双字段覆盖/purl 覆盖率/同名同版本交集/creator/spdxVersion/体积                                                                                                                                                                                                        | `node analyze-r3.js`                                                                                                                                   |
| `pull-r3-driver.ps1`                    | 多镜像串行调度（OBS 限流下禁并行）+ 单镜像最多 12 次重试 + 90s 冷却（临时脚本，随用随建）                                                                                                                                                                                                                                                        | 未归档（临时调度脚本）；重试 / 冷却策略见「职责」列                                                                                                    |

PowerShell 5 两个工程坑（脚本已规避，复用时注意）：① UTF-8 无 BOM 中文注释按 GBK 误解析 → 脚本注释一律 ASCII；② `$ErrorActionPreference='Stop'` 会把 trivy 的 stderr INFO 横幅当错误记录中断脚本 → 原生调用用 EAP=Continue + `$LASTEXITCODE`/产物存在性判定成功。

## 3. sbom-action 配置项

### 3.1 新增输入（action.yml）

| 输入         | 必填           | 默认     | 说明                                                                                                                                                                                                                                                      |
| ------------ | -------------- | -------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `scan-mode`  | 否             | `source` | 扫描模式：`source`（源码/制品目录，`trivy fs`，现状）/ `image`（容器镜像，`trivy image`）                                                                                                                                                                 |
| `image-path` | image 模式必填 | —        | 本地镜像产物路径，**形态自动探测**：文件 = docker-save tar（docker save / buildx `--output type=docker`，或 OBS 下载产物）；目录 = OCI image layout（buildx `--output type=oci,dest=<dir>` / skopeo `oci:`，校验 index.json/oci-layout 标记）；零网络依赖 |

约束与兼容：

- `scan-mode=image` 时 `image-path` **必填**；形态由插件自动探测（file/dir），无需用户声明。
- `scan-mode=image` 时 `target-dir` 不再必填；`scan-mode=source`（缺省）时校验逻辑与现状完全一致。
- `analyze-all-python`/`analyze-dirs` 为 fs 专属参数，image 模式下告警忽略（不中断）。
- 存量 workflow 无需任何改动（不填 `scan-mode` 即现状 source 模式）。

### 3.2 凭据：镜像模式零凭据

`image-path` 两种形态（tar 文件 / OCI layout 目录）均为本地产物解析，不接触 registry——**无任何环境变量透传需求**（原设计的 `TRIVY_USERNAME`/`TRIVY_PASSWORD`/`TRIVY_INSECURE` 随 image-ref 通道一并取消）。镜像侧全部网络与凭据复杂度由构建/获取环节承担。

### 3.3 使用示例

**image-path 文件形态（同 job 构建 + docker save）**：

```yaml
- name: build & save
  run: |
    docker build -t myapp:${{ atomgit.sha }} .
    docker save -o myapp.tar myapp:${{ atomgit.sha }}

- name: sbom-image-scan
  uses: openlibing/sbom-action@v1.2.0
  with:
    scan-mode: image
    image-path: myapp.tar
    name: myapp_1.0
    product-name: openLiBing
    version: 1.0
```

**image-path 目录形态（OCI layout，buildx 直接产 OCI）**：

```yaml
- name: build oci-layout
  run: docker buildx build --platform linux/amd64 --output type=oci,dest=./image-oci .

- name: sbom-image-scan
  uses: openlibing/sbom-action@v1.2.0
  with:
    scan-mode: image
    image-path: ./image-oci
    name: myapp_1.0
    product-name: openLiBing
    version: 1.0
```

## 4. 涉及文件（sbom-action）

| 文件             | 操作 | 说明                                                                                                                                                                                                                                                                                                                      |
| ---------------- | ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `src/index.js`   | 修改 | 新增 `scan-mode`/`image-path` 输入解析；形态自动探测（`statSync().isDirectory()`：file→tar / dir→OCI layout，dir 校验 index.json/oci-layout 标记）；`buildScanArgs` 按 mode 分支（source/image 两形态，image 统一 `--input <pathArg>`）；dir 形态相对路径传递（cwd=父目录，规避 Windows 冒号 bug）；fs 专属参数 WARN 忽略 |
| `action.yml`     | 修改 | 新增 2 个输入声明（`scan-mode` / `image-path`，layout/validation），`version: 1.1.0 → 1.2.0`；`target-dir` 改 required: false（image 模式免校验，source 运行时校验兜底）                                                                                                                                                  |
| `test/*.test.js` | 修改 | `buildScanArgs` 三形态用例、互斥校验用例、dir 标记校验用例、source 模式回归用例                                                                                                                                                                                                                                           |
| `README.md`      | 修改 | 镜像扫描章节（§3 全部内容）+ 两示例 workflow + 环境变量认证说明                                                                                                                                                                                                                                                           |
| `dist/index.js`  | 重建 | `npm run build`（ncc），禁止手编                                                                                                                                                                                                                                                                                          |
| `package.json`   | 修改 | `version: 1.1.0 → 1.2.0`                                                                                                                                                                                                                                                                                                  |

## 5. 平台侧：镜像成分分析报告导出

导出报告至少包含 **三方工具名称、license、version、purl** 四列。数据链路现状（openlibing-sbom，无需改导入）：

| 报告列       | 数据来源                                                                                              | 现状                                                                                                                                 |
| ------------ | ----------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| 三方工具名称 | SPDX `creationInfo.creators`（`Tool: trivy-...`） → 已落库 `SbomCreator`（`SpdxReader.java:156-175`） | 已存储，导出需新增取数列                                                                                                             |
| license      | `licenseConcluded` / `licenseDeclared` 双字段落库（`SpdxReader.java:246-247`）                        | 已存储；trivy 数据双字段齐全 → 导出取 `licenseDeclared` 为主、`licenseConcluded` 兜底（R2 实证 syft concluded 空，选型已规避该风险） |
| version      | SPDX `versionInfo`                                                                                    | 已存储                                                                                                                               |
| purl         | `externalRefs` referenceType=purl                                                                     | 已存储                                                                                                                               |

改造内容：在既有导出链路（sbom-excel-export）上为镜像成分报告新增「三方工具名称」列并核对 license/version/purl 列取数字段口径（declared 主），属 openlibing-sbom 仓导出功能扩展，导入/解析/存储零改动。

## 6. 风险 & 缓解

| 风险                                                                                                 | 缓解                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| ---------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| tar/OCI 产物获取环节的网络与凭据风险（registry/OBS 限流，P0 实证 AscendHub OBS 并发限流）            | 扫描步骤零网络、零凭据，完全不受影响；获取环节由构建侧 workflow 编排（docker save / OBS 下载 / artifact），风险与凭据留在构建侧                                                                                                                                                                                                                                                                                                                        |
| OCI layout 目录的 Windows 路径 bug（trivy 将 `C:\dir` 按 `:` 分割，绝对路径必失败，2026-12-21 实测） | 插件以相对路径传 trivy（cwd=目录父级）规避，本机实测通过；Linux runner 路径无盘符不受影响（生产平台 linux-amd）                                                                                                                                                                                                                                                                                                                                        |
| 大镜像扫描的 runner 磁盘/耗时（13GB tar 本机实测 13.8s，runner 磁盘 IO 未知）                        | README 给 runner 资源建议（磁盘余量 ≥ 2×tar 体积）；P0-3 大镜像 nightly e2e 先行验证                                                                                                                                                                                                                                                                                                                                                                   |
| SPDX 2.3 输出 vs `spdx_2.2_json_sbom` contentType                                                    | 与 source 模式现状完全同源（trivy spdx-json 一直是 2.3），后端解析零改动；如平台后续要求严格 2.2 语义再议专用 contentType                                                                                                                                                                                                                                                                                                                              |
| image 模式误配 fs 专属参数                                                                           | WARN + 忽略（不中断），日志可见；互斥校验 fail-fast 防静默错配                                                                                                                                                                                                                                                                                                                                                                                         |
| SBOM 上传体积超网关上限                                                                              | syft 已排除（R3 实测 64.3MB）；**R3 新发现：Rust 生态大镜像 trivy SPDX 可达 19.6MB**（mindie-motor 9517 cargo 条目），`addAndPublishProduct` 网关请求体上限需平台侧确认。体积构成实测（两工具变大机制不同）：trivy 大在**包条目数量**（cargo 9517 条占 10MB，非 cargo 仅 0.8MB 与 CANN 691KB 同量级）；syft 大在**文件级明细**（`files[]` 42680 条 = 22.6MB 占 64%，另有关系 47700 条 10.6MB）。缓解：上报前压缩 / trivy 侧精简 cargo 条目（边界清晰） |
| 「三方工具名称」列显示 `trivy-dev` 可读性差（版本未注入）                                            | trivy-sbom-tools 定制构建注入版本号（遗留项，非阻塞）；导出列不受影响                                                                                                                                                                                                                                                                                                                                                                                  |

## 7. 跨仓影响

| 仓库             | 影响                                                                                  |
| ---------------- | ------------------------------------------------------------------------------------- |
| sbom-action      | 本次改造主体（§2.3/§3/§4），版本 1.1.0 → 1.2.0                                        |
| openlibing-sbom  | 导出功能列扩展（§5）：新增三方工具名称列 + license 取数口径核对；导入/解析/存储零改动 |
| trivy-sbom-tools | 定制构建注入 trivy 版本号（遗留项，非阻塞）；无接口变化                               |

## 8. 遗留项

- [ ] trivy 定制构建注入版本号（`--version` 现为 dev；影响「三方工具名称」列可读性，非阻塞）
- [ ] Linux 离线 runner 复测（P0-2）
- [ ] 平台导出 license 取数口径最终确认（declared 主 / concluded 兜底，§5 建议已给）
- [x] OCI 形态支持定案（2026-12-21 实测：OCI layout 目录 = trivy `--input` 原生支持；OCI archive tar = trivy 不支持，不提供该形态输入——上游产 OCI 时按目录形态传；插件以单一 `image-path` 自动探测 file/dir 两形态）
