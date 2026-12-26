# 交付归档 — 【openlibing】灰度环境搭建和切换：openlibing-sbom 灰度架构接入

> 关联 Issue：https://gitcode.com/openlibing/openlibing-sbom/issues/214
> 业务 PR：https://gitcode.com/openlibing/openlibing-sbom/merge_requests/231（已合入 master，2026-12-22）
> 设计归档 PR：https://gitcode.com/openlibing/openlibing-docs/merge_requests/1613（Phase 2 基线）
> FE 需求名：【openlibing】灰度环境搭建和切换
> 流程模式：Full（后端开发）

## 1. 业务 PR 交付

| 项        | 值                                         |
| --------- | ------------------------------------------ |
| PR        | openlibing/openlibing-sbom#231             |
| 合入时间  | 2026-12-22 11:18:55                        |
| 目标分支  | master                                     |
| 最终 head | `ace72cba5ed2bdd23006663b7ad2ac27e93c1b82` |
| commit 数 | 7（feat 1 + fix 4 + test 1 + docs 1）      |

### commit 清单

| commit     | 类型 | 说明                                                                                                                                    |
| ---------- | ---- | --------------------------------------------------------------------------------------------------------------------------------------- |
| `caaab828` | feat | 版本 metadata / 版本亲和 LB / 灰度调度门控 / NACOS_CONFIG_IMPORT / 启动脚本                                                             |
| `9f7157ac` | fix  | R1 检视修复（8 条：远端归一 / EmptyResponse 日志 / 状态转换告警 / 单一事实源 / 灰度跳过日志 / javadoc 矛盾 / Config-Registration 测试） |
| `681a93db` | fix  | R2 检视修复（4 条建议：惰性求值 / 跳过重复过滤 / 措辞大小写 / 条件 WARN 类标识）                                                        |
| `3263a0bb` | test | Feign 服务名直连守卫（用户反馈环）                                                                                                      |
| `4a48f7a2` | fix  | R4 检视修复（守卫增扫 SDK 包 + 锚点解耦）                                                                                               |
| `954c6dc4` | docs | README + doc/architecture/gray-release-architecture.md 架构文档                                                                         |
| `ace72cba` | fix  | Phase 4-W 守卫修复（LB 返回类型收窄 / NACOS_CONFIG_IMPORT 空串归一 / Feign @AliasFor 解析）                                             |

## 2. 验证结论

| 验证项          | 结论                | 证据                                                                                                                                                            |
| --------------- | ------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 全量回归        | ✅ 1130 测试 0 失败 | `mvn clean test`（含新增 8 个测试类 45 用例）                                                                                                                   |
| 增量行覆盖率    | ✅ 98.65%（73/74）  | `incremental_coverage.py --ignore-absent`（与 CI ut.yml diff-cover 同口径）；LB/条件/Support/Config 均 100%，Registration 隐式构造器 1 行未覆盖（注解契约已测） |
| pre-commit      | ✅ 全部 Passed      | gitleaks / spotless / checkstyle / spotbugs / PMD                                                                                                               |
| 本地预检视      | ✅ 6 轮收敛         | R1:8 → R2:4 → R3:0 → R4:2 → R5:0 → R6:0；gate 通过（R1 覆盖矩阵 114/114 + 末轮 HEAD 复检 + 14 条 fixed commit 校验）                                            |
| 远端 CI         | ✅ 7 项全绿         | pre-commit / build / ut / api-scan / oss-pr-scan / malicious-code-pr-scan / sca-pr-scan（sca-pr-scan 由 FAILED 经重扫转 COMPLETED）                             |
| SPEC 设计覆盖度 | ✅ 30/30 全覆盖     | 四件套 30 项设计点逐条比对 + 5 项检视/反馈驱动微调（F1-F5，见 §4）                                                                                              |
| 本地多服务联调  | ✅ 随自测验证       | A1-A5 单测语义 + A8 脚本参数展开 5 场景实测；环境级（Nacos metadata 注册实际值/灰度实例装配）随用户自测通过（PR 已合入），未独立环境留证                        |

