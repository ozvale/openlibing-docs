# openlibing-platform-release 接入灰度发布框架（2026-12/gray-release）

## 背景

公司灰度发布框架已在其他服务落地，参考 `openlibing-vulnerability` 的接入实现（commit `90f60d26`，PR https://gitcode.com/openlibing/openlibing-vulnerability/pull/172 ）：
实例启动时注入 `APP_VERSION`，通过 Nacos discovery metadata 上报版本；服务间调用按版本做亲和路由，灰度实例不执行定时任务。

`openlibing-platform-release` 目前尚未接入该框架：所有实例的 Feign 调用都按默认 Round-Robin 随机打到任意版本实例，且灰度实例启动后仍会照常执行所有 `@Scheduled` 定时任务（同步 OBS 桶、同步 issue owner、update 自动化编排、LTS 扫描、运营看板日报），会造成灰度实例与稳定实例重复执行后台任务。

关联业务 Issue：https://gitcode.com/openlibing/openlibing-gateway/issues/184（跨仓）
参考实现：https://gitcode.com/openlibing/openlibing-vulnerability/tree/90f60d26ddf04d71f220ef19cbdf497c38116c5f
关联业务分支：`feat-gray-release-architecture`（基于 `fix_202611_iter2`，commit `8249e8f9`）

## 需求

1. **版本元数据上报**：`application.yaml` 的 Nacos discovery 增加 `metadata.version: ${APP_VERSION:stable}`，未设置环境变量时默认 `stable`。
2. **启动参数透传**：`start.sh` 启动 Java 时增加 `-DAPP_VERSION="${APP_VERSION:-stable}"`，保证 Spring Environment 可读到实例版本。
3. **同版本亲和负载均衡**：新增 `VersionLoadBalancer` 替换默认 Round-Robin：
   - 读目标实例 `metadata.version`（未配置视为 `stable`）；
   - 优先选择与调用方 `APP_VERSION` 同版本的实例；
   - 无同版本实例时回退 `stable` 实例；
   - 稳定调用方（`APP_VERSION=stable`）且无 `stable` 实例时 fail-fast 返回 `EmptyResponse`，避免稳定流量误打到灰度实例；
   - 灰度调用方且既无同版本也无 `stable` 实例时降级全量 Round-Robin 并打 WARN 日志；
   - 无任何实例时返回 `EmptyResponse`。
4. **灰度实例禁用定时任务**：新增 `@ConditionalOnStableVersion` 条件注解（`APP_VERSION` 未设/空/空白/`stable` 视为稳定，其余值视为灰度），标注到以下全部定时任务类，使灰度实例不创建这些 Bean、不调度定时方法：
   - `PlatformWorkJobs`
   - `SyncIssueOwnerJobs`
   - `UpdateAutomationJobs`
   - `LtsScanTaskJobs`
   - `DashboardReportSchedule`
5. **单元测试**：覆盖负载均衡选择策略、稳定版本条件判断、条件 Bean 注册。

## 验收标准

1. `APP_VERSION` 未设置时，Nacos 注册的 `metadata.version` 为 `stable`，`start.sh` 启动 JVM 带 `-DAPP_VERSION=stable`。
2. 灰度实例（`APP_VERSION=canary-v1`）调用下游服务时优先命中 `metadata.version=canary-v1` 的实例，其次 `stable`（含无 metadata）实例，最后才降级 Round-Robin。
3. 稳定实例调用下游服务时只会命中 `stable`（含无 metadata）实例；若下游只有灰度实例则返回空实例列表（不误路由）。
4. 灰度实例的 5 个定时任务类 Bean 不创建，定时任务不执行；稳定实例（含未设置 `APP_VERSION`）行为与改造前完全一致。
5. 新增单测全部通过，`spotless:check`、`checkstyle:check`、`pmd:check`、`spotbugs:check` 及防投毒本地扫描均通过。
