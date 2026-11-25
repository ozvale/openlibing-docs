# github-accel 共享存储异常韧性与 worker 稳健性 — 任务清单

> Issue：https://gitcode.com/openlibing/hidevlab-transport-service/issues/128
> PR：https://gitcode.com/openlibing/hidevlab-transport-service/merge_requests/222
> 分支：`fix-github-accel-guard`（已合入 master：`88c0116`）

## 阶段一：止血（tmp 泄漏 + 阻塞）

- [x] 写方 `mktemp` 失败即退、`trap` 清 tmp、成功后清扫陈旧 tmp（`fe83695`）
- [x] 共享写失败由 `_dirty` 记住，下一轮补写（`3bf4a59`）
- [x] 后台子 shell 不再继承父进程 stdout/锁 fd，避免调用方 `stdout.read()` 永久阻塞（`264cfdb`）
- [x] 建容器钩子整体后台化 + 有界等待 + 超时降级
- [x] SSH 建连与远端命令有界（daemon 线程 + `join(timeout)`）

## 阶段二：单一写方与降级链

- [x] 删除建容器钩子的共享写（-113 行），钩子改为无条件原子写 `LOCAL_STATE`（`fff426d`）
- [x] 读旧值失败不再覆盖共享文件（`b725caf`）
- [x] EIO 不得当成「文件不存在」，用 `ls -a` 正证明（`a11ccf5`）
- [x] worker 读共享有界（10s）+ 卡死 pid 去重 + 降级本地状态
- [x] 探活同时接受共享 IP 与本机兜底 IP（`ca9c4d5`）
- [x] 成功读取后把结果镜像写回 `LOCAL_STATE`（`8b07742`）

## 阶段三：worker 生命周期

- [x] 锁 fd 不进入子进程（`$( … )` / 管道 / 后台子 shell 全部 `9>&-`），停止后锁能正常释放
- [x] SIGTERM/INT 优雅退出，`sleep` 可被打断（`264cfdb`）
- [x] 脚本变化触发换代；新实例失败时旧实例继续（`0306f58`、`6f9e211`）
- [x] 换代改为「旧实例先让锁 → 新实例抢锁 → ready 标记 + 锁状态双重确认」
- [x] 删除控制面 SSH 巡检换代（`98a7d0b`），换代只由建容器 + 自更新触发
- [x] 优先使用 #205 本地分发副本，共享副本仅作回退（`6dcb9bc`）
- [x] 判旧：cmdline 路径 / sha / mtime 三层；ready 等待 35s 覆盖 `WORKER_LOCK_WAIT`
- [x] 单周期预算 `CYCLE_BUDGET=1800s`（`c493f4e`）

## 阶段四：选优与配额

- [x] meta 缓存 + 跨进程单飞（`a078896`）
- [x] 锁丢失/冷启动/锁不可用路径硬化（`0be03ea`）
- [x] TTL 6h、失效即 invalidate、按主机名抖动（`9c70f8d`、`149f738`）
- [x] `403/429` 不重试，按 `Retry-After`/`x-ratelimit-reset` 退避
- [x] 两段式探测：sticky → 粗探（2.5s / 24 并发）→ top-8 三次确认（多数 200）（`4141fc3`、`197c8aa`）

## 阶段五：凭据与可观测性

- [x] 凭据 `ts` + `MAX_CREDITS=8` + `CREDS_TTL=6h` + 时钟容差（`b4a9d86`、`8231088`）
- [x] 升级路径：旧格式（无 `ts`）条目保留补戳（`8296869`）
- [x] 读失败与「空表」分离，避免永久拒绝回写（`d8e2d70`）
- [x] 写入 `mkstemp` + `os.replace`，权限 0600
- [x] worker 周期状态文件 + `github-accel status` CLI（`4651807`）
- [x] 状态语义：块保留时 `no-alive`，真正剥块才 `strip`（`f219a1d`）

## 阶段六：评审驱动的修正

- [x] 14 条低风险审查意见（死代码、注释、`mktemp`、校验、边界）（`2d6e54d`）
- [x] 两条 P2：卡死读可追踪、meta 缓存并发写原子（`8d2be1b`）
- [x] P1 批：子 shell 锁泄漏、mtime 判旧、status 误匹配、钩子宽限、静默拉起失败（`cb0e92b`）
- [x] P2 批：时钟回拨、`--json` 污染、锁打开失败、`LOCAL_STATE` 原子写、状态首轮缺失（`975cacc`）
- [x] 收尾小修：awk 程序生成、失败提示、`--interval` 校验、`nan/inf`（`34c9e35`）
- [x] 测试补齐：`tests/test_github_accel.py` 68 用例，CI 增量覆盖率 94%（`8c014a3`）
- [x] `tests/scripts_dist` 桩补 `get_ssh_connection_with_reason`（`b00c74c`）

## 验证

- [x] `.ga-sim/run_all.sh`：238 项断言全过
- [x] `pytest tests/test_github_accel.py tests/scripts_dist -q`：93 passed / 1 skipped
- [x] CI：ut（含 `diff coverage check` 94%）、build、pre-commit、sca、malicious 全绿
- [x] 真实环境：9 组故障场景 + 20 轮探测对照（median 91.9s → 12.9s）
