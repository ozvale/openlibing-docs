# beta-mq-cloud-tls 详细设计

## 1. 方案设计

beta 与 gamma 环境的 RabbitMQ 均迁移至云上实例并开启 TLS，服务通过同一实例的不同 vhost 隔离（beta 为 `/cicd-beta`，beta 灰度实例为 `/cicd-beta-gray`，gamma 为 `/cicd-gamma`）。连接地址、端口与凭据继续由各环境 Nacos `cicd` 配置提供，代码不感知环境差异。

本次代码侧决策：移除连接工厂中按 `spring.profiles.active` 判断是否启用 TLS 的逻辑，两个连接工厂在建立连接前统一调用 `useTlsWithNoVerification()`。原因是当前所有运行环境（prod、beta、gamma，以及使用 beta 配置快照的本地联调）均连接支持 TLS 的云上实例，无需再按环境分支；后续若出现未开启 TLS 的环境，再以配置开关方式扩展。

保留原有 vhost 与队列命名隔离：vhost 由 `spring.rabbitmq.vhost` 配置，队列/交换机名称由 `spring.rabbitmq.cicd.*` 配置，均未改动。

## 2. 实现逻辑设计

主连接工厂（`RabbitConnectionFactoryConfig.rabbitConnectionFactory`）：

1. 通过 `RabbitConnectionFactoryBean` 设置解密后的 host、port、username、password 与 vhost。
2. 调用 `rabbitConnectionFactory.useTlsWithNoVerification()` 开启 TLS，跳过自签证书与主机名校验（内网自签证书场景）。
3. 包装为 `CachingConnectionFactory`，继续保留 Publisher Confirm 与 Publisher Returns 配置。

WebHook 独立连接工厂（`WebHookRabbitConfig.webHookConnectionFactory`）流程相同，独立连接池与通道配置不变。

配置侧：`cicd.rabbitmq.ip` 仍为密文，运行时由 `SecurityUtil.decrypt(rabbitmqIp, part1)` 解密；`cicd.rabbitmq.port` 为明文端口号；`cicd.rabbitmq.username` / `password` 保持原密文。

## 3. 类设计

| 类                              | 变更                                                                                                                                        |
| ------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| `RabbitConnectionFactoryConfig` | 删除 `env` 字段及 `@Value("${spring.profiles.active}")`；`rabbitConnectionFactory()` 无条件调用 `useTlsWithNoVerification()`；更新注释文案  |
| `WebHookRabbitConfig`           | 删除 `env` 字段及 `@Value("${spring.profiles.active}")`；`webHookConnectionFactory()` 无条件调用 `useTlsWithNoVerification()`；更新注释文案 |
| `RabbitTlsConfigTest`           | 合并原 prod / nonProd 用例：两个连接工厂各保留一个用例，断言调用 `useTlsWithNoVerification()`；`prepare` 移除 `env` 赋值                    |

## 4. 数据模型设计

不涉及。本次无表结构、字段或数据结构变更。

## 5. 性能设计

TLS 握手发生在建立新 AMQP 连接时，连接由 `CachingConnectionFactory` 复用，对现有生产消费吞吐无额外改造。不涉及缓存、线程池或批量逻辑调整。

## 6. API接口设计

不涉及。本次无对外 HTTP 接口新增、修改或删除。

## 7. 安全设计

- 鉴权：不涉及。MQ 账号、密码与 vhost 权限保持不变。
- 敏感信息：MQ 地址密文与凭据仅存于 Nacos，不进入代码仓；Issue、PR 与本文档均以 x.x.x.x 表示地址，不记录真实 IP 与密文。
- 硬编码：不涉及。未新增任何硬编码凭据或地址，TLS 启用逻辑不新增配置常量。
- 审计日志：不涉及。连接初始化日志沿用现有 logger 输出，不打印凭据。
- 传输安全：连接统一启用 TLS（`useTlsWithNoVerification()`），适配内网自签证书；证书链与主机名校验豁免范围由原仅 `prod` 环境扩大到 `prod` / `beta` / `gamma` 及本地联调全部运行环境（两个连接工厂无条件调用），属于内网信任模型下的风险接受；后续应通过 trustStore 校验内网自签 CA / 证书链并启用主机名校验，风险接受与后续项见第 8 节。

