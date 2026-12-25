# 灰度环境搭建和切换（openlibing-cicd 灰度改造）— 详细设计

> 业务 Issue：https://gitcode.com/openlibing/openlibing-cicd/issues/591
> 样例仓落地参考：openlibing-vulnerability master（PR #89 + PR #167，三类 LB 拆分结构）
> 本设计以样例仓 master 实际代码为准；Issue 591 文本中的单类 VersionLoadBalancerConfig、`System.getenv()` 读取、releaseTrack 日志增强三处描述与样例实际不符，不采纳（依据见决策点 D1/D3）。

## 需求背景

openLiBing 灰度发布体系分两层：网关负责流量染色入口（业务仓不感知），业务服务负责版本标识与同版本路由。cicd 当前只有单版本（stable）部署，需要接入灰度框架以支持 stable/gray 双实例并行发布。首个完成改造的样例仓 openlibing-vulnerability 已在生产验证整套方案，cicd 按同一口径接入。

## 1. 方案设计

### 1.1 灰度路由原理

```text
cicd 实例启动
  ├─ Nacos 注册：metadata.version = ${APP_VERSION:stable}（stable 或 gray）
  ├─ 灰度实例（APP_VERSION=gray）：
  │     ├─ xxl executor 不注册、@Scheduled 不调度（@ConditionalOnStableVersion 短路）
  │     └─ Feign 调用 framework/coderepo/codecheck：VersionLoadBalancer 按 metadata.version 过滤
  └─ 稳定实例（APP_VERSION 未设或 stable）：行为与现状完全一致
```

Feign 调用版本亲和（三级降级，照样例 master）：

```text
选实例时（本服务 APP_VERSION=V）：
  1. 过滤目标实例 metadata.version == V        → 命中则 Round-Robin 返回
  2. 无匹配 → 过滤 metadata.version == stable（未配置 version 的实例视为 stable）
  3. 仍无 → 稳定调用方（V=stable）：返回空响应（fail-fast，避免稳定流量误入灰度实例）
           灰度调用方（V≠stable）：降级全量 Round-Robin + WARN 日志（跨仓契约未就绪时不阻塞业务）
```

### 1.2 改动总览

| #   | 改动点                                   | 文件                                                  | 类型           | 样例仓依据                               |
| --- | ---------------------------------------- | ----------------------------------------------------- | -------------- | ---------------------------------------- |
| 1   | 注册 metadata.version                    | `src/main/resources/application.yaml`                 | 配置           | application.yaml `discovery.metadata`    |
| 2   | VersionLoadBalancer 三类                 | `common/config/loadbalancer/`（新建包，3 个文件）     | 新增代码       | `common.config.loadbalancer` 三类        |
| 3   | ConditionalOnStableVersion 注解 + 条件类 | `common/config/`（2 个文件）                          | 新增代码       | `common.config` 两类                     |
| 4   | 定时任务灰度短路                         | `XxlJobConfig` / `XxlJobHandler` / `ScheduleTaskImpl` | 修改（挂注解） | 全部 job 配置类挂注解                    |
| 5   | start.sh 透传                            | `start.sh`                                            | 修改           | `-DAPP_VERSION="${APP_VERSION:-stable}"` |
| 6   | Dockerfile 默认值                        | `Dockerfile`                                          | 修改           | `ENV APP_VERSION=stable`                 |
| 7   | Nacos import 环境变量化                  | `application-prod.yaml`                               | 修改           | `${NACOS_CONFIG_IMPORT:...}`             |

不改动：5 个 FeignClient（已服务名形式）、logback（见 D3）、`feign.client.config.default.ribbon.NFLoadBalancerRuleClassName` 遗留配置（不在本次范围，另行处理）。

### 1.3 关键决策点

| 决策                      | 结论                                                             | 依据                                                                                                                                                                                                                                                                                                                        |
| ------------------------- | ---------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| D1：LB 类结构             | 三类拆分 + 全局 defaultConfiguration（不逐服务指定 name）        | 样例 master 实际实现；issue 591 文本为早期方案已滞后。全局默认对新增被调服务自动生效，无需维护 name 清单；三类拆分避免父上下文重复实例化（Spring Cloud LoadBalancer 官方要求 configuration 类不标 @Configuration、不进组件扫描）                                                                                            |
| D2：定时任务粒度          | 全覆盖短路（XxlJobHandler 14 个 handler，含异步下载/二分等任务） | 样例口径：所有调度相关类全部挂注解（含回调 worker）；粒度区分需拆类，放大改动且偏离样例。代价：灰度实例上手动触发的异步下载/二分会失败，由发布流程保证灰度验证用例不依赖后台任务                                                                                                                                            |
| D3：releaseTrack 日志增强 | 跳过                                                             | 样例仓 git 全历史 + 设计 spec 分支均零命中，从未实现；灰度实例 pod 名含 `-gray`，LTS 按主机名可区分链路                                                                                                                                                                                                                     |
| D4：FeignClient           | 不改                                                             | cicd 的 5 个 FeignClient 均已是 `https://<服务名>` 形式（coderepo 1 个、framework 3 个、codecheck 1 个），无需改为服务名发现；其中 4 个带 `contextId`（`CodeCheckClient` 无），仅 `FrameworkLogClient` 带 `configuration = OperationLogFeignConfig.class`（操作日志超时/重试配置，非内部鉴权），其余 4 个无 `configuration` |
| D5：被调服务未改造兼容    | 自动回退 stable                                                  | framework/coderepo/codecheck 尚未灰度改造（无 version metadata）→ 视为 stable，cicd 灰度实例回退调它们的 stable 实例，不阻塞                                                                                                                                                                                                |

