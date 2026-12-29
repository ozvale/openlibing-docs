# SCA 灰度发布架构接入 Implementation Plan

> **For Trae:** 实施时使用 `executing-plans` 逐任务执行与检查；本计划任务存在顺序依赖，不并行改代码。

**Goal:** 在 `openlibing-sca` 本仓接入与参考服务一致的 APP_VERSION 注册、版本亲和 Feign 路由、稳定版定时任务隔离和可覆盖 Nacos 配置导入。

**Architecture:** 通过公共 YAML 和启动脚本建立版本契约，使用 Spring 条件控制任务 Bean，使用全局 Spring Cloud LoadBalancer 完成同版本优先、stable 回退和差异化降级。所有实现位于 SCA 本仓，不修改 SDK、RabbitMQ、业务接口或部署仓。

**Tech Stack:** Java 21、Spring Boot、Spring Cloud LoadBalancer 5.0.3、OpenFeign、Nacos、JUnit 5、Mockito、AssertJ、Maven。

**执行约束：** 当前业务分支为 `ms_gary`，docs 分支为 `ms_20261229`。先 RED 后 GREEN；本轮业务实现完成后只产生一个业务 commit，不逐任务 commit，不 amend，不推送。现有 RedisConfig、本地测试 Controller、properties、证书和工具目录始终保持未提交。

## 进度: 6/6 complete

- [x] Task 1: 稳定版条件 TDD（11 个测试通过）
- [x] Task 2: 版本 LoadBalancer TDD（9 个路由场景通过）
- [x] Task 3: 9 个定时任务类接入条件并通过契约测试（62 个相关测试通过）
- [x] Task 4: Nacos 元数据与配置导入覆盖（5 个 YAML 校验通过）
- [x] Task 5: 启动脚本传递 APP_VERSION，Dockerfile 增加 ENV APP_VERSION=stable（`bash -n` 通过）
- [x] Task 6: 完整验证、变更自检与一轮业务 commit（`8de0ec9a`，26 文件 +684 −9，13 个 pre-commit 钩子通过）

## 复核修正记录（对照 openlibing-cicd PR #750）

业务 commit 前对照 cicd PR #750 逐项复核，结论与处理：

| #   | 类型 | 内容                                                                                                                    | 处理                                                                                                                        |
| --- | ---- | ----------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| 1   | 改错 | `VersionLoadBalancer.filterByVersion` 未对实例 `metadata.version` 做 trim/blank 归一，带空白的灰度实例会静默回退 stable | 新增 `GrayReleaseConstants.normalizeVersion` 统一归一；补 3 个 LB 用例（2 个先 RED 后 GREEN，1 个为构造期 trim 的回归守卫） |
| 2   | 补齐 | stable 快速失败无日志                                                                                                   | 返回 `EmptyResponse` 前记录 WARN（仅 serviceId）                                                                            |
| 3   | 补齐 | 归一逻辑在 Condition 与 LB 两处重复                                                                                     | 抽取 `GrayReleaseConstants`，两处统一引用                                                                                   |
| 4   | 补齐 | 缺全局注册关系测试                                                                                                      | 新增 `VersionLoadBalancerRegistrationTest`                                                                                  |
| 5   | 补齐 | `conditionalBeanPresentWhenAppVersionUnset` 未隔离宿主 env                                                              | 增加 `assumeTrue` 守卫                                                                                                      |
| 6   | 补齐 | 线上 YAML 缺灰度覆盖说明                                                                                                | `NACOS_CONFIG_IMPORT` 上注明追加 `sca-gray` dataId 的口径                                                                   |
| 7   | 定夺 | Dockerfile `ENV APP_VERSION=stable`：vulnerability #167 删除、cicd #750 新增，两份参考矛盾                              | 用户确认按 cicd #750 加上                                                                                                   |

不适用于 SCA：XxlJobConfig / XxlJobHandler 短路及测试（SCA 无 xxl-job）；`cicd-gray` dataId（SCA 对应 `sca-gray`，属部署侧 Nacos 配置）。

