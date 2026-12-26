# 【openlibing】灰度环境搭建和切换：openlibing-sbom 灰度架构接入 技术设计

关联 Issue: https://gitcode.com/openlibing/openlibing-sbom/issues/214

## 1. 方案设计

### 1.1 方案目标

在不改变 `openlibing-sbom` 对外 HTTP 契约和既有业务语义的前提下，为服务接入 openLiBing 灰度发布架构基础能力：

1. 实例注册 Nacos metadata 携带版本标识 `version`，默认 `stable`，灰度部署通过 `APP_VERSION` 指定非 `stable` 值。
2. 所有 Feign 客户端负载均衡切换为版本亲和策略：同版本优先、回退稳定版本、异常场景按调用方版本差异降级或快速失败。
3. 灰度实例禁用后台定时调度入口：Quartz `ScheduleBatchJobConfig` 与 XXL-Job `XxlJobConfig` 条件装配。
4. Nacos `spring.config.import` 支持环境变量 `NACOS_CONFIG_IMPORT` 覆盖，便于灰度切换到独立 Data ID。
5. MQ 灰度隔离通过 Nacos 下发独立 `spring.rabbitmq.vhost` 实现，不改变监听与模式切换代码。

### 1.2 总体方案

| 能力           | 落点                                                                                               | 方案                                                                                                                                             |
| -------------- | -------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| 版本注入与注册 | `start-openlibing-sbom.sh`、`sbom-web/src/main/resources/application.properties`                   | 启动脚本向 JVM 传入 `-DAPP_VERSION="${APP_VERSION:-stable}"`；基础配置声明 `spring.cloud.nacos.discovery.metadata.version=${APP_VERSION:stable}` |
| 条件装配       | `utils` 模块 `ConditionalOnStableVersion`、`OnStableVersionCondition`                              | 读取 Spring `Environment` 的 `APP_VERSION`，未设、空白、空串、`stable` 视为稳定版本；其余值不匹配                                                |
| 灰度调度隔离   | `ScheduleBatchJobConfig`、`XxlJobConfig`                                                           | 类上标注 `@ConditionalOnStableVersion`，条件不匹配时配置类内所有 `@Bean` 不注册                                                                  |
| 版本亲和 LB    | `utils` 模块 `VersionLoadBalancer`、`VersionLoadBalancerConfig`、`VersionLoadBalancerRegistration` | 通过 `@LoadBalancerClients(defaultConfiguration = VersionLoadBalancerConfig.class)` 接管所有服务的 LB 实例选择                                   |
| 配置导入覆盖   | `application-beta.properties`、`application-gama.properties`、`application-prod.properties`        | `spring.config.import=${NACOS_CONFIG_IMPORT:optional:nacos:application,optional:nacos:framework,optional:nacos:sbom,optional:nacos:xxl-job}`     |
| MQ 灰度隔离    | Nacos 配置 `spring.rabbitmq.vhost`                                                                 | 灰度环境使用独立 vhost；`SbomMqConfig` 读取该键并设置到连接工厂，代码无需改动                                                                    |

### 1.3 关键决策