## 2. 实现逻辑设计

### 2.1 application.yaml（注册版本标识）

`spring.cloud.nacos.discovery` 下新增（`secure: true` 已有）：

```yaml
cloud:
  nacos:
    discovery:
      secure: true
      metadata:
        version: ${APP_VERSION:stable}
```

### 2.2 VersionLoadBalancer 三类（新增包 `com.openlibing.cicd.common.config.loadbalancer`）

**VersionLoadBalancer**（实现类，不注册为 Bean）：

- 构造期从 `Environment` 读 `APP_VERSION` 一次缓存为 `localVersion`（空串/空白归一为 `stable`）——兼容 JVM `-D` 系统属性（start.sh 透传路径）与环境变量（`SystemEnvironmentPropertySource`）两种来源
- `choose(request)`：取实例列表 → `selectInstance`：
  1. 空列表 → `EmptyResponse`
  2. `filterByVersion(localVersion)` 命中 → Round-Robin（`incrementAndGetModulo` 镜像内置实现）
  3. `filterByVersion(STABLE)` 回退（未配置 version 的实例视为 stable）
  4. 仍无：`localVersion==stable` → `EmptyResponse`（fail-fast）；否则 WARN 日志 + 全量 Round-Robin
- `filterByVersion`：实例 `metadata` 为 null 或 version 为空串视为 stable

**VersionLoadBalancerConfig**（@Bean 定义，**不标 @Configuration、不进组件扫描**）：

- `@Bean` 方法 `reactorServiceInstanceLoadBalancer(Environment, LoadBalancerClientFactory, ObjectProvider<ServiceInstanceListSupplier>)`：用 `LoadBalancerClientFactory.getName(environment)` 取当前服务名，构造 VersionLoadBalancer
- bean 名与内置 `LoadBalancerClientConfiguration` 同名，内置版本带 `@ConditionalOnMissingBean` 自动退避

**VersionLoadBalancerRegistration**（唯一 @Configuration）：

- `@LoadBalancerClients(defaultConfiguration = VersionLoadBalancerConfig.class)`，对全部被调服务生效（cicd 的 5 个 FeignClient 目标：codecheck / framework / coderepo 全覆盖）

### 2.3 ConditionalOnStableVersion + OnStableVersionCondition（新增，包 `com.openlibing.cicd.common.config`）

- `@ConditionalOnStableVersion`：`@Target(TYPE)` + `@Conditional(OnStableVersionCondition.class)`
- `OnStableVersionCondition.matches`：`environment.getProperty("APP_VERSION", "stable")`；null/空串/空白/stable → true（Bean 创建），其它值（gray）→ false
- null/空白归一为 stable 与 LB `filterByVersion` 对空 metadata 的处理对齐，避免「任务全禁 + 无日志」的静默失败

### 2.4 定时任务三类挂注解

| 类                                       | 现有注解                                          | 追加                          | 效果                                                |
| ---------------------------------------- | ------------------------------------------------- | ----------------------------- | --------------------------------------------------- |
| `common/config/XxlJobConfig`             | `@Configuration`                                  | `@ConditionalOnStableVersion` | 灰度实例不创建 XxlJobSpringExecutor，不注册到 admin |
| `common/job/XxlJobHandler`               | `@Component` 等                                   | `@ConditionalOnStableVersion` | 灰度实例 14 个 `@XxlJob` handler 不注册             |
| `business/service/impl/ScheduleTaskImpl` | `@EnableScheduling @Configuration @ComponentScan` | `@ConditionalOnStableVersion` | 灰度实例整个类不加载，`@Scheduled` 不调度           |

### 2.5 start.sh / Dockerfile

- `start.sh` java 启动命令新增一行：`-DAPP_VERSION="${APP_VERSION:-stable}" \`
- `Dockerfile` ENV 区新增：`ENV APP_VERSION=stable`（K8s/CCE 部署侧按实例覆盖为 gray）

### 2.6 application-prod.yaml（import 环境变量化）

```yaml
spring:
  config:
    import: ${NACOS_CONFIG_IMPORT:optional:nacos:application,optional:nacos:framework,optional:nacos:cicd,optional:nacos:xxl-job}
