# 【openlibing】灰度环境搭建和切换 — issue_214_【openlibing】灰度环境搭建和切换

> **模板版本**: v3.10-local（随 `openlibing-local-env` skill 提供）
> 本记录为 Phase 3.5 本地多服务联调的执行清单与留证；Phase 5 交付归档时随增量 docs PR 提交到 spec 目录 `self-test.md`。

> 团队：— | 月度：2026-12 | 版本发布日期：2026-12-22 | issue 编号：214 | issue 标题：【openlibing】灰度环境搭建和切换

关联 Issue：https://gitcode.com/openlibing/openlibing-sbom/issues/214
关联设计：`repos/openlibing-docs/spec/openlibing-sbom/task_design/gray-release-architecture/design.md`
关联 PR：https://gitcode.com/openlibing/openlibing-sbom/merge_requests/231（已合入 master）

---

## 5. 需求开发自验证

| 字段       | 内容                                                                                       |
| ---------- | ------------------------------------------------------------------------------------------ |
| 自验证日期 | 2026-12-21（单测+脚本级）/ 2026-12-22（环境级随自测，PR 合入）                             |
| 开发人员   | xuezh1679                                                                                  |
| 验证环境   | 本地（单测+脚本级）；beta/gama 环境级随用户自测                                            |
| 代码分支   | feat-gray-release-architecture @ ace72cba5ed2bdd23006663b7ad2ac27e93c1b82（已合入 master） |

### 5.1 自验证范围

| 需求功能点                                       | 自验证结果            | 说明                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| ------------------------------------------------ | --------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 版本注入与 Nacos 注册 metadata（design.md §2.1） | ✅ 通过               | `start-openlibing-sbom.sh` 注入 `-DAPP_VERSION="${APP_VERSION:-stable}"`（脚本参数展开模拟 5 场景验证）；`application.properties` 声明 `metadata.version=${APP_VERSION:stable}`；空串 `NACOS_CONFIG_IMPORT` 归一 unset（防 Spring 占位符默认值失效）                                                                                                                                                                                                                   |
| 稳定版本条件判断（design.md §2.2）               | ✅ 通过               | `OnStableVersionConditionTest` 9 用例 + `ConditionalOnStableVersionTest` 4 用例 + `StableVersionSupportTest` 7 用例全绿：未设/stable/空串/空白匹配，canary-v1/beta-20261026 不匹配，null context 兼容，条件不匹配输出 WARN（含被跳过配置类 FQCN，log4j2 appender 断言）                                                                                                                                                                                                |
| Quartz 灰度禁调度（design.md §2.2）              | ✅ 通过               | `ScheduleBatchJobConfigTest` 3 用例全绿：稳定/未设置存在 5 组 JobDetail/Trigger，canary-v1 均不存在；`quartz/pom.xml` 显式依赖 utils                                                                                                                                                                                                                                                                                                                                   |
| XXL-Job 灰度禁调度（design.md §2.2）             | ✅ 通过               | `XxlJobConfigTest` 3 用例全绿：稳定/未设置创建 XxlJobSpringExecutor（静态 mock SecurityUtil + MockedConstruction），canary-v1 不创建；优雅停机组件保持启用                                                                                                                                                                                                                                                                                                             |
| 版本亲和 LB 路由（design.md §2.3）               | ✅ 通过               | `VersionLoadBalancerTest` 14 用例 + `VersionLoadBalancerConfigTest` 3 用例全绿：同版本亲和/stable 回退/未配置或空白 metadata 视为 stable/带首尾空白远端值 trim 后命中/灰度降级全量 RR+WARN/稳定 fail-fast EmptyResponse/空列表 EmptyResponse/Round-Robin 轮转/状态转换告警（3 次失败仅 1 条 WARN、恢复后重新武装）；Config 返回类型 `ReactorServiceInstanceLoadBalancer`（内置 @ConditionalOnMissingBean 退避）+ Registration 注册契约 + Config 非 @Configuration 守卫 |
| Nacos 配置导入覆盖（design.md §2.4）             | ✅ 通过               | `application-{beta,gama,prod}.properties` 的 `spring.config.import=${NACOS_CONFIG_IMPORT:...}`；默认导入列表逐项与原值一致；基础 `application.properties` classpath 导入不变；空串归一 unset 防绕过默认值                                                                                                                                                                                                                                                              |
| MQ 灰度 vhost 隔离（design.md §2.5）             | ✅ 通过（代码无改动） | `SbomMqConfig` 仍读取 `spring.rabbitmq.vhost`（@Value 仍在）；监听器与模式切换器代码不变；灰度环境 vhost 由 Nacos 配置下发                                                                                                                                                                                                                                                                                                                                             |
| 启动脚本与配置校验（design.md §2.1/§2.4）        | ✅ 通过               | `bash -n start-openlibing-sbom.sh` 退出码 0；脚本参数展开模拟（unset/空串/stable/canary/含空白值）5 场景符合预期；`Dockerfile` 未改动                                                                                                                                                                                                                                                                                                                                  |
| Feign 服务名直连守卫（用户反馈环）               | ✅ 通过               | `FeignClientServiceNameGuardTest` 2 用例全绿：包扫描仓内 4 + SDK 2 客户端（含 OperationLogModuleClient），断言 `url` 属性为空（用 `AnnotationUtils.getAnnotation` 合并注解解析 `@AliasFor`）+ 仓内 `name` 禁 `http(s)://` 前缀；锚点断言解耦客户端基数                                                                                                                                                                                                                 |