验证结果：灰度相关 25 个测试与全部 schedule 测试通过；全量 `clean test` 2319 个用例中仅 `OpenPersonDMScanDMServiceImplTest#testGetCopyrightAndLicenseWithDto_WithPrNo_PythonScriptFails` 失败，该用例依赖"本机无 Python 脚本"前提，已在未改动的 HEAD `0c8a6f78` 上复现相同失败，属环境导致的历史问题，与本次改动无关。

## 复核修正记录（第二轮：PR #435 AI 检视）

PR 创建后 atomgit-bot 检视报 1 个 P1、1 个 P2、1 个 Medium、2 个 Low，逐条核实：

| 级别   | 意见                                                                                                                | 核实                                                             | 处理                                                                                               |
| ------ | ------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| P1     | `OpenScanController` 以 required `@Autowired` 注入 `VersionScanSchedule` / `PendingCountSchedule`，灰度实例启动崩溃 | 属实（全仓唯一代码级注入点，首轮只查了 `@Scheduled` 漏查消费者） | 改为 `ObjectProvider` 可选注入；`/versionSchedule` 在 Bean 缺失时返回明确失败（commit `261b0e64`） |
| P2     | 缺少灰度下真实消费者上下文可启动的测试                                                                              | 属实                                                             | 新增全仓静态契约扫描（禁止非条件 Bean 以 required 方式依赖 9 个调度类型）与灰度上下文启动用例      |
| Medium | 建议将 stable 快速失败做成可配置 / 核查被调服务 version 取值                                                        | 设计取舍而非缺陷                                                 | 用户确认保持快速失败；部署前核查共享 Nacos 的 `metadata.version` 取值                              |
| Low    | stable 调用方回退分支重复同参扫描                                                                                   | 属实，无行为影响                                                 | 加 `!STABLE.equals(localVersion)` 守卫                                                             |
| Low    | 请求级降级 WARN 可能洪泛                                                                                            | 属实，两份参考 PR 同为请求级                                     | 用户确认不改                                                                                       |
| 未上报 | `VersionScanSchedule:40` Logger 误用 `PendingCountSchedule.class`                                                   | 存量问题                                                         | 不在本 PR 范围                                                                                     |

验证：契约 + 控制器 + 路由 + 全部 schedule 测试 153 个通过；全量 `clean test` 2323 个用例仍仅同一环境用例失败。

---

### Task 1: 稳定版条件 TDD

**Files:**

- Create: `src/test/java/com/openlibing/sca/common/config/OnStableVersionConditionTest.java`
- Create: `src/test/java/com/openlibing/sca/common/config/ConditionalSchedulingTest.java`
- Create: `src/main/java/com/openlibing/sca/common/config/ConditionalOnStableVersion.java`
- Create: `src/main/java/com/openlibing/sca/common/config/OnStableVersionCondition.java`

**Step 1: 写失败测试**

`OnStableVersionConditionTest` 使用 Mockito mock `ConditionContext` / `Environment`，覆盖：

- 隔离宿主环境后未设置 APP_VERSION，结果为 true。
- 显式 stable、空串、纯空白，结果为 true。
- canary-v1、beta-20261026，结果为 false。
- null context、null Environment，按参考兼容语义返回 true。

`ConditionalSchedulingTest` 使用 `ApplicationContextRunner` 和带条件的 MarkerConfig，覆盖未设置/stable 时 Marker Bean 存在、canary 时不存在。

测试核心断言：

```java
assertThat(condition.matches(context, metadata)).isTrue();
assertThat(condition.matches(context, metadata)).isFalse();
runner.withPropertyValues("APP_VERSION=canary-v1")
    .withUserConfiguration(MarkerConfig.class)
    .run(context -> assertThat(context).doesNotHaveBean(Marker.class));
```

**Step 2: 运行测试确认 RED**

Run: `python scripts/run-mvn.py "-Dtest=OnStableVersionConditionTest,ConditionalSchedulingTest" test`

Expected: Maven 编译失败，提示 `ConditionalOnStableVersion` 或 `OnStableVersionCondition` 不存在；不得把“没有测试可运行”当作有效 RED。

**Step 3: 最小实现**

注解定义：

```java
@Target({ElementType.TYPE})
@Retention(RetentionPolicy.RUNTIME)
@Conditional(OnStableVersionCondition.class)
public @interface ConditionalOnStableVersion {}
```

条件实现核心：

