# ClamAV 病毒扫描 Action — 详细设计

> 状态：**v1.0.1 已发布**（`bd22a58`），包含 exceeds-max 与 `.cld` 两个修复。
> 前提：执行机已通过 SFS 预装 ClamAV 与病毒库，ECS cron 每日更新；Action **不检测、不安装、不更新**，只调用 `clamscan` 并输出结果。
> 关联：业务 Issue `openlibing/clamav-action#1`；旧脚本门禁绕过 issue `openlibing/openlibing-ci#20`。

## 1. 方案设计

### 1.1 总体流程

```mermaid
flowchart TD
    A[Action 启动] --> B[parseInputs]
    B -->|校验失败| E1[error exit 2<br/>不写报告]
    B --> C[inspectDatabase]
    C --> D{main/daily 的 .cvd 或 .cld 存在？}
    D -->|否| E2[error exit 2<br/>库不存在]
    D -->|是| F[取 daily.cld/daily.cvd 最新 mtime<br/>计算库年龄]
    F --> G[clamscan --version]
    G -->|失败| E3[error exit 2]
    G --> H{过期且 fail-on-stale-db=true？}
    H -->|是| E4[error exit 2<br/>库已过期]
    H -->|否| I[clamscan -r 扫描]
    I --> J[parseScanOutput<br/>感染/超限分离]
    J --> K{resolveScanResult}
    K -->|spawnError/超时/exit 2 且无超限/未知码| E5[error exit 2]
    K -->|exit 1 / exit 2 且超限 / 命中 / 超限| L[fail<br/>按开关 exit 1 或 0]
    K -->|exit 0 且无命中无超限| M[pass exit 0]
    E2 --> N[writeReport]
    E3 --> N
    E4 --> N
    E5 --> N
    L --> N
    M --> N
    N --> O[setExitCode 0/1/2]
```

### 1.2 技术栈

| 项       | 选择                                                         | 依据                                                    |
| -------- | ------------------------------------------------------------ | ------------------------------------------------------- |
| 语言     | Node.js（CommonJS，ES2022）                                  | 平台 `runs.using` 仅支持 `docker` / `node16` / `node24` |
| 运行时   | `node24`                                                     | `node20` 会在初始化步骤被平台拒绝，详见 §6.1            |
| 测试     | `node:test` + `c8`                                           | 组织内 Action 仓既有约定；行覆盖率 100% 门禁            |
| 打包     | `@vercel/ncc` → `dist/index.js`                              | 平台直接执行 dist；零运行时依赖，无需 `npm install`     |
| 依赖     | 不引入运行时依赖                                             | 只用 `fs` / `path` / `os` / `child_process`             |
| CI       | `build.yml` / `ut.yml` / `pre-commit.yml` / `virus-scan.yml` | 与插件仓现有流水线一致                                  |
| 代码规范 | Prettier + pre-commit（gitleaks）                            | `dist/` 全局排除，避免格式化破坏构建一致性              |

### 1.3 关键决策

| 决策     | 选择                                 | 理由                                        |
| -------- | ------------------------------------ | ------------------------------------------- |
| 环境     | 假定 ClamAV + 病毒库已预装           | 与 trivy 同构；job 内零安装、零拉库         |
| 扫描器   | `clamscan` 一次性进程                | CI 单次扫描足够；无需部署 `clamd`           |
| 库更新   | ECS cron 每日写 SFS                  | job 内库只读，避免并发写                    |
| 扫描上限 | `2G/4G/200000/1800000ms`             | 覆盖 175MB fat jar；避免默认 100M 静默跳过  |
| 超限处理 | `--alert-exceeds-max=yes` + 独立判定 | 超限是 `fail`，不是 `error`；与感染分开统计 |
| 库年龄   | 优先 `daily.cld` / `daily.cvd`       | `.cld` 是 CDIFF 更新后的活动库；main 低频   |
| 结果输出 | 日志 + Step Summary + JSON + outputs | 概览、审计、下游使用                        |
| 版本引用 | 业务仓固定 `@v1.0.1`                 | 不维护 `v1` 漂移 tag，精确版本可追溯        |
| 平台     | v1 仅 Linux                          | 执行机为 Ubuntu 24；Windows 仅本地调试      |

## 2. 实现逻辑设计

### 2.1 模块划分

