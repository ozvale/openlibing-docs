# archive：多仓批量并发安全编译选项扫描（交付归档）

- 目标仓：`openlibing/security-compilation-options-action`
- 关联 Issue：https://gitcode.com/openlibing/security-compilation-options-action/issues/78
- 业务 PR：#51（https://gitcode.com/openlibing/security-compilation-options-action/pulls/51），**已合入**（2026-12-10，`ab09229`，17 commits / 8 files，+802 −35）；命名收尾 PR #52（`06c8139`）
- 分支基线：`feat-multi-repo-scan`（fork `yanzhaohong/security-compilation-options-action`），目标 `master`
- 交付分支 HEAD：`19895f8`（!51 合入点）；当前 `master` @ `ab09229`；基线 `master` @ `4c6289b`（v1.0.3）
- 版本：`action.yml` `version: 1.0.4`（tag 见「遗留与待办」）
- 归档 PR：https://gitcode.com/openlibing/openlibing-docs/pull/1543（分支 `spec-security-compilation-options-action-multi-repo-batch-scan-archive`）
- 归档日期：2026-12-10

## 1. 交付内容

| 类别     | 文件                                | 说明                                                                                                                                                         |
| -------- | ----------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 新增模块 | `src/utils/repository.js`（196 行） | `extractCleanGitUrl` / `isFullGitUrl` / `isValidRepoShortName` / `extractHostFromGitUrl` / `resolveGitUrl`；协议白名单、端口规则、凭证剥离、工作流所在仓缺省 |
| 接线     | `src/index.js`                      | `repository` 非空时跳过 `git remote` 探测；`gitUrl = resolveGitUrl(...)` 单点装配；非法输入 fail-fast，回显前经脱敏（剥离 userinfo / query / fragment）      |
| 输入契约 | `action.yml`                        | 新增可选 `repository`（完整 `.git` URL / `owner/name` 短写；缺省归工作流所在仓；仅 https 与 ssh 系），版本 1.0.3 → 1.0.4                                     |
| 文档     | `README.md`                         | 输入表新增 `repository`；新增「场景四：统一 CI 仓多仓批量扫描」（产物模式：`repository` / `artifact-url` / `artifact-file`）                                 |
| 构建     | `dist/index.js`、`package*.json`    | ncc 重建 dist（2,029,925 bytes），src 与 dist 一致                                                                                                           |
| 测试     | `test/repository.test.js`（229 行） | `node --test`，10 用例（全量 18 用例）：两形态归因、缺省归工作流所在仓、凭证剥离、协议白名单与端口规则                                                       |

## 2. 验证结论

| 项           | 结论                                                                                                                                               | 证据                                                                  |
| ------------ | -------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| 单元测试     | `node --test` **18/18** 全通过                                                                                                                     | 2026-12-10，HEAD `19895f8`                                            |
| 覆盖率       | `repository.js` 行 **100%** / 分支 96.82%；`sanitize.js` 行 96.72%                                                                                 | `npx c8 node --test`（2026-12-10）                                    |
| 构建一致性   | `npm run package` 重建 `dist/index.js`（2,029,925 bytes）                                                                                          | 提交内容                                                              |
| pre-commit   | 全部 Passed（gitleaks / detect-private-key / trailing-whitespace 等）                                                                              | 各轮 commit 前执行                                                    |
| 本地预检视   | R1–R3 收敛：R1 修 P2 协议白名单不一致、R2 收窄白名单为 https/ssh、R3 纯复检 0 新增                                                                 | 逐轮记录见 PR #51 评论                                                |
| E2E 产物模式 | `multi-repo-sec-option-artifact.yml` run #2 `33d598d1` / run #3 `5cfe2efa`，两个 job 全 COMPLETED；`gitUrl` 均为目标仓                             | recordId `2130200336915369984` / `2130200324584116224`                |
| E2E 缺省归因 | run `c1c19213`（不传 repository）：两条 `gitUrl` 均为工作流所在仓（此场景下为 CI 仓） `https://gitcode.com/openlibing-test/security-scan-test.git` | recordId `2130511142836113408` / `2130511131620544512`（design §8.2） |
| BETA 上报    | 产物模式上报行 `git_url` / `package_name` / `run_number` 正确                                                                                      | 同上述 recordId                                                       |

