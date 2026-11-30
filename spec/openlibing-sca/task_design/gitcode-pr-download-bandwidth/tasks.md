# gitcode-pr-download-bandwidth — 实现任务

## 进度: 4/4 complete

- [x] Task 1: cloneAndCheckoutPR 去掉 `git clone --depth 1 -b targetBranch`，改为 `git init` + `git remote add origin`（本地零传输）后直接 fetchAndCheckoutPR；删除 targetBranch 变量与 checkCommand 死校验，日志与 javadoc 同步（clone → init/fetch 语义）
- [x] Task 2: runCloneWithRetry 更名 runGitCmdWithRetry 并新增 isRetryable 判据参数；新增 TRANSIENT_FETCH_FAILURE_MARKERS 常量与 isTransientFetchFailure；fetchAndCheckoutPR 的 fetch 包裹重试（no-op cleanup，仅瞬时传输错误重试，ref 不存在等确定性错误直接落下一个 refSpec）
- [x] Task 3: fetchAndCheckoutPR 新增包内可见 backoffMillis 可注入重载（单测传 0 避免真实退避 sleep）；分支克隆路径重试判据传 result -> true，保留 #167 clone 一律重试语义
- [x] Task 4: DownLoadFilesUtilsTest 更新 token 不进 URL/argv 用例（带认证环境的网络命令 2→1 次、仅 fetch，新增 init / remote add / checkout 本地序列断言）；新增 fetch 瞬时失败重试成功、ref 不存在零重试两个用例；runCloneWithRetry_* 4 例更名 runGitCmdWithRetry_* 并适配 isRetryable 参数

## 交付记录

- PR：openlibing/openlibing-sca#400（ms_scan → master，已合并，标签 ai-assisted / lgtm / approved）
- 变更规模：+192 -65，2 文件