```text
index.js            入口：require('./src/main').run()
src/config.js       默认值常量（路径、上限、阈值）
src/inputs.js       读取 INPUT_*，校验/归一化
src/exec.js         child_process.spawn 封装（无 shell、超时、输出上限）
src/database.js     解析库目录、识别 .cvd/.cld、检查库版本/年龄（不更新）
src/scan.js         组装 clamscan 参数、执行、解析 FOUND/summary、结果判定
src/report.js       Markdown/JSON、ATOMGIT_STEP_SUMMARY、ATOMGIT_OUTPUT
src/main.js         编排、错误边界、退出码
```

### 2.2 输入解析

- 输入来自 `INPUT_<NAME>`；同时兼容连字符保留与转下划线两种 key（`INPUT_SCAN-PATH` / `INPUT_SCAN_PATH`）。
- 统一 `trim`；布尔接受 `true/1/yes/on` 与 `false/0/no/off`；正整数/大小（K/M/G）校验。
- 必填项缺失/非法直接抛出可读错误（平台不会自动校验 `required`）。
- `scan-path` 按逗号或换行拆分；`exclude` / `include` **仅按换行**拆分，避免正则里的逗号被误拆。

### 2.3 执行器解析（不安装）

1. `clamscan-path` 默认 `/opt/openlibing-tools/clamav/bin/clamscan`（SFS 绝对路径，不依赖 PATH）。
2. **不做存在性预检、不安装**：
   - `spawn` 返回 `ENOENT` → 输出明确错误「执行机未预装 ClamAV 或路径不对」，`scan-result=error`，exit 2。
   - 命令执行后退出码 2 → 按扫描错误处理（但超限导致的 exit 2 除外，见 §2.5）。
3. 版本信息通过一次 `clamscan --database=<db-dir> --version` 获取（引擎/库/库日期）；该命令失败同样按 error 处理。

### 2.4 病毒库检查（不更新）

- 库目录优先级：输入 `db-dir` → 默认 `/opt/cached_resources/clamav_db` → 兜底 `/var/lib/clamav`。
- 识别文件：`main.cvd` / `main.cld` / `daily.cvd` / `daily.cld` / `bytecode.cvd` / `bytecode.cld`。
- `hasDatabase`：必须存在 main 或 daily 的 `.cvd` / `.cld`。
- 年龄：优先取 `daily.cld` / `daily.cvd` 中最新的 **mtime**；没有 daily 库时回退到 `main.cld` / `main.cvd`。
  `ageHours = max(0, round((now - mtime) / 3600000, 1))`。
- 过期：`ageHours > db-max-age-hours`（默认 24，严格大于）。
  - `fail-on-stale-db=true` → 扫描前直接 error（exit 2）；
  - 默认 false → 只写告警，继续扫描。
- **不执行 `freshclam`、不写共享库**；库缺失/损坏由 `clamscan` 退出码或版本命令暴露。

为什么必须识别 `.cld`：ClamAV 的 CVD 是压缩签名库；freshclam 用 CDIFF 更新后转为未压缩的 `.cld`，`clamscan` 优先使用 `.cld`。执行机典型布局是 `daily.cld + main.cvd + bytecode.cvd`，只认 `.cvd` 会把 `main.cvd` 的旧 mtime 误判成库年龄（v1.0.1 已修复）。

### 2.5 扫描逻辑

- 参数数组（`spawn`，不使用 shell）：

```text
-r
--database=<db-dir>
--infected
--max-filesize=<max-file-size>
--max-scansize=<max-scan-size>
--max-files=<max-files>
--max-scantime=<max-scan-time>
--alert-exceeds-max=yes
--alert-encrypted=<yes|no>
--scan-archive=<yes|no>
--detect-pua=<yes|no>
[--exclude=<regex>]
[--include=<regex>]
<scan-path>...
```

- 解析：
  - `<file>: <signature> FOUND` → 命中行；
  - `Heuristics.Limits.Exceeded.*` → **超限项**，不计入感染文件；
  - `Scanned files:` / `Infected files:` / `Data scanned:` / `Data read:` / `Known viruses:` / `Engine version:` / `Time:`；
  - `Heuristics.Limits.Exceeded` → `exceedsMax=true`。
- 判定（v1.0.1）：

