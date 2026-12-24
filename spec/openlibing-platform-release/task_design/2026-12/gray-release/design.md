# openlibing-platform-release 灰度发布技术设计

## 1. 设计目标

在不大改现有服务契约的前提下，为 `openlibing-platform-release` 增加以下能力：

1. 用 `APP_VERSION` 标识实例版本，并注册到 Nacos metadata。
2. 用自定义 Spring Cloud LoadBalancer 实现下游调用的版本亲和。
3. 用 Spring 条件装配隔离灰度实例的定时任务。
4. 允许通过 `NACOS_CONFIG_IMPORT` 覆盖各环境 Nacos 配置导入，支持灰度实例使用独立 Data ID。
5. 保持存量部署和本地开发默认行为兼容。

## 2. 版本标识与注册

### 2.1 版本来源

- 实例版本统一读取环境变量/系统属性 `APP_VERSION`。
- 未设置、空串或空白均规范化为 `stable`。
- `start.sh` 启动 Java 进程时透传 `-DAPP_VERSION="${APP_VERSION:-stable}"`，保证容器环境变量可被 Spring 读取。
- `application.yaml` 中注册：

```yaml
spring:
  cloud:
    nacos:
      discovery:
        secure: true
        metadata:
          version: ${APP_VERSION:stable}
```

### 2.2 版本元数据消费规则

- 目标实例的 `metadata.version` 为 `null` 或空串时，按 `stable` 处理，兼容尚未接入灰度标记的旧服务。
- 非空值按字符串精确匹配版本。

## 3. 版本亲和负载均衡

### 3.1 Bean 装配

- `VersionLoadBalancerRegistration` 使用 `@Configuration` +
  `@LoadBalancerClients(defaultConfiguration = VersionLoadBalancerConfig.class)`，为所有 Feign/LoadBalanced 服务注册默认 LB 配置。
- `VersionLoadBalancerConfig` 不标注 `@Configuration`，不进入组件扫描，避免在父上下文创建无 `serviceId` 的实例；它只在每个服务的 LB 子上下文中提供 `ReactorLoadBalancer<ServiceInstance>` Bean。
- 该 Bean 通过 `LoadBalancerClientFactory#getName(environment)` 取自当前服务名，通过 `ObjectProvider<ServiceInstanceListSupplier>` 获取实例列表，并覆盖 Spring Cloud LoadBalancer 默认 `RoundRobinLoadBalancer`。
- 包名放在本仓根包 `com.openlibing.platformrelease.common.config` 下，避免与 `openlibing-common` SDK 的 `com.openlibing.common` 冲突。

### 3.2 选择算法

`VersionLoadBalancer` 构造时读取一次 `APP_VERSION` 并缓存为 `localVersion`，每次调用按以下顺序选择：

1. 实例列表为空：返回 `EmptyResponse`。
2. 筛选 `effectiveVersion == localVersion` 的实例；非空则在其中 Round-Robin 选择。
3. 同版本候选为空时，筛选 `effectiveVersion == stable` 的实例；非空则在其中 Round-Robin 选择。
4. 同版本与 `stable` 均无候选时：
   - `localVersion == stable`：返回 `EmptyResponse`，稳定调用方 fail-fast，避免稳定流量误落到灰度实例。
   - `localVersion != stable`：在全部实例上 Round-Robin 选择并输出 WARN，避免跨仓灰度契约未就绪时阻塞业务。
5. Round-Robin 下标通过 `AtomicInteger` 和 CAS 递增取模，线程安全。

### 3.3 场景汇总

| 调用方版本 | 下游实例                                   | 结果                           |
| ---------- | ------------------------------------------ | ------------------------------ |
| `stable`   | 存在 `stable`（含无 version）              | 在 stable 实例间 Round-Robin   |
| `stable`   | 仅有非 stable 实例                         | `EmptyResponse`（无可用实例）  |
| `gray-x`   | 存在 `gray-x`                              | 在 `gray-x` 实例间 Round-Robin |
| `gray-x`   | 无 `gray-x`，存在 `stable`                 | 在 stable 实例间 Round-Robin   |
| `gray-x`   | 无 `gray-x`，无 `stable`，存在其他版本实例 | 全量 Round-Robin + WARN        |
| 任意       | 下游无任何实例                             | `EmptyResponse`                |

## 4. 灰度实例的定时任务隔离

### 4.1 条件注解

- 新增 `@ConditionalOnStableVersion` 与 `OnStableVersionCondition`。
- 条件求值读取 Spring `Environment` 中的 `APP_VERSION`，缺省为 `stable`；`null`、空白或 trim 后等于 `stable` 时匹配，其余值不匹配。
- `ConditionContext` 或 `Environment` 为空时放行，保持本地单测/旧环境兼容。

### 4.2 应用范围

对全部 `@Scheduled` 所在 Bean 增加 `@ConditionalOnStableVersion`：

