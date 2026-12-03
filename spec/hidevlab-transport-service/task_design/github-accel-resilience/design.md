# github-accel 共享存储异常韧性与 worker 稳健性 — 设计

> 关联 Issue：https://gitcode.com/openlibing/hidevlab-transport-service/issues/128
> 关联 PR：https://gitcode.com/openlibing/hidevlab-transport-service/merge_requests/222
> 既有 pinning 设计：`../github-accel-pinning-meta/design.md`

## 1. 组件与数据流

```
控制面（gunicorn，多实例共用 /dev/shm）
  scheduled_job（每小时）
    ├── health_check / reselect  →  选优：sticky → 粗探 → top-K 确认
    ├── _write_shared_storage    →  唯一写方：SSH 逐台写共享文件（有界）
    └── _prune_creds_file        →  凭据 TTL/上限兜底
  /dev/shm/github_accel：best_ip、creds、creds.lock、meta_cache.json、meta.lock

共享存储：github_accel_ips（每行 "host ip"）、github_accel_ips.lock

物理机 worker（每机一份，建容器时拉起）
  read_shared（有界 10s）→ 空则读 LOCAL_STATE
  → curl --resolve 3 探取众数 → 刷所有 running 容器 /etc/hosts 受管块
  → 失败计数 < 3 保留块（result=no-alive），≥3 剥块回退 DNS（result=strip）
  → 每周期写 /var/run/github_accel_worker_state

建容器钩子（post_create）
  写容器 hosts 受管块 + 写 LOCAL_STATE（原子替换）
  → 刷新本地副本 $DIST_DIR/github_accel_worker.sh
  → 判旧（cmdline 路径 / sha / mtime）→ TERM→等待→KILL → 拉起（ready 握手）
```

> 下文的 `$DIST_DIR` 指宿主机上的脚本分发表目录（仓库变量 `SCRIPTS_REMOTE_ROOT`，由 #205 的 `scripts_dist`/`host_push` 维护），文档不写具体环境路径。

## 2. 关键设计决策

### D1 单一写方，删除建容器钩子的共享写

原实现有两个写方：控制面 SSH 写、建容器钩子在宿主机本地写。容器自己的 hosts 在钩子前半段就用注入的 `$GITHUB_ACCEL_IP` 写好了，钩子的共享写只是「给别的机器广播」，而控制面本身已有全量 SSH 写路径。两侧写逻辑（flock/mktemp/trap/mv/find）重复，且每次修复都要改两处。

决策：删除钩子的共享写（-113 行），共享文件只剩控制面一个写方；钩子改为**无条件**写本机 `LOCAL_STATE`（原来是失败时才写，导致降级副本本身是陈旧的）。

### D2 失败不留 tmp，成功才清扫

写链统一为：

```bash
if ! old=$(cat "$sp" 2>/dev/null); then
  # 读失败要区分「不存在」与「EIO/ESTALE」：目录可读 → 首写，空 old 继续；否则放弃本次写
  ls -d "$(dirname "$sp")" >/dev/null 2>&1 || exit 1
  old=""
fi
new=$(awk_merge "$old" "$ip")
t=$(mktemp "${sp}.tmp.XXXXXX") || exit 1
trap 'rm -f "$t"' EXIT
printf '%s' "$new" > "$t" || exit 1
chmod 0644 "$t" || exit 1             # 仅非敏感共享状态文件；凭据必须 0600，不得套用
mv -f "$t" "$sp" || exit 1            # 先设权限再替换，避免「已替换但仍 0600」窗口
exec 9>&-                             # 先放锁
find "$(dirname "$sp")" -maxdepth 1 -type f -name "$(basename "$sp").tmp.*" -mmin +10 -delete
```

`mktemp` 失败本身无残留；`printf`/`mv` 失败由 EXIT trap 清理；成功后清扫陈旧 tmp（正常 tmp 生命周期 < 1s，`-mmin +10` 不会误删并发方）。清扫放在锁外，避免故障恢复期大量 unlink 挤占写预算。

清扫的 `find` 必须写全过滤条件（`-maxdepth 1 -type f -name "<目标名>.tmp.*"`），禁止只按目录做无 `-name` 的 `-delete`——否则会误删目录里的其它文件。`chmod 0644` 只适用于共享 IP 文件这类非敏感内容；`creds` 等含凭据的文件必须保持 `0600`，不得套用这条规则。

### D3 全链路有界