| 决策                       | 结论与依据                                                                                                                                                                                                              |
| -------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 版本条件与 LB 组件落点     | 放在 `utils` 模块，供 `batch`、`quartz`、`sbom-web` 复用，避免各业务模块重复实现版本判断与负载均衡逻辑                                                                                                                  |
| LB 配置类拆分              | `VersionLoadBalancerRegistration` 只承担 `@Configuration` 与 `@LoadBalancerClients` 注册；`VersionLoadBalancerConfig` 不标注 `@Configuration`，仅在服务级 LB 子上下文加载，避免父上下文创建 `serviceId=null` 的空转实例 |
| 稳定调用方无匹配           | 返回 `EmptyResponse` 触发 fail-fast，防止稳定流量被轮询路由到灰度实例                                                                                                                                                   |
| 灰度调用方无匹配           | 降级为全量实例 Round-Robin 并输出 WARN，保证跨仓 metadata 尚未统一时的可用性                                                                                                                                            |
| 未配置 metadata 的实例     | 视为 `stable`，与 `APP_VERSION` 缺省 `stable` 保持一致                                                                                                                                                                  |
| Feign 客户端               | 现有 4 个客户端和 SDK 内置 `OperationLogWriteFeignClient` 均使用服务名且未配置 `url`，已走 Spring Cloud LoadBalancer，无需改名或增加配置                                                                                |
| Quartz 禁用方式            | 直接对 `ScheduleBatchJobConfig` 配置类加条件，灰度实例不注册 5 组 JobDetail/Trigger（`readSbom`、`restartFailedRead`、`fetchMajunCve`、`sbomDashboardReport`、`reconcileStuckTask`）                                    |
| XXL-Job 禁用方式           | 对 `XxlJobConfig` 配置类加条件，灰度实例不创建 `XxlJobSpringExecutor`，`@XxlJob` handler 不会被扫描注册到 admin 中心                                                                                                    |
| 优雅停机组件               | `BatchJobGracefulStopper`、`GracefulShutdownEndpoint`、`GracefulShutdownListener` 保持启用；其仅在 `preStop` 或上下文关闭时停止本机监听器并处理本机租约任务，不主动触发业务任务，禁用反而破坏停机安全机制               |
| 启动恢复组件               | `SbomRefreshStartupRecovery` 不单独处理，保持既有启动恢复行为                                                                                                                                                           |
| 非 Feign 调用              | 不纳入灰度路由，WebClient/OBS/Git 等继续按原目标调用                                                                                                                                                                    |
| `NACOS_CONFIG_IMPORT` 范围 | 仅调整 `application-beta.properties`、`application-gama.properties`、`application-prod.properties` 的 Nacos 导入行；基础 `application.properties` 的 classpath 导入保持不变                                             |
| `APP_VERSION` 注入点       | 由 `start-openlibing-sbom.sh` 通过带引号的 JVM 参数注入，`Dockerfile` 不新增 ENV                                                                                                                                        |

### 1.4 影响仓清单

- `openlibing-sbom`：需代码改动（`utils`、`quartz`、`sbom-web` 三个模块及测试）。
- `openlibing-docs`：仅文档归档（本需求 SPEC）。
- `openlibing-common`：依赖但无需改动。`utils` 通过现有 `openlibing-common` 依赖已获得 `spring-cloud-starter-openfeign:5.0.3`、`spring-cloud-starter-loadbalancer:5.0.3`、`spring-cloud-loadbalancer:5.0.3` 与 Nacos 组件；内部鉴权拦截器继续生效。
- `openlibing-gateway`：依赖但无需改动。未新增/修改 HTTP 接口路径、鉴权规则、路由、限流或网关注入参数。
- `openlibing-framework`：依赖但无需改动。未修改共享表、菜单权限锚点 `menu_url_info`、操作日志或公共业务能力。
- `openlibing-web` 及其他业务仓、`docs` 仓：不涉及。无页面/接口契约变化。

跨仓交付物（按 `requirement-design-check` §0.6 口径）：

- 前端：无。未新增或修改 HTTP 接口、字段与错误码。
- 网关：无。路由、鉴权、豁免路径、限流均不变。
- 框架：无。未涉及 `menu_url_info` 权限锚点、共享表与公共方法。
- common：无版本升级。沿用当前 BOM 中已有的 LoadBalancer、Nacos、Feign 与内部鉴权组件。
- 中间件：Nacos 环境配置交付项为 `spring.rabbitmq.vhost`（灰度独立 vhost），环境变量交付项为 `APP_VERSION` 与非必填的 `NACOS_CONFIG_IMPORT`；不新增 APIG API、RabbitMQ 队列、OBS 桶前缀或 xxl-job handler。
- 数据：无。无 Liquibase 迁移与存量数据变更。
- 文档：`openlibing-docs` 归档本需求 SPEC（`proposal.md`、`design.md`、`design-review.html`、`tasks.md`、`self-test.md`、`archive.md`）；无 `api.md` 变更。
- docs：不涉及（非插件改动）。

### 1.5 跨仓与部署交付物

| 类别          | 交付项                  | 说明                                                                                                                                           |
| ------------- | ----------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| 环境变量      | `APP_VERSION`           | 稳定实例可不设置，默认 `stable`；灰度实例由部署环境设置为非 `stable` 值，经启动脚本传入 JVM 系统属性                                           |
| 环境变量      | `NACOS_CONFIG_IMPORT`   | 可选。需切换 Nacos 导入来源时设置，如 `optional:nacos:application,nacos:sbom-gray,optional:nacos:xxl-job`；未设置时沿用各 profile 既有导入列表 |
| Nacos 配置    | `spring.rabbitmq.vhost` | 在灰度环境实际生效的 Nacos 配置中设置为独立灰度 vhost 名称，不能为空；否则 `SbomMqConfig` 启动校验失败                                         |
| RabbitMQ 资源 | 独立 vhost 及授权       | 提前创建灰度 vhost，为 `sbom.rabbitmq.username` 对应账号授予 vhost 权限；既有队列/交换机/绑定在灰度 vhost 中可用                               |
| 容器部署      | 灰度 Pod 环境变量       | 仅灰度工作负载设置非 `stable` 的 `APP_VERSION` 及按需设置 `NACOS_CONFIG_IMPORT`；稳定实例保持默认值                                            |
| 回滚          | 环境变量/配置回退       | 灰度回滚时移除 `APP_VERSION` 或设为 `stable`、恢复原 vhost 与配置导入，重启实例即可恢复原有行为；无数据迁移                                    |

