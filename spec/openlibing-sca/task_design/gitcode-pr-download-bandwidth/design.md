# gitcode-pr-download-bandwidth — 技术设计

## 方案概述

将 gitcode PR 扫描下载从「clone 整仓 targetBranch + fetch 整仓 PR head」双快照传输，改为「`git init` + `git remote add origin`（本地零传输）+ 单次 `fetch --depth 1` PR head」：`cloneAndCheckoutPR` 不再克隆 targetBranch，init / remote add 失败按原「克隆仓库失败」语义抛 `ScaException`，随后直接调用 `fetchAndCheckoutPR`；fetch 由通用化的 `runGitCmdWithRetry` 包裹，瞬时传输错误重试、确定性错误直接落下一个 refSpec。网络传输量减半。

## 关键决策

1. **`git init + remote add` 替代整仓 clone，而非直接 clone PR ref**：`git clone -b` 不支持 `refs/merge-requests/<n>/head` 这类非分支 ref；init + remote add 均为本地零传输操作，之后 fetch 语义与现状完全一致，扫描行为不变。
2. **重试骨架 `runCloneWithRetry` 更名 `runGitCmdWithRetry` 并新增 `isRetryable` 判据**：clone 与 fetch 复用同一重试骨架；fetch 成为唯一网络传输后重试兜底迁移至此，且收窄为仅瞬时传输错误重试——ref 不存在（refSpec 兜底列表的正常路径）、鉴权失败等确定性错误重试必然仍失败，不重试直接落下一个 refSpec，避免每次 PR 下载固定多出多次无效 fetch 与退避，拉长扫描时延。常量名 `CLONE_MAX_ATTEMPTS` / `CLONE_RETRY_BACKOFF_MILLIS` 保留，注释更新为 clone/fetch 通用。
3. **瞬时传输错误用特征清单判定（`TRANSIENT_FETCH_FAILURE_MARKERS` + `isTransientFetchFailure`，输出小写匹配）**：覆盖 #167 实测错误形态（early eof / rpc failed / curl 18 / the remote end hung up / connection was reset / timed out），未命中特征的失败按确定性错误处理。
4. **fetch 重试 cleanup 用 no-op**：fetch 幂等且 git 自动清理半成品 pack，重试前无需删目录重来；与 clone 失败必须清理半克隆目录的场景不同。
5. **分支克隆路径显式传 `result -> true`**：#167 的 clone 失败一律重试语义保持不变，重试判据收窄仅针对 fetch 路径。
6. **删除 `targetBranch` 的 `checkCommand` 校验**：该校验仅为防护 `clone -b <targetBranch>` 参数注入；clone 去掉后 targetBranch 不再进入任何命令，校验成为死代码。`repoFilePath` 校验保留。
7. **`fetchAndCheckoutPR` 新增包内可见 backoffMillis 重载**：单测传 0 避免真实退避 sleep（与 runGitCmdWithRetry_* 用例约定一致）；公开 3 参签名委托新重载，外部调用方无感知差异。
8. **认证方式不变（SEC-2）**：token 通过环境变量注入 `git http.extraHeader`，不拼入 remote URL / argv；新增的 init / remote add / checkout 本地命令不携带认证环境。
9. **不引入 partial clone（`--filter=blob:none`）**：依赖 gitcode 服务端 filter 能力，未经验证，作为后续可选优化。

## 涉及文件

| 文件                                            | 操作 | 说明                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| ----------------------------------------------- | ---- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| analysis/utils/security/DownLoadFilesUtils.java | 修改 | cloneAndCheckoutPR：整仓 clone → git init + remote add（本地零传输），删除 targetBranch 变量与校验，javadoc 标注 Refs #170；新增 TRANSIENT_FETCH_FAILURE_MARKERS 常量与 isTransientFetchFailure；runCloneWithRetry → runGitCmdWithRetry（新增 isRetryable 判据）；fetchAndCheckoutPR fetch 包裹重试（no-op cleanup）并新增 backoffMillis 可注入重载；分支克隆路径传 result -> true；日志与 javadoc 同步（clone → init/fetch 语义）                                                                         |
| src/test/.../DownLoadFilesUtilsTest.java        | 修改 | cloneAndCheckoutPR_whenGitcodeClone_tokenNotInUrlOrArgv 更名为 ..._whenGitcodeInitAndFetch_tokenNotInUrlOrArgv（带认证环境的网络命令断言 2→1 次、仅 fetch；新增 init / remote add / checkout 本地序列与 argv 无凭据断言）；新增 fetchAndCheckoutPR_whenFetchFailsOnce_retriesThenSucceeds（early EOF 重试后成功）与 fetchAndCheckoutPR_whenRefNotFound_fallsThroughWithoutRetry（确定性失败零重试，两个 refSpec 各 fetch 1 次）；runCloneWithRetry_* 4 例更名 runGitCmdWithRetry_* 并适配 isRetryable 参数 |

## 风险 & 缓解

| 风险                                                                           | 缓解                                                                                          |
| ------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------- |
| fetch 重试兜底依赖 smart HTTP 单次传输不可续传，极差网络下可能多次重试后仍失败 | 与原 clone 重试行为一致，最多 3 次尝试后按最后一次结果统一抛错，调用方按既有异常语义处理      |
| 瞬时错误特征清单未命中的新错误形态不会被重试                                   | 清单覆盖 #167 实测错误形态；判定为纯字符串包含匹配，后续按需补充 marker 即可                  |
| init / remote-add 引入新的失败分支                                             | 失败抛 ScaException，与原 clone 失败同一错误出口（500 / 克隆仓库失败），调用方无感知差异      |
| refs/merge-requests / refs/pull 双 refSpec 回退                                | 保持原循环结构不变；确定性失败零重试直接落下一个 refSpec（新增用例覆盖），各 refSpec 独立处理 |

## 跨仓影响

无代码跨仓影响；仅 openlibing-sca 单仓内部下载链路优化，对外接口与扫描结果不变。本 spec 归档到 openlibing-docs 仓（docs PR 提交）。
