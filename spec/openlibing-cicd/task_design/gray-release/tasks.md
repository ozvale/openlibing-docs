# 灰度环境搭建和切换（openlibing-cicd 灰度改造）— 实现任务

> 业务 Issue：https://gitcode.com/openlibing/openlibing-cicd/issues/591
> 设计基线：design.md（同目录）

## 进度: 0/12 complete

- [ ] Task 1: `application.yaml` 的 `spring.cloud.nacos.discovery` 下新增 `metadata.version: ${APP_VERSION:stable}`
- [ ] Task 2: 新增 `com.openlibing.cicd.common.config.loadbalancer.VersionLoadBalancer`（三级选择逻辑 + RR 计数）
- [ ] Task 3: 新增 `VersionLoadBalancerConfig`（@Bean 定义，不标 @Configuration）+ `VersionLoadBalancerRegistration`（@LoadBalancerClients defaultConfiguration）
- [ ] Task 4: 新增 `com.openlibing.cicd.common.config.ConditionalOnStableVersion` + `OnStableVersionCondition`
- [ ] Task 5: `XxlJobConfig` / `XxlJobHandler` / `ScheduleTaskImpl` 三类挂 `@ConditionalOnStableVersion`
- [ ] Task 6: `start.sh` java 命令加 `-DAPP_VERSION="${APP_VERSION:-stable}"`
- [ ] Task 7: `Dockerfile` ENV 区加 `ENV APP_VERSION=stable`
- [ ] Task 8: `application-prod.yaml` import 列表改 `${NACOS_CONFIG_IMPORT:...}`（默认值 = 现有 4 条）
- [ ] Task 9: 新增 `VersionLoadBalancerTest`（同版本亲和 / stable 回退 / 无 metadata / fail-fast / 降级 RR / 空串归一 / 空列表）
- [ ] Task 10: 新增 `OnStableVersionConditionTest`（stable / gray / 空串 / 空白 / env 缺失）
- [ ] Task 11: 更新 / 新增 `XxlJobConfigTest` + `ConditionalSchedulingTest`（灰度实例 executor / 调度短路契约）
- [ ] Task 12: 全量验证：`mvn clean compile` + `mvn test` + 增量覆盖率 ≥80% + pre-commit + 本地预检视收敛

## 仓外平台任务（不在代码 PR 内，随上线执行）

- [ ] CCE 新增 `openlibing-cicd-gray` 负载（version 标签 gray + `APP_VERSION=gray` + `NACOS_CONFIG_IMPORT` 追加 `cicd-gray`）——镜像发布后执行
- [ ] CodeArts 流水线新增灰度发布 / 灰度部署 / 灰度验证三环节 + 环境变量同步
- [x] Nacos `cicd-gray` 配置（已完成，内容见 design.md §2.6）