## 2. 实现逻辑设计

### 2.1 版本注入与 Nacos 注册

1. `start-openlibing-sbom.sh` 的 `exec java` 参数列表增加：

   ```bash
   -DAPP_VERSION="${APP_VERSION:-stable}" \
   ```

   使用双引号包裹参数值，避免值中包含空白时发生 shell 分词或通配符展开；环境变量未设置或为空时 `:-` 补齐默认值 `stable`。

2. `sbom-web/src/main/resources/application.properties` 增加：

   ```properties
   spring.cloud.nacos.discovery.metadata.version=${APP_VERSION:stable}
   ```

   Spring 解析占位符时先读取 JVM 系统属性 `APP_VERSION`（由启动脚本传入），未设置时使用默认值 `stable`；Nacos Discovery 将 `metadata.version` 随实例信息注册。

3. 所有实例注册到同一服务名 `openlibing-sbom`；版本字段作为实例 metadata 供 LB 读取，不改变注册中心 namespace/group 结构。

### 2.2 稳定版本条件与调度隔离

`OnStableVersionCondition.matches(ConditionContext, AnnotatedTypeMetadata)` 逻辑：

1. `context == null || context.getEnvironment() == null` 时返回 `true`，保持无可读环境时的向后兼容行为。
2. 从环境读取 `APP_VERSION`，缺省值为 `stable`。
3. 值为 `null`、空串、纯空白，或去除首尾空白后等于 `stable` 时返回 `true`；其余任意值返回 `false`。

`@ConditionalOnStableVersion` 仅可标注在类型上（`@Target(ElementType.TYPE)`），运行时保留，通过 `@Conditional(OnStableVersionCondition.class)` 委托上述条件。

应用位置：

- `ScheduleBatchJobConfig`：灰度实例下该 `@Configuration` 被跳过，其内部 5 组 `JobDetail` / `Trigger` Bean 均不注册：
  - `readSbomJobDetail` / `readSbomJobTrigger`
  - `restartFailedReadJobDetail` / `restartFailedReadJobTrigger`
  - `fetchMajunCveJobDetail` / `fetchMajunCveJobTrigger`
  - `sbomDashboardReportJobDetail` / `sbomDashboardReportJobTrigger`
  - `reconcileStuckTaskJobDetail` / `reconcileStuckTaskJobTrigger`
- `XxlJobConfig`：灰度实例下不创建 `xxlJobExecutor` Bean，`XxlJobSpringExecutor` 不注册到 xxl-job admin，三个 handler（`refreshLicenseLegalityHandler`、`fetchMajunCveHandler`、`pendingVulCleanHandler`）不会被 executor 扫描注册与调度。

`BatchJobGracefulStopper`、`GracefulShutdownEndpoint`、`GracefulShutdownListener` 与 `SbomRefreshStartupRecovery` 保持既有装配。

### 2.3 版本亲和负载均衡路由

`VersionLoadBalancer` 构造阶段从 `Environment` 读取一次 `APP_VERSION`（缺省 `stable`），`null`/空串/空白归一为 `stable`，非空值去除首尾空白后缓存为 `localVersion`；初始化 `AtomicInteger position = 0`。

单次选择流程：

1. `choose(Request request)` 通过 `ObjectProvider<ServiceInstanceListSupplier>` 取 supplier，缺省回退 `NoopServiceInstanceListSupplier`，调用 `supplier.get(request).next()` 进入实例选择。
2. `selectInstance(List<ServiceInstance> instances)`：
   - 实例列表为 `null` 或为空：返回 `EmptyResponse`。
   - 按 `metadata.version` 过滤与 `localVersion` 相等的实例。
   - 若同版本候选为空，则按 `stable` 过滤。
   - 若仍为空：
     - `localVersion` 为 `stable`：返回 `EmptyResponse`（稳定调用方 fail-fast，不将流量路由到灰度实例）。
     - `localVersion` 非 `stable`：输出 WARN 日志（包含 `serviceId`、`localVersion`、实例总数），并将候选集合降级为全部实例。
   - 对最终候选集合执行原子 Round-Robin 下标递增（CAS 更新），返回 `DefaultResponse(matched.get(idx))`。