| 类                                          | 现有注解                                                  | 新增                          |
| ------------------------------------------- | --------------------------------------------------------- | ----------------------------- |
| `common/job/PlatformWorkJobs`               | `@Configuration @EnableScheduling`                        | `@ConditionalOnStableVersion` |
| `common/job/SyncIssueOwnerJobs`             | `@Configuration @EnableScheduling @Slf4j`                 | `@ConditionalOnStableVersion` |
| `common/job/UpdateAutomationJobs`           | `@Configuration @EnableScheduling @Slf4j`                 | `@ConditionalOnStableVersion` |
| `common/job/LtsScanTaskJobs`                | `@Configuration @EnableScheduling @Slf4j`                 | `@ConditionalOnStableVersion` |
| `business/schedule/DashboardReportSchedule` | `@RefreshScope @EnableAsync @EnableScheduling @Component` | `@ConditionalOnStableVersion` |

- 5 个类同时承载 `@EnableScheduling`，灰度实例下全部不创建时 Spring 调度基础设施也不会被启用。
- 本仓无 MQ 监听器、无 `@XxlJob`、无 `CommandLineRunner/ApplicationRunner`；`DashboardBackfillService` 的 `@Async` 非定时任务，保留。
- 灰度实例仅跳过后台定时任务，HTTP 接口仍正常响应。

## 5. Nacos 配置导入覆盖

beta/gama/prod 的 `application-*.yaml` 将 `spring.config.import` 从固定列表改为：

```yaml
spring:
  config:
    import: ${NACOS_CONFIG_IMPORT:optional:nacos:application,optional:nacos:platform-release}
```

- 未设置 `NACOS_CONFIG_IMPORT` 时与原配置完全一致。
- 灰度部署可通过环境变量指定独立 Data ID，例如：
  `NACOS_CONFIG_IMPORT=optional:nacos:application,optional:nacos:platform-release-gray`。
  如灰度 Data ID 只包含覆盖项，需同时导入稳定配置作为基线。
- 稳定实例继续使用原 Data ID，不依赖灰度配置存在。

## 6. 测试

| 测试类                                     | 覆盖点                                                                                                                                           |
| ------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| `.../loadbalancer/VersionLoadBalancerTest` | 同版本亲和、stable 回退、无版本 metadata 视为 stable、无匹配降级 Round-Robin、无实例空响应、stable 调用方 fail-fast、APP_VERSION 空串视为 stable |
| `.../OnStableVersionConditionTest`         | APP_VERSION 未设/stable/空串/空白匹配，canary/任意非 stable 不匹配，context/environment null 兜底                                                |
| `.../ConditionalSchedulingTest`            | `ApplicationContextRunner` 验证条件 Bean 在未设/stable 时存在、canary 时不存在                                                                   |

三组灰度单测共 20 个用例，全部通过。

## 7. 影响范围

| 文件/模块                                                       | 变更                                                     |
| --------------------------------------------------------------- | -------------------------------------------------------- |
| `common/config/ConditionalOnStableVersion.java`                 | 新增                                                     |
| `common/config/OnStableVersionCondition.java`                   | 新增                                                     |
| `common/config/loadbalancer/*`                                  | 新增 3 个类                                              |
| `common/job/*`（4 个）                                          | 加 `@ConditionalOnStableVersion`                         |
| `business/schedule/DashboardReportSchedule.java`                | 加 `@ConditionalOnStableVersion`                         |
| `src/main/resources/application.yaml`                           | 增加 Nacos discovery metadata.version                    |
| `src/main/resources/application-beta.yaml`                      | `spring.config.import` 支持 `NACOS_CONFIG_IMPORT` 占位符 |
| `src/main/resources/application-gama.yaml`                      | `spring.config.import` 支持 `NACOS_CONFIG_IMPORT` 占位符 |
| `src/main/resources/application-prod.yaml`                      | `spring.config.import` 支持 `NACOS_CONFIG_IMPORT` 占位符 |
| `start.sh`                                                      | 增加 `-DAPP_VERSION="${APP_VERSION:-stable}"`            |
| `src/test/java/com/openlibing/platformrelease/common/config/**` | 新增 3 个测试类                                          |

不变更任何对外 HTTP 接口、数据库 schema 与配置中心结构；未设置 `APP_VERSION` 时所有行为与改造前一致。

## 8. 兼容性与风险

| 风险点                        | 处理方式                                                        |
| ----------------------------- | --------------------------------------------------------------- |
| 存量实例未设置 `APP_VERSION`  | 默认 `stable`，注册、调用和定时任务行为保持不变                 |
| 旧服务未提供 version metadata | 视为 `stable`，灰度调用方可回退到旧服务                         |
| 灰度实例误执行后台定时任务    | 五个定时任务类加 `@ConditionalOnStableVersion`，灰度不创建 Bean |
| 目标服务只有灰度实例          | 稳定调用方 fail-fast；结果需通过发布顺序和网关放量避免          |
| Nacos 配置覆盖错误            | 通过 `NACOS_CONFIG_IMPORT` 只在灰度实例显式设置，默认值不变     |
| 运行中修改版本或 vhost 等配置 | 需要滚动替换 Pod；不通过 `@RefreshScope` 热切实例版本与连接配置 |
| 回滚需要重新构建镜像          | 删除灰度工作负载并将 `APP_VERSION` 恢复 `stable` 后滚动替换     |
