# hidevlab-transport-service AI Memory

本文件沉淀经过验证且未来会复用的规则，不存放一次性实现细节。

## 运维与配置

### Apollo 配置变更后需重启服务才生效

本仓的 Apollo 客户端对部分配置项**不热更新**。在 Apollo 修改/新增配置值后，必须重启 transport 服务（`systemctl restart transport-alpha.service`），否则运行时读到的是旧值（可能是 `None`）。

典型表现：Apollo 配置明明改了，但代码报"配置未定义"或拼出含 `%s` 占位符的旧值 URL。

### gunicorn sync worker 超时是长耗时接口的隐形坑

`gunicorn_config.py` 的 `timeout`（当前为 120s）是硬上限。worker 超时会被 master SIGKILL，日志只记 `[ERROR] Error handling request <path>`，**不带 traceback**。

长耗时操作（远程安装、大文件下载、SSH 慢连接）要么：

- 调大 `timeout`（治标），或
- 异步化（治本，可参考 `service/docker_manager.py` 的 `async_install_agent` 模式）

排查此类超时时，先看请求开始到 ERROR 的耗时是否接近 `timeout` 值。

## 接口设计

### body 解析用 `ast.literal_eval` 而非 JSON

本仓所有 POST 接口用 `ast.literal_eval(str(request.get_data(), "utf-8"))` 解析 body，**不是标准 JSON**。调用方需传 Python 字面量格式：

- dict 用 `{}`，字符串必须加引号
- 数字可直接写，不需要引号

新增端点时沿用此模式保持一致性。详见 `transport.py` 中 `set_agent_interval` / `delete_agent` 等既有端点。

## 远程安装

### PXE 刚装完系统的机器可能缺 tar

通过 SSH 在 PXE 新机上执行解压前，必须先确保 tar 可用：

- 检测：`command -v tar`
- 安装：ubuntu/debian 用 `apt-get`，openeuler/centos 用 `dnf`
- 安装命令本身也要加重试（`apt-get -o Acquire::Retries=3` / `dnf --setopt=retries=5`）

参考实现：`service/clab_agent.py` 的 `_ensure_tar_available`。

### 目标机器被释放会导致 SSH 不通

远端机器被释放后，SSH 连接会卡在握手阶段直到超时。`get_ssh_connection` 单次握手 `timeout=10`、`banner_timeout=15`，默认重试 3 次、间隔 5s，总上界约 60s，低于 gunicorn timeout；排查 SSH 不通时，先确认机器是否还在运行。

## 共享状态与长驻脚本

### 单一写方优先

同一个共享文件有多个写方时，清理/加锁/降级逻辑要维护多份，修复必然漏一侧。能收敛成一个写方（通常放在有完整 SSH 路径的控制面）时优先收敛，其余角色只读。

### 「有界等待」的三要素

只加超时不等于有界，必须同时满足：

1. **子进程不继承写端与锁 fd**：`$( … )`、管道、后台子 shell 都会继承，统一用 `{ …; } 9>&-` 或 `cmd 9>&-`；否则主进程被杀后 D 状态子进程仍持锁/攥着调用方的 stdout 管道。
2. **判活读 `/proc/<pid>/stat` 的 state**：`kill -0` 对僵尸进程同样返回成功。
3. **超时后不追加不可回收的孤儿**：记录 `pid + starttime` 做去重，下个周期先看旧进程是否仍卡着，再决定要不要重试。

### `exec 9>file` 失败不会中止脚本

非交互 shell 在重定向失败后仍会继续执行，后续 `flock` 会报 EBADF 并被误判成「已有实例在跑」。必须显式判断：`if ! exec 9>"$lock"; then log …; exit 1; fi`。

### 锁要可重入，但 held 标记只适用于 flock

mkdir 锁用 `pid` 文件自检（锁可能被他方租约回收，不能凭内存标记认为持锁）；flock 路径可用显式 held 标记做重入短路。

### 原子替换要注意权限与「读失败 ≠ 文件不存在」

- `mktemp` 建的是 0600，替换共享文件前要对 tmp 做 `chmod 0644` 再 `mv`（放在 `mv` 之后会留下「已替换但仍 0600」的窗口）；且 0644 只适用于非敏感共享状态，凭据类文件必须 0600。
- `cat file 2>/dev/null` 失败不能当空内容继续合并，否则会用本机行覆盖整份文件；先区分「不存在」与「读失败」（目录可读 → 首写），读失败直接放弃本次写。
- 清陈旧 tmp 用 `find <dir> -maxdepth 1 -type f -name '<目标名>.tmp.*' -mmin +10 -delete`，必须写全 `-type f -name` 过滤，禁止无 `-name` 的 `-delete`；清扫放在锁外；目录项 `stat` 失败（EIO/ESTALE）时 `find` 静默无效，需要 `ls -a` 之类的正证明。