3. `filterByVersion` 读取实例 `metadata.get("version")`：
   - 未配置（`null`）或空串视为 `stable`。
   - 其余值按原值比较（与目标版本完全一致才命中）。

LB 注册与 Bean 创建：

- `VersionLoadBalancerRegistration` 标注 `@Configuration` 与 `@LoadBalancerClients(defaultConfiguration = VersionLoadBalancerConfig.class)`，由 `SbomManagerApplication` 的 `org.opensourceway` 组件扫描加载。
- Spring Cloud LoadBalancer 为每个目标服务创建子上下文时加载 `VersionLoadBalancerConfig`，其 `reactorServiceInstanceLoadBalancer` Bean 使用 `LoadBalancerClientFactory.getName(environment)` 解析当前服务名并构造 `VersionLoadBalancer`。
- `VersionLoadBalancerConfig` 不标注 `@Configuration`，避免进入父上下文组件扫描；其同名 Bean 存在时 Spring Cloud 内置 `LoadBalancerClientConfiguration` 的默认 LB Bean 因 `@ConditionalOnMissingBean` 退避。

### 2.4 Nacos 配置导入覆盖

三个环境 profile 均将原导入列表：

```properties
spring.config.import=optional:nacos:application,optional:nacos:framework,optional:nacos:sbom,optional:nacos:xxl-job
```

改为：

```properties
spring.config.import=${NACOS_CONFIG_IMPORT:optional:nacos:application,optional:nacos:framework,optional:nacos:sbom,optional:nacos:xxl-job}
```

未设置 `NACOS_CONFIG_IMPORT` 时默认值完整保留原 dataId 顺序与 `optional:` 容错语义；设置该环境变量后由外部整体指定导入来源。基础 `application.properties` 中的 `spring.config.import=classpath:/vcs.properties,classpath:/license.properties,classpath:/sonatype.properties,classpath:/uvp.properties` 保持不变。

### 2.5 MQ 灰度隔离

- `SbomMqConfig` 通过 `@Value("${spring.rabbitmq.vhost:}")` 读取 vhost，启动时校验非空并调用 `CachingConnectionFactory#setVirtualHost(vhost)`，现有实现已满足按环境隔离要求，不做代码修改。
- 灰度环境在 Nacos 配置中将 `spring.rabbitmq.vhost` 指向独立 vhost；灰度实例的 RabbitTemplate、监听容器连接与队列/交换机拓扑均落在该 vhost，稳定环境继续使用原 vhost。
- `SbomMqModeSwitcher`、`TriggerMessageListener`、`RetryMessageListener` 保持现状，监听器启停仍由 MQ 链路可用性驱动。

### 2.6 变更文件清单

