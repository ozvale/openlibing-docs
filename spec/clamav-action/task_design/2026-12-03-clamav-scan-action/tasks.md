# ClamAV 病毒扫描 Action — 实现任务与执行记录

## 进度

- **实现完成，v1.0.1 已发布**（`bd22a58`）。
- 原始 45 项任务按实际实现合并记录；验收清单 10/11 已通过，Java 业务仓实际扫描待 PR #573 合入 master 后触发。

> 规模：Standard。目标仓 `openlibing/clamav-action`（fork `LinYP300/clamav-action`）。
> 前提：执行机已通过 SFS 预装 ClamAV 与病毒库，ECS cron 每日更新；Action 不检测、不安装、不更新。
> 约束：Action 插件仓行覆盖率 100%；每轮 AI 编码交付一个 commit；所有远端写操作先确认。

---

## 0. 仓库与环境

- [x] **0.1 仓库与分支**
  - `origin=LinYP300/clamav-action`、`upstream=openlibing/clamav-action`；
  - 基于 `upstream/master` 创建开发分支，未在 master 直接开发。
- [x] **0.2 仓库设置**
  - 默认分支 `master`、保护分支、推送限制已启用；
  - 后续变更统一走 fork 分支 + PR。
- [x] **0.3 创建 Issue**
  - 业务 Issue：`openlibing/clamav-action#1`，已打 `ai-assisted`；
  - 旧脚本门禁绕过 issue：`openlibing/openlibing-ci#20`；
  - `.cld` 误报 issue：`openlibing/clamav-action#2`。
- [x] **0.4 文档骨架**
  - `proposal.md` / `design.md` / `design-review.html` / `tasks.md` 已生成并更新到 v1.0.1。
- [x] **0.5 SFS 预装 ClamAV（ops）**
  - 官方 RPM 用 `rpm -ivh --prefix=/sfs/tools/clamav --nodeps --noscripts` 安装；
  - wrapper 设置 `LD_LIBRARY_PATH` / `CVD_CERTS_DIR`；
  - `freshclam.conf` 指向 `/sfs/clamav_db`；
  - 初始化 freshclam，验证 `clamscan --database=/sfs/clamav_db --version`。
- [x] **0.6 Runner manifest 只读挂载**
  - 新增 `clamav_db` 只读 subPath 挂载；
  - ClamAV 二进制复用已有 `/opt/openlibing-tools` 挂载；
  - Pod 内验证版本命令与扫描。
- [x] **0.7 ECS cron 每日更新**
  - `/etc/cron.d/clamav-freshclam`：每日 02:30 执行 freshclam，日志写入 `/sfs/clamav_db/freshclam.log`，更新后 `chmod -R a+rX`；
  - 实测 `daily.cld` mtime 与 cron 时间一致（2026-12-07 02:30）。

## 1. 脚手架与规范

- [x] **1.1 工程骨架**
  - `package.json`、`.gitignore`、`README.md`、`action.yml`；
  - 运行时零依赖；devDependencies：`@vercel/ncc`、`c8`、`prettier`；
  - 提交 `package-lock.json`。
- [x] **1.2 代码规范**
  - `.prettierrc`、`.prettierignore`；
  - `.pre-commit-config.yaml`：基础检查 + gitleaks + prettier（`language: node` 隔离环境）；
  - `dist/` 全局排除，避免格式化破坏构建一致性。
- [x] **1.3 action.yml**
  - `name: 'clamav-action'`、`version: '1.0.1'`、`author: 'openlibing'`；
  - inputs/outputs 按 design.md 第 4 节；
  - `runs: { using: 'node24', main: 'dist/index.js' }`。
- [x] **1.4 流水线骨架**
  - `build.yml` / `ut.yml` / `pre-commit.yml` / `code-metrics-scan.yml` / `virus-scan.yml` / `oss-*.yml`；
  - 不再使用 bootstrap tool cache / setup-node，直接使用执行机预装 Node 20.20.2。

## 2. 输入与执行基础

- [x] **2.1 `src/config.js`**
  - 默认值：`2G/4G/200000/1800000ms`、SFS 绝对路径、库阈值 24h；
  - 纯常量导出，单测可引用。
