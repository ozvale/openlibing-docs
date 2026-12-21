# 【openlibing】【sbom】镜像成分分析 — 技术设计

关联 Issue: https://gitcode.com/openlibing/openlibing-sbom/issues/212

关联文档: 同目录 `user-requirement-desc.md`（需求）、`user-tool-select-analyze.md`（工具选型实证复核）。

## 1. 方案概述

### 1.1 特性背景与价值

当前 sbom-action（v1.1.0）仅支持源码/制品目录扫描（`trivy fs`），openlibing-sbom 平台暂不支持容器镜像成分分析。本特性为插件新增**镜像扫描模式**，复用既有 SPDX → OIDC → `addAndPublishProduct` 上报链路，使镜像制品与源码制品归一到 openlibing-sbom 页面展示，并支持导出含三方工具名称、license、version、purl 的镜像成分分析报告。

### 1.2 方案概述

在 sbom-action 内新增 `scan-mode` 输入（`source` 默认 / `image`），image 模式调用 `trivy image` 子命令，支持两条镜像获取通道：**image-ref（registry 引用，trivy 原生直连拉取，无需 docker）**与 **image-tar（docker save 产物 tar）**；SPDX 输出、上报契约、输出参数零变化。平台侧导出功能在既有数据链路上扩展报告列（SbomCreator / license / version / purl 均已落库）。

### 1.3 架构决策与取舍

1. **D1 工具选型：维持 trivy（定制版 v1.1.1），否决 syft**。三轮实证（R1 首轮 + R2 二次执行 2026-12-18 + R3 arm64 MindIE 双镜像 2026-12-21）结论一致：包检出能力 trivy 更优（CANN 镜像 PyPI 多检 19 个：87 vs 68；**R3 在 mindie-motor 上实证 Rust/cargo 生态检出代差——trivy 9517 个 vs syft 0，真实包 10261 vs 747**）、license 双字段齐全（syft concluded 大面积为空）、离线可用（空缓存 + 断网实证）、集成成本压倒性（复用 `TRIVY_RELEASE_BASE` 下载链路与上报契约，零改造）、gitcode 分发通道公司网络可达（syft 依赖 github，实测 11~97 KB/s）。详见 §2.1。被否备选 = syft v1.58.0：需新建发布仓 + 双工具并存 + license 字段口径适配 + 输出体积 12~27 倍，代价不成比例。
2. **D2 镜像获取：registry 引用直拉为主（trivy 原生能力），docker-save tar 为兜底**，均为业界标准形态（trivy-action `image-ref`、anchore scan-action `image`/`path`、GitLab CS 同款）。被否备选：① 要求 runner 必须有 docker daemon（把插件能力绑死在 runner 运行时，自托管 runner 无 docker/无权限即瘫痪，且远程拉取场景 docker pull 纯属冗余——trivy 本就 dockerless 直连 registry，官方文档明确）；② 插件自研 registry API 拉取组 tar（P0 调研的 `pull-image-save.ps1` 仅为无 docker 环境取证手段：token/manifest/blob/SHA 校验/多架构选择全需自维护，trivy 原生已有同能力，产品化属重复造轮子）；③ OCI layout 目录支持（本轮不做，留扩展点）。**现网约束（2026-12-21 补充）**：现网镜像由 `pipelineascode/buildkit-dev` 插件构建（不归本团队维护）——其 v2.1.0 `output_mode=obs/both` 虽能在 runner 客户端导出 docker-loadable tar，但上传 OBS 后立即删除本地文件，且 obs 模式强制 OBS 凭据；**不修改插件则本地 tar 不可得**，通道 B 收敛为用户自备兜底（workflow 内 docker build + docker save），buildkit-dev 构建的镜像一律走 image-ref 主通道（产物已在 SWR，扫描拉取走内网 registry，与 P0 实证限流的 AscendHub OBS 链路不同），详见 §2.2。
3. **D3 插件改造：单插件 `scan-mode` 开关，否决新建独立 sbom-image-action 插件仓**。下载/解压/校验、OIDC 认证、addAndPublishProduct 上报、输出面板四条链路完全复用，双插件仓意味着四链路双份维护；`scan-mode` 缺省 `source` 保证存量 workflow 零影响。
4. **D4 认证传递：私仓凭证走 `TRIVY_USERNAME`/`TRIVY_PASSWORD` 环境变量透传，不新增插件 secret 输入**。trivy 官方 CI 认证形态即环境变量；插件 `execFileSync` 子进程默认继承父进程 env，零代码透传；凭证留在 workflow secrets，不落 action.yml、不进日志。自签/HTTP registry 用 `TRIVY_INSECURE` 同款透传。被否备选 = 插件新增 username/password 输入（凭证可能被 action.yml 配置明文留存）。
5. **D5 上报契约零变化：SPDX 2.3 JSON 仍以 `spdx_2.2_json_sbom` contentType 上报**。trivy `--format spdx-json` 输出 SPDX-2.3（R2 实证），与 source 模式（现状一直在跑）同源，后端 `SpdxReader` 解析链路零改动；镜像成分与源码成分在平台侧同构落库，页面展示与导出自然归一。若平台后续需要严格 SPDX-2.2 语义再议专用 contentType，本轮不引入。