```java
public class OnStableVersionCondition implements Condition {
  private static final String APP_VERSION_PROPERTY = "APP_VERSION";
  private static final String STABLE = "stable";

  @Override
  public boolean matches(ConditionContext context, AnnotatedTypeMetadata metadata) {
    if (context == null || context.getEnvironment() == null) {
      return true;
    }
    String version = context.getEnvironment().getProperty(APP_VERSION_PROPERTY, STABLE);
    return version == null || version.isBlank() || STABLE.equals(version.trim());
  }
}
```

两个新 Java 文件使用仓内 2026 版权头和 `com.openlibing.sca.common.config` 包名。注解 Javadoc 说明只用于 stable Bean 创建，不用于认证授权。

**Step 4: 运行测试确认 GREEN**

Run: `python scripts/run-mvn.py "-Dtest=OnStableVersionConditionTest,ConditionalSchedulingTest" test`

Expected: `BUILD SUCCESS`，两个测试类全部通过。

---

### Task 2: 版本 LoadBalancer TDD

**Files:**

- Create: `src/test/java/com/openlibing/sca/common/config/loadbalancer/VersionLoadBalancerTest.java`
- Create: `src/main/java/com/openlibing/sca/common/config/loadbalancer/VersionLoadBalancer.java`
- Create: `src/main/java/com/openlibing/sca/common/config/loadbalancer/VersionLoadBalancerConfig.java`
- Create: `src/main/java/com/openlibing/sca/common/config/loadbalancer/VersionLoadBalancerRegistration.java`

**Step 1: 写失败测试**

参考已核对的 `openlibing-vulnerability` 提交 `90f60d26ddf04d71f220ef19cbdf497c38116c5f` 中 `VersionLoadBalancerTest`，包名改为 SCA，保留以下 9 个场景：

1. 灰度调用选择同版本实例。
2. 无同版本时回退 stable。
3. 灰度无同版及 stable 时全量轮询。
4. 目标完全无实例时无 server。
5. stable 调用选择 stable。
6. 无版本元数据实例按 stable。
7. 无元数据实例优先作为 stable 回退，而不是进入灰度全量降级。
8. stable 无 stable 候选时返回空响应。
9. 本地 APP_VERSION 为空时按 stable。

测试使用 `DefaultServiceInstance`、mock `ServiceInstanceListSupplier` 和 `Flux.just(instances)`，不断言日志文本，不依赖真实 Nacos。

**Step 2: 运行测试确认 RED**

Run: `python scripts/run-mvn.py "-Dtest=VersionLoadBalancerTest" test`

Expected: 编译失败，提示 `VersionLoadBalancer` 不存在。

**Step 3: 实现版本选择**

`VersionLoadBalancer` 实现 `ReactorServiceInstanceLoadBalancer`，构造时读取并缓存本地版本，空白按 stable。核心选择逻辑必须保持：

```java
private Response<ServiceInstance> selectInstance(List<ServiceInstance> instances) {
  if (instances == null || instances.isEmpty()) {
    return new EmptyResponse();
  }
  List<ServiceInstance> matched = filterByVersion(instances, localVersion);
  if (matched.isEmpty()) {
    matched = filterByVersion(instances, STABLE);
  }
  if (matched.isEmpty()) {
    if (STABLE.equals(localVersion)) {
      LOGGER.warn("no stable instance for service {}; failing fast with empty response", serviceId);
      return new EmptyResponse();
    }
    LOGGER.warn(
        "no version-matched or stable instance for service {} (localVersion={}); "
            + "falling back to round-robin over all {} instances",
        serviceId,
        localVersion,
        instances.size());
    matched = instances;
  }
  int idx = incrementAndGetModulo(matched.size());
  return new DefaultResponse(matched.get(idx));
}
```

`filterByVersion` 先用 `GrayReleaseConstants.normalizeVersion` 对本实例版本与实例 `metadata.version` 归一（null / 空白 → stable，其余 trim），对缺少 metadata 或归一后为空的实例使用 stable；轮询下标使用 `AtomicInteger` CAS。`choose` 从 `ServiceInstanceListSupplier` 获取列表，不访问外部服务。

`VersionLoadBalancerConfig` 不标注 `@Configuration`，通过 `LoadBalancerClientFactory#getName(environment)` 获取 serviceId。`VersionLoadBalancerRegistration` 使用：