```

默认值 = 现有写死的 4 条（生产行为不变）。**回退边界**：Spring `${VAR:default}` 仅在变量未设置时回退默认值，变量为空串或列表不完整时会整体替换 import 列表——生产流水线不得设置 `NACOS_CONFIG_IMPORT`（若必须设置，须校验其非空且包含全部生产 dataId：`application`/`framework`/`cicd`/`xxl-job`），仅灰度负载在完整 4 条基础上追加 `cicd-gray`。灰度负载通过 CCE 环境变量设置全量 5 条（`cicd-gray` 追加在**末尾**，properties 后者覆盖前者，覆盖注册 IP）。Nacos `cicd-gray` 配置已就绪：`spring.cloud.nacos.discovery.ip = openlibing-cicd-gray.default.svc.cluster.local`。

### 2.7 仓外平台操作清单（不在本 PR 范围）

| 平台                                      | 操作                                                                                                                                   | 状态               |
| ----------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- | ------------------ |
| Nacos（`openlibing-prod` / `OPENLIBING`） | 新增 Data ID `cicd-gray`（properties）：`spring.cloud.nacos.discovery.ip = openlibing-cicd-gray.default.svc.cluster.local`             | ✅ 已完成          |
| CCE（default 命名空间）                   | 新增负载 `openlibing-cicd-gray`：复用原负载配置 + version 标签 gray + `APP_VERSION=gray` + `NACOS_CONFIG_IMPORT`（4 条 + `cicd-gray`） | 待办（镜像发布后） |
| CodeArts 流水线                           | 「构建和检查」与「生产发布」之间新增：灰度发布（人工审核）→ 灰度部署 → 灰度验证（TestPlan）；同步配置环境变量避免发布覆盖              | 待办               |

**时序约束**：代码合入 → 镜像发布 → 建 CCE 灰度负载。禁止用旧镜像先建灰度负载（老代码不识别 `APP_VERSION`，灰度实例会双跑全部定时任务且注册不带版本标识）。

## 3. 类设计

### 3.1 VersionLoadBalancer

```text
package com.openlibing.cicd.common.config.loadbalancer

VersionLoadBalancer implements ReactorServiceInstanceLoadBalancer
├─ 常量：VERSION_METADATA_KEY = "version"；STABLE = "stable"
├─ 字段：serviceId(String)；supplierProvider(ObjectProvider<ServiceInstanceListSupplier>)
│        localVersion(String，构造期缓存)；position(AtomicInteger，RR 计数)
├─ 构造器：(serviceId, supplierProvider, Environment) → localVersion = normalize(env.getProperty("APP_VERSION","stable"))
├─ choose(Request) → Mono<Response<ServiceInstance>>：supplier.get(request).next().map(this::selectInstance)
├─ selectInstance(List<ServiceInstance>)：三级选择（同版本 → stable 回退 → fail-fast / 降级 RR）
├─ filterByVersion(List<ServiceInstance>, String)：null metadata / 空 version 视为 stable
└─ incrementAndGetModulo(int)：CAS 自增取模（镜像内置 RoundRobinLoadBalancer）
```

### 3.2 VersionLoadBalancerConfig / VersionLoadBalancerRegistration

```text
VersionLoadBalancerConfig（不标 @Configuration）
└─ @Bean ReactorLoadBalancer<ServiceInstance> reactorServiceInstanceLoadBalancer(
       Environment, LoadBalancerClientFactory, ObjectProvider<ServiceInstanceListSupplier>)
     = new VersionLoadBalancer(factory.getName(env), supplierProvider, env)

VersionLoadBalancerRegistration
└─ @Configuration @LoadBalancerClients(defaultConfiguration = VersionLoadBalancerConfig.class)
```

### 3.3 ConditionalOnStableVersion / OnStableVersionCondition

```text
ConditionalOnStableVersion（注解）
└─ @Target(TYPE) @Retention(RUNTIME) @Conditional(OnStableVersionCondition.class)

OnStableVersionCondition implements Condition
├─ APP_VERSION_PROPERTY = "APP_VERSION"；STABLE = "stable"
└─ matches(ConditionContext, AnnotatedTypeMetadata)：
     env 缺失 → true（向后兼容）；version null/空白/stable → true；其它 → false