### 5.2 自验证执行情况

- 自验用例：8 项功能点全部通过
- 单元测试：8 个测试类 45 用例全绿；全量回归 1130 测试 0 失败（`mvn clean test`）
- 接口自测：不适用（本需求未新增或修改 HTTP 接口、请求/响应字段与错误码）

#### 5.2.1 A 部分：后端服务面验证（本地多服务联调）

> 本需求为后端配置 / 条件装配 / 服务发现负载均衡改造，无新增或修改 HTTP 接口、主键、数据表与写操作接口；三步验证（接口响应 / 数据入库 / 操作日志入库）中「数据入库」「操作日志」不适用（无表结构与写接口变化），验证落在启动参数、条件装配、Nacos 注册 metadata、LB 路由语义与配置导入。

**前置条件**：`bash -n start-openlibing-sbom.sh` 通过；新增单测全绿；全量回归 1130 测试 0 失败。

| 编号 | 验证点              | 操作 / 入参要点                                                                      | 期望结果                                                                                                             | 实际结果                                                                                                                                            | 结论                                                             |
| ---- | ------------------- | ------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------- |
| A1   | 默认稳定版本        | 不设置 `APP_VERSION` 启动 / 条件求值                                                 | 条件匹配；Quartz 5 组 Job 与 XXL-Job executor 正常装配；注册 metadata version=`stable`                               | 单测 `ScheduleBatchJobConfigTest`/`XxlJobConfigTest`/`ConditionalOnStableVersionTest` 未设置用例全绿；脚本参数展开模拟 unset→`-DAPP_VERSION=stable` | 单测+脚本级通过；环境级随自测                                    |
| A2   | 灰度版本条件        | 设置 `APP_VERSION=canary-v1`                                                         | 条件不匹配；`ScheduleBatchJobConfig` 与 `XxlJobConfig` Bean 均不注册；LB `localVersion=canary-v1`；输出灰度跳过 WARN | 单测 canary-v1 用例全绿（Bean 不存在）；`OnStableVersionConditionTest#warnsWhenConditionNotMatched` 断言 WARN 含 canary-v1 与被跳过类名             | ✅                                                               |
| A3   | 空串 / 空白版本边界 | 设置 `APP_VERSION=`（空串）或空白                                                    | 按 `stable` 处理：条件匹配，LB 按稳定调用方规则（无匹配 fail-fast `EmptyResponse`）                                  | 单测空串/空白用例全绿；脚本参数展开模拟 empty→`-DAPP_VERSION=stable`                                                                                | ✅                                                               |
| A4   | LB 同版本亲和与回退 | 实例集合含同版本、`stable`、未配置 metadata 实例                                     | 同版本优先；无同版本回退 `stable`；未配置 metadata 视为 `stable`                                                     | `VersionLoadBalancerTest` 11+3 用例覆盖全部路由语义                                                                                                 | ✅                                                               |
| A5   | LB 无匹配边界       | 稳定调用方无匹配；灰度调用方无匹配；空实例列表                                       | 稳定返回 `EmptyResponse`；灰度降级全量 Round-Robin 并有状态转换 WARN（3 次仅 1 条）；空列表返回 `EmptyResponse`      | `VersionLoadBalancerTest#warnsOnceWhileDegradedAndRearmsAfterRecovery` appender 断言通过                                                            | ✅                                                               |
| A6   | Nacos 配置导入覆盖  | 分别不设置 / 设置 `NACOS_CONFIG_IMPORT` / 空串                                       | 未设置时默认导入列表与现状一致；设置后整体覆盖；空串归一为未设置（启动脚本 unset）                                   | 三 profile 默认导入逐项核对一致；`bash -n` 通过；空串 unset 逻辑验证                                                                                | ✅                                                               |
| A7   | MQ vhost 隔离       | 灰度环境 Nacos 配置独立 `spring.rabbitmq.vhost`                                      | `SbomMqConfig` 校验通过并设置连接工厂 vhost                                                                          | 代码无改动（`SbomMqConfig` @Value 仍在）；环境级随用户自测                                                                                          | 单测+代码核对通过；环境级（vhost 实际生效）随用户自测，PR 已合入 |
| A8   | 启动脚本注入        | 模拟 `start-openlibing-sbom.sh` 的 `-DAPP_VERSION="${APP_VERSION:-stable}"` 参数展开 | 未设置/空串→`-DAPP_VERSION=stable`；灰度值→对应值；含空白值不发生分词                                                | 脚本参数展开模拟 5 场景全部符合预期（双引号防分词验证）                                                                                             | ✅                                                               |