### 升级路径必须在读侧保留旧数据

格式演进（如给凭据加 `ts`）时，读路径要把旧条目保留并补默认值；否则升级首启的第一次剪枝会把存量清空，唯一写方随之失去全部凭据。改完必须有「旧格式 → 新格式」的单元测试。

## 探测与限流

### 并发探测共享同一份网络预算

高并发会把单次超时吃满，导致可达目标被记成 `000`。做法：短超时、低并发的粗筛，再对少量候选做多次确认（多数 200 才算可用）；当前值仍可用时优先 sticky 复用，避免每小时重扫。

### 未认证 GitHub API 是 60 次/h/出口 IP

多实例部署必须跨进程单飞（flock）+ 缓存 + TTL 抖动（按主机名散列）；`403/429` 不重试，按 `x-ratelimit-reset` 退避，缓存有值时继续用。

## 资源治理

### 所有出站 HTTP 调用必须带 timeout

`requests.*` 一律显式传 `timeout=(5, 30)`（或等价常量）。尤其是鉴权链路 `base/auth_filter.py`：它是每个请求的同步阻塞点，无超时会把 sync worker 占满。token 服务不可用要返回 503，不要混同为 401。

### 异步端点必须走 `base.async_task.start_async_task`

禁止新增裸 `threading.Thread(...).start()`。统一入口提供每 worker 并发槽位（`ASYNC_TASK_MAX_CONCURRENCY`，默认 64），满额由 429 处理器返回背压；线程仍是 daemon，保留 worker 被 kill 时任务随进程退出的语义。

### gunicorn worker 数按 CPU 自适应

默认 `min(2*cpu+1, 16)`，不再固定 96。现网需要更高并发时用 `GUNICORN_WORKERS` 覆盖，不要改死代码。

### 修改 `tools/ssh.py` 后要同步 gitleaks 指纹

`.gitleaksignore` 用“文件:规则:行号”指纹，`tools/ssh.py` 内任何行数变动都会让既有忽略失效。改完先跑 pre-commit，按报出的新行号更新指纹。

## GitCode 与交付流程

### fork 跨仓 PR 的创建

`gitcode pr create --fork` 在部分仓库返回 `403 apig token has not permission`。改用 API `POST /repos/<upstream>/pulls`，body 为 `{"title","body","head":"<fork-owner>:<branch>","base":"master"}`；创建后用 `gitcode pr view <n> --json` 校验 `head.repo.full_name` 是否为 fork。

### 逐条回复与解决审查意见

`gitcode pr reply` 在部分仓库返回成功但不落地。改用 `gitcode pr comment <n> --body-file <f>` 发说明，再用 `gitcode pr comment resolve <n> <discussion-id>` 标记；`discussion_id` 从评论列表 API 取。

### PR 内容边界

PR 描述与评论**不得**出现内部部署信息（环境代号、主机 IP/主机名、目录路径、部署方式、凭据相关内容）与测试实测数据。测试结论只进本地报告；需要清理历史评论时用 `gitcode pr comment delete <id> --yes`，描述用 `gitcode pr edit --body-file` 覆盖。

### 作者不能自合

仓库开启 `disable_merge_by_self`，`merge_by_self_passed=false` 是权限问题（需要 Committer 的 MERGE 权限），不是代码问题；不要为此反复改代码或重跑流水线。

## 测试

### 真实命令不可少

语法类错误（如 awk 程序拼接）只有把生成物喂给真实 `awk` 才能测出；`cat`/`mv` 用 stub 会把「失败」测成「通过」。只有环境依赖（flock/setsid/pgrep）才 stub。

### pytest 采集期的模块替换

其他 `conftest.py` 可能把 `sys.modules[...]` 换成桩（如把 `service.github_accel` 换成假模块）。需要真实模块时，用 `importlib.util.spec_from_file_location` 按文件加载，或在更早收集的目录里先 import 真实模块。

### diff coverage 门禁

只统计被测试导入的文件；`diff-cover.exe` 可能被执行策略拦截，改用 `python -m diff_cover.diff_cover_tool`。

### Windows/Git Bash 限制

无 `flock`/`setsid`/`pgrep`，`ps` 不支持 `-eo`；路径型环境变量会被转成 `D:/…`，断言时需转回 MSYS 形式；`python -c` 与 heredoc 在 pwsh 下容易被拆坏，脚本一律落盘再执行。