| 调用                    | 上界                                     | 超时后的行为                       |
| ----------------------- | ---------------------------------------- | ---------------------------------- |
| 选优探测（粗探 / 确认） | 2.5s / 5s                                | 记为不可用，进入下一个候选         |
| `api.github.com/meta`   | 10s                                      | 有缓存用缓存，无缓存回落 DNS       |
| SSH TCP 建连            | 3s                                       | 跳过该主机（不涨失败计数，属竞争） |
| 远端写命令              | `timeout -k 3 25 bash -c …` + 客户端 20s | 标记写失败，`_dirty` 下轮重试      |
| SSH 会话/执行           | daemon 线程 `join(20s)`                  | `client.close()`，放弃本次写       |
| 共享读（worker）        | 10s                                      | 降级 `LOCAL_STATE`，记录卡死 pid   |
| docker 调用             | 10s                                      | 跳过该容器，继续下一个             |
| 状态读取（CLI）         | 10s                                      | 返回 UNREACHABLE，不拖死整轮       |
| 整轮写预算              | 120s                                     | 停止尝试剩余主机                   |
| worker 单周期           | 1800s                                    | 中止本轮刷新，进入下一周期         |

### D4 锁 fd 不进子进程

`flock` 绑定的是 open file description，子进程继承 fd 后即使父进程被杀，锁也不会释放（D 状态子进程无法回收）。因此：

- 所有 `$( … )`、管道、后台子 shell 里碰外部命令的位置都加 `9>&-`（`{ …; } 9>&-`、`( … ) 9>&-`、`cmd 9>&-`）；
- 换代时拉起新实例前先 `exec 9>&-` 让出锁，新实例 `flock -w 30` 抢锁，用 ready 标记与锁状态双重确认；
- 实测：不带 `9>&-` 时 `/proc/<child>/fd` 有 fd 9，带上后为空。

### D5 有界读 + 卡死去重 + 本地兜底 + 镜像

worker 读共享改为后台 `( exec cat "$sp" >"$tmp" ) </dev/null >/dev/null 2>&1 9>&- &`（与 D4 一致：后台子 shell 必须关掉锁 fd 和继承的 stdout），主流程 0.1s 轮询 `/proc/<pid>/stat` 的 state（`kill -0` 对僵尸同样返回成功，不能用）。超时则 `kill -9`（尽力）、记录 `READ_STUCK_PID`（`pid starttime`），下轮若该 pid 仍存活且 starttime 一致则直接跳过，避免每周期叠加孤儿。任一成功读或探活后把结果镜像写回 `LOCAL_STATE`，使共享坏掉时仍有新鲜兜底。

### D6 换代：本地副本优先、判旧可解释、失败保留

- 脚本来源改为 #205 的本地分发目录（`$DIST_DIR`），共享副本仅作回退；本地副本 `cp -a` 保留 mtime，判旧才有意义。
- 判旧优先级：运行中进程的 cmdline 路径 ≠ 本地副本 → 旧；状态文件记录的 pid 与 sha 一致时比 sha；否则 mtime 兜底（并拒绝未来时间）。
- 拉起后等待 ready 标记（最长 35s，覆盖 `WORKER_LOCK_WAIT=30`），并区分「进程已退出」与「仍在等锁」。
- 新实例起不来时，旧实例继续跑（不退出），同一坏版本连续失败 3 次后放弃并记录。

### D7 meta 单飞 + 缓存 + 退避

`/dev/shm/github_accel/meta_cache.json` 缓存 CIDR 与 ETag；`meta.lock` 做跨进程单飞：

- 命中新鲜缓存直接返回；
- 未命中则 `flock(LOCK_EX|LOCK_NB)`，抢到者拉取并写缓存，抢不到者短等后复用缓存；
- `flock` 非竞争错误（EMFILE/ENOSPC 等）降级为无锁拉取（写缓存用 `mkstemp` + `os.replace`，不会互相截断）；
- `403/429` 不重试，按 `Retry-After`/`x-ratelimit-reset` 写 `next_try_at` 退避；
- TTL 6h + 每机 `crc32(hostname) % 1800s` 抖动，避免整机群同时过期撞配额；
- 选不新 IP 时 invalidate（保留退避、清新鲜度），下一轮重试。

### D8 两段式探测 + sticky

- sticky：当前 `best_ip` 3 探中 2 次 200 即沿用，跳过全量扫描；
- 粗探：全部候选并发 24、2.5s 超时、只探 1 次，按「先 200、再耗时」排序；
- 确认：对前 8 个候选各探 3 次（间隔 2s、8 并发），200 次数 ≥2 才视为可用；
- 选择：可用候选按中位耗时升序；无 200 时退而用非 `000`；全不可用返回空串（保留旧 IP）。

### D9 凭据 TTL、上限与升级路径

`creds` 为 JSON-lines；新增 `ts` 字段，`MAX_CREDITS=8`、`CREDS_TTL=6h`、`CLOCK_SKEW_TOLERANCE=300s`：

