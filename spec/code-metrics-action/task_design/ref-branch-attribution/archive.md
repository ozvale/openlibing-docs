# archive：ref 为 tag / commitId 时归因到所属分支（交付归档）

- 目标仓：`openlibing/code-metrics-action`
- 关联 Issue：https://gitcode.com/openlibing/code-metrics-action/issues/89
- 业务 PR：#61（https://gitcode.com/openlibing/code-metrics-action/pulls/61），已合入
- 分支基线：`feat-multi-repo-scan`（fork `yanzhaohong/code-metrics-action`），合入 `master` 的 merge commit `ad805b8`
- 交付分支 HEAD：`fc91d54`；合入区间 `0e68ebf..fc91d54`（35 commits，16 files，+4362 −85）
- 版本：`action.yml` `version: 1.0.7`（tag 见「遗留与待办」）
- 归档日期：2026-12-08

## 1. 交付内容

| 类别     | 文件                                                         | 说明                                                                                                   |
| -------- | ------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------ |
| 新增模块 | `src/utils/branchResolver.ts`（815 行）                      | ref 安全校验、包含提交的分支查询、远程名选取、默认分支四级探测、浅克隆补历史、选取规则、分级日志       |
| 接线     | `src/main.ts`                                                | 显式 `ref` 与推断链（tag / 短 sha）统一解析；非法 `ref` 告警跳过；同源自检                             |
| 加固     | `src/utils/sanitize.ts`                                      | URL 内嵌凭证剥离（含 `%40` 密码、`git@` 保留、IP / 端口 / scoped registry 边界）、不可见字符与长度收敛 |
| 文档     | `README.md`                                                  | 新增「分支归因」段：机制、浅克隆与 refspec 理由、默认分支探测链、开销与约束、`ref` 校验口径            |
| 输入契约 | `action.yml`                                                 | `ref` 描述补充「tag / commitId 自动归因」                                                              |
| 测试     | `test/branchResolver.test.ts` + `test/sanitize.test.ts` 扩充 | 15 suites / 195 tests                                                                                  |

## 2. 验证结论

| 项             | 结论                                                                                                                                      | 证据                                                                                |
| -------------- | ----------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------- |
| 单元测试       | 15 suites / 195 tests 全通过                                                                                                              | `npx jest`（2026-12-08，HEAD `fc91d54`）                                            |
| 增量覆盖率     | 改动行 351/351 = **100%**（插件仓门槛 100%）                                                                                              | `branchResolver.ts` 268/268、`multiRepo.ts` 78/78、`sanitize.ts` 5/5                |
| 构建一致性     | `npm run package` 重建 `dist/index.js`（2,424,570 bytes），src 与 dist 一致                                                               | 提交内容                                                                            |
| pre-commit     | 全部 Passed（gitleaks / detect-private-key / trailing-whitespace 等）                                                                     | 各轮 commit 前执行                                                                  |
| 本地预检视     | R1–R13 收敛；R13 为纯复检轮，0 阻塞 / 0 重要 / 0 建议                                                                                     | 逐轮记录见 PR #61 描述                                                              |
| E2E（GitCode） | 4 scan job + 聚合 job 全绿：`ref=v1.0.6`→`master`（recordId `2130133658497208322`）、40 位 sha→`master`（recordId `2130133697177079810`） | `openlibing-test/security-scan-test` Actions 历史，2026-12-08                       |
| 回归           | 分支形态（`ref=master`）与 PR 事件 `branchName` 与 v1.0.7 一致                                                                            | E2E + 单测                                                                          |
| BETA 上报      | 修复后真实产物上传 BETA 两条记录 `git_url` / `package_name` / `run_number` 正确                                                           | recordId `2130211638014513152`（DrivingSDK）、`2130211628682186752`（mind-cluster） |

## 3. 实现期相对 design.md 的偏差（均已同步进 design.md）

| 偏差                                                                                                | 原因                                                                                                                                                                      |
| --------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 矩阵值直存完整 `.git` URL（不做短名 + `format()` 构造，2026-12-08 用户定稿）                        | GitCode checkout 吃完整 URL、裸 `owner/repo` fetch 失败（实测 run `1a97dd6b`）；网页 job 名拼矩阵值会带 URL——用户已知悉并接受该可读性代价，换取 checkout 与插件直传同一值 |
| 远程名不写死 `origin`，新增 `selectRemote` / `resolveBranchTip`                                     | 扫描根可能来自非 origin 的检出（fork / 多远程），写死会在这些形态下取不到候选分支                                                                                         |
| 默认分支改为惰性求值                                                                                | 分支形态（主路径）必须零网络；实测 `git init` + fetch 形态不产生 `refs/remotes/origin/HEAD`，提前探测会白等 1–2 分钟                                                      |
| 新增浅克隆 `fetch --unshallow` 补历史与 `degraded` 标志                                             | design 初版对浅克隆直接降级；实测「补一次历史」能覆盖多数 tag 场景，失败再降级并告警                                                                                      |
| `isSafeRef` 改为「放行 CJK 等可见字符、拒绝 Cc/Z/Cf/变体选择符/填充字符」，长度按 `/` 分段 255 字节 | git 本身允许中文 ref；整串 255 字节会误拒合法长 ref；不可见字符才是日志伪装的真实风险                                                                                     |
| `sanitize` 追加 URL 内嵌凭证剥离                                                                    | 复检发现 `branchName` / 日志回显可能带出 `https://user:pass@host` 凭证                                                                                                    |

