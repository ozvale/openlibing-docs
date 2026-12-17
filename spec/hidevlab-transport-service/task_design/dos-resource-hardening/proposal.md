# proposal：transport DoS 资源治理加固

- 日期：2026-12-10
- 仓库：hidevlab-transport-service
- 分支：fix-dos-hardening
- 代码提交：981b611
- 关联 Issue：待补（提交 PR 时创建并回填）

## 背景

2026-12-09 对 hid-agent / clabagent / transport / infra-manager / foreman 做了拒绝服务与资源滥用白盒扫描。复核后，transport 侧确认 4 项资源治理缺失，并补充 1 项扫描漏报（`tools/ssh.py`）。这些问题都不是算法型 DoS，而是超时、请求体上限、worker/线程数量等资源边界缺失。

## 问题与复核结论

| 编号 | 问题                                                                                  | 复核结论                                                         |
| ---- | ------------------------------------------------------------------------------------- | ---------------------------------------------------------------- |
| 1    | `base/auth_filter.py` 的 `requests.post` 无 timeout，token 服务挂起会占满 sync worker | 属实；45 个路由中 42 个走该校验，`ENABLE_AUTH` 默认 True         |
| 2    | `gunicorn_config.py` worker 固定下限 96                                               | 属实；现网 alpha/beta 各 96 个 sync worker                       |
| 3    | 全仓未设置 `MAX_CONTENT_LENGTH`，请求体全量缓冲                                       | 属实；40+ handler 使用 `request.get_data()`                      |
| 4    | transport 17 处异步端点裸起 daemon 线程，无并发上限                                   | 属实；16 处在 transport.py，1 处在 docker_manager.py             |
| 5    | `tools/ssh.py` 的 paramiko `connect` 无 timeout（扫描漏报）                           | 属实；3 次重试 × 30s 间隔可累积到 gunicorn timeout               |
| 6    | davinci 设备正则存在 `(X+)+` 嵌套量词                                                 | 结构属实，但输入来自本机 `ls /dev/davinci*`，不可由 API 用户控制 |

## 目标

1. token 校验失败/超时快速失败，不再无限占用 worker。
2. worker 数量按 CPU 自适应并设上限，避免小规格主机自我 OOM。
3. 请求体在进入 handler 前被拦截，超限返回 413。
4. 异步任务有界，满额返回 429 背压，保留 daemon 线程语义。
5. SSH 建连与重试总耗时有明确上界。
6. 消除正则灾难性回溯结构（防御性）。

## 不在本次范围

- foreman / infra-manager / hid-agent / clabagent 的同类问题。
- 异步任务队列化、任务持久化（本轮只做并发闸门）。
- nginx 等外部网关的 body 限制。

## 验收标准

- [x] `auth_filter` 请求带 `(5, 30)` 超时；超时/网络异常/响应非法返回 503。
- [x] `get_ssh_connection` 单次 `timeout=10`、`banner_timeout=15`，重试间隔 5s。
- [x] `workers` 默认 `min(2*cpu+1, 16)`，`GUNICORN_WORKERS` 可覆盖。
- [x] `MAX_CONTENT_LENGTH` 默认 16MB，超限返回 JSON 413。
- [x] 异步任务槽位默认每 worker 64，满额返回 JSON 429。
- [x] davinci 正则无嵌套量词，合法输入行为不变。
- [x] 全量单测通过（524 passed / 2 skipped），pre-commit 全绿。