## 3. 检视闭环

| 轮次                | 意见数                   | 处置                                                                                                         |
| ------------------- | ------------------------ | ------------------------------------------------------------------------------------------------------------ |
| 本地预检视 R1-R6    | 14 条（重要 6 / 建议 8） | 全数修复闭环                                                                                                 |
| PR atomgit-bot 检视 | 3 条（阻塞 1 / 建议 2）  | 全数修复 + 回复 + resolve（VersionLoadBalancerConfig 返回类型 / NACOS_CONFIG_IMPORT 空串 / Feign @AliasFor） |
| PR xsyj 合规检视    | 1 条                     | sca-pr-scan 转绿后合规 bot 自动 resolve                                                                      |

## 4. 设计偏差（Phase 2 基线 → 实际交付）

> 以下 5 项为检视意见与用户反馈驱动的健壮性/可观测性增强，偏离 Phase 2 design.md 基线，均在设计范围内（未改接口契约/数据模型/关键决策），design.md 与 design-review.html 保留 Phase 2 基线，偏差记录在本节（§4）。

| #   | 偏差点                                                  | 来源                                     | 实现                                                                                                                                                                                                                                                      | 偏差性质                                               |
| --- | ------------------------------------------------------- | ---------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------ |
| F1  | 远端 metadata.version 归一（空白/trim，与本地口径一致） | R1 重要（correctness + platform）        | `VersionLoadBalancer#filterByVersion` 复用 `StableVersionSupport.normalize`                                                                                                                                                                               | 健壮性增强（防 K8s helm 值带空白致亲和静默失效）       |
| F2  | EmptyResponse 失败路径补状态转换式 WARN                 | R1 重要（platform）                      | `VersionLoadBalancer#warnStateTransition` + `versionSummary`（去重限 5，不含地址/凭证）                                                                                                                                                                   | 可观测性增强（替换内置 LB 的可观测性）                 |
| F3  | 告警按「状态转换」触发（实参惰性求值）                  | R1 建议 + R2 建议（performance）         | `AtomicBoolean` CAS 闸门 + `!STABLE.equals(localVersion)` 跳过重复过滤                                                                                                                                                                                    | 性能优化（避免降级态每请求 WARN 洪泛）                 |
| F4  | 灰度跳过装配输出 WARN（含被跳过配置类 FQCN）            | R1 建议（platform）                      | `OnStableVersionCondition#matches` 不匹配分支 WARN                                                                                                                                                                                                        | 设计 §7.4 覆盖缺口补齐（灰度跳过调度应产生运行期日志） |
| F5  | Feign 服务名直连守卫                                    | 用户反馈环 + R4 重要（platform + tests） | `FeignClientServiceNameGuardTest`：包扫描 `org.opensourceway.sbom.clients.feign` + SDK 包 `com.openlibing.common.aspect.operationlog`（与 `@EnableFeignClients` 注册口径一致），断言 `url` 属性为空 + `name` 禁 `http(s)://` 前缀，锚点断言解耦客户端基数 | 新增守卫（防回归 URL 直连绕过 LB 与版本亲和路由）      |

### 单一事实源提取（F1 配套）

新增 `StableVersionSupport`（`utils` 模块 `org.opensourceway.sbom.utils.config`）：`APP_VERSION` 键名 / `stable` 常量 / `normalize`（null/空串/空白→stable，其余 trim）/ `isStable`。条件装配（门控判灰）与版本亲和路由（路由判灰）统一复用，消除两侧口径漂移的脑裂风险。

## 5. 改动清单（最终）

### 主代码（openlibing-sbom 仓）

