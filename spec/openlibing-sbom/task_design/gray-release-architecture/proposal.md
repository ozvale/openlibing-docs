# 【openlibing】灰度环境搭建和切换：openlibing-sbom 灰度架构接入

关联 Issue: https://gitcode.com/openlibing/openlibing-sbom/issues/214

## 需求背景

openLiBing 平台推进灰度发布架构接入，需要让 `openlibing-sbom` 具备实例版本标识、灰度流量路由、灰度实例后台调度隔离以及环境配置切换能力。当前服务所有实例注册到 Nacos 时没有版本 metadata，Feign 调用使用默认轮询策略，缺少同版本亲和与稳定版本回退能力；同时 Quartz 定时任务和 XXL-Job 执行器在全部实例上无条件装配，灰度实例会与稳定实例重复触发后台任务。

本次参考 `openlibing-vulnerability` 的灰度落地实践，在 `openlibing-sbom` 接入版本 metadata、版本亲和负载均衡、灰度实例调度入口条件装配、Nacos 配置导入覆盖与 RabbitMQ vhost 隔离，默认未配置 `APP_VERSION` 时保持 `stable` 行为，不影响现有部署与接口契约。

## 功能描述

### 做什么

- 服务注册 metadata 增加实例版本标识 `spring.cloud.nacos.discovery.metadata.version=${APP_VERSION:stable}`。
- 启动脚本 `start-openlibing-sbom.sh` 通过 `-DAPP_VERSION="${APP_VERSION:-stable}"` 注入实例版本。
- `utils` 模块新增 `@ConditionalOnStableVersion` / `OnStableVersionCondition` 条件组件，以及 `VersionLoadBalancer`（含 `VersionLoadBalancerConfig`、`VersionLoadBalancerRegistration`），实现同版本优先、无匹配回退 `stable`、未配置 metadata 视为 `stable`、灰度调用方无匹配降级全量 Round-Robin 并输出 WARN、稳定调用方无匹配返回 `EmptyResponse` 的路由语义。
- 灰度实例禁用后台调度入口：`ScheduleBatchJobConfig`（Quartz 5 组任务）与 `XxlJobConfig`（XXL-Job executor）增加 `@ConditionalOnStableVersion`；`quartz/pom.xml` 显式声明 `utils` 依赖。
- `application-beta.properties`、`application-gama.properties`、`application-prod.properties` 的 Nacos `spring.config.import` 改为环境变量 `NACOS_CONFIG_IMPORT` 可覆盖，默认值与现状一致。
- MQ 灰度隔离通过 Nacos 配置独立 `spring.rabbitmq.vhost` 实现，`SbomMqConfig` 继续读取该配置项，监听器与模式切换器代码不变。
- 补充条件判断、负载均衡路由、调度配置在稳定/灰度场景下的单元测试。

### 不做什么

- 不修改现有 4 个 Feign 客户端及 SDK 内置 Feign 客户端名称，不新增 `url` 配置；现有服务名调用已走 Spring Cloud LoadBalancer。
- 非 Feign 调用（WebClient / OBS / Git 等）不纳入灰度路由。
- 不单独处理 `SbomRefreshStartupRecovery`。
- `BatchJobGracefulStopper` 保持启用，不加灰度条件。
- 不修改 HTTP 接口契约、业务逻辑语义与数据模型。
- 不修改 `Dockerfile` 中 ENV 注入方式，不修改基础 `application.properties` 的 classpath 配置导入。

## 验收标准

- [ ] Nacos 注册 metadata 包含 `version=${APP_VERSION:stable}`，未设置 `APP_VERSION` 时注册为 `stable`
- [ ] `APP_VERSION` 未设置、空串、空白或为 `stable` 时条件匹配；任意非 `stable` 值（如 `canary-v1`、`beta-20261026`）条件不匹配
- [ ] `VersionLoadBalancer` 满足：同版本优先、无同版本回退 `stable`、未配置/空 `metadata.version` 视为 `stable`、灰度调用方无匹配降级全量 Round-Robin 并输出 WARN、稳定调用方无匹配返回 `EmptyResponse`、无实例返回 `EmptyResponse`
- [ ] `APP_VERSION` 为灰度值时 `ScheduleBatchJobConfig` 与 `XxlJobConfig` 不装配 Bean；`stable` 或未设置时正常装配
- [ ] `application-beta.properties`、`application-gama.properties`、`application-prod.properties` 的 `spring.config.import` 支持 `NACOS_CONFIG_IMPORT` 覆盖，未设置时默认导入顺序与现状一致
- [ ] `start-openlibing-sbom.sh` 启动参数注入 `-DAPP_VERSION="${APP_VERSION:-stable}"`
- [ ] 灰度环境通过 Nacos 配置独立 `spring.rabbitmq.vhost`，`SbomMqConfig` 启动校验通过并连接到独立 vhost
- [ ] 相关单元测试全部通过，pre-commit 通过