- [x] **2.2 `src/inputs.js` + 单测**
  - 默认值、布尔解析、size 解析（K/M/G）、正整数、逗号/换行路径、正则按换行拆分；
  - `INPUT_<NAME>` 兼容连字符保留/转下划线；
  - 非法输入抛可读错误。
- [x] **2.3 `src/exec.js` + 单测**
  - `runCommand(cmd, args, { timeoutMs, maxOutputBytes })`；
  - `shell: false`、stdout/stderr 上限保留尾部、超时 SIGTERM→SIGKILL；
  - `ENOENT`/超时/spawn 异常映射。
- [x] **2.4 日志输出**
  - 直接使用 `console.log` + `::error::` / `::warning::`；
  - 未单独引入 `src/log.js`（见偏差表）。

## 3. 执行器与病毒库检查

- [x] **3.1 `clamscan-path` 解析 + `ENOENT` 映射**
  - 默认绝对路径 `/opt/openlibing-tools/clamav/bin/clamscan`；
  - 不预检、不安装；`ENOENT` → `scan-result=error` / exit 2。
- [x] **3.2 版本解析**
  - `ClamAV 1.5.5/28203/Sun Dec 6 06:28:47 2026` → engine/db/date；
  - 命令失败 → error。
- [x] **3.3 病毒库目录与年龄**
  - 显式 `db-dir`、默认 SFS、`/var/lib/clamav` 兜底；
  - 识别 `main.cvd` / `main.cld` / `daily.cvd` / `daily.cld` / `bytecode.cvd` / `bytecode.cld`；
  - 年龄优先 daily 的 `.cld/.cvd` 最新 mtime，main 兜底；
  - 只读检查，不执行 freshclam、不写库。

## 4. 扫描与解析

- [x] **4.1 参数组装**
  - 默认 + 各输入组合，`--exclude`/`--include` 多次、布尔转 yes/no；
  - `buildScanArgs(config, dbDir)` 纯函数。
- [x] **4.2 执行与解析**
  - 测试样本：干净、EICAR、`Heuristics.Limits.Exceeded`、exit 2、空输出；
  - 解析 FOUND 行与 summary 字段；
  - `Heuristics.Limits.Exceeded.*` 归入 `exceededFiles`，不计入感染。
- [x] **4.3 判定映射**
  - `0 pass`；`1 fail`；`2 error`；`exit 2 + 超限` → `fail`；
  - `fail-on-detection=false` → exit 0 但 `scan-result=fail`；
  - `fail-on-exceeds-max=false` → exit 0 但 `scan-result=fail`；
  - exit 1 无命中无超限（未知失败）固定 exit 1。

## 5. 报告与输出

- [x] **5.1 Markdown**
  - 信息表、统计表、命中明细、转义（`|`/换行）、截断 50 条、结论；
  - 超限提示与库过期告警。
- [x] **5.2 JSON 报告**
  - `schemaVersion`、`scanResult`、`reason`、`database`、`target`、`summary`、`infected`、`exceedsMax`、`exitCode`、`error`；
  - `report-path` 指定时写入，父目录自动创建。
- [x] **5.3 Step Summary / outputs**
  - `ATOMGIT_STEP_SUMMARY` 存在时追加；缺失时跳过；
  - `ATOMGIT_OUTPUT` 写入 11 个 outputs。
- [x] **5.4 报告失败处理**
  - 写报告异常只记 `::warning::`，不改变扫描结论与退出码。

## 6. 编排与入口

- [x] **6.1 `src/main.js` + 单测**
  - pass / fail / error 主路径；依赖注入 mock；
  - 输入校验失败不写报告；库检查先于扫描。
- [x] **6.2 `index.js`**
  - `require('./src/main').run()`；`require.main === module` 判断；
  - 单测覆盖入口执行与 exit 2。
- [x] **6.3 dist 构建**
  - `npm run build` 生成 `dist/index.js`（零运行时依赖，无 `licenses.txt`）；
  - CI 校验 `git diff --exit-code dist`。

## 7. 测试与覆盖率