## 2. 实现设计

### 2.1 工具选型实证数据（R1 首轮 + R2 二次执行）

测试环境：Windows 11 本机（生产 runner 为 linux-amd，最终结论需 Linux 复测，见 §2.4）。测试样本：alpine:3.19（apk）、debian:bookworm-slim（dpkg）、python:3.12-slim（dpkg+pypi）、CANN 9.3.0-beta.2-310p ubuntu22.04+py3.12（13.06GB，deb+pypi+golang）。工具版本：trivy 定制版 v1.1.1 / syft v1.58.0。

**R2 二次执行**（2026-12-18 16:01，8 组扫描全部成功，产物归档于桌面 `sbom-image-analysis-p0\sbom-output-r2\`）：

| 镜像                 | trivy 真实包数 | syft 真实包数          | 共同检出（同名同版本） | trivy-only | syft-only |
| -------------------- | -------------- | ---------------------- | ---------------------- | ---------- | --------- |
| alpine:3.19          | 15             | 16（含 1 个 oci 根包） | 15                     | 0          | 1         |
| debian:bookworm-slim | 88             | 93                     | 88                     | 0          | 5         |
| python:3.12-slim     | 88             | 104                    | 88                     | 0          | 10        |
| CANN 13.06GB         | **316**        | 312                    | 272                    | 42*        | 35*       |

\* CANN 的 only 差异大部分为已知命名规范化口径差（python 包名下划线 vs hyphen、go 模块伪版本 vs 正式版本），非能力差；真实能力差 = **PyPI 87 vs 68（trivy 多检 19 个发行版）**，与 R1 完全一致。包数口径：全部含 externalRefs 的 SPDX 包（含 dpkg deinstall 残留、binary/generic 分类器条目），两工具同口径对比。syft-only 条目经 R1 抽查均为 dpkg 残留条目与 binary 分类器疑似噪声（`Simple Launcher@1.1.0.14` 等），对「实际安装组件」的业务口径是负担。

**license 字段覆盖（非 NOASSERTION 包数，R2）**：

| 镜像                 | trivy licenseConcluded | trivy licenseDeclared | syft licenseConcluded | syft licenseDeclared |
| -------------------- | ---------------------- | --------------------- | --------------------- | -------------------- |
| alpine:3.19          | 15/15                  | 15/15                 | **0**                 | 15                   |
| debian:bookworm-slim | 85/85                  | 85/85                 | **14**                | 74                   |
| python:3.12-slim     | 84/84                  | 84/84                 | **5**                 | 83                   |
| CANN 13.06GB         | 196/196                | 196/196               | **99**                | 136                  |

trivy 双字段齐全（任意取数口径无缺口）；syft concluded 大面积为空（导出需求含 license 列，若取 concluded 则 syft 数据不可用；取 declared 则 trivy 同样完整）。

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

R3 关键结论：① **cargo（Rust）生态检出代差**——mindie-motor 内嵌 `.cargo/registry` vendored crates（2432 个唯一 crate）与 `vllm-workspace/vllm/rust/Cargo.lock`（路径抽查确认为真实来源），trivy 全量编目 9517 个、syft 为 0，真实包数差 13.7 倍；除 cargo 外其余生态完全对齐（rpm 370=370、golang 32=32）。② rpm 生态首次覆盖且两工具一致（689=689）。③ license 结论继续成立（trivy 双字段同步填充，syft concluded 近全空；cargo 元数据天然缺 license，导出报告需容忍空值）。④ 大镜像耗时同量级（75~119s），R1/R2 的"trivy 快 2 倍"不再普遍成立，降级为次要项。⑤ **trivy 19.6MB / syft 64.3MB** 触发上报体积新风险（网关上限待确认，见 §6）。完整数据见 `user-tool-select-analyze.md` §5。

**选型基线命令（P0-1 实证，插件实现基线）**：

```text
trivy image --input <tar> --format spdx-json -o <out> --offline-scan
```

- `--format spdx-json` 自动禁用安全扫描、免漏洞库，空缓存 + 断网可用（R1 Test A/B 实证 + R2 空缓存目录复验）。
- **禁止叠加 `--scanners vuln`**（离线必然失败，R1 Test C 实证）。
- registry 引用模式实证可用（R1 alpine-registry 扫描成功；`--offline-scan` 只影响漏洞库下载，不影响镜像拉取）。

### 2.2 镜像获取业界方案

| 业界实践                                             | 镜像来源形态                                            | 私仓认证                                                  | docker 依赖                   |
| ---------------------------------------------------- | ------------------------------------------------------- | --------------------------------------------------------- | ----------------------------- |
| aquasecurity/trivy-action（GitHub Actions 事实标准） | `image-ref` 输入（registry 引用或本地 daemon tag）      | `TRIVY_USERNAME`/`TRIVY_PASSWORD` env；ECR/GCS 走 SDK env | 可选（trivy 可直连 registry） |
| anchore/scan-action                                  | `image`（registry 引用）或 `path`（docker archive tar） | registry 凭证 env                                         | 可选                          |
| GitLab Container Scanning                            | registry 引用                                           | `DOCKER_USER`/`DOCKER_PASSWORD`                           | 无（trivy 原生拉取）          |

业界共识：**CI 中镜像扫描首选 registry 引用直拉（scanner 自带 dockerless 拉取），本地构建未推送的镜像走 docker-save tar**。本设计采纳同款双通道：

- **通道 A：`image-ref`（主通道）**——`trivy image <ref> --format spdx-json -o <out> --offline-scan`，trivy 内置 registry 客户端直连拉取（无需 docker）；私仓凭证经 `TRIVY_USERNAME`/`TRIVY_PASSWORD` env 透传（D4），`TRIVY_INSECURE` 覆盖自签 registry。适用：CI 已产出并推送到 registry 的镜像（swr/harbor 等内网仓）。
- **通道 B：`image-tar`（兜底通道）**——`trivy image --input <tar> ...`，用户在同一 job 内 `docker build` + `docker save`，或从上游 artifact 下载 tar；插件侧零网络依赖。适用：registry 不通/限流场景（P0 实证 AscendHub OBS 存在并发限流）或镜像未推送。
- 两通道 `--offline-scan` 语义一致：只跳过漏洞库下载，不影响镜像获取（拉取走 registry、tar 走本地解析）。

**通道 B 产物来源的现网约束（buildkit-dev 插件分析，2026-12-21）**：

现网镜像由 `pipelineascode/buildkit-dev`（GitCode Actions 自托管 runner + 远程 buildkitd，amd64×2/arm64×2）构建，**插件不归本团队维护**。其实际能力矩阵（`oidc/build-and-push.sh` v2.1.0）：

| 插件现状                       | 与方案二（image-tar）的关系                                                                                                                                                                          |
| ------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `output_mode=registry`（默认） | 只推 SWR，无 tar 产出                                                                                                                                                                                |
| `output_mode=obs/both`         | buildx `type=docker` 在 runner 客户端落盘单架构 docker-loadable tar（无需 daemon）→ 上传 OBS → **`rm -f` 删除本地 tar**（build-and-push.sh:755）；obs 模式强制 OBS endpoint/bucket/AK/SK（:486-489） |
| tar 落盘路径                   | `$RUNNER_TEMP/gitcode-build-<pid>/artifacts/`，路径不写 step outputs，下游不可寻址                                                                                                                   |

结论：**不修改插件则本地 tar 不可得，经 buildkit-dev 打通方案二不成立**。可行的替代（均不推荐为主路径）：① `output_mode=obs` + 下游从 OBS 下载 tar 再扫描——多一次 OBS 上传/下载（10GB 级 tar）+ OBS 凭据治理，成本高于 image-ref 直拉；② workflow 内用户自备 `docker build + docker save`——runner 需有 docker daemon，且绕开了现有构建插件。因此 **buildkit-dev 构建的镜像统一走 image-ref 主通道**：构建产物本就推入 SWR，SBOM 扫描从内网 registry 直拉，与 P0 实证限流的 AscendHub（OBS 底座社区仓）不是同一条链路，网络风险可控。image-tar 通道保留给「镜像未推送 / registry 完全不可达且用户可自备 docker」的场景。

### 2.3 sbom-action 插件改造设计

**改造后执行流（image 模式，source 模式零改动）**：

```text
run()
 ├─ inputs 解析：+scan-mode、+image-ref、+image-tar
 ├─ 校验分支：
 │   ├─ scan-mode=source（缺省）：现状逻辑，target-dir 必填 → trivy fs
 │   └─ scan-mode=image：
 │       ├─ image-ref / image-tar 恰填其一（都填或都不填 → 报错退出）
 │       ├─ image-tar：path.resolve + existsSync 校验
 │       ├─ image-ref：拒空白/控制字符，格式由 trivy 校验兜底
 │       └─ target-dir 不再要求；analyze-all-python / analyze-dirs 非空 → core.warning 忽略（fs 专属参数）
 ├─ downloadTrivy（复用，零改动）
 ├─ buildScanArgs 分支：
 │   ├─ source: ['fs','--format','spdx-json','-o',out,'--offline-scan',(...fs 参数),target]
 │   ├─ image-tar: ['image','--format','spdx-json','-o',out,'--offline-scan','--input',tarAbs]
 │   └─ image-ref: ['image','--format','spdx-json','-o',out,'--offline-scan',ref]
 ├─ execFileSync(trivyBin, args)（子进程继承 env：TRIVY_USERNAME/PASSWORD/INSECURE 自动透传）
 └─ 上报与输出（addAndPublishProduct / STEP_OUTPUT / ATOMGIT_OUTPUT / Step Summary：零改动）
