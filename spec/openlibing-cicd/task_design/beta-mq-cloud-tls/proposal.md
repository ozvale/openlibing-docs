# beta-mq-cloud-tls

## 需求背景

beta 环境自建 RabbitMQ 已迁移至云上实例并开启 TLS（地址 x.x.x.x:5671），gamma 环境同步迁移至同一云实例，环境之间通过 vhost 隔离。当前代码仅在 `spring.profiles.active=prod` 时启用 TLS，beta/gamma 仍按明文 AMQP 建连，无法连接加密端口。

## 功能描述

- 移除 `RabbitConnectionFactoryConfig` 与 `WebHookRabbitConfig` 的 `prod` 环境判断，主连接工厂与 WebHook 连接工厂统一调用 `useTlsWithNoVerification()`。
- 清理上述两个类中不再使用的 `spring.profiles.active` 注入字段。
- 更新 `RabbitTlsConfigTest` 断言连接工厂始终启用 TLS，并同步 `.gitleaksignore` 存量误报行号。
- 仓库外 Nacos 配置（人工操作）：beta/gamma 的 `cicd.rabbitmq.port` 改为 `5671`，`cicd.rabbitmq.ip` 替换为新地址密文；账号、密码与 vhost 保持不变。

## 验收标准

- [ ] `RabbitTlsConfigTest` 通过，主连接工厂与 WebHook 连接工厂均调用 `useTlsWithNoVerification()`。
- [ ] `pre-commit` 全部通过。
- [ ] beta/gamma 发布后成功连接云上 MQ，消息生产与消费正常。
- [ ] 切换前已确认旧自建 RabbitMQ 队列无滞留事件（积压、延迟/重试消息、死信队列），切换后旧实例无滞留事件。
- [ ] Issue、PR 与文档中不出现真实 IP 地址（统一以 x.x.x.x 表示）。

## 影响范围

- `openlibing-cicd`：`common/config/rabbitmq` 下 2 个配置类与 1 个单测，`.gitleaksignore` 行号同步。
- Nacos：`openlibing-beta` / `openlibing-gamma` 的 `cicd` 配置（仓库外手工变更）。