| clamscan 情况                                    | scan-result | Action 退出码                 |
| ------------------------------------------------ | ----------- | ----------------------------- |
| spawn 失败 / 超时 / exit 2 且无超限 / 未知退出码 | `error`     | `2`                           |
| exit 2 且存在超限                                | `fail`      | `fail-on-exceeds-max ? 1 : 0` |
| exit 0 且无命中、无超限                          | `pass`      | `0`                           |
| exit 0 但解析到命中或超限                        | `fail`      | 按开关：`1` 或 `0`            |
| exit 1 且有命中                                  | `fail`      | `fail-on-detection ? 1 : 0`   |
| exit 1 且有超限                                  | `fail`      | `fail-on-exceeds-max ? 1 : 0` |
| exit 1 但无命中无超限（未知失败）                | `fail`      | **固定 `1`**                  |

ClamAV 在 `--alert-exceeds-max=yes` 下遇到超限文件会返回 **exit 2**；因此必须先判断 `exceedsMax`，再判断 `exit 2`，否则会把超限误判为扫描错误。

### 2.6 报告与输出

- 日志：引擎/库版本、扫描对象、统计、命中/超限、结论。
- Step Summary：`ATOMGIT_STEP_SUMMARY` 存在时追加 Markdown（仅 Action 进程内可靠）。
- JSON 报告：`report-path` 指定时写入完整结果。
- Outputs：写入 `ATOMGIT_OUTPUT`（存在时），共 11 个。
- 报告写入失败只记 `::warning::`，不改变扫描结论与退出码。

### 2.7 错误边界

- `main.run()` 捕获所有异常：打印 `::error::<message>`，写 `scan-result=error`，`process.exitCode=2`。
- 输入校验失败时不写报告（配置对象尚未建立）。
- 报告异常不影响 `setExitCode`。

### 2.8 SFS 预装与每日更新（ops，实际执行）

目标：与 trivy 同构，ClamAV 与病毒库只部署一次，job 只读复用。

| 项             | ECS 路径                               | Pod 路径                                          |
| -------------- | -------------------------------------- | ------------------------------------------------- |
| ClamAV 二进制  | `/sfs/tools/clamav`                    | `/opt/openlibing-tools/clamav`（复用 tools 挂载） |
| 病毒库         | `/sfs/clamav_db`                       | `/opt/cached_resources/clamav_db`（只读 subPath） |
| freshclam 配置 | `/sfs/tools/clamav/etc/freshclam.conf` | 同左（只读）                                      |
| 证书           | `/sfs/tools/clamav/etc/certs`          | 同左（只读）                                      |
| 更新日志       | `/sfs/clamav_db/freshclam.log`         | 只读可见                                          |

实际部署要点：

1. 官方 RPM 是 **CPack 可重定位包**，默认前缀 `/usr/local`；用 `rpm -ivh --prefix=/sfs/tools/clamav --nodeps --noscripts clamav-1.5.5.linux.x86_64.rpm` 直接装到 SFS。
2. `clamscan` / `freshclam` 动态链接库在 `/sfs/tools/clamav/lib64`；创建 wrapper，设置 `LD_LIBRARY_PATH` 与 `CVD_CERTS_DIR`，`exec` 改名后的 `*.bin`。
3. freshclam 配置：`DatabaseDirectory=/sfs/clamav_db`、`UpdateLogFile=...`、`DatabaseOwner root`、`DatabaseMirror database.clamav.net`、`CVDCertsDirectory=...`、`Checks 1`。
4. 每日更新 cron（`/etc/cron.d/clamav-freshclam`，0644）：

```cron
30 2 * * * root /sfs/tools/clamav/bin/freshclam \
  --config-file=/sfs/tools/clamav/etc/freshclam.conf \
  --datadir=/sfs/clamav_db >> /sfs/clamav_db/freshclam.log 2>&1; \
  chmod -R a+rX /sfs/clamav_db
```

5. freshclam 生成文件默认 `600 root`，cron 末尾的 `chmod -R a+rX` 不能省；SFS 若存在 `root_squash`，需确认写权限。
6. Runner manifest 增加 `clamav_db` 只读 subPath 挂载；ClamAV 二进制复用已有 `tools` 挂载。
7. 验证：`/sfs/tools/clamav/bin/clamscan --database=/sfs/clamav_db --version`。

病毒库文件关系：`main.cvd` / `daily.cvd` / `bytecode.cvd` 是官方压缩库；CDIFF 更新后生成 `daily.cld` / `main.cld`（未压缩活动库）。`daily` 高频更新，`main` / `bytecode` 低频更新，因此 main/bytecode 的 mtime 长期不变是正常的。

## 3. 类设计

Node CommonJS 模块，按职责拆分；每个模块导出纯函数，便于单测注入依赖。

