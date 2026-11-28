# github-accel 共享存储异常韧性与 worker 稳健性 — 提案

> 关联业务 Issue：https://gitcode.com/openlibing/hidevlab-transport-service/issues/128
> 关联业务 PR：https://gitcode.com/openlibing/hidevlab-transport-service/merge_requests/222
> 合入提交：https://gitcode.com/openlibing/hidevlab-transport-service/commit/88c0116af289732c8cb8f9ae00fe2f73fabd98a8

## 1. 背景

github-accel 用共享存储上的 `github_accel_ips` 在控制面（transport）与各物理机的常驻 worker 之间分发「GitHub 域名 → 最优 IP」的映射：控制面选优后写共享文件，worker 读取后用 `curl --resolve` 探活并刷新容器 `/etc/hosts` 的受管块。既有 pinning 架构与选优依据见同目录上级的 `github-accel-pinning-meta/design.md`。

2026-10 起在生产上暴露的问题（均已复现并定位）：

| #   | 现象                                                                                                                                                                 | 直接后果                                                 |
| --- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------- |
| P1  | 共享存储「半死」（挂载仍在，`cat`/`mktemp`/`mv` 局部 EIO/ESTALE，目录项 `stat` 失败显示为 `???`）时，写方 `github_accel_ips.tmp.XXXXXX` 持续堆积，存储恢复后也不消失 | 目录噪音、`readdir` 变慢，故障期后需人工清理             |
| P2  | worker 周期里对共享文件是**无界** `cat`；D 状态不可中断睡眠会把整个周期挂死，容器 hosts 停止刷新                                                                     | 加速链静默失效，且每次重启叠一个卡死子进程               |
| P3  | 探测并发过高（164 候选 × 64 并发 × 3 探 × 5s 超时）会把自己的 5s 预算吃满，可达 IP 被记 `000`；连续 3 个周期误判后 worker 真剥受管块                                 | 加速链回落 DNS，且下一次选优更慢（正反馈）               |
| P4  | 同一出口 IP 下有近百个 transport 实例，每实例每小时拉一次 GitHub meta，启动即拉、失败重试 3 次                                                                       | 未认证配额（60 次/h/出口 IP）被打空，`403` 后选不出新 IP |
| P5  | 凭据表（物理机 IP/账号/口令）没有条数与 TTL 上限；升级时旧格式条目被当成过期整表清空                                                                                 | 明文凭据长期驻留；升级窗口内唯一写方失去全部凭据         |
| P6  | 共享写路径的 `awk` 合并程序语法错误（pattern-action 被套进 action 块），每次写都 `exit 1`，只靠日志暴露                                                              | 单写方模式下共享文件停更                                 |

## 2. 目标

1. **写方硬化**：任何失败路径都不留下 `*.tmp.*`；成功写入时清理陈旧 tmp，且不误删并发方的新 tmp。
2. **全链路有界**：SSH 建连、远端命令、docker 调用、共享读写、状态采集都必须有超时与降级路径。
3. **单一写方**：共享文件只由控制面写；建容器钩子不再写共享，只写容器 hosts 与本机兜底状态。
4. **worker 稳健性**：有界读、单实例、信号可退出、脚本变化后可换代、换代失败保留旧实例、周期有整轮预算。
5. **选优稳定性**：meta 请求单飞 + 缓存 + 限流退避；探测改为「短超时粗探 + 少量候选确认」，并优先复用当前仍存活的 IP。
6. **可观测性**：worker 周期写状态文件，控制面提供 `github-accel status` 聚合视图。
7. **凭据最小化**：条数上限 + TTL + 升级保留旧格式条目。

## 3. 非目标

- 不改 pinning 的整体架构（控制面选优、共享文件分发、worker 刷 hosts）。
- 不做 systemd/cron 级别的 worker 自愈（换代仍由「建容器」与 worker 自更新触发）。
- 不做 worker 侧 HTTP 三级降级（IP 数据源仍是共享文件）。
- 不做 GlusterFS split-brain 仲裁，存储侧只给运维口径（`ping-timeout`、`heal`）。

## 4. 验收标准

| ID  | 验收标准                                                                                                                   | 验证方式                      |
| --- | -------------------------------------------------------------------------------------------------------------------------- | ----------------------------- |
| AC1 | `mktemp` 失败、写入失败、`mv` 失败、旧值读失败四种路径均无 tmp 残留；写成功后清理 ≥10 分钟的陈旧 tmp，保留并发方 fresh tmp | 脚本级故障注入 + 沙箱用例     |
| AC2 | 共享读挂起时 ≤10s 放弃并降级本机兜底状态；卡死进程被记录（pid+starttime），后续周期不重复追加                              | 隔离 FIFO + 真实挂起          |
| AC3 | 远端写命令总预算、SSH 会话建立、状态读取（10s）、docker（10s）均有上界                                                     | 代码审计 + 超时用例           |
| AC4 | 共享文件只有一个写方；建容器钩子不产生共享 IO                                                                              | 静态检查 + 钩子实测           |
| AC5 | worker 单实例（锁 fd 不进子进程）、SIGTERM 一个周期内退出、脚本变化触发换代且失败时旧实例继续服务                          | 真实环境换代 + 假锁持有者用例 |
| AC6 | meta 每机每小时最多 1 次真实请求；`403/429` 按 `x-ratelimit-reset` 退避；缓存跨进程单飞                                    | 并发进程实测                  |
| AC7 | 凭据 ≤8 条、TTL 6h；升级时旧格式（无 `ts`）条目保留并补时间戳                                                              | 单元测试 + 真实升级           |
| AC8 | `github-accel status` 能区分 `OK/NO-WORKER/NO-STATE/STUCK/LATE/STALE-SCRIPT/BAD-STATE/MISSING` 并给出退出码                | 单测 + 真实主机               |

## 5. 约束

- 不引入新运行时依赖：bash、coreutils、curl、python3 均为现网已有组件。
- 兼容存量部署：旧 worker 无需人工升级（建容器钩子会刷新本地副本并换代）；旧格式凭据可直接读。
- 安全：文档与 PR 不出现真实环境信息（主机名/IP、环境代号、凭据）；凭据只落 tmpfs（`0700` 目录 / `0600` 文件）。仓库里的产品默认配置键与目录占位符（如 `SCRIPTS_REMOTE_ROOT`、`$DIST_DIR`）允许出现，具体环境的路径一律用占位符。

## 6. 交付物

- 代码：`service/github_accel.py`、`script/github_accel_worker.sh`、`script/github_accel_post_create.sh`、`tools/scripts_admin.py`、`tools/scripts_dist.py`，以及 `tests/` 下的单元测试。
- 文档：本目录 `proposal.md` / `design.md` / `tasks.md` / `archive.md`。
- 验证：本地脚本沙箱与 pytest 套件（合计 238 + 93 项）、CI（含 UT 与增量覆盖率门禁）、真实环境故障注入（含 1 小时探测对照实验）。

## 7. 风险与回滚

- 风险：新的有界读/换代逻辑在极慢存储上可能多耗一个超时窗口；选优改两段式后若粗探超时过短会漏掉慢 IP（用 sticky + 提高粗探超时缓解）。
- 回滚：三个脚本与控制面模块均为文件级替换，保留上一版本备份即可回退；共享文件格式未变（仍是 `host ip` 行），旧新版本可混跑。