- [x] **7.1 测试夹具**
  - 干净/感染/超限/错误/版本输出均以内联字符串或 mock 提供；
  - 未单独维护 `test/fixtures/`。
- [x] **7.2 覆盖率 100%**
  - `c8 --all --include='src/**/*.js' --include='index.js' --check-coverage --lines 100`；
  - 91 个用例全部通过。
- [x] **7.3 覆盖抖动修复**
  - `exec` 的 SIGKILL catch 在固定 25ms 等待下偶发未覆盖；
  - 改为等待 SIGTERM/SIGKILL 两次 kill 都发生后再 close，覆盖稳定 100%。

## 8. CI 与质量

- [x] **8.1 build**
  - `npm ci` → `npm run build` → `git diff --exit-code dist`。
- [x] **8.2 ut**
  - `npm ci` → `npm test`（100% 行覆盖率门禁）；
  - PR 场景上传覆盖率报告。
- [x] **8.3 pre-commit**
  - trailing-whitespace、EOF、yaml/json、gitleaks、prettier；
  - 不执行 `npm ci`，prettier 使用 pre-commit 隔离 node 环境。
- [x] **8.4 code-metrics**
  - 手动 + push master 触发。
- [x] **8.5 virus-scan（插件仓自扫描）**
  - 手动 / PR / `/virus-scan` 触发；master push 触发已提 PR #4 去掉（待合入）；
  - `npm ci` + `npm run build` 后使用已发布 Action 扫描 `dist`；
  - 原 EICAR `smoke.yml` 未保留（平台未注册该 workflow，改用已发布引用自扫描）。
- [x] **8.6 OSS 扫描**
  - `oss-pr-scan.yml` / `oss-version-scan.yml` 使用 trivy-action。

## 9. 发布

- [x] **9.1 README**
  - 功能、inputs/outputs、使用示例、SFS 前提、限制与故障排查。
- [x] **9.2 v1.0.0**
  - `action.yml` / `package.json` 版本 1.0.0，tag `v1.0.0` → `f9095a0`。
- [x] **9.3 v1.0.1**
  - 包含 exceeds-max 修复（PR #2）与 `.cld` 修复（PR #3）；
  - `action.yml` / `package.json` / `package-lock.json` 版本 1.0.1；
  - tag `v1.0.1` → `bd22a58`（两个修复共用该 tag）。
- [x] **9.4 PR 合入**
  - PR #2 / #3 均通过 fork PR 合入 master，打 `ai-assisted`、关联 Issue。

## 10. 业务仓接入

- [x] **10.1 openlibing-framework（Java）**
  - Issue #229 / PR #573；
  - `mvn clean package -Dmaven.test.skip=true` → 扫描 `target`；
  - `large` 执行机，`pull_request_target` + `allow-unsafe-pr-checkout` + `/virus-scan` 评论触发；
  - PR 检查已通过，Java 扫描待合入 master 后由 push 触发。
- [x] **10.2 openlibing-ai-agent（Python）**
  - Issue #101 / PR #88；
  - `python -m pip wheel . --no-deps -w dist` → 扫描 `dist`；
  - `large` 执行机，`pull_request` / 评论 / push master 触发；
  - PR 的 virus-scan 已通过：wheel 1 个文件、命中 0、结论 pass。
- [ ] **10.3 Java 扫描实际验证**
  - 待 PR #573 合入 master 后，由 `push: master` 触发并确认 `target` 扫描结果。
- [ ] **10.4 推广到其他仓**
  - 按同一模式接入 nightly；先评估扫描耗时。

## 11. 文档与归档

- [x] **11.1 design-review.html**
  - 总体流程、Action 契约、关键决策、验证计划、风险与回滚；与 design.md 一致。
- [x] **11.2 docs PR 准备**
  - 分支 `spec-clamav-action-clamav-scan-action`；
  - 更新 proposal/design/design-review/tasks；
  - 本地 `pre-commit run --files ...` 通过后提交。
- [ ] **11.3 archive.md**
  - Phase 5 用户触发后补充：Issue/PR、commit、覆盖率、实测耗时、偏差。

---

## 偏差记录（设计 vs 实际）