| 文件                                                                                                        | 操作 | 内容                                                                       |
| ----------------------------------------------------------------------------------------------------------- | ---- | -------------------------------------------------------------------------- |
| `utils/src/main/java/org/opensourceway/sbom/utils/config/ConditionalOnStableVersion.java`                   | 新增 | 条件注解定义                                                               |
| `utils/src/main/java/org/opensourceway/sbom/utils/config/OnStableVersionCondition.java`                     | 新增 | `APP_VERSION` 判定实现                                                     |
| `utils/src/main/java/org/opensourceway/sbom/utils/config/loadbalancer/VersionLoadBalancer.java`             | 新增 | 版本亲和路由与降级逻辑                                                     |
| `utils/src/main/java/org/opensourceway/sbom/utils/config/loadbalancer/VersionLoadBalancerConfig.java`       | 新增 | LB Bean 定义                                                               |
| `utils/src/main/java/org/opensourceway/sbom/utils/config/loadbalancer/VersionLoadBalancerRegistration.java` | 新增 | `@LoadBalancerClients` 注册                                                |
| `utils/pom.xml`                                                                                             | 修改 | 显式声明 `spring-cloud-starter-loadbalancer` 依赖                          |
| `quartz/pom.xml`                                                                                            | 修改 | 显式声明 `utils` 依赖                                                      |
| `quartz/src/main/java/org/opensourceway/sbom/quartz/config/ScheduleBatchJobConfig.java`                     | 修改 | 类增加 `@ConditionalOnStableVersion`                                       |
| `sbom-web/src/main/java/org/opensourceway/sbom/config/XxlJobConfig.java`                                    | 修改 | 类增加 `@ConditionalOnStableVersion`                                       |
| `sbom-web/src/main/resources/application.properties`                                                        | 修改 | 增加 `spring.cloud.nacos.discovery.metadata.version=${APP_VERSION:stable}` |
| `sbom-web/src/main/resources/application-beta.properties`                                                   | 修改 | `spring.config.import` 支持 `NACOS_CONFIG_IMPORT`                          |
| `sbom-web/src/main/resources/application-gama.properties`                                                   | 修改 | `spring.config.import` 支持 `NACOS_CONFIG_IMPORT`                          |
| `sbom-web/src/main/resources/application-prod.properties`                                                   | 修改 | `spring.config.import` 支持 `NACOS_CONFIG_IMPORT`                          |
| `start-openlibing-sbom.sh`                                                                                  | 修改 | 增加 `-DAPP_VERSION="${APP_VERSION:-stable}"`                              |
| `sbom-web/src/test/java/org/opensourceway/sbom/utils/config/OnStableVersionConditionTest.java`              | 新增 | 条件判断单测                                                               |
| `sbom-web/src/test/java/org/opensourceway/sbom/utils/config/ConditionalOnStableVersionTest.java`            | 新增 | 条件注解 Bean 装配单测                                                     |
| `sbom-web/src/test/java/org/opensourceway/sbom/config/loadbalancer/VersionLoadBalancerTest.java`            | 新增 | 路由语义单测                                                               |
| `sbom-web/src/test/java/org/opensourceway/sbom/quartz/config/ScheduleBatchJobConfigTest.java`               | 新增 | Quartz 装配单测                                                            |
| `sbom-web/src/test/java/org/opensourceway/sbom/config/XxlJobConfigTest.java`                                | 新增 | XXL-Job 装配单测                                                           |

## 3. 类设计

### 3.1 条件组件（`org.opensourceway.sbom.utils.config`）