```java
@Configuration
@LoadBalancerClients(defaultConfiguration = VersionLoadBalancerConfig.class)
public class VersionLoadBalancerRegistration {}
```

不得把配置类放入父上下文组件扫描，不得新增请求头或 Feign 拦截器。

**Step 4: 运行测试确认 GREEN**

Run: `python scripts/run-mvn.py "-Dtest=VersionLoadBalancerTest" test`

Expected: 9 个场景全部通过，`BUILD SUCCESS`。

---

### Task 3: 定时任务稳定版条件

**Files:**

- Create: `src/test/java/com/openlibing/sca/common/config/ScheduledStableVersionContractTest.java`
- Modify: `src/main/java/com/openlibing/sca/common/schedule/PRCombinedListenerSchedule.java`
- Modify: `src/main/java/com/openlibing/sca/common/schedule/MindClusterLicenseSchedule.java`
- Modify: `src/main/java/com/openlibing/sca/common/schedule/LicenseCacheSchedule.java`
- Modify: `src/main/java/com/openlibing/sca/common/schedule/AutoBinaryLicenseSchedule.java`
- Modify: `src/main/java/com/openlibing/sca/common/schedule/PendingCountSchedule.java`
- Modify: `src/main/java/com/openlibing/sca/common/schedule/DashboardReportSchedule.java`
- Modify: `src/main/java/com/openlibing/sca/common/schedule/ManualVersionScanSchedule.java`
- Modify: `src/main/java/com/openlibing/sca/common/schedule/MongoCompensationSchedule.java`
- Modify: `src/main/java/com/openlibing/sca/common/schedule/VersionScanSchedule.java`

**Step 1: 写失败契约测试**

将上述 9 个类型列入 `SCHEDULE_TYPES`，使用 `AnnotationUtils.findAnnotation` 断言每个类型都有 `@ConditionalOnStableVersion`：

```java
assertThat(SCHEDULE_TYPES)
    .allSatisfy(
        type ->
            assertThat(AnnotationUtils.findAnnotation(type, ConditionalOnStableVersion.class))
                .as("%s must only be created for stable", type.getSimpleName())
                .isNotNull());
```

**Step 2: 运行测试确认 RED**

Run: `python scripts/run-mvn.py "-Dtest=ScheduledStableVersionContractTest" test`

Expected: 测试失败并指出任务类缺少稳定版条件。

**Step 3: 修改 9 个任务类**

每个类仅新增 import 和类级注解，不改任务方法、cron、依赖或 `@EnableScheduling`：

```java
import com.openlibing.sca.common.config.ConditionalOnStableVersion;

@EnableScheduling
@Component
@ConditionalOnStableVersion
public class ExampleSchedule {}
```

不修改 `ScheduledTaskConfiguration`、`Schedule` 工具类或 RabbitMQ Listener。

**Step 4: 运行契约与相关既有测试**

Run: `python scripts/run-mvn.py "-Dtest=ScheduledStableVersionContractTest,*ScheduleTest" test`

Expected: 契约测试及现有 schedule 测试通过，`BUILD SUCCESS`。

---

### Task 4: Nacos 元数据与配置导入覆盖

**Files:**

- Modify: `src/main/resources/application.yaml`
- Modify: `src/main/resources/application-beta.yaml`
- Modify: `src/main/resources/application-gama.yaml`
- Modify: `src/main/resources/application-prod.yaml`

**Step 1: 注册版本元数据**

在公共 `spring.cloud.nacos.discovery` 下增加：

```yaml
metadata:
  version: ${APP_VERSION:stable}
```

保留 `secure: true`，不修改 local 的 Nacos disabled 配置。

**Step 2: 修改 3 个线上 profile**

将原来的两项 import 列表替换为：

```yaml
spring:
  config:
    import: ${NACOS_CONFIG_IMPORT:optional:nacos:application,optional:nacos:sca}
```

不改变 server-addr、group、namespace、file-extension 或 RabbitMQ 队列。

**Step 3: 校验 YAML 与默认值**

Run: 使用 Python `yaml.safe_load` 读取 4 个 YAML，并断言 beta/gama/prod 的 `spring.config.import` 都等于 `${NACOS_CONFIG_IMPORT:optional:nacos:application,optional:nacos:sca}`。

