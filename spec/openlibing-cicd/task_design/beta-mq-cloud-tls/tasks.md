# beta-mq-cloud-tls — 实现任务

## 进度: 0/6 complete（Task 1-5 已在 openlibing-cicd PR 761 实现并验证，待该 PR 合入后勾选）

- [ ] Task 1: `RabbitConnectionFactoryConfig` 移除 `prod` 判断与 `env` 字段，统一启用 TLS（实现见 openlibing-cicd PR 761 commit `9fc11ed8`）
- [ ] Task 2: `WebHookRabbitConfig` 移除 `prod` 判断与 `env` 字段，统一启用 TLS（实现见 openlibing-cicd PR 761 commit `9fc11ed8`）
- [ ] Task 3: 更新 `RabbitTlsConfigTest` 断言与用例结构（实现见 openlibing-cicd PR 761 commit `9fc11ed8`）
- [ ] Task 4: 同步 `.gitleaksignore` 存量误报行号（实现见 openlibing-cicd PR 761 commit `9fc11ed8`）
- [ ] Task 5: 运行单测与 `pre-commit` 检查（验证出处：openlibing-cicd PR 761 本地验证记录，`mvn -Dtest=RabbitTlsConfigTest test` 与 `pre-commit` 全部 Passed；待该 PR 合入后勾选）
- [ ] Task 6: Nacos 更新 beta/gamma 的 `cicd.rabbitmq.port` 与 `cicd.rabbitmq.ip` 密文（人工执行；切换前确认旧自建实例队列无滞留事件）
