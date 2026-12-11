# 硬编码 URL 扫描插件 — 实现任务清单

## 前置

- [x] 用户签核本 6 文件评审材料（P1 门禁）
- [x] 建仓 `sky140/hardcoded-url-scan-action`（C77 前置资源：用户名、token 可用、仓库名未占用）

## Phase 2 开发

- [x] `gitcode repo create sky140/hardcoded-url-scan-action --public` 并 clone 到 `repos/`
- [x] `action.yml`：name / description / inputs（scan-dirs、exclude-patterns、allowlist、severity-threshold、report-file）/ `runs.using: node16` / `runs.main: dist/index.js`
- [x] `package.json`：name、version `0.1.0`、`engines.node >= 16`、零 dependencies、devDependency `@vercel/ncc`、scripts `test` / `build`
- [x] `src/index.js`：自包含扫描器（函数模块见 design.md）
- [x] `test/url-scan.test.js`：纯函数、契约、端到端三态、fs 失败分支、CLI spawn、dist 兼容
- [x] 本地验证：`npm ci` → `npm test`（39/39）→ fixture 冒烟 → `npm run build` → `node -c dist/index.js`
- [x] 增量覆盖率实测 100%（C64，`-action` 仓）
- [x] `.gitcode/workflows/self-test.yml`：插件仓自测
- [x] commit + push

## Phase 3 测试（C58：先询问用户）

- [x] 询问用户是否测试，用户选择「完整 P3 端到端」
- [x] 三类必测（C59）：纯函数 / 契约 / 产物兼容（node16 加载 dist）
- [x] 端到端（C60）：`openlibing-cicd-test` 自测分支，公共执行机 + 自定义执行机跑通，run #4 全绿
- [x] 退出码实测：`pass=0 blocked=1 skipped=2 error=3`
- [x] 私仓场景：私仓 × 公共执行机通过；私仓 × 自定义执行机因执行机未接单未覆盖（环境限制，已记录）
- [x] 双平台回归（C46）：GitCode 自测 + 本地验证；GitHub 侧代码级适配（ATOMGIT_* 优先回退 GITHUB_*），无 GitHub 凭据未做真机回归
- [x] 联调期临时配置还原（C63）：自测 workflow 仅在自测分支，未进组织仓主干

## Phase 4 发布

- [x] 出「发布结论」：目标版本 0.1.0、SemVer 依据、tag 清单（`v0.1.0` + 浮标 `v0`）
- [x] 用户授权（C78）后：PR #1 合入 main、推送附注 tag `v0.1.0` 与浮标 `v0`
- [x] 发布后核对（C67）：`openlibing-cicd-test` run #5 用 `@v0.1.0` 跑正向用例，两 job 全 COMPLETED；同时以 `v0.1.0` tag 克隆 dist 断言 0/1/2/3
- [x] 回滚预案：浮标可前移；版本 tag 不移动，回滚发补丁版

## Phase 5 交付

- [x] `README.md`：输入参数表 / 输出参数表 / 匹配语义 / 退出码 / 使用示例（C24 / C68）
- [x] `design-review.html` 串讲材料（与 design.md 一致）
- [x] docs 归档 docs PR：https://gitcode.com/openlibing/openlibing-docs/merge_requests/1512（已提交，待评审合入）
- [x] ai_memory 沉淀（随 docs PR #1512 提交）
- [x] 交付条款逐条核销（C11、C24、C68-C78）

## 评审整改（docs PR #1512 检视意见：report-file 自扫描幂等性）

- [x] supplement 内嵌实现：`walk` 把 `report-file` 解析后的绝对路径（`ctx.reportAbs`）作为隐式排除项，与 `.git` / `node_modules` 同级；supplement 演示连跑两轮并断言 stdout 与退出码一致
- [x] 文档同步确定性口径：design.md（排除语义第 6 条 / 关键决策「报告自排除」/ 风险行改已缓解 / 验证计划第 7 条幂等用例）、design-review.html（exclude 语义与关键决策点）、proposal.md（输入参数表与验收项）
- [x] 本地验证：内嵌扫描器同 fixture（`report-file` 落在 `scan-dirs "."` 内）连续运行两次，`total-findings` 与退出码完全一致
- [ ] 插件仓 `src/index.js` 同步隐式排除，`test/url-scan.test.js` 增补「报告位于扫描目录内 → 第二轮 findings 不增长」用例（挂账 v0.1.1，与 hasOwnProperty 守卫、outputs 声明同批）
- [ ] 组织仓迁移（讨论 2bbf41d7，2026-12-11 决策方案 A）：`openlibing/hardcoded-url-scan-action` 建仓暂受组织权限阻塞（`sky140` 组织角色 `customized`，API/CLI 均 422 Forbidden）；迁入准备已在插件仓本地 commit（组织治理文件 4 件 + README uses 切换 + pre-commit 全量验证），待建仓后推送全量历史与 `v0.1.0` / `v0` tag，并按 `gitcode-repo-create` 规范应用治理配置、同步归档 `uses:` 与跨仓影响表（细节见 design.md「仓归属迁入说明」）

## 交付记录

| 项                   | 结果                                                                                       |
| -------------------- | ------------------------------------------------------------------------------------------ |
| 业务 Issue           | https://gitcode.com/sky140/hardcoded-url-scan-action/issues/1                              |
| 业务 PR              | https://gitcode.com/sky140/hardcoded-url-scan-action/pulls/1（已合入，标签 `ai-assisted`） |
| 发布 tag             | `v0.1.0`（附注）+ `v0`（浮标）                                                             |
| 自测 run（分支引用） | openlibing-test/openlibing-cicd-test run #4，全绿                                          |
| 自测 run（tag 引用） | openlibing-test/openlibing-cicd-test run #5，全绿（C67）                                   |
| docs 归档 PR         | https://gitcode.com/openlibing/openlibing-docs/merge_requests/1512（已提交，待评审合入）   |
| 已知限制             | 私仓 × 自定义执行机（执行机未接单）、GitHub 真机回归（无仓/凭据）                          |
