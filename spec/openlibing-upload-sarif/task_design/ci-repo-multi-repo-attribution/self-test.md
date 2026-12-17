# self-test：统一 CI 仓多仓批量上传 SARIF（ci-repo-multi-repo-attribution）

- 被测版本：`upload-sarif-action` **v1.0.3**，已合入 main `894e6af`（`!40`）；`v1.0.3` tag 已发布（附注 tag 指向 `894e6af`）；当前主仓版本 `1.1.0`（tag `v1.1.0` 指向 `2aa4da9`），多仓模式 README 口径为 `v1.1.0+`
- 测试仓：`openlibing-test/security-scan-test`（main `dda2f03`，新增全量场景 workflow `sarif-full-scenario.yml`）
- 被测插件引用：`openlibing/upload-sarif-action@main`（测试时 `v1.0.3` tag 尚未发布，`@main` 固定到 `894e6af`；现 `v1.0.3` tag 已发布并指向同一提交）
- 测试时间：2026-12-11（两轮：10:42 / 10:48）
- 运行入口：测试仓「流水线 → sarif-full-scenario → 运行」（`workflow_dispatch`）

## 一、功能契约（本轮最终口径）

| 维度           | 口径                                                                                                                                                                                          |
| -------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `repository`   | 完整 `.git` URL 或 `owner/name` 短写；短写按扫描根 remote 的 host 拼完整 URL                                                                                                                  |
| `ref`          | **只接受分支名**（与 `code-metrics-action` v1.0.7 对齐）：有目标仓工作副本时要求本地 `refs/heads/*` 或 `refs/remotes/<remote>/*` 可见；无工作副本（产物模式 / 无 `.git`）时按声明值上报并告警 |
| 40 位 commitId | 所有身份下**跳过上报**：`result=skipped`，不上传 OBS、不回调                                                                                                                                  |
| `commitId`     | `target` 取扫描根 HEAD；其余取平台触发 sha                                                                                                                                                    |
| 失败语义       | `repository` 形态非法 / `path` 越界或不存在 → `[ERROR]` + `result=failed` + 退出码 1                                                                                                          |
| 跳过语义       | `result=skipped`，流水线不失败；日志给 WARN 与修复建议                                                                                                                                        |

## 二、用例与结论（19 个场景）

E2E 由测试仓 `sarif-full-scenario` 覆盖，每个场景末尾断言 `steps.upload.outputs.result` 等于期望值。

| ID  | 场景                                      | 期望                        | 结论                                                                                                                                      |
| --- | ----------------------------------------- | --------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| T1  | 三输入全缺省（单仓 platform）             | success                     | ✅                                                                                                                                        |
| T2  | 仅 `path=./`                              | success                     | ✅                                                                                                                                        |
| T3  | 子目录扫描根 `path=subdir`                | success                     | ✅                                                                                                                                        |
| T4  | 源码模式：完整 URL + `ref=main`（target） | success                     | ✅                                                                                                                                        |
| T5  | 源码模式：`owner/name` 短写 + `ref=main`  | success                     | ✅（E2E 只断言 `result=success`；短写拼 host 由单测 `test/repository.test.js` 的 `resolveGitUrl` 用例覆盖，E2E 未直接核验回调 `repoUrl`） |
| T7  | `ref` 为 tag（有工作副本）                | skipped                     | ✅                                                                                                                                        |
| T8  | `ref` 为 40 位 commitId（有工作副本）     | skipped                     | ✅                                                                                                                                        |
| T9  | `ref` 含非法字符 `bad-ref~1`              | success（回落平台分支）     | ✅                                                                                                                                        |
| T10 | detached HEAD + 缺省 `ref`                | success（回落平台分支）     | ✅                                                                                                                                        |
| T11 | 产物模式（other）+ 声明分支名             | success（按声明值上报）     | ✅                                                                                                                                        |
| T12 | 产物模式 + 缺省 `ref`                     | success（取平台分支并告警） | ✅                                                                                                                                        |
| T13 | 产物模式 + 40 位 commitId                 | skipped                     | ✅                                                                                                                                        |
| T14 | 无 `.git`（none）+ 声明分支名             | success（按声明值上报）     | ✅                                                                                                                                        |
| T15 | 无 `.git` + 40 位 commitId                | skipped                     | ✅                                                                                                                                        |
| T16 | `repository: not-a-repo`                  | failed（退出码 1）          | ✅                                                                                                                                        |
| T17 | `path: ../outside`                        | failed（退出码 1）          | ✅                                                                                                                                        |
| T18 | `sarif_file` 目录模式（2 个文件）         | success                     | ✅                                                                                                                                        |
| T19 | `report_file`（CodeArts Markdown）        | success                     | ✅                                                                                                                                        |
| T20 | 任务 URL 解析失败 + `sarif_file`          | success（不回显原始地址）   | ✅                                                                                                                                        |

