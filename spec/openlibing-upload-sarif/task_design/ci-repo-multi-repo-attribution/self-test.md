# self-test：统一 CI 仓多仓批量上传 SARIF（ci-repo-multi-repo-attribution）

- 被测版本：`upload-sarif-action` v1.0.3（开发分支 `feat-multi-repo-attribution`，HEAD `be019fa`）
- 测试仓：`openlibing-test/security-scan-test`（main `402fb9b`，workflow `multi-repo-sarif-upload.yml`）
- 运行：pipelineRunId `ddaa73402088414490d31155113d3889`，2 个矩阵 job 全部 success

## 一、用例与结论

| #   | 用例                                            | 形态                                                   | 期望                                                                         | 结论                        |
| --- | ----------------------------------------------- | ------------------------------------------------------ | ---------------------------------------------------------------------------- | --------------------------- |
| 1   | 源码模式：真实仓 `upload-sarif-action@main`     | checkout 真仓 + 生成 SARIF                             | `模式=多仓`、branch=main、commitId=目标仓 HEAD、OBS 仓名=upload-sarif-action | ✅                          |
| 2   | 源码模式：真实仓 `code-metrics-action@master`   | 同上                                                   | branch=master、commitId=目标仓 HEAD、OBS 仓名=code-metrics-action            | ✅                          |
| 3   | 单仓回归（三输入缺省）                          | 单测 `run-attribution.test.js`                         | payload/OBS 与 v1.0.2 逐字段一致                                             | ✅（单测）                  |
| 4   | 产物模式（CI 仓被 checkout、目标仓无副本）      | 单测 `attribution.test.js`                             | 不取 CI 仓 HEAD/分支；commitId 回落 ref/平台                                 | ✅（单测）                  |
| 5   | tag / commitId ref 跳过上报（`result=skipped`） | 单测 `attribution.test.js` / `run-attribution.test.js` | 非分支 → `skipReport`，不上传 OBS、不回调；分支名 → 原样上报                 | ✅（单测）                  |
| 6   | GitHub 动态矩阵                                 | —                                                      | 同口径                                                                       | ⏳ 未执行（需 GitHub 凭据） |

## 二、E2E 证据（GitCode）

### job 1：`upload-sarif-action@main`

```text
[repo] repository=https://gitcode.com/openlibing/upload-sarif-action.git ref=main path=./ 模式=多仓
[obs] OBS 仓名按 repository 归因: upload-sarif-action（平台仓名 security-scan-test）
[branch] ref=main 为分支名，直接上报
[commit] commitId=545c27a23ed454b9f695dbd3120a409dc75f875a（来源：scan-root）
OBS 路径: obs://openlibing-gitcode-action/codeartscheck-results/upload-sarif-action/20261209.06/ddaa7340.../real-repo.sarif
回调响应: {"code":200,"msg":"success","data":"6b18f1ed04bc9e3282cbabbf"}
```

交叉验证（`inspect-attribution` 步）：`HEAD = 545c27a2...`、`branch = main`，与插件一致；平台上下文 `commitId=402fb9b5...`（CI 仓提交）未污染上报值。

### job 2：`code-metrics-action@master`

```text
[repo] repository=https://gitcode.com/openlibing/code-metrics-action.git ref=master path=./ 模式=多仓
[obs] OBS 仓名按 repository 归因: code-metrics-action（平台仓名 security-scan-test）
[branch] ref=master 为分支名，直接上报
[commit] commitId=ad805b8e7d9c73eae20653378bfcde89477f70ff（来源：scan-root）
OBS 路径: obs://openlibing-gitcode-action/codeartscheck-results/code-metrics-action/20261209.06/ddaa7340.../real-repo.sarif
回调响应: {"code":200,"msg":"success","data":"6b18f1de04bc9e3282cbabbe"}
```

## 三、过程中修复的问题

| 问题                   | 现象                                                                   | 修复                                                                                   |
| ---------------------- | ---------------------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| slim runner 无 node    | `prepare-sarif` 步 `node: command not found`（exit 127），上传步被跳过 | 改为纯 shell（grep/printf）生成 SARIF；模板中禁止在 `run:` 用 node                     |
| 产物模式误用 CI 仓 git | CI 仓被 checkout 时 `commitId`/`branch` 取到 CI 仓值（静默错值）       | 新增 `gitRootIsTarget` 门控：remote 与 `repository` 不一致时不使用扫描根 HEAD/本地分支 |

## 四、遗留

- GitHub 侧 E2E（`openlibing-test/openlibing-metrics-test` 动态矩阵）未执行，需 GitHub 凭据。
- `ref` 为 tag/commitId 的 E2E 未覆盖（本轮测试仓 workflow 统一用分支）；该路径由单测覆盖，且需关注 2026-12-09 测试仓注释提到的「ref 只支持分支」契约变更动向。
- 版本 tag `v1.0.3` 待授权发布。
