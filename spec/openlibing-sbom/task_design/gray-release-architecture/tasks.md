# 【openlibing】灰度环境搭建和切换：openlibing-sbom 灰度架构接入 — 实现任务

> 本清单与同目录 [design.md](./design.md) 一一对应；执行过程中不得偏离设计，如设计发生实质变化按工作流回写 SPEC 后重新归档。

## 进度: 6/6 complete

### Task 1: utils 模块 LB 依赖与稳定版本条件组件

**Files:**

- Modify: `utils/pom.xml`（新增 `spring-cloud-starter-loadbalancer` 直接依赖，版本由 `openlibing-common` BOM 管理）
- Create: `utils/src/main/java/org/opensourceway/sbom/utils/config/ConditionalOnStableVersion.java`
- Create: `utils/src/main/java/org/opensourceway/sbom/utils/config/OnStableVersionCondition.java`
- Test: `sbom-web/src/test/java/org/opensourceway/sbom/utils/config/OnStableVersionConditionTest.java`

**Steps:**

- [x] 1.1 先写失败测试 `OnStableVersionConditionTest`：覆盖 `APP_VERSION` 未设置 / `stable` / 空串 / 空白返回 `true`，`canary-v1`、`beta-20261026` 返回 `false`，`context` 或 `Environment` 为 `null` 时兼容放行；未设置用例移除宿主 `systemEnvironment` 与 `systemProperties` 属性源（使用 `StandardEnvironment`）
- [x] 1.2 在 `repos/openlibing-sbom` 执行 `mvn test -pl sbom-web -Dtest=OnStableVersionConditionTest`，确认因类不存在而 FAIL
- [x] 1.3 在 `utils/pom.xml` 增加 `spring-cloud-starter-loadbalancer` 依赖；实现 `ConditionalOnStableVersion`（`@Target(ElementType.TYPE)`、`@Retention(RetentionPolicy.RUNTIME)`、`@Conditional(OnStableVersionCondition.class)`）与 `OnStableVersionCondition`（`APP_VERSION` 缺省 `stable`，`null`/空串/空白/`stable`（trim 后）匹配，其余不匹配）
- [x] 1.4 重跑 `mvn test -pl sbom-web -Dtest=OnStableVersionConditionTest`，确认 PASS
- [x] 1.5 补充 `ConditionalOnStableVersionTest`（`ApplicationContextRunner` + 标注 `@ConditionalOnStableVersion` 的测试 Bean）：未设置 / `APP_VERSION=stable` 时 Bean 存在，`APP_VERSION=canary-v1` 时不存在；运行 `mvn test -pl sbom-web -Dtest=ConditionalOnStableVersionTest` 确认 PASS

### Task 2: 版本亲和负载均衡器与全局注册

**Files:**

- Create: `utils/src/main/java/org/opensourceway/sbom/utils/config/loadbalancer/VersionLoadBalancer.java`
- Create: `utils/src/main/java/org/opensourceway/sbom/utils/config/loadbalancer/VersionLoadBalancerConfig.java`
- Create: `utils/src/main/java/org/opensourceway/sbom/utils/config/loadbalancer/VersionLoadBalancerRegistration.java`
- Test: `sbom-web/src/test/java/org/opensourceway/sbom/config/loadbalancer/VersionLoadBalancerTest.java`

**Steps:**

- [x] 2.1 先写失败测试 `VersionLoadBalancerTest`（Mockito 单测，不启动 Spring 上下文）：同版本亲和；无同版本回退 `stable`；未配置 / 空 `metadata.version` 视为 `stable`；灰度调用方（如 `canary-v1`）无匹配时降级全量 Round-Robin；稳定调用方无匹配返回 `EmptyResponse`；实例列表为空返回 `EmptyResponse`；`APP_VERSION` 空串按 `stable` 调用方行为处理；Round-Robin 连续调用轮转
- [x] 2.2 执行 `mvn test -pl sbom-web -Dtest=VersionLoadBalancerTest` 确认 FAIL
- [x] 2.3 实现 `VersionLoadBalancer`（构造时读取一次 `APP_VERSION` 并归一为 `localVersion`；`choose(Request)` 取 `ServiceInstanceListSupplier`，缺省 `NoopServiceInstanceListSupplier`；`selectInstance` 按同版本 → `stable` → 灰度降级全量并 WARN / 稳定返回 `EmptyResponse`；`filterByVersion` 将未配置或空 `metadata.version` 视为 `stable`；`AtomicInteger` CAS 递增 Round-Robin）
- [x] 2.4 实现 `VersionLoadBalancerConfig`（不标注 `@Configuration`，`@Bean reactorServiceInstanceLoadBalancer` 通过 `LoadBalancerClientFactory.getName(environment)` 解析服务名构造 LB）与 `VersionLoadBalancerRegistration`（`@Configuration` + `@LoadBalancerClients(defaultConfiguration = VersionLoadBalancerConfig.class)`）
- [x] 2.5 重跑 `mvn test -pl sbom-web -Dtest=VersionLoadBalancerTest` 确认 PASS

### Task 3: Quartz 调度灰度禁用

**Files:**

- Modify: `quartz/pom.xml`（显式新增 `utils` 模块依赖）
- Modify: `quartz/src/main/java/org/opensourceway/sbom/quartz/config/ScheduleBatchJobConfig.java`（类增加 `@ConditionalOnStableVersion`）
- Test: `sbom-web/src/test/java/org/opensourceway/sbom/quartz/config/ScheduleBatchJobConfigTest.java`

**Steps:**

