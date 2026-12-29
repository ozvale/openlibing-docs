# SCA 灰度发布架构接入 — 技术设计

## 方案概述

在 `openlibing-sca` 本仓适配 `openlibing-vulnerability` 的灰度架构：以 `APP_VERSION` 为统一版本标识，通过 Nacos 元数据、Spring Cloud LoadBalancer 和 Spring 条件注解完成版本路由及稳定版定时任务隔离，不引入新依赖或跨仓 SDK 修改。同时吸收 `openlibing-cicd` PR #750 的落地口径：版本归一常量、stable 快速失败日志、Dockerfile 默认版本。

## 已确认决策

| 决策          | 结论                                      | 理由                                                          |
| ------------- | ----------------------------------------- | ------------------------------------------------------------- |
| 接入位置      | SCA 本仓实现                              | 避免 SDK 跨仓改造和版本发布前置                               |
| 版本来源      | `APP_VERSION`，默认 `stable`              | 与参考服务及部署契约一致                                      |
| 路由方式      | 全局 `ReactorServiceInstanceLoadBalancer` | 当前依赖为 Spring Cloud LoadBalancer 5.0.3，无 Netflix Ribbon |
| 同版本无候选  | 回退 stable                               | 保证跨服务灰度契约未完全接入时的兼容性                        |
| stable 无候选 | 返回空结果并快速失败，记录 WARN           | 阻止稳定流量误入其他灰度版本，并留下排障证据                  |
| 灰度无候选    | 全量轮询并记录 WARN                       | 保留参考实现的灰度可用性取舍                                  |
| 版本归一      | `GrayReleaseConstants.normalizeVersion`   | 调用方与实例两侧统一 trim / 空白口径，对齐 cicd PR #750       |
| 镜像默认版本  | Dockerfile `ENV APP_VERSION=stable`       | 对齐 cicd PR #750（vulnerability #167 不 bake，用户确认采用） |
| 定时任务      | 9 个任务 Bean 仅 stable 创建              | 避免灰度与稳定实例重复调度                                    |
| RabbitMQ      | 不修改                                    | 用户明确选择仅对齐参考 PR 的任务隔离范围                      |
| 配置导入      | 3 个线上 profile 支持环境变量覆盖         | 对齐 PR #172，默认值保持不变                                  |
| SDK           | 不修改、不升级                            | 现有 `openlibing-common` 已传递 LoadBalancer 依赖             |

## 架构与数据流

1. 部署系统设置 `APP_VERSION`；未设置或空白值均按 `stable`。
2. `start.sh` 将版本传入 JVM，Spring `Environment` 可读取该值。
3. Nacos discovery 将版本写入实例 `metadata.version`。
4. Feign 基于服务名发现实例后，由全局 `VersionLoadBalancer` 选择目标实例。
5. 任务类上的 `@ConditionalOnStableVersion` 在 Bean 创建前读取同一版本属性；非 stable 实例不创建这些任务 Bean。
6. 固定 URL 的 Feign Client 不经过服务发现，不进入版本 LoadBalancer。

## 版本路由算法

设本实例版本为 `localVersion`：

1. 从目标服务实例列表筛选 `metadata.version == localVersion`，有候选则轮询选择。
2. 无同版本候选时筛选 `stable`；缺少 `version` 元数据的实例视为 `stable`。
3. 仍无候选时：
   - `localVersion=stable`：返回 `EmptyResponse`，不降级到其他显式灰度版本。
   - 其他版本：记录包含 serviceId、localVersion、实例数量的 WARN，并在全部实例中轮询。
4. 原始实例列表为空时直接返回 `EmptyResponse`。
5. 同版本或 stable 候选集大于一个实例时使用原子计数器轮询。
6. 本实例版本与实例 `metadata.version` 均先经 `GrayReleaseConstants.normalizeVersion` 归一（null / 空白 → stable，其余 trim），避免带空白的灰度实例被误判为不匹配而静默回退 stable。

不新增请求头，不新增 Feign `RequestInterceptor`，既有认证拦截器保持原样。

## 稳定版条件

`OnStableVersionCondition` 通过 `GrayReleaseConstants.APP_VERSION_PROPERTY` 读取 `Environment.getProperty(...)`，并经 `GrayReleaseConstants.normalizeVersion` 归一后与 stable 比较：

- 未设置、`null`、空串或纯空白：匹配，按 stable。
- `stable`（忽略首尾空白）：匹配。
- 其他任意值：不匹配。
- 为与参考实现保持兼容，条件上下文或 Environment 为 `null` 时放行。

注解目标为类型，应用于 9 个任务类。`ScheduledTaskConfiguration` 调度线程池保留；灰度实例没有这些任务 Bean，因此不会注册对应的 `@Scheduled` 方法。

## Nacos 配置导入

beta、gama、prod 使用：

```yaml
spring:
  config:
    import: ${NACOS_CONFIG_IMPORT:optional:nacos:application,optional:nacos:sca}
```

- 未设置环境变量时与原有两个 import 项等价。
- 设置后允许部署侧覆盖，无需修改源码和重新打包。
- local 使用本地 `sca.properties` 且禁用 Nacos，不做修改。

## 涉及文件

### 新增主代码

