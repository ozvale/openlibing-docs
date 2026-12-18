# 灰度环境搭建和切换（openlibing-cicd 灰度改造）

## 需求背景

openLiBing 平台正在建设灰度发布能力：网关侧负责流量染色入口（业务仓不涉及），业务服务侧负责自身的版本标识上报与同版本调用路由。样例仓 openlibing-vulnerability 已完成改造并在生产打通（样例仓 PR #89 落地、PR #167 修复），openlibing-cicd 作为下游业务服务需按同一口径接入，使 cicd 支持 stable/gray 双实例并行、灰度实例不执行定时任务、Feign 调用按版本亲和路由。

业务 Issue：https://gitcode.com/openlibing/openlibing-cicd/issues/591

## 功能描述

**做什么**（仓内代码改动，参考样例仓 master 实际落地方案）：

1. Nacos 服务注册 metadata 上报实例版本（`version: ${APP_VERSION:stable}`）
2. 新增 VersionLoadBalancer 三类（Feign 调用按版本亲和选实例，含三级降级）
3. 新增 `@ConditionalOnStableVersion` 注解 + `OnStableVersionCondition` 条件类
4. 定时任务灰度短路：`XxlJobConfig` / `XxlJobHandler` / `ScheduleTaskImpl` 三类全部挂注解（灰度实例不注册 xxl executor、不执行任何 @Scheduled / @XxlJob 任务）
5. `start.sh` 透传 `-DAPP_VERSION`、`Dockerfile` 注入 `ENV APP_VERSION=stable` 默认值
6. `application-prod.yaml` 的 Nacos import 列表环境变量化（`NACOS_CONFIG_IMPORT`）

**不做什么**：

- FeignClient 改服务名：cicd 的 5 个 FeignClient 已全部是 `https://<服务名>` 形式，天然满足
- 日志增强（releaseTrack）：经核实样例仓从未实现（git 全历史零命中），跳过；灰度实例 pod 名带 `-gray`，LTS 按主机名即可区分
- 定时任务粒度区分：照抄样例口径，全覆盖短路（含异步下载、二分任务等用户手动触发的 handler），不拆分 XxlJobHandler
- CCE 灰度工作负载创建、CodeArts 流水线灰度环节、Nacos `cicd-gray` 配置：仓外平台侧操作（Nacos `cicd-gray` 已由用户配好）

## 验收标准

- [ ] AC1：生产实例（`APP_VERSION` 未设）行为完全不变——定时任务照常执行、注册 `metadata.version=stable`、Feign 调用照旧（同版本亲和在目标无 version 时视其为 stable）
- [ ] AC2：灰度实例（`APP_VERSION=gray`）——xxl executor 不注册到 admin、`@Scheduled` 任务不执行、注册 `metadata.version=gray`、Feign 调用优先选同版本实例
- [ ] AC3：LB 三级降级：同版本 → 回退 stable →（稳定调用方 fail-fast 返回空响应；灰度调用方降级全量 Round-Robin 并打 WARN）
- [ ] AC4：新增代码（LB 三类、条件类）配套单测，改动行增量覆盖率 ≥80%
- [ ] AC5：`APP_VERSION` 经 start.sh `-D` 系统属性与容器环境变量两种方式均可被 Spring Environment 读到
- [ ] AC6：`NACOS_CONFIG_IMPORT` 默认值与现有写死列表完全一致（不改变生产行为），灰度负载可追加 `cicd-gray`；生产流水线不得设置 `NACOS_CONFIG_IMPORT`（或必须人为校验其非空且包含全部生产 dataId：`application`/`framework`/`cicd`/`xxl-job`），避免空串/部分列表整体替换生产 import 列表（Spring `${VAR:default}` 对空串不回退默认值）

## 影响范围

- 仓内：`application.yaml`、`application-prod.yaml`、`start.sh`、`Dockerfile`、`com.openlibing.cicd.common.config`（新增 5 个类）、`common/job/XxlJobHandler.java`、`common/config/XxlJobConfig.java`、`business/service/impl/ScheduleTaskImpl.java`（挂注解）+ 对应测试
- 跨仓（只读依赖，无代码改动）：openlibing-framework / openlibing-coderepo / openlibing-codecheck（作为 Feign 被调方，未灰度改造时 cicd 自动回退其 stable 实例）
- 仓外平台（另行操作）：CCE 灰度工作负载 `openlibing-cicd-gray`、CodeArts 流水线灰度环节、Nacos `cicd-gray` 配置（已完成）