- [x] 3.1 先写失败测试 `ScheduleBatchJobConfigTest`（`ApplicationContextRunner` 加载 `ScheduleBatchJobConfig`）：`APP_VERSION` 未设置与 `stable` 时存在 5 个 `JobDetail` 与 5 个 `Trigger` Bean；`APP_VERSION=canary-v1` 时 10 个 Bean 均不存在
- [x] 3.2 执行 `mvn test -pl sbom-web -Dtest=ScheduleBatchJobConfigTest` 确认灰度用例 FAIL（条件未生效）
- [x] 3.3 在 `quartz/pom.xml` 增加 `utils` 依赖，在 `ScheduleBatchJobConfig` 类上添加 `@ConditionalOnStableVersion`
- [x] 3.4 重跑 `mvn test -pl sbom-web -Dtest=ScheduleBatchJobConfigTest` 确认 PASS

### Task 4: XXL-Job 执行器灰度禁用

**Files:**

- Modify: `sbom-web/src/main/java/org/opensourceway/sbom/config/XxlJobConfig.java`（类增加 `@ConditionalOnStableVersion`）
- Test: `sbom-web/src/test/java/org/opensourceway/sbom/config/XxlJobConfigTest.java`

**Steps:**

- [x] 4.1 先写失败测试 `XxlJobConfigTest`（`ApplicationContextRunner` 加载 `XxlJobConfig`，静态 mock `SecurityUtil` 与执行器构造，避免执行器网络注册副作用）：`APP_VERSION` 未设置与 `stable` 时创建 `XxlJobSpringExecutor` Bean；`APP_VERSION=canary-v1` 时不创建
- [x] 4.2 执行 `mvn test -pl sbom-web -Dtest=XxlJobConfigTest` 确认灰度用例 FAIL
- [x] 4.3 在 `XxlJobConfig` 类上添加 `@ConditionalOnStableVersion`
- [x] 4.4 重跑 `mvn test -pl sbom-web -Dtest=XxlJobConfigTest` 确认 PASS

### Task 5: Nacos 配置、版本 metadata 与启动脚本

**Files:**

- Modify: `sbom-web/src/main/resources/application.properties`（新增 `spring.cloud.nacos.discovery.metadata.version=${APP_VERSION:stable}`）
- Modify: `sbom-web/src/main/resources/application-beta.properties`（`spring.config.import=${NACOS_CONFIG_IMPORT:...}`）
- Modify: `sbom-web/src/main/resources/application-gama.properties`（同上）
- Modify: `sbom-web/src/main/resources/application-prod.properties`（同上）
- Modify: `start-openlibing-sbom.sh`（`exec java` 参数新增 `-DAPP_VERSION="${APP_VERSION:-stable}"`）

**Steps:**

- [x] 5.1 在 `application.properties` 增加 Nacos discovery metadata version 配置
- [x] 5.2 将 `application-beta.properties`、`application-gama.properties`、`application-prod.properties` 的 `spring.config.import` 改为 `${NACOS_CONFIG_IMPORT:optional:nacos:application,optional:nacos:framework,optional:nacos:sbom,optional:nacos:xxl-job}`；不改基础 `application.properties` 的 classpath 导入
- [x] 5.3 在 `start-openlibing-sbom.sh` 的 `exec java` 参数中增加 `-DAPP_VERSION="${APP_VERSION:-stable}" \`；`Dockerfile` 不改
- [x] 5.4 验证：`bash -n start-openlibing-sbom.sh` 通过；核对三环境 profile 的默认导入顺序与现状一致；核对 `SbomMqConfig` 仍读取 `spring.rabbitmq.vhost` 且无代码改动

### Task 6: 集成验证与交付

**Steps:**

- [x] 6.1 运行新增单测全集：`mvn test -pl sbom-web -Dtest='OnStableVersionConditionTest,ConditionalOnStableVersionTest,VersionLoadBalancerTest,ScheduleBatchJobConfigTest,XxlJobConfigTest'`
- [x] 6.2 运行 `pre-commit run --files <本轮变更文件...>`，全部 Passed（钩子自动修复的格式改动一并纳入提交）
- [x] 6.3 `python .agents/scripts/incremental_coverage.py --repo repos/openlibing-sbom` 实测增量行覆盖率 ≥80%
- [x] 6.4 按 `atomgit-pr-review` 本地预检视模式对 `<base>...HEAD` 全量 diff 多轮检视至末轮零新增意见，并逐条修复
- [x] 6.5 全部 SPEC 文档（`proposal.md` / `design.md` / `design-review.html` / `tasks.md`）覆盖度比对通过
- [x] 6.6 按 Commit 规范提交一个本轮交付 commit（引用 `Refs #214`，含 AI trailers），已合入 master（PR #231，2026-12-22）

## 验证方式

| 验证项                    | 命令 / 方式                                                                                | 通过标准     |
| ------------------------- | ------------------------------------------------------------------------------------------ | ------------ |
| 条件判断与装配            | `mvn test -pl sbom-web -Dtest=OnStableVersionConditionTest,ConditionalOnStableVersionTest` | 全绿         |
| LB 路由语义               | `mvn test -pl sbom-web -Dtest=VersionLoadBalancerTest`                                     | 全绿         |
| Quartz / XXL-Job 灰度装配 | `mvn test -pl sbom-web -Dtest=ScheduleBatchJobConfigTest,XxlJobConfigTest`                 | 全绿         |
| 启动脚本语法              | `bash -n start-openlibing-sbom.sh`                                                         | 退出码 0     |
| 配置导入默认值核对        | 对比 `application-{beta,gama,prod}.properties` 变更前后默认导入列表                        | 顺序与项一致 |
| 增量覆盖率                | `python .agents/scripts/incremental_coverage.py --repo repos/openlibing-sbom`              | ≥80%         |
| pre-commit                | `pre-commit run --files <变更文件...>`                                                     | 全部 Passed  |
