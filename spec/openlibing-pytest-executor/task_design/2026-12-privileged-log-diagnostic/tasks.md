# Nightly 失败用例特权诊断日志自动采集 — 实现任务

## 进度: 7/7 complete

- [x] Task 1: `main.py` 新增 `--privileged_log` 参数；`scheduler_config.py` 新增开关、命令超时、TTL、日志目录名配置
- [x] Task 2: `xml_processor.py` 新增 `has_failed_case(xml_files)` 环境级失败判定
- [x] Task 3: `env_manager.py` 在 apply 响应与状态轮询中按 device 回填 `node`
- [x] Task 4: 新增 `src/diagnostic/privileged_log.py`：门禁判断、特权容器申请、就绪轮询、心跳保活
- [x] Task 5: 采集器命令执行与产物回收：`dmesg`、`msnpureport -f`、导出目录打包、`{unique_id}-{node}` 归档、
      `finally` 释放特权容器
- [x] Task 6: `run_scheduler.py` 串联（初始化采集器、提前创建大目录、失败后触发、保留原有释放顺序）；
      `log_archiver.py` 排除诊断日志目录
- [x] Task 7: 补充单测：采集器门禁/payload/目录命名/异常路径释放、`has_failed_case`、`node` 回填；
      运行相关单测与格式检查

## 验证方式

- `pytest pytest-executor/tests -k "privileged or xml_processor or env_manager_device_match"` 全绿
- 新增单测覆盖异常路径（申请失败、命令超时、采集异常）下的特权容器释放
- `ruff check` / 行宽 ≤120
