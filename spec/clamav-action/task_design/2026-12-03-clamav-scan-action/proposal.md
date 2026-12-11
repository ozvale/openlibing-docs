# ClamAV 病毒扫描 Action（clamav-action）

> 状态：**v1.0.1 已发布**（`bd22a58`）；插件仓与 Python 业务仓已验证，Java 业务仓待 PR #573 合入后验证。
> 关联：业务 Issue `openlibing/clamav-action#1`；旧脚本门禁绕过 `openlibing/openlibing-ci#20`；`.cld` 误报 `openlibing/clamav-action#2`。

## 需求背景

华为云流水线中的「病毒扫描」环节需要迁移到 GitCode。原实现为 `openlibing-ci/build/check/virus.sh`：从 OBS/共享路径取构建产物，安装 ClamAV 后执行 `clamscan -r`。

迁移验证阶段发现原脚本存在「假扫描」：`clamscan` 默认 `--max-filesize=100 MB`，175 MB 的 Spring Boot fat jar 会被跳过并视为干净（exit 0）；且脚本用 `grep "Infected files: 0"` 判定，无法区分「超限跳过」和「真干净」。该逻辑漏洞已提 `openlibing/openlibing-ci#20`。因此新实现不能照搬脚本，必须显式设置扫描上限、按退出码判定并保留可核验的统计信息。

组织已创建 `openlibing/clamav-action` 插件仓；openlibing 组织执行机环境与《新执行机 trivy 环境安装 SOP（EulerOS 2.0 + trivy 0.76.x）》一致（Ubuntu 24 job Pod、SFS 工具链、job 结束销毁）。

## 功能描述

### 做什么

- 新建 `clamav-action` Action：直接使用执行机预装的 ClamAV 与病毒库，扫描构建产物并输出结论。
- 前提（执行机预装，类似 trivy）：
  - ClamAV 二进制预装在 SFS `/sfs/tools/clamav`，只读挂载到 `/opt/openlibing-tools/clamav`；
  - 病毒库预装在 SFS `/sfs/clamav_db`，只读挂载到 `/opt/cached_resources/clamav_db`；
  - ECS cron 每日执行 `freshclam` 更新 SFS 病毒库，更新后补 `chmod a+rX`。
- Action 不做安装、不做存在性预检、不执行 `freshclam`；直接调用 `clamscan`（含一次 `--database=... --version` 读取引擎/库版本）。
- 扫描参数：显式设置 `max-file-size`、`max-scan-size`、`max-files`、`max-scan-time`，开启 `--alert-exceeds-max=yes`，把「静默跳过」变为「显式失败」。
- 病毒库检查：识别 `main/daily/bytecode` 的 `.cvd` 与 `.cld`，年龄优先取 `daily.cld` / `daily.cvd`，避免低频 `main.cvd` 造成误报。
- 结果输出：任务概览（`ATOMGIT_STEP_SUMMARY`）、日志、可选 JSON 报告、Action outputs。
- 验证：插件仓 `virus-scan.yml` 自扫描（已发布引用）+ `openlibing-framework`（Java）+ `openlibing-ai-agent`（Python）。

### 不做什么

- 不检测、不安装 ClamAV；不执行 `freshclam`；不管理病毒库生命周期。
- 不修改华为云流水线，不做 OBS 下载（产物由同一 job 的构建步骤产生）。
- 不引入常驻 `clamd`/`clamdscan`（v1 用一次性 `clamscan`）。
- 不删除、不隔离感染文件（只报告并阻断）。
- 不做 Windows 安装与扫描（v1 仅 Linux；Windows 本地调试可自行装 ClamAV）。

## 验收标准

- [x] 在 openlibing 执行机跑通 `SFS 预装 → 扫描` 链路。
- [x] job 内无安装、无 freshclam，仅执行 `clamscan`。
- [x] 未预装或 `clamscan` 不可执行时：输出明确错误并以 exit 2 结束（不自动安装）。
- [x] 175 MB fat jar：显式放大上限后 `Data scanned ≥ 800 MiB`、`Infected files: 0`、exit 0。
- [x] EICAR 测试文件：`infected-count=1`、`fail-on-detection=true` 时 exit 1；关闭时 exit 0。
- [x] 超限文件：`--alert-exceeds-max=yes` 生效；`Heuristics.Limits.Exceeded.*` 不计入感染，按 `fail` 处理，由 `fail-on-exceeds-max` 控制阻断。
- [x] 病毒库每日由 ECS cron 更新；Action 能识别 `.cld` 活动库与版本/日期，过期时告警或按配置失败。
- [x] 任务概览展示扫描结果（Action 进程写 `ATOMGIT_STEP_SUMMARY`）。
- [x] 单元测试全绿，行覆盖率 100%（91 个用例）。
- [x] README、action.yml、版本/tag 完整，可被 `openlibing/clamav-action@v1.0.1` 引用。
- [ ] Java 业务仓 nightly 扫描实际通过（PR #573 合入 master 后由 push 触发验证）。

## 实施结果

| 项            | 结果                                                                |
| ------------- | ------------------------------------------------------------------- |
| v1.0.0        | `f9095a0`，首个发布（node24、扫描/报告/输出、SFS 预装）             |
| v1.0.1        | `bd22a58`，包含 exceeds-max（PR #2）与 `.cld` 修复（PR #3）         |
| 单测          | 91 个用例通过，行覆盖率 100%                                        |
| 插件仓自扫描  | dist 1 个文件、命中 0、9s、pass                                     |
| Python 业务仓 | `openlibing-ai-agent` PR #88：wheel 1 个文件、命中 0、pass（large） |
| Java 业务仓   | `openlibing-framework` PR #573：检查已通过，扫描待合入后触发        |
| 旧脚本问题    | `openlibing/openlibing-ci#20` 已记录逻辑漏洞与修复建议              |

## 影响范围

| 范围       | 内容                                                                                                   |
| ---------- | ------------------------------------------------------------------------------------------------------ |
| 新仓       | `openlibing/clamav-action`（fork：`LinYP300/clamav-action`）                                           |
| 业务仓     | `openlibing/openlibing-framework`（Java，PR #573）、`openlibing/openlibing-ai-agent`（Python，PR #88） |
| 验证       | 插件仓 `virus-scan.yml` 自扫描 + 两个业务仓 PR 流水线                                                  |
| 文档仓     | `openlibing-docs`：本 spec 目录                                                                        |
| 执行机 SFS | `/sfs/tools/clamav`（ClamAV 二进制）、`/sfs/clamav_db`（病毒库）、ECS cron 每日更新                    |
| 运行环境   | openlibing 自建 runner（Ubuntu 24 job Pod，SFS 工具链，job 结束销毁）                                  |