- 读写时按 `ts` 剪枝；超上限按 `(ts, 位置)` 保留最新（表头是 MRU，不能直接弹尾）；
- 升级路径：`ts<=0` 的旧条目**保留并补当前时间**，避免升级首启把整表清空；未来时间戳在容差内夹到 `now`；
- 写入用 `mkstemp` 同目录 + `os.replace`，保持 0600。

### D10 可观测性

worker 每周期写 `pid/sha/script/started/last_cycle/result/ip/alive`。`tools/scripts_admin.py github-accel status` 通过 SSH 汇总，判定：

| 结论           | 依据                                    |
| -------------- | --------------------------------------- |
| `MISSING`      | 目标主机不可达                          |
| `NO-WORKER`    | 无 worker 进程                          |
| `NO-STATE`     | 有进程但无状态文件                      |
| `STUCK`        | `last_cycle` 远超周期（> 1.5×interval） |
| `LATE`         | `last_cycle` 略超周期                   |
| `STALE-SCRIPT` | 状态里的 sha ≠ 宿主机脚本 sha           |
| `BAD-STATE`    | 时间戳非有限值/未来过多                 |
| `OK`           | 其余                                    |

### D11 明确不做的

- 删除 worker 侧「熔断标记」：周期是 1h，TTL 300s 的熔断窗口从未真正生效，反而多一份状态且需要人工复位；失败由 `_dirty` 与卡死去重承担。
- 删除控制面 SSH 巡检换代：`MAX_CREDITS=8` 决定了它只能覆盖少数主机，且与「写共享成功即返回」耦合；换代改为建容器触发 + worker 自更新。
- 不做 systemd 自愈（见非目标）。

## 3. 失败矩阵

| 场景                            | 行为                                                          | 恢复                                                         |
| ------------------------------- | ------------------------------------------------------------- | ------------------------------------------------------------ |
| 共享存储半死（读写 EIO/ESTALE） | 写：`cat` 失败即放弃，不覆盖；读：10s 超时降级 `LOCAL_STATE`  | 存储恢复后下一周期自动读回；失败写由 `_dirty` 在下一小时补写 |
| 目录项 `stat` 失败（`???`）     | 写路径 `ls -a` 正证明失败 → 不清扫、不写入                    | 同上                                                         |
| 锁被 D 状态子进程占住           | 新实例 `flock -w 30` 失败退出，旧实例继续；钩子报「未 ready」 | 存储恢复后子进程退出，下一次建容器换代                       |
| 远端命令挂起                    | `timeout -k 3 25` 兜底 + 客户端 20s 放弃                      | 下轮重试                                                     |
| GitHub 限流 `403/429`           | 不重试，写退避，缓存有值则继续用                              | 退避到期后重试                                               |
| 探测全 `000`                    | 返回空串 → 保留旧 `best_ip`                                   | 下一小时重选；sticky 减少无谓重选                            |
| 凭据过期/超限                   | 剪枝并落盘                                                    | 下一次多容器创建补入                                         |
| worker 脚本更新                 | 下一次建容器触发换代                                          | 从不建容器的机器需手工触发或等自更新                         |

## 4. 兼容与迁移

- 共享文件格式不变，新旧版本可混跑；旧 worker 读新文件无影响。
- 旧格式 `creds`（无 `ts`）可直接读，首启补时间戳。
- 控制面升级后，未升级的 worker 仍能读共享并刷 hosts（行为退化为旧版）。
- 建容器钩子升级后，仍兼容旧 worker（TERM→KILL→拉起路径不变）。
- 换代由「建容器」触发，**从不建容器的机器不会自动升级**：上线后需逐台显式重启一次 worker（或建一次容器），否则会长期停在旧行为。

## 5. 测试策略

- 脚本级：`.ga-sim` 沙箱（真实 bash、stub docker/flock/setsid/pgrep）覆盖 238 项断言：tmp 清理、挂起降级、锁泄漏、换代、状态语义、预算、凭据剪枝等。
- 单元级：`tests/test_github_accel.py`（68 用例）覆盖控制面全模块；`tests/scripts_dist` 覆盖 CLI 连接路径；CI 增量覆盖率门禁 60%，实测 94%。
- 真实环境：故障注入（挂起 FIFO、只读目录、陈旧 tmp、换代、重启、CLI），以及 1 小时探测对照实验（20 轮）。

## 6. 回滚

文件级替换：保留上一版本三个脚本与控制面模块的备份，回滚后重启服务/重新拉起 worker 即可。共享文件与 `creds` 格式向后兼容，不需要数据迁移。