```

### 3.4 测试类（新增，与样例仓测试同构）

| 测试类                               | 覆盖                                                                                                                  |
| ------------------------------------ | --------------------------------------------------------------------------------------------------------------------- |
| `VersionLoadBalancerTest`            | 同版本亲和 / stable 回退 / 无 metadata 视为 stable / 稳定方 fail-fast / 灰度方降级 RR / 空列表 / APP_VERSION 空串归一 |
| `OnStableVersionConditionTest`       | stable / gray / 空串 / 空白 / env 缺失各分支                                                                          |
| `XxlJobConfigTest`（更新，如已存在） | 灰度实例下 executor bean 不创建的契约                                                                                 |
| `ConditionalSchedulingTest`          | `@ConditionalOnStableVersion` 对 `@EnableScheduling` 类的短路（参照样例 ApplicationContextRunner 方案）               |

## 4. 数据模型设计

不涉及。本次改动无表、schema、索引、数据迁移（灰度标识全部走 Nacos metadata 与环境变量，不落库）。数据库继续由 Liquibase 管理，无新增 changeSet。

## 5. 性能设计

- LB 选择路径：每次 Feign 调用增加一次内存 List 过滤（实例数个位数，O(n) 常数级），无网络额外开销；`localVersion` 构造期缓存，无重复读环境
- 定时任务短路：灰度实例少跑任务（负载下降），生产实例零影响
- CCE 灰度负载副本数与生产负载一致（默认 1 副本起），资源消耗由仓外部署侧控制，不触发 HPA 策略变化
- 无新增中间件依赖（复用现有 Nacos / Spring Cloud LoadBalancer）

## 6. API接口设计

不涉及。本次改动无 HTTP 接口增删改、无入参出参变化、无接口路径变化（对前端无感知）。内部行为变化（Feign 实例选择逻辑）不影响接口契约。

## 7. 安全设计

- **鉴权**：不涉及。无新接口；cicd 本仓无 `InternalAuthFeignConfiguration` 类，Feign 内部鉴权由公共 SDK `openlibing-common` 的 `InternalAuthRequestInterceptor`（`com.openlibing.common.interceptor`，`@Component` 经 cicd `@ComponentScan(basePackages = {"com.openlibing.cicd", "com.openlibing.common"})` 加载）对内部目标注入 `X-Internal-Token`，服务端由 `InternalAuthFilter` 校验；VersionLoadBalancer 只改实例选择，不改请求头与鉴权链路
- **敏感信息**：不涉及。版本标识（stable/gray）非敏感数据，仅出现在 Nacos metadata、日志、环境变量中
- **硬编码**：无新增硬编码凭证或地址；`APP_VERSION` 默认值 `stable` 为行为常量非敏感配置；灰度负载地址仅存在于仓外 Nacos `cicd-gray` 配置中
- **审计日志**：不涉及。灰度路由属基础设施行为，非用户操作，不接入操作日志（`X-Operation-Log` 机制不适用）；LB 降级时打 WARN 应用日志用于排障

## 设计自检核对表（requirement-design-check）

| 检查项                                                  | 结论   | 依据或原因                                                                                                                                          |
| ------------------------------------------------------- | ------ | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| 0.x 架构与跨仓影响面                                    | 符合   | 请求链路：网关（染色，仓外）→ cicd（本仓）；跨仓只读依赖 framework/coderepo/codecheck，其未灰度改造时 cicd 回退其 stable 实例（D5），无跨仓代码改动 |
| 1-6 接口与页面能力（筛选/分页/直达/复用/批量/网关身份） | 不适用 | 无 HTTP 接口变化（第 6 章）                                                                                                                         |
| 7-10 数据模型（主键/索引/存量/扩展）                    | 不适用 | 无数据模型变化（第 4 章）                                                                                                                           |
| 11-12 口径一致性                                        | 符合   | 生产行为不变（默认值与现状完全一致）；灰度仅为新增并行实例                                                                                          |
| 13 接口授权                                             | 不适用 | 无资源归属校验变化                                                                                                                                  |
| 14 敏感数据全链路                                       | 不适用 | 无敏感数据（第 7 章）                                                                                                                               |
| 15 外部回调与幂等                                       | 不适用 | 无新增回调                                                                                                                                          |
| 16 资源上限与容量                                       | 符合   | 性能影响常数级（第 5 章）；无新容量契约                                                                                                             |
| 17 内部/机机接口鉴权                                    | 符合   | Feign 内部鉴权链路（公共 SDK `InternalAuthRequestInterceptor` / `InternalAuthFilter`）不动，仅改实例选择                                            |
| 18 状态字段自愈                                         | 不适用 | 无状态字段                                                                                                                                          |
| 19 对外契约向后兼容                                     | 符合   | metadata 新增注册项对消费方（网关/其他服务）为增量信息；生产实例（APP_VERSION 未设）全行为不变，是本次最强约束（AC1）                               |
| 20 写操作操作日志                                       | 不适用 | 无写操作接口                                                                                                                                        |
| Feign 内部鉴权与路径前缀                                | 符合   | 不新增 Feign 接口与路径前缀                                                                                                                         |
