# 防投毒后端灰度发布技术设计

## 1. 设计目标

在不大改现有服务契约的前提下，为 `openlibing-anti-poison` 增加以下能力：

1. 用 `APP_VERSION` 标识实例版本，并注册到 Nacos metadata。
2. 用自定义 Spring Cloud LoadBalancer 实现下游调用的版本亲和。
3. 用 Spring 条件装配隔离灰度实例的共享 PR 扫描 MQ 监听。
4. 允许通过环境变量覆盖 Nacos 配置导入，支持灰度实例使用独立 Data ID。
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

- 目标实例的 `metadata.version` 为 `null`、空串或空白时，按 `stable` 处理，兼容尚未接入灰度标记的旧服务。
- 非空值按 trim 后精确匹配版本字符串。

## 3. 版本亲和负载均衡

### 3.1 Bean 装配

- `VersionLoadBalancerRegistration` 使用 `@Configuration` +
  `@LoadBalancerClients(defaultConfiguration = VersionLoadBalancerConfig.class)`，为所有 Feign/LoadBalanced 服务注册默认 LB 配置。
- `VersionLoadBalancerConfig` 不标注 `@Configuration`，不进入组件扫描，避免在父上下文创建无 `serviceId` 的实例；它只在每个服务的 LB 子上下文中提供 `ReactorLoadBalancer<ServiceInstance>` Bean。
- 该 Bean 通过 `LoadBalancerClientFactory#getName(environment)` 取自当前服务名，通过 `ObjectProvider<ServiceInstanceListSupplier>` 获取实例列表，并覆盖 Spring Cloud LoadBalancer 默认 `RoundRobinLoadBalancer`。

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

## 4. 灰度实例的共享任务隔离

### 4.1 条件注解

- 新增 `@ConditionalOnStableVersion` 与 `OnStableVersionCondition`。
- 条件求值读取 Spring `Environment` 中的 `APP_VERSION`，缺省为 `stable`；`null`、空白或 trim 后等于 `stable` 时匹配，其余值不匹配。
- `ConditionContext` 或 `Environment` 为空时放行，保持本地单测/旧环境兼容。

### 4.2 应用范围

- `PrScanMqListener` 添加 `@ConditionalOnStableVersion`。
- 灰度实例上该 Bean 不创建，不监听 PR 扫描 MQ 队列；稳定实例正常创建并消费。
- 本次只隔离 PR 扫描共享 MQ 监听器，HTTP 接口仍按正常路由处理。

## 5. Nacos 配置导入覆盖

beta/gama/prod 的 `spring.config.import` 从固定列表改为：

```yaml
spring:
  config:
    import: ${NACOS_CONFIG_IMPORT:optional:nacos:application,optional:nacos:anti-poison}
```

- 未设置 `NACOS_CONFIG_IMPORT` 时与原配置完全一致。
- 灰度部署可通过环境变量指定独立配置，例如：
  `NACOS_CONFIG_IMPORT=optional:nacos:application,nacos:anti-poison-gray`。
- 稳定实例继续使用原 Data ID，不依赖灰度配置存在。

## 6. 配套修复

### 6.1 版本扫描报告地址

`ConstantsArgs.OPENLIBING_POISON_VERSION` 从错误的 `/apps/entryCheckVersion/poisoningresult` 改为前端实际路由 `/apps/versionCheckNew/poisoningresult`，避免版本扫描结果返回不可访问的报告地址。

### 6.2 目录删除安全

`FileUtil.deleteDirectory`/`deleteFile` 改用 NIO API：

- 删除时使用 `LinkOption.NOFOLLOW_LINKS` 判断路径，不跟随符号链接。
- 目录递归通过 `Files.walkFileTree` 完成，符号链接只删除链接本身，不删除链接指向目标。
- 单个条目删除失败记录错误日志并继续处理其余条目，最终返回是否全部删除成功。

## 7. 兼容性与风险

| 风险点                        | 处理方式                                                    |
| ----------------------------- | ----------------------------------------------------------- |
| 存量实例未设置 `APP_VERSION`  | 默认 `stable`，注册、调用和 MQ 行为保持不变                 |
| 旧服务未提供 version metadata | 视为 `stable`，灰度调用方可回退到旧服务                     |
| 灰度实例误消费 PR 扫描任务    | `PrScanMqListener` 条件装配，灰度不创建 Bean                |
| 目标服务只有灰度实例          | 稳定调用方 fail-fast；结果需通过发布顺序和网关放量避免      |
| Nacos 配置覆盖错误            | 通过 `NACOS_CONFIG_IMPORT` 只在灰度实例显式设置，默认值不变 |
| 回滚需要重新构建镜像          | 删除灰度工作负载并将 `APP_VERSION` 恢复 `stable` 后滚动替换 |

## 8. 测试设计

- `VersionLoadBalancerTest`：覆盖同版本优先、stable 回退、全量降级 WARN、无实例、无 metadata 视为 stable、稳定调用方 fail-fast、空 `APP_VERSION` 处理。
- `VersionLoadBalancerConfigTest`：验证 LB Bean 的服务名绑定与装配行为。
- `OnStableVersionConditionTest`：覆盖未设置、`stable`、空白、`gray` 等条件结果。
- `FileUtilTest`：覆盖普通目录、单文件、符号链接目录安全删除及异常路径。
- 应用启动与双版本联调：在 beta 环境通过环境变量构造 stable/gray 实例，验证注册元数据、网关分流、Feign 版本亲和、MQ 隔离及回滚。