| 模块              | 导出                                                               | 职责                                                                                       |
| ----------------- | ------------------------------------------------------------------ | ------------------------------------------------------------------------------------------ |
| `src/inputs.js`   | `parseInputs(env)`                                                 | 读取/校验 inputs，返回配置对象                                                             |
| `src/exec.js`     | `runCommand(cmd, args, opts)`                                      | spawn 封装；返回 `{code, stdout, stderr, durationMs, timedOut, spawnError}`；超时/输出上限 |
| `src/database.js` | `inspectDatabase(config, deps)`                                    | 解析库目录、`.cvd/.cld`、mtime/年龄、版本（只读）                                          |
| `src/scan.js`     | `buildScanArgs` / `scan` / `parseScanOutput` / `resolveScanResult` | 组装参数、执行、解析、判定                                                                 |
| `src/report.js`   | `buildMarkdown` / `buildJson` / `writeReport`                      | Markdown/JSON/Step Summary/outputs                                                         |
| `src/main.js`     | `run(deps)`                                                        | 编排、错误处理、退出码                                                                     |
| `index.js`        | —                                                                  | `require('./src/main').run()`                                                              |

依赖注入：`deps` 可传入 `runCommand`、`fs`、`now` 等，单测全 mock，不触网/不装包。

## 4. 数据模型设计

### 4.1 Action inputs

| 名称                  | 类型   | 默认                                        | 说明                                 |
| --------------------- | ------ | ------------------------------------------- | ------------------------------------ |
| `scan-path`           | string | `.`                                         | 待扫描文件/目录；多个用逗号/换行分隔 |
| `clamscan-path`       | string | `/opt/openlibing-tools/clamav/bin/clamscan` | 执行机预装命令/绝对路径              |
| `db-dir`              | string | `/opt/cached_resources/clamav_db`           | 预装病毒库目录                       |
| `db-max-age-hours`    | number | `24`                                        | 库过期阈值（1~8760）                 |
| `fail-on-stale-db`    | bool   | `false`                                     | 库过期是否失败（默认只告警）         |
| `fail-on-detection`   | bool   | `true`                                      | 检出是否失败                         |
| `fail-on-exceeds-max` | bool   | `true`                                      | 超限是否失败                         |
| `max-file-size`       | size   | `2G`                                        | `--max-filesize`                     |
| `max-scan-size`       | size   | `4G`                                        | `--max-scansize`                     |
| `max-files`           | number | `200000`                                    | `--max-files`                        |
| `max-scan-time`       | number | `1800000`                                   | `--max-scantime`（ms）               |
| `alert-encrypted`     | bool   | `true`                                      | `--alert-encrypted`                  |
| `detect-pua`          | bool   | `false`                                     | `--detect-pua`                       |
| `scan-archive`        | bool   | `true`                                      | `--scan-archive`                     |
| `exclude`             | string | —                                           | 排除正则（换行分隔）                 |
| `include`             | string | —                                           | 仅扫描正则（换行分隔）               |
| `report-path`         | string | —                                           | JSON 报告路径                        |
| `summary`             | bool   | `true`                                      | 是否写 Step Summary                  |
| `debug`               | bool   | `false`                                     | 调试日志                             |

### 4.2 Action outputs

| 名称               | 示例                      | 说明               |
| ------------------ | ------------------------- | ------------------ |
| `scan-result`      | `pass`/`fail`/`error`     | 扫描结论           |
| `infected-count`   | `0`                       | 命中文件数         |
| `scanned-count`    | `677`                     | 扫描文件数         |
| `data-scanned`     | `826.11 MiB`              | 实际扫描数据量     |
| `engine-version`   | `1.5.5`                   | ClamAV 引擎版本    |
| `db-version`       | `28203`                   | 病毒库版本         |
| `db-date`          | `Sun Dec 6 06:28:47 2026` | 病毒库日期         |
| `db-age-hours`     | `7.5`                     | 病毒库年龄（小时） |
| `exit-code`        | `0`                       | clamscan 退出码    |
| `report-path`      | `...`                     | JSON 报告路径      |
| `duration-seconds` | `9`                       | 扫描耗时           |

### 4.3 JSON 报告结构

```json
{
  "schemaVersion": 1,
  "scanResult": "pass",
  "reason": null,
  "engineVersion": "1.5.5",
  "database": {
    "version": "28203",
    "date": "Sun Dec 6 06:28:47 2026",
    "dir": "/opt/cached_resources/clamav_db",
    "ageHours": 7.5,
    "warning": null
  },
  "target": "dist",
  "summary": {
    "scannedFiles": 1,
    "infectedFiles": 0,
    "dataScanned": "86.81 KiB",
    "dataRead": "31.10 KiB (ratio 2.79:1)",
    "durationSeconds": 9
  },
  "infected": [],
  "exceedsMax": false,
  "exitCode": 0,
  "error": null
}
```