## 影响范围

| 模块 / 文件                                                                                                 | 操作 | 说明                                                                            |
| ----------------------------------------------------------------------------------------------------------- | ---- | ------------------------------------------------------------------------------- |
| `utils/src/main/java/org/opensourceway/sbom/utils/config/ConditionalOnStableVersion.java`                   | 新增 | 稳定版本条件注解                                                                |
| `utils/src/main/java/org/opensourceway/sbom/utils/config/OnStableVersionCondition.java`                     | 新增 | 读取 `APP_VERSION` 的条件实现                                                   |
| `utils/src/main/java/org/opensourceway/sbom/utils/config/loadbalancer/VersionLoadBalancer.java`             | 新增 | 版本亲和负载均衡器                                                              |
| `utils/src/main/java/org/opensourceway/sbom/utils/config/loadbalancer/VersionLoadBalancerConfig.java`       | 新增 | LB Bean 配置（无 `@Configuration`）                                             |
| `utils/src/main/java/org/opensourceway/sbom/utils/config/loadbalancer/VersionLoadBalancerRegistration.java` | 新增 | `@LoadBalancerClients` 全局注册                                                 |
| `utils/pom.xml`                                                                                             | 修改 | 显式声明 `spring-cloud-starter-loadbalancer` 直接依赖（版本由 common BOM 管理） |
| `quartz/pom.xml`                                                                                            | 修改 | 显式声明 `utils` 模块依赖                                                       |
| `quartz/src/main/java/org/opensourceway/sbom/quartz/config/ScheduleBatchJobConfig.java`                     | 修改 | 增加 `@ConditionalOnStableVersion`，灰度实例禁用 5 组 Quartz 任务注册           |
| `sbom-web/src/main/java/org/opensourceway/sbom/config/XxlJobConfig.java`                                    | 修改 | 增加 `@ConditionalOnStableVersion`，灰度实例禁用 XXL-Job executor               |
| `sbom-web/src/main/resources/application.properties`                                                        | 修改 | 增加 Nacos discovery metadata version                                           |
| `sbom-web/src/main/resources/application-beta.properties`                                                   | 修改 | `spring.config.import` 支持 `NACOS_CONFIG_IMPORT` 覆盖                          |
| `sbom-web/src/main/resources/application-gama.properties`                                                   | 修改 | `spring.config.import` 支持 `NACOS_CONFIG_IMPORT` 覆盖                          |
| `sbom-web/src/main/resources/application-prod.properties`                                                   | 修改 | `spring.config.import` 支持 `NACOS_CONFIG_IMPORT` 覆盖                          |
| `start-openlibing-sbom.sh`                                                                                  | 修改 | java 启动参数增加 `-DAPP_VERSION="${APP_VERSION:-stable}"`                      |
| `sbom-web/src/test/java/org/opensourceway/sbom/utils/config/OnStableVersionConditionTest.java`              | 新增 | 条件判断单测                                                                    |
| `sbom-web/src/test/java/org/opensourceway/sbom/utils/config/ConditionalOnStableVersionTest.java`            | 新增 | 条件注解 Bean 装配单测                                                          |
| `sbom-web/src/test/java/org/opensourceway/sbom/config/loadbalancer/VersionLoadBalancerTest.java`            | 新增 | 路由语义单测                                                                    |
| `sbom-web/src/test/java/org/opensourceway/sbom/quartz/config/ScheduleBatchJobConfigTest.java`               | 新增 | Quartz 稳定/灰度装配单测                                                        |
| `sbom-web/src/test/java/org/opensourceway/sbom/config/XxlJobConfigTest.java`                                | 新增 | XXL-Job 稳定/灰度装配单测                                                       |

## 跨仓影响

无跨仓代码改动。本次仅修改 `openlibing-sbom` 单仓，并在 `openlibing-docs` 归档 SPEC 文档。`openlibing-common`、`openlibing-gateway`、`openlibing-framework` 与前端仓无需改动；环境侧需在灰度部署中设置 `APP_VERSION`、按需设置 `NACOS_CONFIG_IMPORT`，并在 Nacos 灰度配置中指定独立 `spring.rabbitmq.vhost`（RabbitMQ 侧提前创建对应 vhost 并完成账号授权）。
