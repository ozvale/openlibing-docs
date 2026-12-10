# 需求开发自验证 — 【openLiBing】openlibing插件支持CI仓配置运行（security-compilation-options-action）

> **模板版本**: v3.10-local（随 `openlibing-local-env` skill 提供）
> 变更：multi-repo-batch-scan（security-compilation-options-action v1.0.3 → v1.0.4）
> 本文档为 Phase 5 交付归档版（执行留证已回填），随增量 docs PR 入库。

> 团队：openLiBing 插件 | 月度：202612 | 版本发布日期：待授权（v1.0.4） | issue 编号：78（openlibing/security-compilation-options-action；姊妹变更共用 https://gitcode.com/openlibing/code-metrics-action/issues/89 的 FE 锚点） | issue 标题：【openLiBing】openlibing插件支持CI仓配置运行

---

## 5. 需求开发自验证

| 字段       | 内容                                                                                                                                                                                                                                                                                                               |
| ---------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 自验证日期 | 2026-12-07 ~ 2026-12-10                                                                                                                                                                                                                                                                                            |
| 开发人员   | yanzhaohong（AI 辅助）                                                                                                                                                                                                                                                                                             |
| 验证环境   | 本地 Windows：ncc 重建 dist + `INPUT_REPOSITORY` 等环境变量 `node dist/index.js` 模拟 CI（fixture ELF 产物）；E2E：GitCode `openlibing-test/security-scan-test`（`multi-repo-sec-option-artifact.yml` dispatch）+ GitHub `openlibing-test/openlibing-metrics-test`（`uses: ./.scoa`）；数据核验：BETA 只读库上报行 |
| 代码分支   | `feat-multi-repo-scan` @ `19895f8`（目标 `master`，PR #51）                                                                                                                                                                                                                                                        |

### 5.1 自验证范围

> 对应 proposal.md 验收标准与边界用例；结果列为最终结论。

| 需求功能点                                                             | 自验证结果 | 说明与证据                                                                                                                                                                                                                                              |
| ---------------------------------------------------------------------- | ---------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1. 缺省回归：`repository` 缺省时行为稳定（上报工作流所在仓地址）       | 部分通过   | 新语义已验：单测缺省用例 18/18；E2E run `c1c19213`（平台版本 `ab09229`）两条上报 `gitUrl` 均为工作流所在仓（此场景下为 CI 仓 `https://gitcode.com/openlibing-test/security-scan-test.git`）。存量单仓工作流（checkout 落 `./`）未执行回归，见 4.3 / 5.3 |
| 2. 归因：`repository` 非空时 payload `gitUrl` = 目标仓真实值           | 通过       | E2E run `33d598d1` / `5cfe2efa` 两个 job COMPLETED，上报行 `git_url` 为目标仓；BETA 只读库核验 `git_url` / `package_name` / `run_number` 正确                                                                                                           |
| 3. 多产物保留：`artifact-path` 多行时逐包独立结果、逐 key 累加概览不变 | 未验证     | 既有能力，本次未改动；`test/` 4 个文件无多产物用例、E2E 每仓仅 1 个产物，未实测多行 `artifact-path` 的逐包 payload 与概览累加                                                                                                                           |
| 4. 并发与可读：矩阵逐仓 job、`fail-fast: false`、job 名可定位仓库      | 通过       | `multi-repo-sec-option-artifact.yml` 2 仓矩阵并发跑，两 job 均 COMPLETED；网页 job 名拼矩阵值即仓名                                                                                                                                                     |
| 5. 一仓多产物链路：`$ATOMGIT_OUTPUT` 多行 step output 分隔符写法       | 未验证     | 平台多行 output 分隔符未单独实证；单产物多仓主路径不受影响，平台不支持时按方案变更评估 `artifact-glob`                                                                                                                                                  |
| 6. 边界：`repository` 含内嵌凭证 / 非法协议时被剥离或拒绝              | 通过       | 单测覆盖多 `@`、scp 形态的 userinfo 剥离；query/fragment 不属于仓库标识：入口校验拒绝（fail-fast），回显经 `sanitizeRepositoryEcho` 脱敏后再输出，不把凭证带入日志；`http` / `git` / `git+https` 入口拒绝并回显脱敏值                                   |
| 7. 构建命令渲染                                                        | 不适用     | 2026-12-08 产物模式定稿：模板不构建、不 checkout，无 `build-cmd` 类输入                                                                                                                                                                                 |

### 5.2 自验证执行情况

- 自验用例：7 条（通过 3 / 部分通过 1 / 未验证 2 / 不适用 1）
- 单元测试：`node --test` **18/18** 通过（2026-12-10，HEAD `19895f8`）
- 覆盖率：`npx c8 node --test` → `repository.js` 行 **100%** / 分支 96.82% / 函数 100%；`sanitize.js` 行 96.72%
- 构建一致性：`npm run package` 重建 `dist/index.js`（2,029,925 bytes），src 与 dist 一致
- pre-commit：全部 Passed（gitleaks / detect-private-key / trailing-whitespace 等）
- 接口自测：不涉及后端 HTTP 接口改动（插件经 APIG 上报既有接口，payload 契约不变）；替代验证 = E2E 流水线上报成功 + BETA 库行核对

#### 5.2.1 A 部分：纯后端多服务联调

**本次不涉及**。判断依据：本变更不触及任何后端服务代码（cicd/gateway/framework/common 均无改动，requirement-design-check 已核对）；插件上报接口与 payload 契约不变。替代链路：本地 `node dist` 模拟 → E2E 流水线 → BETA 只读库核对上报行（`gitUrl` 归因）。

#### 5.2.2 B 部分：前后端联调

**本次不涉及**。判断依据：无 Controller/DTO/接口路径/页面字段改动（插件仓 + workflow 配置类变更，接口变动检测结论=无接口变更）。

### 5.3 自验证结论

**提测结论**：达到提测标准。主路径（多仓逐仓并发、显式归因、缺省归工作流所在仓）均有单测与 E2E 双证据（E2E 在 `ab09229` 上执行；命名收尾提交 `06c8139` 经 PR #52 合入，行为不变）。**三项未完成**：① 多行 `artifact-path` 的逐包结果与概览累加未实测（`test/` 无用例、E2E 每仓单产物）；② 一仓多产物的 `$ATOMGIT_OUTPUT` 多行写法未实证（平台用法边界）；③ 存量单仓工作流回归（`repository` 缺省跑一次既有 nightly，tasks.md 4.3）未执行——均不改变本次交付语义，回归后如发现差异按方案变更流程处理。

- 遗留风险：一仓多产物多行 output 平台写法未实证（已评估 `artifact-glob` 备选）；`repository` 短写跨域名场景依赖 CI 仓 host，跨域名须显式完整 URL（design §2.2 已写明）
- 移交测试注意事项：统一 CI 仓模式为可选能力，openlibing 社区仓保持单仓模式不迁移；测试环境用 `security-scan-test` / `openlibing-metrics-test`；产物由各目标仓流水线产出，产物链接鉴权由下载步骤自行带入（不要把产物桶设为公开读）；位策略按版本绑定、不跨版本复用（design §8.3）