| 文件                                                              | 说明                                       |
| ----------------------------------------------------------------- | ------------------------------------------ |
| `common/config/ConditionalOnStableVersion.java`                   | 稳定版条件注解                             |
| `common/config/GrayReleaseConstants.java`                         | 版本属性键、stable 常量与 normalizeVersion |
| `common/config/OnStableVersionCondition.java`                     | APP_VERSION 条件判断                       |
| `common/config/loadbalancer/VersionLoadBalancer.java`             | 版本亲和与回退算法                         |
| `common/config/loadbalancer/VersionLoadBalancerConfig.java`       | LB 子上下文 Bean 配置，不进组件扫描        |
| `common/config/loadbalancer/VersionLoadBalancerRegistration.java` | 全局 LoadBalancer 注册                     |

以上路径均位于 `src/main/java/com/openlibing/sca/`。

### 修改主代码与配置

| 文件                                              | 操作                                                                                                                              |
| ------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| `common/schedule/PRCombinedListenerSchedule.java` | 增加稳定版条件                                                                                                                    |
| `common/schedule/MindClusterLicenseSchedule.java` | 增加稳定版条件                                                                                                                    |
| `common/schedule/LicenseCacheSchedule.java`       | 增加稳定版条件                                                                                                                    |
| `common/schedule/AutoBinaryLicenseSchedule.java`  | 增加稳定版条件                                                                                                                    |
| `common/schedule/PendingCountSchedule.java`       | 增加稳定版条件                                                                                                                    |
| `common/schedule/DashboardReportSchedule.java`    | 增加稳定版条件                                                                                                                    |
| `common/schedule/ManualVersionScanSchedule.java`  | 增加稳定版条件                                                                                                                    |
| `common/schedule/MongoCompensationSchedule.java`  | 增加稳定版条件                                                                                                                    |
| `common/schedule/VersionScanSchedule.java`        | 增加稳定版条件                                                                                                                    |
| `src/main/resources/application.yaml`             | 注册版本元数据                                                                                                                    |
| `src/main/resources/application-beta.yaml`        | 支持 NACOS_CONFIG_IMPORT                                                                                                          |
| `src/main/resources/application-gama.yaml`        | 支持 NACOS_CONFIG_IMPORT                                                                                                          |
| `src/main/resources/application-prod.yaml`        | 支持 NACOS_CONFIG_IMPORT                                                                                                          |
| `start.sh`                                        | 传递 APP_VERSION                                                                                                                  |
| `Dockerfile`                                      | 增加 ENV APP_VERSION=stable                                                                                                       |
| `analysis/controller/OpenScanController.java`     | 调度 Bean 改为 `ObjectProvider` 可选注入；`/versionSchedule` 在 Bean 缺失时返回明确失败（第二轮检视修正，业务 commit `261b0e64`） |

### 新增测试

| 文件                                                    | 覆盖点                                                              |
| ------------------------------------------------------- | ------------------------------------------------------------------- |
| `OnStableVersionConditionTest.java`                     | 默认、空白、stable、非 stable 与兼容分支                            |
| `ConditionalSchedulingTest.java`                        | Spring 上下文中条件 Bean 的创建与缺席                               |
| `ScheduledStableVersionContractTest.java`               | 9 个 SCA 任务类均应用稳定版条件                                     |
| `loadbalancer/VersionLoadBalancerTest.java`             | 同版本、回退、降级、空实例、快速失败及 trim/blank 归一              |
| `loadbalancer/VersionLoadBalancerRegistrationTest.java` | 全局 defaultConfiguration 注册关系                                  |
| 灰度上下文启动与全仓静态契约扫描用例                    | 灰度上下文可启动；禁止非条件 Bean 以 required 方式依赖 9 个调度类型 |

以上测试位于 `src/test/java/com/openlibing/sca/common/config/` 对应包下。

## 错误处理与可观测性

- 无实例沿用 LoadBalancer 的空响应语义，不自定义业务异常。
- stable 快速失败与灰度全量降级均记录 WARN：灰度全量降级含 serviceId、localVersion、实例数量，stable 快速失败仅含 serviceId（第二轮复核口径）；均不记录请求体、凭证或完整实例地址。
- stable 快速失败由现有 Feign 调用链向上传递，便于发现目标服务版本配置异常。
- 不新增 metrics 或审计链路，避免超出参考实现范围。

## 风险与缓解

| 风险                    | 处理                                                                                                                               |
| ----------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| 被调服务未注册 version  | 视为 stable，保持调用可用                                                                                                          |
| stable 目标只剩灰度实例 | 快速失败，防止稳定流量串版                                                                                                         |
| 灰度目标无同版及 stable | 全量轮询并 WARN，属于参考实现的可用性取舍                                                                                          |
| 灰度实例仍消费 RabbitMQ | 用户接受的剩余风险，本次不改 MQ；部署侧可用 `sca-gray` Nacos dataId 覆盖 MQ 连接到灰度 vhost/队列作配置级缓解（cicd PR #750 口径） |
| 部署未注入 APP_VERSION  | 默认 stable，保持现有行为；灰度部署必须显式注入                                                                                    |
| 本地修改混入提交        | 仅暂存本设计列出的业务文件，提交前检查 diff                                                                                        |

## 跨仓影响

本需求只修改 `openlibing-sca` 与本文档。完整灰度链路依赖被调服务及部署系统采用同一 `version` / `APP_VERSION` 契约，但不要求本次修改这些仓库。

## 验证策略

1. 新增并运行条件、LoadBalancer 和任务契约测试。
2. 校验 beta、gama、prod YAML 可解析且占位符保留。
3. 校验 `start.sh` Bash 语法和默认版本参数。
4. 执行 `python scripts/run-mvn.py clean test`。
5. 用户在部署环境验证 stable/灰度注册、路由及定时任务行为；本地测试不替代联调。
6. `bash -n start.sh`（Git Bash）与 Dockerfile `ENV APP_VERSION=stable` 文本检查。