| 项            | 原设计                   | 实际                                                                                                 |
| ------------- | ------------------------ | ---------------------------------------------------------------------------------------------------- |
| 运行时        | `node20`                 | `node24`（平台拒绝 node20；仅支持 docker/node16/node24）                                             |
| CI 文件       | 单个 `ci.yml`            | `build.yml` / `ut.yml` / `pre-commit.yml` / `code-metrics-scan.yml` / `virus-scan.yml` / `oss-*.yml` |
| Node 环境     | bootstrap + setup-node   | 执行机预装 Node 20.20.2，不使用 setup-node                                                           |
| 默认 clamscan | `clamscan`（依赖 PATH）  | `/opt/openlibing-tools/clamav/bin/clamscan`（绝对路径）                                              |
| 库文件        | `main.cvd` / `daily.cvd` | 增加 `.cld`；年龄优先 daily 的 `.cld/.cvd`                                                           |
| 超限 exit 2   | 统一按 error             | `exit 2 + exceedsMax` → `fail`，由开关决定阻断                                                       |
| 冒烟          | `uses: ./` + EICAR       | 删除 smoke；插件仓用已发布引用自扫描                                                                 |
| 版本引用      | `@v1`                    | 精确 `@v1.0.1`，不维护 v1 漂移 tag                                                                   |
| 日志模块      | 单独 `src/log.js`        | 直接 `console.log` + workflow 命令                                                                   |
| 代码规范      | ESLint + Prettier        | Prettier + pre-commit（未引入 ESLint）                                                               |
| 测试夹具      | `test/fixtures/`         | 内联字符串/mock                                                                                      |
| SFS 安装      | deb/tar 解包             | 官方 RPM + `--prefix` + wrapper                                                                      |

## 验收清单

- [x] SFS 预装可用时：job 内无安装、无 freshclam，仅执行 `clamscan`。
- [x] 未预装或 `clamscan` 不可执行时：输出明确错误并以 exit 2 结束。
- [x] 175 MB fat jar：显式放大上限后 `Data scanned ≥ 800 MiB`、`Infected 0`、exit 0。
- [x] EICAR：`infected-count=1`、`fail-on-detection=true` 时 exit 1；关闭时 exit 0。
- [x] 超限：`Heuristics.Limits.Exceeded.*` 不计入感染；按 `fail` 处理，开关控制阻断。
- [x] 病毒库每日由 ECS cron 更新；识别 `.cld` 活动库；过期告警或按配置失败。
- [x] Step Summary 在任务概览展示。
- [x] 单测全绿，行覆盖率 100%（91 个用例）。
- [x] `openlibing/clamav-action@v1.0.1` 可引用；tag 正确。
- [ ] nightly build job 的 Java 扫描通过（PR #573 合入后验证）。
- [x] docs spec 三件套齐全（proposal 可选、design 必选、design-review 必选）。

## 风险与待确认

| 风险/决策        | 说明                                                  | 处理                                          |
| ---------------- | ----------------------------------------------------- | --------------------------------------------- |
| Java 扫描验证    | framework 新 workflow 未在 base 分支，PR 阶段无法触发 | PR #573 合入后 push master 触发               |
| 库更新失败/过期  | cron/网络问题导致库过期                               | 库年龄告警；`fail-on-stale-db` 可配；日志排查 |
| 官方库更新间隔   | daily 长时间无新版本时 mtime 仍可能 >24h              | 调整 `db-max-age-hours` 或接受告警            |
| SFS 只读并发     | job 不能写共享库                                      | Action 只读；更新仅 ECS cron                  |
| 100% 覆盖率      | Action 仓硬性要求                                     | c8 门禁；覆盖抖动测试已修复                   |
| 扫描耗时         | 175 MB fat jar 约 9.5 分钟                            | 仅 nightly/业务仓接入；PR 门禁评估后再接      |
| 单文件 2 GB 上限 | 更大产物无法覆盖                                      | 文档提示拆分或调大上限                        |
| 精确版本引用     | 不使用 `v1` 漂移 tag                                  | 业务仓固定 `@v1.0.1`，升级需显式改版本        |