Expected: 4 个文件解析成功，3 个断言通过；local 仍只导入 `optional:classpath:sca.properties`。

---

### Task 5: 启动脚本传递版本

**Files:**

- Modify: `start.sh:39-47`

**Step 1: 添加 JVM 参数**

在 `java` 命令的 `$RASP_OPTS` 后增加：

```bash
-DAPP_VERSION="${APP_VERSION:-stable}" \
```

其余 RASP、JRE、trustStore 和编码参数原样保留。

**Step 2: 校验脚本**

Run: `bash -n start.sh`

Expected: exit code 0，无输出。再用文本检查确认脚本只有这一处新增参数。

---

### Task 6: 完整验证与业务交付

**Step 1: 格式化新增/修改 Java**

Run: `python scripts/run-mvn.py spotless:apply`

Expected: `BUILD SUCCESS`。随后检查 `git diff --name-only`，若格式化触及计划外文件，只保留本次计划内改动，不带入无关格式化。

**Step 2: 完整测试**

Run: `python scripts/run-mvn.py clean test`

Expected: `BUILD SUCCESS`，新增测试与既有测试均无失败。若失败，先定位并修复本次引入的问题；不得声明通过或跳过失败测试。

**Step 3: 资源与依赖检查**

- 确认 `target/classes/application.yaml` 保留 `${APP_VERSION:stable}`。
- 确认 3 个线上 profile 保留 `${NACOS_CONFIG_IMPORT:...}`。
- 确认 `git diff -- pom.xml` 为空。
- 执行 `git diff --check`，不得有 whitespace 错误。

**Step 4: 变更范围自检**

- 主代码、测试和配置只能包含 Task 1-5 列出的文件。
- `git status --short` 中原有 RedisConfig 和本地未跟踪文件仍可存在，但不得暂存。
- 无 RabbitMQ、Controller、业务 Service、数据库或部署仓改动。
- 无新依赖、凭证、完整实例地址日志或权限判断。

**Step 5: 暂存并检查提交行数**

仅 `git add --` Task 1-5 的精确文件列表。使用 `git diff --cached --numstat` 计算新增与删除总行数；若超过 1000 行，停止提交并报告，不得强行提交。

**Step 6: 一轮业务 commit**

Commit message:

```text
feat(common): add gray release routing and stable scheduling

Add APP_VERSION metadata, version-aware Feign routing, stable-only
scheduled beans, and overridable Nacos imports for SCA gray deployment.

Co-authored-by: Trae <noreply@trae.ai>
Generated-by: kimi
```

Expected: commit 成功并记录 hash；不 push、不创建业务 PR。交付时提供测试结果、自检结果和待用户部署自测项。

## 安全约束映射

- Task 1：版本条件仅用于 Bean 创建，不作为认证或授权逻辑；由条件测试验证。
- Task 2：stable 无 stable 候选必须快速失败；灰度降级日志不得包含凭证、请求体或完整实例地址；由路由测试和代码自检验证。
- Task 4：仅修改非敏感导入配置，默认 dataId 不变；由 YAML 与资源检查验证。
- Task 5：版本默认 stable，确保未注入配置的现存部署安全回退；由脚本检查验证。
- Task 6：不得新增依赖或用本地测试替代真实 Nacos 联调结论；由依赖 diff、测试输出和交付说明验证。

## 用户部署自测（业务 commit 后）

- stable 未设置 APP_VERSION 时注册 stable，9 个任务正常调度。
- 灰度设置 `APP_VERSION=canary-v1` 后注册 canary-v1，9 个任务不调度。
- Feign 同版本路由、stable 回退及无候选行为与参考实现一致。
- 未设置/设置 `NACOS_CONFIG_IMPORT` 两种场景的配置导入符合预期。
- RabbitMQ 行为保持原样，其灰度共享队列消费为已接受风险；如需隔离，部署侧用 `sca-gray` Nacos dataId 覆盖 MQ 连接并经 `NACOS_CONFIG_IMPORT` 追加（无需改代码）。
- 用户明确确认自测完成后才讨论后续 PR；当前无业务 Issue，按硬规则不得创建业务 PR。