> T6「同名仓不同 owner」由既有 `e2e-sarif-multi.yml`（S06 同名仓隔离）覆盖，本 workflow 不重复。

## 三、执行结论

- **10 个 job 中，除 `fail-cases`（T16/T17 为预期失败）外全部通过**；`fail-cases` 的失败是设计内结果（断言 `steps.upload.outcome == failure` 成立）。
- 插件侧断言全部命中；单元测试与覆盖率见下：

| 项           | 结果                                        |
| ------------ | ------------------------------------------- |
| 单测         | 186 tests / 184 pass / 0 fail / 2 skipped   |
| 增量行覆盖率 | 823 / 823 = 100%（Action 插件仓门槛 100%）  |
| pre-commit   | 全部 Passed（eslint / gitleaks / prettier） |

## 四、关键日志证据

T16（预期失败）：

```text
===== [3] 收集并生成 SARIF =====
[ERROR] 归因参数校验失败: repository 仅支持完整 git URL 或 owner/name 短写，实际输入: not-a-repo
[OUTPUT] result=failed
```

T17（预期失败）：

```text
===== [3] 收集并生成 SARIF =====
[ERROR] 归因参数校验失败: path 目录不存在或不可访问: ../outside
[OUTPUT] result=failed
```

T5（短写拼 host，**E2E 只断言 result=success，未直接核验回调 repoUrl**）：

```text
[repo] repository=openlibing-test/security-scan-test ref=main path=./ 模式=多仓（扫描根身份：target）
```

> `[repo]` 打印的是**原始输入**（经 `describeRepoRef` 脱敏；短写仍为短写），不是拼好的完整 URL。短写按扫描根 host 拼完整 URL 已由单测 `test/repository.test.js` 的 `resolveGitUrl owner/name 短写按扫描根 host 拼完整 URL` 覆盖；回调 payload 的 `repoUrl` 未在 E2E 中直接核验，不能据 `[repo]` 日志判定该项闭环。

T11（产物模式，注意 `other`）：

```text
[repo] repository=https://gitcode.com/z_awei/test04.git ref=main path=./ 模式=多仓（扫描根身份：other）
[WARN] ref=main 无目标仓工作副本（扫描根身份：other），无法本地校验是否为分支，按声明值上报；如为 tag 请改填分支名
```

## 五、过程中修复的问题（本轮新增）

| 问题                   | 现象                                                                                           | 修复                                                                                                                                                 |
| ---------------------- | ---------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ref` 口径与姊妹仓相反 | `tag/commitId → 所属分支` 与 `code-metrics-action` v1.0.7「只接受分支名」冲突                  | 删除 `branchResolver.js`，改为只接受本地可见分支名；有工作副本时 tag / 未知 ref → `skipped`，40 位 commitId 一律跳过；无工作副本时按声明值上报并告警 |
| 产物模式被误伤         | 产物模式无目标仓副本，一律判非分支 → 全部跳过上报                                              | 无工作副本时按声明值上报并告警；40 位 commitId 仍跳过                                                                                                |
| 归因参数非法无失败信号 | `resolveAttribution` 抛错直接冒到入口，消费方拿不到 `result`                                   | `try/catch` → `[ERROR]` + `result=failed` + 退出码 1                                                                                                 |
| 平台校验限制           | workflow 的 `if` 不支持 `matrix`；step name 不允许 `+`/`=`；`checkout.repository` 只吃完整 URL | 去掉 `if`、拆 job、规范命名、checkout 与插件输入分离                                                                                                 |

## 六、遗留

- GitHub 侧 E2E（动态矩阵）未执行，需 GitHub 凭据；口径与 GitCode 一致，风险低。
- 版本状态：`v1.0.3` tag 已发布（附注 tag 指向 `894e6af`）；业务仓后续将版本号升至 `1.1.0`（`v1.1.0` tag 指向 `2aa4da9`），多仓模式 README 对外口径为 `v1.1.0+`；`v1.0.3` 与 `v1.1.0` 的多仓归因实现代码相同。
- 测试仓临时分支 `e2e-sarif-full-scenario` 与本次 workflow 内容重复，可清理。
