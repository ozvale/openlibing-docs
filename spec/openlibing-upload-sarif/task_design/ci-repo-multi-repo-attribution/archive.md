# archive：统一 CI 仓多仓批量上传 SARIF（ci-repo-multi-repo-attribution）

## 一、交付信息

| 项           | 内容                                                                                                                                                                       |
| ------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| FE 需求      | openlibing插件支持CI仓配置运行（Issue：https://gitcode.com/openlibing/openlibing-docs/issues/223）                                                                         |
| 业务仓 Issue | https://gitcode.com/openlibing/upload-sarif-action/issues/40                                                                                                               |
| 业务仓 PR    | https://gitcode.com/openlibing/upload-sarif-action/merge_requests/40（**已合入**，合并提交 `894e6af`）                                                                     |
| 版本         | `upload-sarif-action` 1.0.2 → **1.0.3**（多仓归因实现；tag `v1.0.3` 指向 `894e6af`）；后续主仓升至 **1.1.0**（tag `v1.1.0` 指向 `2aa4da9`，README 多仓模式口径 `v1.1.0+`） |
| 设计归档 PR  | https://gitcode.com/openlibing/openlibing-docs/merge_requests/1539                                                                                                         |
| 交付归档 PR  | 本 PR                                                                                                                                                                      |
| 交付日期     | 2026-12-11                                                                                                                                                                 |

## 二、最终实现要点

- 新增 3 个可选输入 `repository` / `ref` / `path`（命名对齐 `actions/checkout`），三输入全缺省且判为单仓时与 v1.0.2 逐字段一致；
- 扫描根身份四态 `target` / `platform` / `other` / `none`，决定 `branch` / `commitId` 取值与是否跳过上报；
- `ref` 只接受分支名（对齐 `code-metrics-action` v1.0.7）：有工作副本时本地校验，无工作副本时按声明值上报并告警；40 位 commitId 一律 `skipped`；`isSafeRef` 失败的非法引用告警并忽略 ref，回落平台分支继续上报；
- OBS 键 `{tool}/{repo}/{date}.{HH}/{runId}[/{owner}]/{file}`：多仓模式追加 owner 段区分同名仓，仓名段不变（满足后端 `segments[1]` 校验）；
- 日志出口统一：仓库地址 / 远端地址 / 任务 URL 先脱敏再清控制字符，无法解析的任务 URL 不回显；
- 非法 `repository` / `path` 统一 `result=failed` + 退出码 1；非法 `ref` 告警并忽略、回落平台分支继续上报。

## 三、验证结论

| 项             | 结果                                                                                                         |
| -------------- | ------------------------------------------------------------------------------------------------------------ |
| 单测           | 186 tests / 184 pass / 0 fail / 2 skipped                                                                    |
| 增量行覆盖率   | 823 / 823 = 100%（Action 插件仓门槛 100%）                                                                   |
| pre-commit     | 全部 Passed                                                                                                  |
| E2E（GitCode） | 19 个场景通过：单仓回归 3、源码模式 4、tag 1、detached HEAD 1、产物模式 3、无 `.git` 2、失败语义 2、数据源 3 |
| E2E 执行入口   | `openlibing-test/security-scan-test` → `sarif-full-scenario`（2026-12-11）                                   |
| 自测文档       | 同目录 `self-test.md`                                                                                        |

## 四、设计偏差（开发过程中确认）

| 项                  | 原设计                              | 最终实现                                                                                                                                                                         | 原因                                                                                                                              |
| ------------------- | ----------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| `ref` 语义          | tag / commitId 解析为所属分支后上报 | 只接受分支名；有工作副本时 tag / 未知 ref → `skipped`，40 位 commitId 一律跳过；无工作副本时按声明值上报并告警；非法引用（`isSafeRef` 失败）告警并忽略 ref，回落平台分支继续上报 | 与 `code-metrics-action` v1.0.7 对齐：同一提交可能属于多个分支，选哪个都是猜，且浅克隆候选不全、需 `fetch --unshallow` 违背零网络 |
| 产物模式 `ref`      | 显式 ref 一律本地解析               | 无工作副本时按声明值上报并告警                                                                                                                                                   | 产物模式无目标仓副本，无法本地校验；否则产物模式全部被跳过（失去功能）                                                            |
| `branchResolver.js` | 新增该模块                          | 已删除，新增 `refName.js`                                                                                                                                                        | 同上：不再做 tag→分支推断，归因链路零网络                                                                                         |

## 五、遗留与后续

- `v1.0.3` tag 已发布（附注 tag 指向 `894e6af`）；主仓后续版本号已升至 `1.1.0`（tag `v1.1.0` 指向 `2aa4da9`），多仓模式 README 对外口径为 `v1.1.0+`；`v1.0.3` 与 `v1.1.0` 的多仓归因实现代码相同；
- `action.yml` 运行时仍为 `node16`（上游已 EOL）；本目录契约视图已按当前主仓 `1.1.0` 的 `action.yml` 更新（运行时仍 `node16`），升级 `node20` 属业务代码变更（需同步 `action.yml` / `dist` / CI 回归），建议另开变更跟踪；
- GitHub 侧 E2E 未执行（需 GitHub 凭据），口径与 GitCode 一致；
- `upload-ut-action` 仍沿用「tag → 所属分支」旧口径，与本仓及 `code-metrics-action` 不一致，建议另开 issue 跟踪；
- 自进化候选池记录：`fadbd33faf22`（CLI 输出误判乱码）、`165457e915c3`（PR 描述与 README 重复描述契约导致反复检视）。