| 类                           | 类型                         | 职责                                                                                                                                                                         |
| ---------------------------- | ---------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ConditionalOnStableVersion` | `@interface`                 | 属性注解：`@Target(ElementType.TYPE)`、`@Retention(RetentionPolicy.RUNTIME)`、`@Conditional(OnStableVersionCondition.class)`                                                 |
| `OnStableVersionCondition`   | `class implements Condition` | `matches(ConditionContext context, AnnotatedTypeMetadata metadata)`：读取 `APP_VERSION` 并判断是否稳定版本；常量 `APP_VERSION_PROPERTY = "APP_VERSION"`、`STABLE = "stable"` |

### 3.2 负载均衡组件（`org.opensourceway.sbom.utils.config.loadbalancer`）

| 类                                | 职责与关键成员                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| --------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `VersionLoadBalancer`             | 实现 `ReactorServiceInstanceLoadBalancer`；字段 `serviceId`、`ObjectProvider<ServiceInstanceListSupplier> supplierProvider`、`localVersion`、`AtomicInteger position`；构造方法 `(String serviceId, ObjectProvider<ServiceInstanceListSupplier> supplierProvider, Environment environment)`；公开方法 `Mono<Response<ServiceInstance>> choose(Request request)`；私有方法 `Response<ServiceInstance> selectInstance(List<ServiceInstance> instances)`、`List<ServiceInstance> filterByVersion(List<ServiceInstance> instances, String version)`、`int incrementAndGetModulo(int modulo)` |
| `VersionLoadBalancerConfig`       | 无 `@Configuration`、无状态配置类；`@Bean public ReactorLoadBalancer<ServiceInstance> reactorServiceInstanceLoadBalancer(Environment environment, LoadBalancerClientFactory loadBalancerClientFactory, ObjectProvider<ServiceInstanceListSupplier> supplierProvider)`；通过 `loadBalancerClientFactory.getName(environment)` 取得当前服务名创建 `VersionLoadBalancer`                                                                                                                                                                                                                    |
| `VersionLoadBalancerRegistration` | `@Configuration` 类；标注 `@LoadBalancerClients(defaultConfiguration = VersionLoadBalancerConfig.class)`，仅负责全局默认 LB 配置注册                                                                                                                                                                                                                                                                                                                                                                                                                                                     |

### 3.3 修改的配置类

| 类                       | 变更                               | 说明                                                                           |
| ------------------------ | ---------------------------------- | ------------------------------------------------------------------------------ |
| `ScheduleBatchJobConfig` | 新增 `@ConditionalOnStableVersion` | 灰度实例跳过该配置类，5 组 Quartz JobDetail/Trigger Bean 不注册                |
| `XxlJobConfig`           | 新增 `@ConditionalOnStableVersion` | 灰度实例跳过该配置类，`xxlJobExecutor` Bean 不创建，XXL-Job 执行器不注册 admin |

### 3.4 依赖关系

- `utils/pom.xml` 新增 `spring-cloud-starter-loadbalancer` 直接依赖（不指定版本，由 `openlibing-common` BOM 与父 POM dependencyManagement 管理），使 `utils` 直接声明其使用的 LB API。
- `quartz/pom.xml` 新增 `utils` 模块依赖（`${project.version}`），使 `ScheduleBatchJobConfig` 直接使用 `org.opensourceway.sbom.utils.config.ConditionalOnStableVersion`，不依赖 `batch -> utils` 的传递依赖。
- `sbom-web` 已依赖 `utils` 与 `quartz`，无需新增模块依赖。

### 3.5 单元测试设计

测试文件统一放在 `sbom-web/src/test/java/`，使用 JUnit 5 + AssertJ + Mockito + Spring `ApplicationContextRunner`：

| 测试类                           | 覆盖场景                                                                                                                                                                                                                                                 |
| -------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `OnStableVersionConditionTest`   | 未设置 / `stable` / 空串 / 空白返回匹配；`canary-v1`、`beta-20261026` 不匹配；`context` 或 `Environment` 为 `null` 时向后兼容返回匹配；未设置用例移除宿主 `systemEnvironment` 与 `systemProperties` 属性源，避免本机环境影响                             |
| `ConditionalOnStableVersionTest` | 使用 `ApplicationContextRunner` + 标注 `@ConditionalOnStableVersion` 的测试 Bean：未设置、`APP_VERSION=stable` 时 Bean 存在；`APP_VERSION=canary-v1` 时 Bean 不存在                                                                                      |
| `VersionLoadBalancerTest`        | 同版本亲和；无同版本时回退 `stable`；无 `metadata.version` 实例视为 `stable`；灰度调用方无匹配且无 `stable` 时降级全量 Round-Robin；稳定调用方无匹配返回 `EmptyResponse`；实例列表为空返回 `EmptyResponse`；`APP_VERSION` 空串按 `stable` 调用方行为处理 |
| `ScheduleBatchJobConfigTest`     | `ApplicationContextRunner` 加载 `ScheduleBatchJobConfig`：`APP_VERSION` 未设置与 `stable` 时存在 5 个 `JobDetail` 与 5 个 `Trigger` Bean；`APP_VERSION=canary-v1` 时均不存在                                                                             |
| `XxlJobConfigTest`               | `ApplicationContextRunner` 加载 `XxlJobConfig`：`APP_VERSION` 未设置与 `stable` 时创建 `XxlJobSpringExecutor`（静态 mock `SecurityUtil` 与构造器，避免执行器网络注册副作用）；`APP_VERSION=canary-v1` 时不创建该 Bean                                    |

## 4. 数据模型设计

不涉及。

本需求无数据库表、字段、索引或 Liquibase 变更，无存量数据迁移。Nacos 实例 `metadata.version` 属于服务发现运行期元数据，不落业务库；`spring.rabbitmq.vhost`、`APP_VERSION`、`NACOS_CONFIG_IMPORT` 属于部署配置，无数据模型变更与数据回滚操作。

## 5. 性能设计

- 启动期：`OnStableVersionCondition` 对每个标注配置类求值一次，仅读取一次环境属性，`VersionLoadBalancer` 构造时读取一次 `APP_VERSION`，均为 O(1) 内存读取，无可测启动耗时增量。
- 调用期：每次 Feign 负载均衡在原有 Reactor supplier 链路上增加一次实例列表线性过滤 O(n) 与一次 CAS Round-Robin 下标递增 O(1)；实例数通常为个位数，无额外网络请求、数据库访问、线程池或连接，不增加 GC 压力。
- 内存：每个目标服务 LB 子上下文持有 1 个 `AtomicInteger` 与 1 个版本字符串；无新增缓存或集合驻留，无内存增长风险。
- 调度与 MQ：灰度实例不装配 Quartz 触发器和 XXL-Job executor，可降低灰度实例后台任务资源消耗；MQ vhost 隔离仅改变连接使用的 vhost 名称，不改变队列拓扑、消息吞吐、消费者并发或连接数。
- 容量影响：不新增服务副本、HPA 策略或外部依赖连接；`openlibing-sbom` 现有生产资源配额与固定副本策略无需调整，CPU/内存增量可忽略。
- 回滚性能：移除灰度环境变量与 vhost 配置后恢复原有路由和调度行为，无性能遗留。

## 6. API接口设计

不适用。

本需求未新增、修改或删除任何 HTTP 接口、RPC 接口及 Feign 客户端方法签名，未修改请求/响应字段、错误码、路径或鉴权要求；无需同步前端接口文档。现有 4 个 Feign 客户端（`CoderepoClient`、`FrameworkClient`、`ScaClient`、`VulViewClient`）及 SDK 内置 `OperationLogWriteFeignClient` 继续按服务名调用，仅在客户端负载均衡阶段由 `VersionLoadBalancer` 选择目标实例，对调用方与目标服务契约透明。

## 7. 安全设计

### 7.1 鉴权

不涉及新增或变更鉴权逻辑。未新增接口、未修改 Feign 内部鉴权配置及 `internal.auth.path-prefix`；`InternalAuthRequestInterceptor` 与目标服务 `InternalAuthFilter` 链路保持不变。`VersionLoadBalancer` 仅执行客户端实例选择，不绕过既有鉴权、不改变凭证传递方式。

### 7.2 敏感信息

本需求不新增敏感配置或凭证。`APP_VERSION`、`NACOS_CONFIG_IMPORT`、`spring.rabbitmq.vhost` 均为非敏感标识与配置值；RabbitMQ 账号、密码、IP 与 `security.part1` 继续沿用原有 Nacos 配置与 `SecurityUtil` 解密机制，不在设计、日志或代码中输出明文。LB 降级 WARN 日志仅输出 `serviceId`、`localVersion` 与实例数量，不包含凭证、地址集合或请求内容。

### 7.3 硬编码

不新增硬编码凭证、令牌、密钥或环境地址。`stable` 仅为版本协议常量；配置键名与默认占位符按既有规范写入配置文件。启动脚本使用 `-DAPP_VERSION="${APP_VERSION:-stable}"` 双引号包围参数值，避免环境变量值含空白时引发参数拆分或通配符展开；Nacos 服务地址、RabbitMQ 地址继续通过既有 profile/Nacos 配置管理。

### 7.4 审计日志

不涉及写操作接口与业务操作日志变更，无需新增操作日志接入。条件装配和 LB 路由仅产生必要的运行期日志（灰度实例跳过调度配置、灰度调用方无匹配降级 WARN），不记录敏感信息；既有 graceful-shutdown 与任务执行日志保持不变。

## 设计自检核对表

| 检查项                                                | 结论（符合 / 不适用 / 需调整） | 依据或原因                                                                                                                                                                                                                                             |
| ----------------------------------------------------- | ------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 0.x 架构与跨仓影响面（gateway / framework / common）  | 符合                           | 已核对 `openlibing-sbom`、`openlibing-common` 依赖与 Feign/SDK 调用；gateway 无路由/鉴权/限流改动，framework 无菜单/共享表/操作日志改动，common 仅作为依赖提供 LB 与 Nacos 组件无需改动；影响仓仅 `openlibing-sbom` 代码与 `openlibing-docs` SPEC      |
| 0.3.1 团队维护边界                                    | 符合                           | 用户明确需求范围为 `openlibing-sbom` 灰度接入与 `openlibing-docs` SPEC 归档，未扩大修改范围到其他仓                                                                                                                                                    |
| 0.4 Nacos 配置中心与注册中心                          | 符合                           | 新增本地基础配置 `metadata.version=${APP_VERSION:stable}`；沿用现有 group `OPENLIBING` 与 beta/gamma/prod namespace；三环境 profile 的 Nacos import 支持 `NACOS_CONFIG_IMPORT` 覆盖并保持默认列表；灰度 MQ 隔离通过 Nacos 下发 `spring.rabbitmq.vhost` |
| 0.4.1 Feign 内部鉴权与路径前缀                        | 不适用                         | 未新增或修改 Feign 接口、内部 Controller 或内部路径前缀；现有 Feign 调用与 common 内部鉴权拦截器保持不变                                                                                                                                               |
| 0.8 性能设计基线（HPA / 中间件容量）                  | 符合                           | 无新增服务副本、线程、连接、表查询或中间件负载；LB 仅增加 O(n) 内存过滤；`openlibing-sbom` 现有限额与固定副本策略可覆盖，无容量风险                                                                                                                    |
| 筛选项按字段类型选择能力                              | 不适用                         | 本需求无列表查询与筛选接口                                                                                                                                                                                                                             |
| 所有筛选项“不传即不过滤”                              | 不适用                         | 无筛选接口                                                                                                                                                                                                                                             |
| 服务端分页、pageSize 上限与排序白名单                 | 不适用                         | 无分页查询接口                                                                                                                                                                                                                                         |
| 二级/详情页唯一标识 URL 直达                          | 不适用                         | 无前端页面改动                                                                                                                                                                                                                                         |
| 跳转平台既有页面的链接参数与单点拼装                  | 不适用                         | 无页面跳转链接生成                                                                                                                                                                                                                                     |
| 新增接口前三问（接口复用/精简）                       | 不适用                         | 未新增或修改 HTTP 接口                                                                                                                                                                                                                                 |
| 数据变更批量必要性、集合上限与事务边界                | 不适用                         | 无数据变更接口                                                                                                                                                                                                                                         |
| 身份校验接口与网关注入身份参数                        | 不适用                         | 未新增或修改接口，现有鉴权链路不变                                                                                                                                                                                                                     |
| 长整型 ID 字符串传递、雪花主键与列类型                | 不适用                         | 无主键与接口 ID 变更                                                                                                                                                                                                                                   |
| 复合唯一/索引列 MySQL 索引长度限制                    | 不适用                         | 无表结构或索引变更                                                                                                                                                                                                                                     |
| 表索引命中真实查询路径                                | 不适用                         | 无表结构或查询变更                                                                                                                                                                                                                                     |
| 新字段新数据默认值与存量数据应有值分别设计            | 不适用                         | 无表字段新增                                                                                                                                                                                                                                           |
| 固定顺序输出与老数据回退取值                          | 不适用                         | 无对外集合输出与老数据读取变更                                                                                                                                                                                                                         |
| 展示与筛选口径一致、跨入口能力一致                    | 不适用                         | 无展示页与查询接口                                                                                                                                                                                                                                     |
| 新增平台/来源/状态枚举值的发布顺序与回滚              | 不适用                         | 无业务枚举新增                                                                                                                                                                                                                                         |
| 面向用户文档描述与钉住版本一致                        | 不适用                         | 本需求为内部灰度接入改造，不涉及面向终端用户的方案文档版本口径                                                                                                                                                                                         |
| 资源标识接口授权锚点、统一拒绝口径与范围放行数据出口  | 不适用                         | 无资源类 HTTP 接口                                                                                                                                                                                                                                     |
| 写操作接口接入操作日志                                | 不适用                         | 未新增或修改写操作 HTTP 接口                                                                                                                                                                                                                           |
| 敏感数据全链路方案                                    | 符合                           | 不新增敏感数据；不引入明文凭证；日志不输出敏感信息，既有 Nacos/RabbitMQ 凭证机制不变                                                                                                                                                                   |
| 外部回调/Webhook 验签防重放、入口与消费幂等           | 不适用                         | 未新增外部回调或 Webhook，MQ 拓扑与消费逻辑不变                                                                                                                                                                                                        |
| 去重依赖故障降级方向与两层 TTL                        | 不适用                         | 无去重锁或回调事件处理改动                                                                                                                                                                                                                             |
| 文件/文本/批量容量上限与超限失败行为                  | 不适用                         | 未新增输入接口或文件处理                                                                                                                                                                                                                               |
| 内部/机机接口应用层验签、来源白名单、防重放与入参上限 | 不适用                         | 未新增或修改内部/机机接口                                                                                                                                                                                                                              |
| 状态字段自愈路径与派生字段同写                        | 不适用                         | 无状态字段变更                                                                                                                                                                                                                                         |
| 对外契约（HTTP/MQ/配置项）向后兼容与发布顺序          | 符合                           | 未改 HTTP/MQ 消息结构；`APP_VERSION`、`NACOS_CONFIG_IMPORT`、`spring.rabbitmq.vhost` 均以默认值保持既有行为，灰度能力为增量 opt-in 配置，灰度环境先准备 vhost 与独立配置再部署                                                                         |
