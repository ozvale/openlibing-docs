# 技术方案

## 1. 版本标识与透传

| 位置                                  | 变更                                                                   |
| ------------------------------------- | ---------------------------------------------------------------------- |
| `src/main/resources/application.yaml` | `spring.cloud.nacos.discovery.metadata.version: ${APP_VERSION:stable}` |
| `start.sh`                            | `$RASP_OPTS \` 后新增 `-DAPP_VERSION="${APP_VERSION:-stable}" \`       |

- 平台侧（beta/gama/prod）的 `spring.config.import` 已有 Nacos 配置，`metadata.version` 写在公共 `application.yaml`，无需改 profile 文件。
- 空串/纯空白统一规范化：`OnStableVersionCondition` 与 `VersionLoadBalancer` 构造期都将空/空白视为 `stable`，与 Nacos 未设版本 metadata 的实例处理一致。

## 2. 新增类（包 `com.openlibing.platformrelease.common.config`）

> 包名放在本仓根包 `com.openlibing.platformrelease` 下，避免与 `openlibing-common` SDK 的 `com.openlibing.common` 冲突；Spring Boot 默认组件扫描 `com.openlibing.platformrelease` 可覆盖。

| 文件                                                | 职责                                                                                                                                                                                                                       |
| --------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ConditionalOnStableVersion.java`                   | 条件注解，`@Conditional(OnStableVersionCondition.class)`                                                                                                                                                                   |
| `OnStableVersionCondition.java`                     | 读 `environment.getProperty("APP_VERSION", "stable")`，null/blank/trim 后等于 `stable` 返回 true；context/environment 为 null 时放行返回 true（向后兼容）                                                                  |
| `loadbalancer/VersionLoadBalancer.java`             | `ReactorServiceInstanceLoadBalancer` 实现，见下节                                                                                                                                                                          |
| `loadbalancer/VersionLoadBalancerConfig.java`       | 不标 `@Configuration`；提供 `@Bean reactorServiceInstanceLoadBalancer(Environment, LoadBalancerClientFactory, ObjectProvider<ServiceInstanceListSupplier>)`，serviceId 取 `loadBalancerClientFactory.getName(environment)` |
| `loadbalancer/VersionLoadBalancerRegistration.java` | `@Configuration @LoadBalancerClients(defaultConfiguration = VersionLoadBalancerConfig.class)`，全局注册                                                                                                                    |

### VersionLoadBalancer 选择逻辑

1. supplier 为空/实例列表为空 → `EmptyResponse`。
2. 过滤 `metadata.version == localVersion`（null/空视为 `stable`）。
3. 无同版本 → 过滤 `stable`。
4. 仍为空：
   - `localVersion == stable` → `EmptyResponse`（fail-fast，稳定流量不打灰度实例）；
   - 灰度调用方 → WARN 日志 + 降级全量实例 Round-Robin。
5. 命中集合内用 CAS `incrementAndGetModulo` 做 Round-Robin 选取。

常量：`VERSION_METADATA_KEY = "version"`、`STABLE = "stable"`、`localVersion` 构造期从 `environment.getProperty("APP_VERSION", "stable")` 读取一次并缓存。

## 3. 定时任务禁用

对全部 `@Scheduled` 所在 Bean 增加 `@ConditionalOnStableVersion`（参考实现共 5 个，本仓无 XXL-JOB / MQ 监听器）：

| 类                                          | 现有注解                                                  | 新增                          |
| ------------------------------------------- | --------------------------------------------------------- | ----------------------------- |
| `common/job/PlatformWorkJobs`               | `@Configuration @EnableScheduling`                        | `@ConditionalOnStableVersion` |
| `common/job/SyncIssueOwnerJobs`             | `@Configuration @EnableScheduling @Slf4j`                 | `@ConditionalOnStableVersion` |
| `common/job/UpdateAutomationJobs`           | `@Configuration @EnableScheduling @Slf4j`                 | `@ConditionalOnStableVersion` |
| `common/job/LtsScanTaskJobs`                | `@Configuration @EnableScheduling @Slf4j`                 | `@ConditionalOnStableVersion` |
| `business/schedule/DashboardReportSchedule` | `@RefreshScope @EnableAsync @EnableScheduling @Component` | `@ConditionalOnStableVersion` |

- 5 个类同时承载 `@EnableScheduling`，灰度实例下全部不创建时 Spring 调度基础设施也不会被启用。
- 无 MQ 监听器、无 `@XxlJob`、无 `CommandLineRunner/ApplicationRunner`；`DashboardBackfillService` 的 `@Async` 非定时任务，保留。
- LoadBalancer 依赖由 `openlibing-common` 传递引入，无需修改 `pom.xml`。

## 4. 测试

| 测试类                                     | 覆盖点                                                                                                                                           |
| ------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| `.../loadbalancer/VersionLoadBalancerTest` | 同版本亲和、stable 回退、无版本 metadata 视为 stable、无匹配降级 Round-Robin、无实例空响应、stable 调用方 fail-fast、APP_VERSION 空串视为 stable |
| `.../OnStableVersionConditionTest`         | APP_VERSION 未设/stable/空串/空白匹配，canary/任意非 stable 不匹配，context/environment null 兜底                                                |
| `.../ConditionalSchedulingTest`            | `ApplicationContextRunner` 验证条件 Bean 在未设/stable 时存在、canary 时不存在                                                                   |

## 5. 影响范围

| 文件/模块                                                       | 变更                                          |
| --------------------------------------------------------------- | --------------------------------------------- |
| `common/config/ConditionalOnStableVersion.java`                 | 新增                                          |
| `common/config/OnStableVersionCondition.java`                   | 新增                                          |
| `common/config/loadbalancer/*`                                  | 新增 3 个类                                   |
| `common/job/*`（4 个）                                          | 加 `@ConditionalOnStableVersion`              |
| `business/schedule/DashboardReportSchedule.java`                | 加 `@ConditionalOnStableVersion`              |
| `src/main/resources/application.yaml`                           | 增加 Nacos discovery metadata.version         |
| `start.sh`                                                      | 增加 `-DAPP_VERSION="${APP_VERSION:-stable}"` |
| `src/test/java/com/openlibing/platformrelease/common/config/**` | 新增 3 个测试类                               |

不变更任何对外 HTTP 接口、数据库 schema 与配置中心结构；未设置 `APP_VERSION` 时所有行为与改造前一致。