## 3. 实现期相对 design.md 的偏差（均已同步进 design.md）

| 偏差                                                                                                       | 原因                                                                                                                                                         |
| ---------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 模板改为「产物已在 OBS」模式：不 checkout、不构建、无 token（2026-12-08 用户口径）                         | 统一 CI 仓只做「下载 → 扫描 → 上报」；100 仓不重复构建，也避免跨仓 token 需求；矩阵只留 `repository` / `artifact-url` / `artifact-file`                      |
| `repository` 缺省从「目标仓 `git remote` 推断」改为「工作流所在仓地址」（2026-12-09；2026-12-10 措辞泛化） | 产物模式不 checkout，扫描根 `.git` 本就指 CI 仓；原推断在统一 CI 仓形态下不可达且语义含糊                                                                    |
| 协议白名单由 https/ssh/http 收窄为 https/ssh（2026-12-09 复审）                                            | 用户确认 GitCode 未提供 http 克隆入口，为统一端口规则而兼容 http 属过度设计；http 明文与不可达链接由入口拒绝，回显经脱敏（剥离 userinfo / query / fragment） |
| 端口规则简化：https 保留显式端口，ssh 系丢弃端口                                                           | 避免把「脚本形态远程」原样拼成不可达链接                                                                                                                     |
| `gitUrl` 统一归一为 `https://<host>/<owner>/<name>.git`                                                    | 后端 `repo_info` 以 `.git` 结尾登记、sec-option 按 `git_url` 精确等值；缺后缀会「上报成功但列表查不到」                                                      |
| 位策略按版本绑定（2026-12-09 用户口径，design §8.3）                                                       | 扫描输出与被扫版本天然绑定：扫 vX 就用 vX 的位数/编译选项策略，矩阵每格自带策略，不跨版本合并、不做并集或去重                                                |
| 归因派生抽为 `src/utils/repository.js` 纯函数                                                              | 插件仓增量行覆盖率门槛 100%，入口主流程由 E2E 覆盖；纯函数边界可直接单测，行为契约不变                                                                       |

## 4. 遗留与待办

| 项                                         | 状态     | 说明                                                                                                      |
| ------------------------------------------ | -------- | --------------------------------------------------------------------------------------------------------- |
| 业务 PR #51 合入                           | 已完成   | 2026-12-10 合入 `ab09229`；命名收尾由 PR #52（`06c8139`）承载                                             |
| v1.0.4 tag / 插件市场发布                  | 待授权   | `action.yml` 已升 1.0.4，远端最新 tag 仍为 `v1.0.3`；Phase 4.5 发布动作须用户单独授权                     |
| 一仓多产物 `$ATOMGIT_OUTPUT` 多行写法      | 未验证   | tasks 4.4；平台是否支持多行 step output 分隔符未单独实证，平台不支持时按方案变更评估 `artifact-glob` 备选 |
| 存量单仓 nightly 回归（`repository` 缺省） | 未执行   | tasks 4.3；缺省归因已由 run `c1c19213` 与单测覆盖，存量 nightly 未单独触发                                |
| GitHub 侧 E2E                              | 历史结论 | tasks 4.2 已于 2026-12-07 以 `uses: ./.scoa` 本地引用验证；scoa 无公开 GitHub action 仓                   |
| tag / commitId 扫描与 checkout `path`      | 不适用   | tasks 4.5；产物模式不 checkout，模板无 `ref` / `path` 字段，随姊妹变更结论保留、本仓不落地                |
| 自进化候选池                               | 已记录   | 见 §5                                                                                                     |