说明：`infected` 只含真实感染；`Heuristics.Limits.Exceeded.*` 不计入 `infected`，通过 `exceedsMax=true` 表示。

## 5. 性能设计

| 阶段                | 实测/预期   | 说明                                                                        |
| ------------------- | ----------- | --------------------------------------------------------------------------- |
| SFS 预装复用        | 0 s         | `/opt/openlibing-tools/clamav` + `/opt/cached_resources/clamav_db` 只读挂载 |
| 库加载              | 数秒        | `clamscan` 每次启动加载库                                                   |
| 插件仓 dist 扫描    | ~9 s        | 1 个文件、86.81 KiB                                                         |
| 175 MB fat jar 扫描 | ~9 分 25 秒 | `Data scanned 826 MiB`，单线程                                              |
| 总耗时（nightly）   | ~12–15 分钟 | 含构建；可接受                                                              |

- v1 不引入 `clamd`；若后续 nightly 多仓总时长不可接受，再评估常驻 daemon + `clamdscan --multiscan`。
- job 内不做安装/拉库，扫描耗时是主要成本。
- `max-scan-time=1800000` 覆盖 9 分 25 秒的现状，留足余量。

## 6. API 接口设计

### 6.1 Action 契约

```yaml
runs:
  using: "node24"
  main: "dist/index.js"
```

- 输入：`INPUT_<NAME>` 环境变量。
- 输出：`ATOMGIT_OUTPUT` 追加 `name=value`。
- Step Summary：`ATOMGIT_STEP_SUMMARY` 追加 Markdown。
- 退出码：0 通过、1 检出/超限、2 错误/未预装。

平台限制（实测）：`runs.using` 仅接受 `docker` / `node16` / `node24`；写 `node20` 会在初始化步骤直接失败：

```text
'using: node20' is not supported, use 'docker', 'node16' or 'node24' instead.
```

`setup-node` 只影响 `run:` 步骤的 PATH，无法改变 Action 运行时；因此 v1.0.1 声明 `node24`。

### 6.2 调用示例

```yaml
- name: Virus scan
  uses: openlibing/clamav-action@v1.0.1
  with:
    scan-path: target
    max-file-size: 2G
    max-scan-size: 4G
    max-scan-time: "1800000"
```

业务仓统一引用精确版本 `@v1.0.1`；不维护 `v1` 漂移 tag。

## 7. 安全设计

### 7.1 鉴权

不涉及：Action 不调用远端 API，不需要 token/证书。

### 7.2 敏感信息

不涉及：不读取、不输出密钥；日志只打印路径、版本、统计与命中签名。

### 7.3 硬编码

- 不硬编码凭证、AK/SK、token。
- 默认上限、SFS 路径为公开常量，集中在 `src/config.js`。
- 不提供 `--remove`/`--move` 等破坏性参数。

### 7.4 审计日志

记录以下信息（不含敏感数据）：

- 执行时间、扫描对象、ClamAV 版本；
- 病毒库版本/日期/年龄；
- 扫描参数（上限、告警开关）；
- `Scanned files`、`Infected files`、`Data scanned`、`Data read`、耗时；
- 命中文件与签名（截断至 50 条，完整列表在 JSON 报告）；
- 退出码与最终结论。

### 7.5 命令执行安全

- 全部通过 `spawn(cmd, args, { shell: false })` 执行，参数数组传参，避免 shell 注入。
- 不对 `scan-path` / `db-dir` 做 shell 拼接；路径原样传给 `clamscan`。
- `report-path` 写入前创建父目录；报告写入失败只告警。
- 输出总量限制（默认 10 MiB），防止异常输出撑爆日志；命中列表截断。
- 不使用 `--remove`/`--move`/`--copy`，避免误删/误移。

### 7.6 共享病毒库与预装二进制

- SFS 病毒库以**只读**方式挂载到 job Pod，Action 不写共享库，避免并发写坏。
- 库更新由 ECS cron 单点执行，依赖 `freshclam` 的 CVD 签名校验。
- Action 只读检查库版本/日期；过期告警或按 `fail-on-stale-db` 失败。
- 预装二进制放 `/sfs/tools/clamav`，权限 `a+rX`；job 内不修改 SFS 内容。
- 未预装/路径错误时明确失败，不尝试在线安装。