```

**要点**：

1. 包数统计口径（externalRefs 过滤）与输出键（`task-id`/`sbom-file`/`detail-link`/`package-count`/`relationship-count`）不变，镜像模式自然复用。
2. `productName`、社区属性输入、`repository` 归因、`env`、`debug` 逻辑不变（镜像建品同样要求 attribute 至少一项，如 CANN 社区 `product-name`/`version`/`arch`）。
3. R2 实证 creator 为 `Tool: trivy-dev`（定制构建未注入版本号），平台导出「三方工具名称」列可读性受影响 → 列入 trivy-sbom-tools 构建遗留项（非阻塞，见 §6）。

### 2.4 P0 验证项清单

| #    | 验证项                                                                                                                    | 状态                                                                                                                  |
| ---- | ------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| P0-1 | trivy 定制版离线镜像扫描（`trivy image --input <tar> --format spdx-json --offline-scan` 空缓存断网可用；v1.1.1 无需升级） | ✅ 完成（R1 Test A/B/C + R2 空缓存复验）                                                                              |
| P0-2 | Linux 离线 runner 复测（生产平台对齐；R1/R2 基于 Windows 本机初筛 + runner 等价性论证）                                   | ⏳ 实现阶段执行                                                                                                       |
| P0-3 | 大镜像端到端联调（下载 → 扫描 → 上报 → 页面展示）                                                                         | ⏳ 实现阶段执行（本机实证：CANN 13.8s / 673KB；**mindie-motor 25.85GB 118.6s / 19.6MB**——上报体积需平台确认网关上限） |
| P0-4 | 私仓认证 e2e（`image-ref` 模式 + `TRIVY_USERNAME/PASSWORD`）                                                              | ⏳ 实现阶段执行                                                                                                       |

### 2.5 执行脚本清单（需求「列出具体执行脚本」，实证流水线已归档可复现）

全部实证（R1~R3）由以下脚本产出，归档于桌面 `sbom-image-analysis-p0\scripts\`：

| 脚本                                    | 职责                                                                                                                                                                                                                                      | 用法                                                                                                                                                   |
| --------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `pull-image-save.ps1`                   | registry 匿名拉取 → docker-save tar（层级断点续传；`-Architecture amd64/arm64`）                                                                                                                                                          | `.\pull-image-save.ps1 -Registry swr.cn-south-1.myhuaweicloud.com -Repo ascendhub/mindie -Tag <tag> -Architecture arm64 -WorkDir <work> -OutTar <tar>` |
| `scan-image.ps1`                        | 双工具基线扫描：`trivy image --input <tar> --format spdx-json -o <out> --offline-scan`（每样本独立空缓存；**禁止** `--scanners vuln`，P0 阴性对照实证）+ `syft <tar> -o spdx-json=<out>`，自动计时、产物入 `sbom-output\`、日志入 `logs\` | `.\scan-image.ps1 -Tar <tar> -Name <样本名>`                                                                                                           |
| `analyze-packages.js` / `analyze-r3.js` | SPDX 指标统计：真实包数（externalRefs 口径）/生态分布（purl 前缀）/license 双字段覆盖/purl 覆盖率/同名同版本交集/creator/spdxVersion/体积                                                                                                 | `node analyze-r3.js`                                                                                                                                   |
| `pull-r3-driver.ps1`                    | 多镜像串行调度（OBS 限流下禁并行）+ 单镜像最多 12 次重试 + 90s 冷却（临时脚本，随用随建）                                                                                                                                                 | 参见桌面 `P0-实测结论.md`                                                                                                                              |

PowerShell 5 两个工程坑（脚本已规避，复用时注意）：① UTF-8 无 BOM 中文注释按 GBK 误解析 → 脚本注释一律 ASCII；② `$ErrorActionPreference='Stop'` 会把 trivy 的 stderr INFO 横幅当错误记录中断脚本 → 原生调用用 EAP=Continue + `$LASTEXITCODE`/产物存在性判定成功。

## 3. sbom-action 配置项

### 3.1 新增输入（action.yml）

| 输入        | 必填                            | 默认     | 说明                                                                                                                                              |
| ----------- | ------------------------------- | -------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| `scan-mode` | 否                              | `source` | 扫描模式：`source`（源码/制品目录，`trivy fs`，现状）/ `image`（容器镜像，`trivy image`）                                                         |
| `image-ref` | image 模式与 `image-tar` 二选一 | —        | 镜像 registry 引用（如 `swr.cn-south-1.myhuaweicloud.com/ns/app:v1.0`），trivy 原生直连 registry 拉取，**无需 docker**；私仓认证见 §3.2           |
| `image-tar` | image 模式与 `image-ref` 二选一 | —        | docker save 产物 tar 路径（工作区内相对/绝对路径），零网络依赖；同一 job 内 `docker build && docker save -o app.tar app:tag` 或 artifact 下载产物 |

约束与兼容：

- `scan-mode=image` 时 `image-ref`/`image-tar` **恰填一个**（都不填或都填 → 报错退出并给指引）。
- `scan-mode=image` 时 `target-dir` 不再必填；`scan-mode=source`（缺省）时校验逻辑与现状完全一致。
- `analyze-all-python`/`analyze-dirs` 为 fs 专属参数，image 模式下告警忽略（不中断）。
- 存量 workflow 无需任何改动（不填 `scan-mode` 即现状 source 模式）。

### 3.2 环境变量透传（不新增插件输入）

| 环境变量                            | 用途                                                  | 配置方式                                                                                |
| ----------------------------------- | ----------------------------------------------------- | --------------------------------------------------------------------------------------- |
| `TRIVY_USERNAME` / `TRIVY_PASSWORD` | image-ref 模式私仓认证                                | workflow `env` 块引用 `secrets.*`（trivy 官方 CI 认证形态；插件子进程自动继承，零代码） |
| `TRIVY_INSECURE`                    | 自签证书 / HTTP registry（如内网 harbor、swr 自托管） | 同上，`true` 开启                                                                       |

### 3.3 使用示例

**image-ref 模式（推荐，扫已推送镜像）**：

```yaml
- name: sbom-image-scan
  id: sbom
  uses: openlibing/sbom-action@v1.2.0
  with:
    scan-mode: image
    image-ref: swr.cn-south-1.myhuaweicloud.com/openlibing/cann:v9.3.0-beta.2
    name: cann_9.3.0-beta.2
    product-name: CANN
    version: 9.3.0-beta.2
    arch: x86_64
  env:
    TRIVY_USERNAME: ${{ secrets.SWR_USERNAME }}
    TRIVY_PASSWORD: ${{ secrets.SWR_PASSWORD }}
