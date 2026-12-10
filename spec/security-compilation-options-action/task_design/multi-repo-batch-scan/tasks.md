# tasks：多仓批量并发安全编译选项扫描（multi-repo-batch-scan）

> 分支：`feat-multi-repo-scan`（基于 `upstream/master` @ 4c6289b 创建，当前在 bump-version-v1.0.3 旧分支上，须先切出）；remote 已规范化（0.1 已完成）
> 目标版本：v1.0.4

## 0. 前置（P2 编码开始前）

- [x] 0.1 remote 规范化（用户已批准，2026-12-03 执行完毕）：`origin`=个人 fork（唯一可写）、`upstream`=主仓（push=no_push_allowed）
- [x] 0.2 `git fetch` 最新主仓 master（远端 4c6289b，本地分支旧）→ 基于 `upstream/master` 建分支 `feat-multi-repo-scan`，推个人 fork（2026-12-07 已推送，HEAD 683d4cf）

## 1. 插件改造（security-compilation-options-action）

- [x] 1.1 `action.yml`：新增 `repository` 可选输入（**命名对齐 checkout，2026-12-07 五点修订**；默认空，description 写明两形态（完整 URL / owner/name 短写）与缺省推断语义）；版本 1.0.3 → 1.0.4
- [x] 1.2 `src/index.js`：`gitUrl = getInput('repository') ?（完整 URL 归一化 / 短写拼 host）（凭证清洗）: git remote 推断链`（保留既有凭证清洗）；更新「统一使用工作流所在代码仓」过时注释。落地时将归因派生抽为 `src/utils/repository.js` 纯函数（覆盖率门禁需要，见 design §3 修订）
- [x] 1.3 `README.md`：输入表新增 `repository`；新增「场景四：统一 CI 仓多仓批量扫描（可选）」（~~build-cmd matrix 模板、artifact-pattern~~ → 2026-12-08 由 §6.1 重写为产物模式：repository / artifact-url / artifact-file）

## 2. 统一 CI 仓资产（~~按平台各用最优形态，本变更补 scoa 模板片段，随姊妹变更 examples/ 交付~~ → 2026-12-08 不适用：模板不构建、不 checkout，改为每仓「repository + artifact-url + artifact-file」，见 §6.1）

- [x] 2.1 ~~双平台 scoa 模板片段：GitCode 静态 include 条目（`repository`=完整 `.git` URL / `ref` / `build-cmd` / `artifact-pattern`）…产物 find 步骤 → step output → 插件引用；path 缺省不写~~（2026-12-08 撤销，产物模式见 §6.1）
- [x] 2.2 ~~`repos.json` 字段语义：`build-cmd`/`artifact-pattern`~~（2026-12-08 撤销：字段为 repository / artifact-url / artifact-file）
- [x] 2.3 ~~build-cmd 转义防错位~~（2026-12-08 撤销：模板不含 run: 类构建命令）

## 3. 测试（P3，推送前置）

- [x] 3.1 单测：repository 覆盖优先级（完整 URL / 短写两形态）/ 缺省回归（checkout 落 ./ 推断即目标仓）/ 凭证剥离（多 @、scp、query/fragment）/ 协议白名单
- [x] 3.2 增量行覆盖率 ≥100%（`node --test --experimental-test-coverage --test-coverage-include="src/utils/repository.js"`：行 100%、分支 93.75%、函数 100%）
- [x] 3.3 `npm run build` 重建 dist + `node dist/index.js` 本地模拟 CI（fixture ELF 产物 + INPUT_REPOSITORY 两形态）
- [x] 3.4 pre-commit 全部 Passed
- [x] 3.5 本地预检视收敛（2026-12-07：2 个只读子代理 × 5 轮，末轮双方均「未发现新增问题，检视收敛」；修复项见提交 54a2608 / 02deba7 / 8652ff4 / 683d4cf）

## 4. E2E 双平台联调（推送后）