## 8. 发布设计

- 配置变更（人工，Nacos）：`openlibing-beta` / `openlibing-gamma` 的 `cicd` 配置中，`cicd.rabbitmq.port` 由 `5672` 改为 `5671`，`cicd.rabbitmq.ip` 由旧地址密文替换为新地址密文；变更原因：MQ 迁移至云上实例并开启 TLS。账号、密码、vhost 不变。
- 应用发布：发布 `openlibing-cicd` 新版本，使 beta/gamma 实例使用新代码连接云上 MQ。本地联调环境需同步更新 `.local/nacos-config/OPENLIBING/cicd.properties` 的端口与地址密文（不入库）。
- 旧自建实例消息排空与补偿：MQ 实例整体切换前，需确认旧自建 RabbitMQ 各队列无积压、无未到 TTL 的延迟/重试消息、无未处理死信队列消息，必要时等待 TTL 到期或人工补推/转存；切换后确认旧实例无滞留事件、云上实例消费与流水线状态更新正常；如发现滞留消息则人工重放至云上实例对应队列。
- 回滚前置条件与方案：旧自建 RabbitMQ 实例及其队列/数据需在 beta/gamma 发布验收通过前保持保留（保留/下线时机由运维在切换验收通过后确认，下线前不得执行回滚）。旧实例仍在保留期时，在维护窗口内回退 `openlibing-cicd` 应用版本并将 Nacos `cicd.rabbitmq.port` / `cicd.rabbitmq.ip` 恢复为旧自建实例配置；旧实例已下线时不具备恢复 Nacos 原配置回滚的条件，只能前滚修复或由运维从备份恢复旧实例后再回滚。代码为无状态配置逻辑，无本地持久化数据迁移；旧实例在途消息按上一条执行排空与补偿确认。
- 安全风险接受与后续项：`useTlsWithNoVerification()` 关闭证书链与主机名校验，豁免范围由原仅 `prod` 扩大到 `prod` / `beta` / `gamma` 与本地联调全部运行环境；当前接受该内网自签证书场景下的风险，后续通过 trustStore 校验内网自签 CA 与证书链并启用主机名校验。
- 数据库变更：本次不涉及，无 Liquibase 变更与人工迁移 SQL。

## 设计自检核对表

| 检查项                             | 结论               | 依据或原因                                                                                                            |
| ---------------------------------- | ------------------ | --------------------------------------------------------------------------------------------------------------------- |
| 架构与跨仓影响面                   | 不适用             | 仅修改 openlibing-cicd 连接工厂配置逻辑，无跨仓调用变化                                                               |
| 接口契约 / 接口授权                | 不适用             | 无 HTTP 接口变动                                                                                                      |
| 数据模型 / 表结构与索引            | 不适用             | 无数据库变更                                                                                                          |
| 敏感数据全链路                     | 符合               | 地址密文仅存于 Nacos，文档与远端描述统一脱敏为 x.x.x.x                                                                |
| 安全传输                           | 符合（带豁免说明） | 连接统一启用 TLS，但证书链与主机名校验豁免范围由仅 prod 扩大到全部运行环境，风险接受与 trustStore 后续项见第 7 / 8 节 |
| 发布设计                           | 符合               | 已列明 Nacos 配置变更、应用发布顺序与回滚方式                                                                         |
| 数据库迁移（Liquibase / 人工 SQL） | 不适用             | 本次无数据库变更                                                                                                      |
| 运行期 DDL / DML 语句              | 不适用             | 本次无新增或修改的数据库语句                                                                                          |