**三步验证证据**：

- 接口响应：不适用（无新增/修改 HTTP 接口）
- 数据入库：不适用（无表结构 / 存量数据变更）
- 操作日志入库：不适用（无写操作接口）
- 启动与装配证据：单测结果（`mvn test -pl sbom-web -Dtest='...'` 45 用例全绿）、`bash -n start-openlibing-sbom.sh` 输出、配置导入默认值对比结果、脚本参数展开模拟输出

**异常与边界**：空串/空白 `APP_VERSION`、未配置 metadata、空实例列表、稳定调用方无匹配、灰度调用方无匹配、远端 metadata 带首尾空白、非法/空 `spring.rabbitmq.vhost` —— 均由单测或脚本模拟覆盖。

**MQ 与定时任务断言**：

- 定时任务：灰度实例不装配 `ScheduleBatchJobConfig` 与 `XxlJobConfig`（单测 + 启动日志/上下文校验）；稳定实例保持既有调度行为
- MQ：`SbomMqConfig` 读取的 `spring.rabbitmq.vhost` 由 Nacos 灰度配置下发为独立 vhost；监听器启停逻辑不变

#### 5.2.2 B 部分：前端页面验证（本地多服务联调，同环境）

本次不涉及前端：判断依据为本次改动未触及 Controller 方法签名、DTO 结构、接口路径与页面字段，仅涉及启动参数、Nacos metadata、条件装配、负载均衡与部署配置。

### 5.3 自验证结论

**提测结论**：✅ 通过（PR #231 已合入 master，2026-12-22）

- 遗留风险：环境级验证（Nacos metadata 注册实际值/灰度实例装配/vhost 实际生效）随用户自测通过，PR 已合入；未在本自验证文档独立留证；CI 7 项 workflow 全绿（含 sca-pr-scan）
- 移交测试注意事项：灰度环境需设置非 `stable` 的 `APP_VERSION`、按需设置 `NACOS_CONFIG_IMPORT`，并在 Nacos 灰度配置中指定独立 `spring.rabbitmq.vhost`（需提前创建 vhost 并完成账号授权）；不得配置 `feign.*.name` 为 URL 或 `spring.cloud.openfeign.client.config.<contextId>.url`（Feign 守卫拦截 url 属性，配置级直连开关绕过 LB）
