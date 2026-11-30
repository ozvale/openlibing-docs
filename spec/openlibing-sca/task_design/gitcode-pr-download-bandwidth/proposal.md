# gitcode-pr-download-bandwidth

## 需求

优化 gitcode PR 门禁扫描的下载链路带宽：`DownLoadFilesUtils#cloneAndCheckoutPR` 原先整仓克隆 targetBranch 后再整仓拉取 PR head，而扫描实际只按 PR 变更文件清单拷贝文件，targetBranch 快照在 fetch + checkout PR head 后从未被使用。本次改造去掉这段冗余整仓克隆，gitcode PR 扫描下载带宽由约 2×仓库体积降为约 1×。

业务 Issue：openlibing/openlibing-sca#170（PR 描述「关联 Issue」留空，代码注释标注 Refs #170；#167 为既有 clone 重试兜底语义来源）。

交付 PR：openlibing/openlibing-sca#400（已合并，ms_scan → master）。

## 背景

- PR 门禁扫描（doPersonScanV3）的 gitcode 下载链路先 `git clone --depth 1 -b <targetBranch>` 拉目标分支快照（约 1×仓库体积），随后 `fetchAndCheckoutPR` 再拉 PR head 快照（约 1×仓库体积），最终 `processAndCopyFiles` 只按变更文件清单拷贝少量文件——扫描一个只改几 KB 的 PR，网络传输量 ≈ 2×整仓体积，与 PR 大小无关。
- #167 已为 clone 建立瞬时传输失败（curl 18 / early EOF）重试兜底；clone 去掉后，fetch 成为链路中唯一网络传输，重试兜底需随之迁移，否则唯一网络操作失去重试保护。

## 验收标准

- [x] `cloneAndCheckoutPR` 不再整仓克隆 targetBranch，改为本地 `git init` + `git remote add origin`（零网络传输）后直接 `fetchAndCheckoutPR`
- [x] `targetBranch` 变量及其 `checkCommand` 校验随克隆命令一并移除（不再进入任何命令）
- [x] fetch 成为 PR 下载链路唯一网络传输；`runCloneWithRetry` 重试兜底迁移到 fetch 并更名 `runGitCmdWithRetry`（no-op cleanup）
- [x] fetch 重试仅对瞬时传输错误（early eof / rpc failed / curl 18 等特征）触发；ref 不存在等确定性错误直接落下一个 refSpec，不产生无效重试与退避
- [x] 分支克隆路径重试判据保持 `result -> true`，保留 #167 clone 一律重试语义
- [x] token 安全约束保持：token 不进 URL、不进命令行参数，仅通过认证环境变量注入（SEC-2）；init / remote add / checkout 等本地命令 argv 均不含凭据
- [x] 单测覆盖新命令序列（init / remote-add / fetch / checkout）与鉴权约束，新增 fetch 瞬时失败重试成功、ref 不存在零重试两个用例
- [x] 扫描行为不变：检出 PR head 工作区、按清单拷贝变更文件、异常语义保持（init / remote add 失败沿用「克隆仓库失败」错误出口）

## 影响范围

- openlibing-sca 仓：analysis/utils/security 模块 `DownLoadFilesUtils` 及对应测试
- 接口契约变化：无（`fetchAndCheckoutPR` 新增包内可见 backoffMillis 重载仅服务单测注入；对外扫描行为与结果不变）
- 不改动：gitee 下载路径、版本扫描 downloadVersion 路径、scanoss / OBS 上传链路
- 带宽收益：gitcode PR 扫描下载量由 ≈2×仓库体积降至 ≈1×仓库体积