## 5. 经验沉淀（候选池条目）

1. **「缺省即推断」在多仓场景要重新审视**：插件缺省值必须与调用形态匹配——产物模式不 checkout，任何基于工作目录 `git remote` 的推断都会指向 CI 仓，显式输入才是归因唯一可靠来源。
2. **协议白名单不要为「规则统一」扩大攻击/误导面**：为统一端口处理而纳入 http，会引入明文与不可达链接；用户实际只用 https/ssh 时，直接拒绝更安全。
3. **上报链接必须与后端登记形态逐字一致**：`repo_info` 以 `.git` 结尾登记，归一化缺失会造成「上报成功但列表查不到」的静默故障，必须以 BETA 库行核验收尾。
4. **位数/编译选项策略按版本绑定**：扫描结论天然绑定版本，矩阵每格自带策略，不做跨版本并集或去重；策略配置正确即报告可修复，不存在跨版本的「不可修复」推导。

## 6. v2 语义说明

本归档对应 **v2 形态**（2026-12-09 用户口径）：`repository` 可选、缺省归工作流所在仓、协议白名单 https/ssh、位策略按版本绑定。design.md 初版的「缺省按目标仓 `git remote` 推断」「http 兼容」等内容已在 §8 中标注为历史结论，不再作为线上交付语义；后续以 design.md §1.2 / §2.2 / §8 为准。

## 7. 增量归档（2026-12-10）：归因口径措辞泛化 + 兼容性核正

### 7.1 本次增量

| 项                   | 内容                                                                                                                                                                                                                                                                                   |
| -------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 语义定义（用户口径） | 缺省归因对象 = **工作流所在仓**（本次运行所属仓）；「统一 CI 仓」只是其中一种形态，不是需求定义本身                                                                                                                                                                                    |
| 代码收尾             | `refactor(sec-option): generalize default attribution to workflow repo`（`06c8139`）= 原 `ce656f2` cherry-pick 到 `ab09229` 之上；`resolveCiRepositoryUrl` / `resolveCiHost` → `resolveWorkflowRepositoryUrl` / `resolveWorkflowHost`，缺省日志 / `action.yml` / README 同步；行为不变 |
| 交付 PR              | 新增 PR #52（基于 !51 合入后 master `ab09229`）；!51 已合入（`ab09229 !51 merge feat-multi-repo-scan into master`），`ce656f2` 未随 !51 进入 master，由 #52 承载                                                                                                                       |
| 描述核正             | PR #51、issue #78、cma issue #89 正文同步：兼容性表格由「行为变更」核正为「取值不变（常规单仓）/ 反例写法修正」；验收标准补「单仓 = 工作流所在仓即被扫目标仓」边界                                                                                                                     |
| 验证                 | `node --test` 18/18（`repository.test.js` 10/10）；pre-commit 全 Passed；E2E 证据仍在 `ab09229` 上取得（命名前后行为一致，未因命名重跑）                                                                                                                                               |

### 7.2 兼容性结论（核正后）

- **常规单仓（工作流所在仓 = 被扫目标仓）**：升级 v1.0.4 后上报 `gitUrl` 与 v1.0.3 一致，零改动可用。
- **反例写法（目标仓被 checkout 到工作区根 `./`）**：v1.0.3 误归目标仓 → v1.0.4 归工作流所在仓，属修正；release notes 需明示。
- **纯产物无 checkout**：v1.0.3 无 `git remote` 时仅 `core.warning`、以空 `gitUrl` 继续（job 不失败，上报可能被后端拒绝、列表查不到数据），v1.0.4 起按工作流所在仓正常归因；该场景未做实测（未运行 v1.0.3 纯产物 E2E），不得引用为「升级前失败」；BETA 库 `sec_option_scan_record` 338 行全部 https + `.git`、空 `git_url` 0 行，无存量 ssh 形态回退风险。