- [x] 4.1 security-scan-test：multi-repo-sec-option-scan.yml（**静态 include 形态**，`repository` 完整 URL 直存、path 缺省，2 个真实产物仓，插件 `repository` 缺省走推断）→ dispatch → 逐 job 上报核对通过（最终 dist 683d4cf，run `2a9c5ca80ae84ad794e736f5be89d77b`（run #5，COMPLETED）：scoa gitUrl `https://gitcode.com/openlibing/security-compilation-options-action.git` / recordId 2129934144115970048；metrics gitUrl `https://gitcode.com/openlibing/code-metrics-action.git` / recordId 2129934126931906560）。openlibing-cicd 条目因私有 Maven 401（既有 nightly 同因失败）移出矩阵
- [x] 4.2 GitHub openlibing-metrics-test：**动态形态**（repos.json + setup + fromJSON）分支 push 触发，同口径核对通过（run 47829872102 第 3 次尝试，最终 dist 683d4cf，三形态均上报成功：short → `https://github.com/openlibing-test/code-metrics-action` / recordId 2129934134037057536；full → `https://github.com/openlibing-test/openlibing-metrics-test.git` / recordId 2129934122586607616；infer → `.../openlibing-metrics-test` / recordId 2129934122662105088）。scoa 无公开 GitHub action 仓，故插件源码 clone 后本地引用 `uses: ./.scoa`
- [ ] 4.3 存量单仓工作流回归（repository 缺省跑一次既有 nightly）——2026-12-10：未单独触发；缺省归因已由 E2E run `c1c19213` 与单测覆盖（见 archive §4）
- [ ] 4.4 一仓多产物链路验证：GitCode `$ATOMGIT_OUTPUT` 多行 step output 分隔符写法实证；平台不支持则评估插件侧 `artifact-glob` 输入补充方案（届时按方案变更流程补评审）——2026-12-10：未验证，记为遗留（见 archive §4）
- [x] 4.5 tag/commitId 扫描与 GitCode checkout `path` 缺省落点：随姊妹变更 tasks 6.4-6.6 用例 ①-④ 结论同步——**不适用**：2026-12-08 产物模式定稿后模板不 checkout，无 `ref` / `path` 字段

## 5. 收尾（P4/P5）

- [x] 5.1 业务 PR（6 步闸门证据 + 关联 Issue）：[PR #51](https://gitcode.com/openlibing/security-compilation-options-action/merge_requests/51)（base master ← fork `feat-multi-repo-scan`，17 commits / 8 files，`ai-assisted` 已追加，`Refs #78`，正文过 secret_scan 且 `view --json` 无乱码）
- [ ] 5.2 版本 tag v1.0.4 与 dist 发布（**须用户单独授权**）——2026-12-10：`action.yml` 已升 1.0.4，远端最新 tag 仍为 `v1.0.3`
- [x] 5.3 spec 增量归档 docs PR；ai_memory.md 沉淀——2026-12-10：交付归档（本目录 `self-test.md` + `archive.md` + `tasks.md` 增量），PR https://gitcode.com/openlibing/openlibing-docs/pull/1543（分支 `spec-security-compilation-options-action-multi-repo-batch-scan-archive`）

## 6. 2026-12-08 修订：统一 CI 仓场景改为「产物已在 OBS」（用户口径）

- [x] 6.1 README 场景四整段重写：矩阵只保留 `repository` / `artifact-url` / `artifact-file` 三字段；步骤为「curl 下载 → 插件扫描上报」；删除 checkout、`build-cmd`、`artifact-pattern`、token 示例与 GitHub 相关表述（用户明确要求：新增示例不提 token 和 github）
- [x] 6.2 代码微调：`repository` 非空时跳过 `git remote get-url origin` 探测（产物扫描 job 不 checkout，避免无意义失败告警）；其余逻辑不动；`npm test` 15/15、dist 已重建
- [x] 6.3 spec 同步：`security-compilation-options-action-workflow.yml` 与 supplement 模板改为产物模式；`design.md` §2.3 流程图/模板要点、§1.3 决策表、§5 性能、§7 风险行按修订更新（保留历史结论并标注不适用）
- [x] 6.4 E2E（security-scan-test `multi-repo-sec-option-artifact.yml`）：每格用 runner 自带 ELF 打包模拟 OBS 产物；无 checkout、无构建；2 仓矩阵按 `repository` 归因上报（run #2 `33d598d121a84d76b7e706f95adfe610`、run #3 `5cfe2efa84f84fc99273f84c9e472031`，两 job 均 COMPLETED；recordId 2130200336915369984 / 2130200324584116224，git 告警在 run #3 消失）
- [ ] 6.5 发布：README 示例版本引用随 PR 合入后切正式 tag（沿用 5.2，待用户授权）——2026-12-10：未执行，随 5.2 一并待授权