## 4. 遗留与待办

| 项                          | 状态   | 说明                                                                                                                                                  |
| --------------------------- | ------ | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| GitHub 侧 E2E               | 未执行 | 补充模板（`code-metrics-action-workflow-supplement.yml`）已同步归因说明；GitHub 测试仓需在 GitHub Actions 侧手动触发，纳入后续 github-adaptation 流程 |
| 浅克隆 E2E                  | 未构造 | 单测覆盖「补历史成功 / 失败降级」两条路径；E2E 未单独建浅克隆测试仓                                                                                   |
| v1.0.7 tag 与插件市场发布   | 待执行 | `action.yml` 已升 1.0.7，远端仅到 v1.0.6；Phase 4.5 发布收尾动作                                                                                      |
| 设计归档 docs PR（Phase 2） | 未创建 | 本次 Phase 5 归档一并提交设计文件本体（主干无基线），设计归档与交付归档合并为一个 docs PR                                                             |
| 自进化候选池                | 已记录 | 本轮经验见 §5                                                                                                                                         |

## 5. 经验沉淀（候选池条目）

1. **GitCode 跨仓 checkout 必须落子目录**（`path:`），根目录留给 CI 仓自身；两者顺序敏感——先跨仓 checkout 到根再 self-checkout 会卡在「Setting up auth」。
2. **GitCode 网页 job 名由矩阵值拼接**：矩阵值直存完整 `.git` URL（checkout 与插件同值直传）；job 名带 URL 的可读性代价用户已知悉并接受（放弃短名 + `format()` 方案）。
3. **`git for-each-ref --contains` 在浅克隆下不可靠**：浅克隆只有单条历史，必须 `fetch --unshallow --no-tags --no-write-fetch-head` 后重查。
4. **默认分支探测要惰性**：分支形态是主路径，任何提前的网络探测都会拖慢每个 job。

## 6. v2 修正归档（2026-12-09，同一需求）

> **v1 作废声明**：§1–§5 为 **v1 交付归档（2026-12-08）**，其中「tag / commitId 归因到所属分支」能力已在 v2 删除，仅作历史留存；
> 当前线上交付与验证以本章（§6）为准——`ref` 只支持分支名，tag / commitId / 未知 / 非法一律「扫描照常、跳过上报」。

### 6.1 背景与决策

v1 的「tag/commitId 推断所属分支」在实现与预检视中暴露两类无法消除的问题：同一提交可属于多个分支（选取即猜测）、浅克隆下候选分支集不完整；且推断最坏需要一次 `fetch --unshallow`，与插件零网络定位冲突。用户 2026-12-09 决定：**`ref` 只接受分支名**；传 tag / commitId 时扫描照常、上报直接跳过，用 warning 告知，让用户在 workflow 输出中看到总体结果。同一需求修正，**不升级版本号**。

### 6.2 交付

| 项   | 内容                                                                                                                    |
| ---- | ----------------------------------------------------------------------------------------------------------------------- |
| PR   | https://gitcode.com/openlibing/code-metrics-action/merge_requests/62                                                    |
| 分支 | `feat-branch-ref-only`（基于 `master`）                                                                                 |
| 提交 | `ac425a3`（主体）→ `d62b8c2`（预检视修正）→ `6a2fda6`（覆盖率用例）                                                     |
| 代码 | 删除 `branchResolver.ts`（+1109 行测试）；新增 `refKind.ts`；`main.ts` / `scanner.ts` / README / action.yml / dist 同步 |
| 行为 | 分支名 → 正常上报；tag / commitId / 未知 / 非法 → 扫描照常、跳过上报、warning + 「本次未上报」摘要                      |

### 6.3 验证证据

| 项          | 结果                                                                                                                                                            |
| ----------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| tsc         | 0 错误                                                                                                                                                          |
| jest        | 15 suites / 148 tests 全绿                                                                                                                                      |
| 增量覆盖率  | 127/127 = **100%**（Action 仓阈值 100%）                                                                                                                        |
| pre-commit  | 全部 Passed（含 gitleaks）                                                                                                                                      |
| 本地预检视  | 2 轮，末轮 0 新增意见                                                                                                                                           |
| E2E GitCode | run `4455a0c1`：master recordId `2130589654411661313`；tag / commitId 两条均 warning + 未上报、无 recordId；同流水线 scoa@master recordId `2130589681896935426` |

### 6.4 遗留

| 项            | 状态   | 说明                                                                                                 |
| ------------- | ------ | ---------------------------------------------------------------------------------------------------- |
| GitHub 侧 E2E | 未执行 | 入库新增的跳过上报逻辑与平台无关，GitHub 侧走同一份 `main.ts`；与既有 github-adaptation 流程一并回归 |
| 版本 tag      | 不执行 | 用户明确本次为同一需求修正、不升版本；待后续统一发版                                                 |