## 8. 版本、发布与接入

### 8.1 版本与 tag

| 版本   | commit    | 内容                                                          |
| ------ | --------- | ------------------------------------------------------------- |
| v1.0.0 | `f9095a0` | 首个发布：node24、扫描/报告/输出、SFS 预装                    |
| v1.0.1 | `bd22a58` | 修复 exceeds-max 判定与 `.cld` 库年龄误报；两个修复共用该 tag |

- `action.yml` / `package.json` / `package-lock.json` 均为 `1.0.1`。
- 不维护 `v1` 主版本漂移 tag；业务仓固定 `@v1.0.1`。
- 发版流程：改版本 → PR 合入 → 在 master merge commit 上打 annotated tag → 推送。

### 8.2 插件仓 CI

| Workflow                                   | 触发                      | 内容                                                       |
| ------------------------------------------ | ------------------------- | ---------------------------------------------------------- |
| `build.yml`                                | 手动 / PR / `/build`      | `npm ci` → `npm run build` → `git diff --exit-code dist`   |
| `ut.yml`                                   | 手动 / PR / `/ut`         | `npm ci` → `npm test`（c8 行覆盖率 100%）                  |
| `pre-commit.yml`                           | 手动 / PR / `/pre-commit` | pre-commit：gitleaks、prettier、基础检查；`dist/` 全局排除 |
| `code-metrics-scan.yml`                    | 手动 / push master        | code-metrics-action                                        |
| `virus-scan.yml`                           | 手动 / PR / `/virus-scan` | 构建 dist 后自扫描；使用已发布 Action 引用                 |
| `oss-pr-scan.yml` / `oss-version-scan.yml` | PR / 手动                 | trivy 开源漏洞与 license 扫描                              |

说明：插件仓自扫描使用 `openlibing/clamav-action@master` dogfooding；master push 触发已提交 PR #4 去掉（待合入），保留手动/PR/评论。

### 8.3 业务仓接入

| 仓                     | Issue / PR  | 构建                                                              | 扫描     | 状态                                         |
| ---------------------- | ----------- | ----------------------------------------------------------------- | -------- | -------------------------------------------- |
| `openlibing-framework` | #229 / #573 | `python3 scripts/run-mvn.py clean package -Dmaven.test.skip=true` | `target` | PR 检查已通过；Java 扫描待合入 master 后触发 |
| `openlibing-ai-agent`  | #101 / #88  | `python -m pip wheel . --no-deps -w dist`                         | `dist`   | PR 的 virus-scan 已在 large 执行机通过       |

- framework 使用 `pull_request_target` + `allow-unsafe-pr-checkout: true`（fork PR 构建需要 Maven 私仓 secrets），并支持 `/virus-scan` 评论触发；
- ai-agent 使用 `pull_request` / 评论触发，`large` 执行机；
- 两个仓均为 `self-hosted large`。

### 8.4 验证证据

| 项            | 结果                                                                                |
| ------------- | ----------------------------------------------------------------------------------- |
| 单测          | 91 个用例通过，行覆盖率 100%（c8 门禁）                                             |
| 插件仓自扫描  | run `57940a...`：dist 1 个文件、命中 0、9s、pass                                    |
| 超限处理      | 2MiB + `max-file-size=1M`：`fail`、`infected-count=0`、默认 exit 1；关闭开关 exit 0 |
| `.cld` 修复   | ECS `daily.cld` 02:30 更新、`main.cvd` 12-04；库版本 28203，修复后年龄约 7.5h       |
| Python 业务仓 | ai-agent PR #88 virus-scan：wheel 1 个文件、命中 0、pass                            |
| Java 业务仓   | framework PR #573 待合入后由 push master 触发                                       |

### 8.5 已知限制与后续

1. Java 业务仓的实际扫描在 PR #573 合入后验证；合入前新 workflow 不在 base 分支，无法提前触发。
2. ClamAV 引擎版本不随 cron 更新；需按安全公告人工升级 RPM。
3. 库年龄基于文件 mtime；官方 `daily` 更新间隔过长时仍可能超过 24h 阈值，可调整 `db-max-age-hours`。
4. 单文件上限 2GB；更大的产物需拆分或调整 `max-file-size`。
5. v1 不引入 `clamd`；如 nightly 多仓耗时不可接受，再评估常驻 daemon。
