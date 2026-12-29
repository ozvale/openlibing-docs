# SCA 灰度发布架构接入

## 需求背景

`openlibing-sca` 需要与 `openlibing-vulnerability` 已落地的灰度发布架构对齐，使稳定实例与灰度实例能够并存：

- 通过 `APP_VERSION` 标识实例版本并注册到 Nacos。
- 基于服务发现的 Feign 调用按版本亲和路由，稳定流量不误入灰度实例。
- 灰度实例不执行 `@Scheduled` 定时任务，避免与稳定实例重复调度。
- 各线上环境可通过 `NACOS_CONFIG_IMPORT` 覆盖 Nacos 配置导入项，且默认行为不变。

## 参考实现

- 灰度架构：`openlibing/openlibing-vulnerability` PR #167，合并提交 `90f60d26ddf04d71f220ef19cbdf497c38116c5f`。
- Nacos 配置导入覆盖：同仓 PR #172。
- 二次参考：`openlibing/openlibing-cicd` PR #750（版本归一常量、stable 快速失败日志、Dockerfile 默认版本、灰度 MQ 配置级隔离口径）。

## 功能描述

### 本次实现

1. 公共配置新增 `spring.cloud.nacos.discovery.metadata.version: ${APP_VERSION:stable}`。
2. `start.sh` 增加 `-DAPP_VERSION="${APP_VERSION:-stable}"`，Dockerfile 增加 `ENV APP_VERSION=stable`，未注入时默认稳定版。
3. 在 `com.openlibing.sca.common.config` 下实现稳定版条件注解、条件判断及 `GrayReleaseConstants` 版本归一常量。
4. 在 `com.openlibing.sca.common.config.loadbalancer` 下实现全局版本亲和 LoadBalancer。
5. 为 9 个现有 `@Scheduled` 任务类增加稳定版条件。
6. beta、gama、prod 的 Nacos 导入配置改为 `NACOS_CONFIG_IMPORT` 占位符，默认值保持 `application,sca`。
7. 增加条件、路由（含 trim/blank 归一）、全局注册和 SCA 定时任务契约测试，并执行 YAML、启动脚本和完整 Maven 测试验证。

### 明确不做

- 不修改 RabbitMQ Listener 或其消费容器；灰度实例仍可能消费共享队列，作为已接受的剩余风险记录。
- 不修改 HTTP 主动请求触发的异步任务。
- 不修改固定 URL 的 `OpenlibingSbomClient` 调用方式。
- 不修改业务接口语义、数据库模型、部署仓或其他业务仓（例外：`OpenScanController` 调度 Bean 改为 `ObjectProvider` 可选注入，灰度实例上 `/versionSchedule` 在 Bean 缺失时返回明确失败，见复核修正记录第二轮）。
- 不将灰度版本标签用于认证或授权。
- 不清理现有无效 Ribbon 配置，避免无关变更。

## 验收标准

- [ ] 未设置 `APP_VERSION` 时实例按 `stable` 注册，现有定时任务正常创建，默认行为兼容。
- [ ] 灰度实例注册自身版本；基于服务发现的 Feign 调用优先选择同版本实例。
- [ ] 无同版本实例时回退 stable；无版本元数据的目标实例按 stable 处理。
- [ ] stable 调用方在无同版本及 stable 实例时快速失败，不路由到其他灰度版本。
- [ ] 灰度调用方在无同版本及 stable 实例时降级全量轮询并记录 WARN。
- [ ] 9 个 `@Scheduled` 任务类仅在 stable 实例创建；除 `OpenScanController` 在灰度实例 Bean 缺失时对 `/versionSchedule` 返回明确失败外，其余 HTTP 与 RabbitMQ 行为不变。
- [ ] beta、gama、prod 未设置 `NACOS_CONFIG_IMPORT` 时仍导入 `application` 和 `sca`，设置后可覆盖。
- [ ] 相关单元测试、YAML/脚本检查及 `python scripts/run-mvn.py clean test` 通过。
- [ ] 真实 Nacos 路由和灰度任务行为由用户在部署环境自测确认。

## 影响范围

- 业务仓：仅 `openlibing-sca`。
- 模块：`common.config`、`common.config.loadbalancer`、`common.schedule`、`analysis.controller`（`OpenScanController` 可选注入与降级响应）、环境配置和启动脚本。
- 跨服务契约：被调服务需注册 `metadata.version` 才能获得完整同版本路由；未接入时按 stable 兼容。
- 部署前置：灰度实例由部署系统注入非 stable 的 `APP_VERSION`；部署仓修改不在本次范围。

## 流程与关联

- 流程模式：Full。
- 业务分支：继续使用 `ms_gary`，现有本地 Redis 与测试文件不纳入提交。
- 业务 Issue：用户明确要求本次不创建。根据仓库硬规则，未补充业务 Issue 前不得创建业务 PR。
