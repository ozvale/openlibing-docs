# 【openlibing-codecheck】灰度环境搭建和切换 — 三仓实现对比

## 一、对照范围

| 仓库          | 取证基线                                                                                                                                                           | 适用范围                                                         |
| ------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------- |
| CodeCheck     | [原 master 7e209dec](https://gitcode.com/openlibing/openlibing-codecheck/tree/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83) 与[本次设计](design.md)                    | 基于原服务接入，保留业务链路                                     |
| CICD          | [Issue 591](https://gitcode.com/openlibing/openlibing-cicd/issues/591)、[PR 750](https://gitcode.com/openlibing/openlibing-cicd/pull/750)，`627ee9f0` → `84ce9f7f` | 快照中 13 个生产文件、5 个测试文件。参考消息隔离和共享数据库方案 |
| vulnerability | [主仓 master 快照 8f5f97bb](https://gitcode.com/openlibing/openlibing-vulnerability/tree/8f5f97bb968da56d4076da71fbcf260d6af301df)                                 | 以启动、选路、条件装配源码为准                                   |

对照以指定代码版本为准。环境参数和实际流量去向需在部署后核验。

## 二、启动、注册与选路

| 对比项       | CodeCheck                                                                                   | CICD PR 750                          | vulnerability                            |
| ------------ | ------------------------------------------------------------------------------------------- | ------------------------------------ | ---------------------------------------- |
| 启动参数     | start.sh 注入 APP_VERSION，缺省 stable，Dockerfile 不改                                     | start.sh 透传，Dockerfile 另设默认值 | start.sh 透传，Dockerfile 未设置该默认值 |
| 配置列表覆盖 | beta、gama、prod 保留原五项，支持 NACOS_CONFIG_IMPORT                                       | PR 仅改 prod                         | beta、gama、prod 支持                    |
| 服务注册     | 同名服务用 metadata.version 区分                                                            | 同左                                 | 同左                                     |
| 负载均衡     | 注册、配置、选择器分离，读取本机 APP_VERSION                                                | 同类结构，增加公共版本常量类         | 注册、配置、选择器分离                   |
| 本机版本     | 缺失和空白按 stable，其余去除首尾空格                                                       | 同左                                 | 同左                                     |
| 目标实例版本 | 缺失和空白按 stable，其余去除首尾空格                                                       | 同左                                 | 缺失或空串按 stable，其余精确匹配        |
| 调用策略     | 同版优先，再回落 stable。两者均无且存在其他实例时，稳定调用方返回空响应，灰度调用方全量轮询 | 同左                                 | 同左                                     |
| 选路告警     | 按目标服务对连续异常告警一次，命中同版或稳定实例后重置                                      | 灰度全量回退时逐次告警               | 灰度全量回退时逐次告警                   |

## 三、任务、消息与数据

| 对比项       | CodeCheck                                                                                       | CICD PR 750                                        | vulnerability                           |
| ------------ | ----------------------------------------------------------------------------------------------- | -------------------------------------------------- | --------------------------------------- |
| 全局调度     | XXL、规则集任务、整点扫描只在稳定组启用                                                         | XXL 与 ScheduleTaskImpl 限稳定组                   | XXL 和业务调度条件装配，保留原 XXL 开关 |
| 业务入口     | 整点触发独立委托，ScheduleDelegateImpl 保留手动调用，Controller 不改                            | ScheduleTaskImpl 仅增加装配条件                    | 按定时类职责限制 Bean                   |
| 业务消息     | 部署时以 spring.rabbitmq.vhost 覆盖原值，每组连接本组 vhost。项目更名沿用独立连接且仅稳定组订阅 | 沿用原连接工厂，部署配置区分 vhost，无跨组投递改造 | 参考源码未发现同类 RabbitMQ 接入        |
| 共享库和迁移 | 保留 MySQL、MongoDB 及 Liquibase 执行顺序，无灰度表和 changeSet                                 | PR 未修改业务库、实体或迁移                        | 沿用原迁移配置                          |
| 任务归属     | 无 Redis 分组键、跨 vhost 发送或回调协议扩展                                                    | PR 未增加此类机制                                  | 无对应的扫描和 PR 归属逻辑              |

**CodeCheck 特有边界**。静态告警导出由受理组直接发送消息，可在本组验证文件。共享库中的扫描结果可能由稳定组调度，外部回调以实际接收组为准。lintrunner 动态检查项保留进程内状态。候选版本验证应按[验收清单](tasks.md)逐段记录实际处理实例。

## 四、代码依据

- CICD 的 [PR 文件列表](https://gitcode.com/openlibing/openlibing-cicd/pull/750/files)、[版本选择器](https://gitcode.com/openlibing/openlibing-cicd/blob/84ce9f7fb3365b76ef8eb46cb8e85dbcdfdb92e9/src/main/java/com/openlibing/cicd/common/config/loadbalancer/VersionLoadBalancer.java)、[生产配置](https://gitcode.com/openlibing/openlibing-cicd/blob/84ce9f7fb3365b76ef8eb46cb8e85dbcdfdb92e9/src/main/resources/application-prod.yaml)、[原连接工厂](https://gitcode.com/openlibing/openlibing-cicd/blob/627ee9f079e9b4f5bcf8e60cf9fc3afd7b8bc7db/src/main/java/com/openlibing/cicd/common/config/rabbitmq/RabbitConnectionFactoryConfig.java) 和 [原流水线结果上报](https://gitcode.com/openlibing/openlibing-cicd/blob/627ee9f079e9b4f5bcf8e60cf9fc3afd7b8bc7db/src/main/java/com/openlibing/cicd/business/listener/PipelineEventConsumer.java)。
- vulnerability 的 [版本选择器](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/java/com/openlibing/common/config/loadbalancer/VersionLoadBalancer.java)、[启动脚本](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/start.sh)、[版本注册与 Liquibase](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/resources/application.yaml) 和 [XXL 配置](https://gitcode.com/openlibing/openlibing-vulnerability/blob/8f5f97bb968da56d4076da71fbcf260d6af301df/src/main/java/com/openlibing/common/config/XxlJobConfig.java)。
- CodeCheck 的 [RabbitMQ 连接工厂](https://gitcode.com/openlibing/openlibing-codecheck/blob/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/java/com/openlibing/codecheck/common/config/rabbitmq/RabbitConnectionFactoryConfig.java)和[原整点任务](https://gitcode.com/openlibing/openlibing-codecheck/blob/7e209dec3a30ee01ad2077f3bf1b9ecefe532f83/src/main/java/com/openlibing/codecheck/business/impl/ScheduleDelegateImpl.java)。