```

**image-tar 模式（同 job 构建 + docker save）**：

```yaml
- name: build & save
  run: |
    docker build -t myapp:${{ atomgit.sha }} .
    docker save -o myapp.tar myapp:${{ atomgit.sha }}

- name: sbom-image-scan
  uses: openlibing/sbom-action@v1.2.0
  with:
    scan-mode: image
    image-tar: myapp.tar
    name: myapp_1.0
    product-name: openLiBing
    version: 1.0
```

## 4. 涉及文件（sbom-action）

| 文件             | 操作 | 说明                                                                                                                                                                                                                  |
| ---------------- | ---- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `src/index.js`   | 修改 | 新增 `scan-mode`/`image-ref`/`image-tar` 输入解析与互斥校验；`buildScanArgs` 按 mode 分支（image-tar/image-ref/source 三形态）；tar 存在性校验、ref 控制字符校验、fs 专属参数 WARN 忽略；认证零改动（env 子进程继承） |
| `action.yml`     | 修改 | 新增 3 个输入声明（layout/validation），`version: 1.1.0 → 1.2.0`                                                                                                                                                      |
| `test/*.test.js` | 修改 | `buildScanArgs` 三形态用例、互斥校验用例、source 模式回归用例                                                                                                                                                         |
| `README.md`      | 修改 | 镜像扫描章节（§3 全部内容）+ 两示例 workflow + 环境变量认证说明                                                                                                                                                       |
| `dist/index.js`  | 重建 | `npm run build`（ncc），禁止手编                                                                                                                                                                                      |
| `package.json`   | 修改 | `version: 1.1.0 → 1.2.0`                                                                                                                                                                                              |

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

| 风险                                                                          | 缓解                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| ----------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 私仓认证未配置导致 image-ref 拉取失败                                         | 失败信息透出 trivy 原始报错（认证类错误文案明确）；README 认证章节 + secrets 示例；文档注明「registry 不通/限流场景改用 image-tar 兜底」                                                                                                                                                                                                                                                                                                               |
| registry 限流（P0 实证 AscendHub OBS 并发限流）                               | image-tar 兜底通道覆盖；文档写明限流场景建议                                                                                                                                                                                                                                                                                                                                                                                                           |
| 大镜像扫描的 runner 磁盘/耗时（13GB tar 本机实测 13.8s，runner 磁盘 IO 未知） | README 给 runner 资源建议（磁盘余量 ≥ 2×tar 体积）；P0-3 大镜像 nightly e2e 先行验证                                                                                                                                                                                                                                                                                                                                                                   |
| SPDX 2.3 输出 vs `spdx_2.2_json_sbom` contentType                             | 与 source 模式现状完全同源（trivy spdx-json 一直是 2.3），后端解析零改动；如平台后续要求严格 2.2 语义再议专用 contentType                                                                                                                                                                                                                                                                                                                              |
| image 模式误配 fs 专属参数                                                    | WARN + 忽略（不中断），日志可见；互斥校验 fail-fast 防静默错配                                                                                                                                                                                                                                                                                                                                                                                         |
| SBOM 上传体积超网关上限                                                       | syft 已排除（R3 实测 64.3MB）；**R3 新发现：Rust 生态大镜像 trivy SPDX 可达 19.6MB**（mindie-motor 9517 cargo 条目），`addAndPublishProduct` 网关请求体上限需平台侧确认。体积构成实测（两工具变大机制不同）：trivy 大在**包条目数量**（cargo 9517 条占 10MB，非 cargo 仅 0.8MB 与 CANN 691KB 同量级）；syft 大在**文件级明细**（`files[]` 42680 条 = 22.6MB 占 64%，另有关系 47700 条 10.6MB）。缓解：上报前压缩 / trivy 侧精简 cargo 条目（边界清晰） |
| 「三方工具名称」列显示 `trivy-dev` 可读性差（版本未注入）                     | trivy-sbom-tools 定制构建注入版本号（遗留项，非阻塞）；导出列不受影响                                                                                                                                                                                                                                                                                                                                                                                  |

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
- [ ] （延后）OCI layout 目录扫描支持（`scan-mode=image` 扩展点）
