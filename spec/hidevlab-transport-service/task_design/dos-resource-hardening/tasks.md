# tasks：transport DoS 资源治理加固

## 代码

- [x] 新建 `fix-dos-hardening` 分支（基于 origin/master 3c76fde）
- [x] `base/auth_filter.py`：`AUTH_TIMEOUT=(5,30)`、`sign_request(timeout=...)`、`AuthServiceUnavailable`
- [x] `transport.py`：503 错误处理器
- [x] `tools/ssh.py`：`timeout=10`、`banner_timeout=15`、重试间隔 5s
- [x] `gunicorn_config.py`：`workers=min(2*cpu+1,16)`
- [x] `transport.py`：`MAX_CONTENT_LENGTH=16MB` + JSON 413
- [x] 新增 `base/async_task.py`：有界槽位 + `AsyncTaskBusy`
- [x] `transport.py` 16 处、`docker_manager.py` 1 处裸线程替换为 `start_async_task`
- [x] `transport.py`：429 错误处理器
- [x] `docker_manager.py`：davinci 正则去除嵌套量词
- [x] `.gitleaksignore`：同步 `tools/ssh.py` 行号指纹

## 测试

- [x] 新增 `tests/test_dos_hardening.py`（9 个用例）
- [x] 更新 `tests/transport_ut_env.py` 测试桩（errorhandler/config/requests 异常）
- [x] 更新 `tests/npu_blacklist_route/_route_stubs.py` 测试桩
- [x] `pytest tests -q`：524 passed / 2 skipped
- [x] `pre-commit run --files ...`：全部通过

## 交付

- [x] 代码提交：`981b611 fix(transport): harden DoS resource governance`
- [x] spec 文档归档到 openlibing-docs
- [ ] 业务 Issue / PR（用户确认后创建，PR 需打 `ai-assisted`）
- [ ] 部署验证（alpha → beta，重启后观察 429/413/503 与 worker 数）
