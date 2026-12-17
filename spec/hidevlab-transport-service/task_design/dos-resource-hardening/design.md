# design：transport DoS 资源治理加固

## 方案

### 1. 鉴权链路超时与 fail-closed

- `base/auth_filter.py` 新增 `AUTH_TIMEOUT = (5, 30)`，`sign_request()` 增加 `timeout` 参数并透传给 `requests.post`。
- `auth_filter()` 捕获 `requests.RequestException / ValueError / KeyError / TypeError`，记录日志后抛 `AuthServiceUnavailable`。
- `transport.py` 注册 `AuthServiceUnavailable` 错误处理器，返回 `{"code": 503, ...}`。
- 语义：token 非法仍是 `legal=false` → 401；token 服务不可用 → 503，避免把基础设施故障误报成鉴权失败。

### 2. SSH 建连有界

- `tools/ssh.py::get_ssh_connection` 增加 `timeout=10`、`banner_timeout=15`。
- 重试间隔默认从 30s 降到 5s：默认总耗时上界约 `3*(15+5)=60s`，低于 gunicorn `timeout=120`。
- 保留原有重试次数与异常处理逻辑。

### 3. gunicorn worker 自适应

```python
workers = int(os.getenv("GUNICORN_WORKERS", str(min(multiprocessing.cpu_count() * 2 + 1, 16))))
```

- 小规格主机不再被动拉起 96 个 sync worker。
- 现网如需维持更高并发，用 `GUNICORN_WORKERS` 显式覆盖，不改代码。

### 4. 请求体上限

- `transport.py` 初始化后设置 `APP.config["MAX_CONTENT_LENGTH"]`，默认 `16 * 1024 * 1024`，可用同名环境变量覆盖。
- 注册 413 错误处理器，返回 JSON 而非 Flask 默认 HTML。
- 超限时 werkzeug 在 handler 读取 body 前直接拒绝，避免大包进入 worker 内存。

### 5. 异步任务并发闸门

- 新增 `base/async_task.py`：每 worker 进程一个 `BoundedSemaphore`，默认 64 槽位（`ASYNC_TASK_MAX_CONCURRENCY` 可覆盖）。
- `start_async_task(target, *args)` 拿不到槽位时抛 `AsyncTaskBusy`；`transport.py` 统一转 429。
- 线程仍为 daemon，保留“worker 被 kill 时任务随进程退出”的原有语义；槽位在任务结束时释放。
- transport.py 16 处、docker_manager.py 1 处裸 `threading.Thread(...).start()` 全部替换。

### 6. 正则去回溯风险

```python
r"^\s*--device\s+/dev/davinci\d+(?:\s+--device\s+/dev/davinci\d+)*\s*$"
```

替换原 `^(\s*--device\s+/dev/davinci[0-9]+\s*)+$`，消除嵌套量词歧义；输入仍来自本机设备枚举。

## 参数汇总

| 环境变量                     | 默认值             | 说明                           |
| ---------------------------- | ------------------ | ------------------------------ |
| `GUNICORN_WORKERS`           | `min(2*cpu+1, 16)` | gunicorn worker 数             |
| `MAX_CONTENT_LENGTH`         | `16777216`（16MB） | 单请求体上限                   |
| `ASYNC_TASK_MAX_CONCURRENCY` | `64`               | 每 worker 同时运行的异步任务数 |

## 行为变化与兼容性

| 场景             | 变更前                                    | 变更后                    |
| ---------------- | ----------------------------------------- | ------------------------- |
| token 服务不可达 | 请求长时间挂起，最终 worker 被 kill / 500 | 最多 30s 读超时，返回 503 |
| 请求体超过 16MB  | 全量读入内存                              | 直接 413                  |
| 异步任务突发     | 无上限建线程                              | 超过槽位返回 429          |
| 默认 worker 数   | ≥96                                       | ≤16（可用 env 覆盖）      |
| SSH 目标不可达   | 单次握手可挂很久，3×30s 重试              | 单次 ≤15s，总上界约 60s   |

部署注意：worker 默认值下降会影响并发容量，现网部署前需确认是否需要设置 `GUNICORN_WORKERS`。

## 测试与验证

- 新增 `tests/test_dos_hardening.py`：鉴权超时/异常 503、请求体配置、413/429 处理器、异步槽位满额拒绝、SSH 建连参数。
- 测试桩同步：`tests/transport_ut_env.py`、`tests/npu_blacklist_route/_route_stubs.py` 补 `errorhandler`、`APP.config`、`base.async_task` 与 requests 异常类型。
- 结果：`pytest tests -q` → 524 passed / 2 skipped；pre-commit（gitleaks/ruff/pylint/bandit）全绿。

## 回滚

- 代码回滚：revert 本次 commit 即可，无数据/配置迁移。
- 热调整：worker、body 上限、异步槽位均可用环境变量覆盖，无需改代码。
