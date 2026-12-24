# beta-mq-cloud-tls — 实现任务

## 进度: 5/6 complete

- [x] Task 1: `RabbitConnectionFactoryConfig` 移除 `prod` 判断与 `env` 字段，统一启用 TLS
- [x] Task 2: `WebHookRabbitConfig` 移除 `prod` 判断与 `env` 字段，统一启用 TLS
- [x] Task 3: 更新 `RabbitTlsConfigTest` 断言与用例结构
- [x] Task 4: 同步 `.gitleaksignore` 存量误报行号
- [x] Task 5: 运行单测与 `pre-commit` 检查
- [ ] Task 6: Nacos 更新 beta/gamma 的 `cicd.rabbitmq.port` 与 `cicd.rabbitmq.ip` 密文（人工执行）