| 模块     | 文件                                                       | 操作                                                        |
| -------- | ---------------------------------------------------------- | ----------------------------------------------------------- |
| utils    | `config/StableVersionSupport.java`                         | 新增（单一事实源）                                          |
| utils    | `config/ConditionalOnStableVersion.java`                   | 新增                                                        |
| utils    | `config/OnStableVersionCondition.java`                     | 新增（条件不匹配 WARN）                                     |
| utils    | `config/loadbalancer/VersionLoadBalancer.java`             | 新增（状态转换告警 + 实参惰性求值）                         |
| utils    | `config/loadbalancer/VersionLoadBalancerConfig.java`       | 新增（返回类型 `ReactorServiceInstanceLoadBalancer`）       |
| utils    | `config/loadbalancer/VersionLoadBalancerRegistration.java` | 新增                                                        |
| utils    | `pom.xml`                                                  | 修改（显式声明 spring-cloud-starter-loadbalancer）          |
| quartz   | `config/ScheduleBatchJobConfig.java`                       | 修改（加 `@ConditionalOnStableVersion`）                    |
| quartz   | `pom.xml`                                                  | 修改（显式依赖 utils）                                      |
| sbom-web | `config/XxlJobConfig.java`                                 | 修改（加 `@ConditionalOnStableVersion`）                    |
| sbom-web | `resources/application.properties`                         | 修改（metadata.version）                                    |
| sbom-web | `resources/application-{beta,gama,prod}.properties`        | 修改（NACOS_CONFIG_IMPORT 覆盖）                            |
| sbom-web | `resources/log4j2-test.xml`                                | 修改（注册测试 logger）                                     |
| 根       | `start-openlibing-sbom.sh`                                 | 修改（-DAPP_VERSION + 空串 NACOS_CONFIG_IMPORT 归一 unset） |
| 根       | `README.md`                                                | 修改（索引新增「八、灰度发布架构」）                        |
| 根       | `doc/architecture/gray-release-architecture.md`            | 新增（架构文档）                                            |

### 测试（8 个测试类 45 用例）

`OnStableVersionConditionTest` / `ConditionalOnStableVersionTest` / `StableVersionSupportTest` / `VersionLoadBalancerTest` / `VersionLoadBalancerConfigTest` / `ScheduleBatchJobConfigTest` / `XxlJobConfigTest` / `FeignClientServiceNameGuardTest`

## 6. 部署交付项（环境侧）

| 类别       | 配置项                                                          | 说明                                                          |
| ---------- | --------------------------------------------------------------- | ------------------------------------------------------------- |
| 环境变量   | `APP_VERSION`                                                   | 稳定实例可不设（默认 stable）；灰度实例设为非 stable 值       |
| 环境变量   | `NACOS_CONFIG_IMPORT`                                           | 可选，切换 Nacos 导入来源；空串等同未设（启动脚本归一 unset） |
| Nacos 配置 | `spring.rabbitmq.vhost`                                         | 灰度环境独立 vhost（非空，提前创建并授权）                    |
| Nacos 配置 | `feign.*.name`                                                  | 须为服务名，不得配成 URL（Feign 守卫拦截）                    |
| Nacos 配置 | 不得出现 `spring.cloud.openfeign.client.config.<contextId>.url` | OpenFeign 5.x 配置级直连开关，绕过 LB                         |

## 7. 回滚

移除 `APP_VERSION` 或设为 stable、恢复原 vhost 与配置导入，重启实例即恢复原有行为；无数据库表结构与存量数据迁移。

## 8. 自进化候选池记录

本轮运行中发现 3 个改进点，已记入 `.local/self-evolve/` 候选池（不入库，达阈值后由 `harness-self-evolve` 提 Issue/PR）：

1. GitCode git-over-HTTPS 418 限流影响 `atomgit-pr-fix-watch` 的 `prepare` 克隆（建议 watch.py prepare 增加本地克隆回退或 SSH 兜底）
2. `incremental_coverage.py` 默认口径把 javadoc/import 行计入分母（javadoc 密集的配置类需求系统性偏低），建议默认口径与 CI diff-cover 对齐或文档说明 `--ignore-absent` 适用场景
3. Feign 守卫测试初始只扫仓内包、漏掉 SDK 包内第二个客户端 `OperationLogModuleClient`（建议守卫测试模式文档化「扫描范围须与 `@EnableFeignClients` 注册口径一致」）
