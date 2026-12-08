# Issue #233 实现计划

基于 [详细设计](design.md) 执行，设计验收用例为 A1–A5。

- [ ] 在 `test/unit/test_provision_npu_start.py` 和 `test/unit/test_capacity_repo.py` 增加状态化 ConfigMap 测试。让修改过的 `resourceVersion` 随读写推进，先验证五次 409 后第六次恢复、持续 409、末轮由竞争者先登记和非 409 的当前结果。
- [ ] 在 `app/repository/cm_repo.py` 增加严格单次首次入队操作，保留普通入队契约。在 `app/services/env_queue_svc.py` 接入预算、退避、末轮确认和已有认领验证，验证 A1、A3、A4、A5。
- [ ] 在 `app/services/env_wait_svc.py` 接入首次入队冲突的终态 CAS，复用失败字段和清理标记。在 `test/unit/test_env_startup_wait.py` 验证冲突终态到期后仍可查询、无额外超时历史，以及已释放、已就绪或身份变化时的并发保护。覆盖历史追加失败、末次读取后的迟到条目，以及在途创建在终态后的对账与清理，验证 A2、A4。
- [ ] 使用 `test/unit/env_api_fixtures.py` 的本地 FastAPI 夹具补充进程内 HTTP 验证，检查创建 201、详情、队列/工作负载数量和环境历史。状态化后端替身驱动实际 CAS 路径，虚拟时钟和退避替身用于验证预算，不依赖真实睡眠或夹具的 worker 等待上限。
- [ ] 先运行目标测试，再按业务仓规则运行全量 `test/unit`、Ruff、构建或编译检查，以及针对变更文件的 pre-commit。测量增量行覆盖率，目标至少 80%。
- [ ] 逐项比对设计、串讲材料、提案与代码测试证据。完成多轮本地预检视和本地自测留证后提交业务改动。

编码范围限于设计所列的业务仓模块和验证用例。沿用现有错误、日志、资源身份和测试夹具，控制代码变更范围。
