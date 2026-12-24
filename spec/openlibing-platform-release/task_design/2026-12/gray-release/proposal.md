# openlibing-platform-release 灰度发布接入

| 项目           | 记录                                                                                                                                                                                               |
| -------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 业务仓         | `openlibing-platform-release`，Nacos 服务名为 `openlibing-platform-release`                                                                                                                        |
| 业务及文档分支 | `feat-gray-release-architecture` / `spec-openlibing-platform-release-gray-release`                                                                                                                 |
| 需求与实现     | [关联 Issue：openlibing-gateway#184](https://gitcode.com/openlibing/openlibing-gateway/issues/184) · [业务 PR !290](https://gitcode.com/openlibing/openlibing-platform-release/merge_requests/290) |
| 参考实现       | [openlibing-vulnerability#172](https://gitcode.com/openlibing/openlibing-vulnerability/pull/172)（commit `90f60d26`）                                                                              |

## 需求背景

灰度发布体系建设要求 `openlibing-platform-release` 支持稳定版与灰度版同时在线：两版使用相同的 Nacos 服务名，由网关按用户流量分流；发布服务在通过 Feign/LoadBalance 调用下游服务时保持版本亲和；灰度实例不能执行后台定时任务，避免与稳定实例重复同步 OBS 桶、同步 issue owner、执行 update 自动化编排、LTS 扫描和运营看板日报。

灰度框架要求在应用启动时注入 `APP_VERSION`，通过 Nacos discovery metadata 上报实例版本，服务间调用按版本做亲和路由。

## 需求范围

1. **版本元数据上报**：`application.yaml` 的 Nacos discovery 增加 `metadata.version: ${APP_VERSION:stable}`，未设置环境变量时默认 `stable`。
2. **启动参数透传**：`start.sh` 启动 Java 时增加 `-DAPP_VERSION="${APP_VERSION:-stable}"`，保证 Spring Environment 可读到实例版本。
3. **同版本亲和负载均衡**：新增 `VersionLoadBalancer` 替换默认 Round-Robin：
   - 读取目标实例 `metadata.version`（未配置视为 `stable`）；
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
5. **Nacos 配置导入灰度覆盖**：`application-beta.yaml`、`application-gama.yaml`、`application-prod.yaml` 的 `spring.config.import` 支持通过环境变量 `NACOS_CONFIG_IMPORT` 覆盖，默认值保持 `optional:nacos:application,optional:nacos:platform-release`，便于灰度实例订阅独立 Gray Data ID。
6. **单元测试**：覆盖负载均衡选择策略、稳定版本条件判断、条件 Bean 注册。

## 已确认的发布规则

1. 稳定版与灰度版都注册为 `openlibing-platform-release`，通过 `APP_VERSION` 标记实例版本；未配置或为空时默认 `stable`，灰度部署显式指定 `gray`、`canary-v1` 等非 `stable` 值。
2. 版本元数据通过 Nacos 实例 `metadata.version` 暴露，供网关分流与其他服务做版本亲和选择。
3. 稳定实例只调用稳定下游实例；若目标服务没有稳定实例，返回无可用实例（fail-fast），不能把稳定流量回退到灰度实例。
4. 灰度实例优先调用同版本下游；没有同版本实例时回退稳定实例；既无同版本也无稳定实例时，降级到全量 Round-Robin 并输出 WARN，保证灰度联调期间业务可用。
5. 仅稳定实例创建并调度定时任务；灰度实例不创建五个定时任务 Bean。HTTP 请求处理不受该条件限制。
6. beta/gama/prod 支持通过 `NACOS_CONFIG_IMPORT` 覆盖默认 Nacos Data ID 列表；未设置时保持原有行为。

## 范围边界

本次只调整发布服务后端、环境配置和启动脚本，不新增外部 HTTP 接口、权限、数据库结构或独立 Nacos 服务名。CCE 灰度工作负载、网关放量比例、双版本联调与回滚由发布流程执行。运行期间不切换实例版本，修改版本需滚动替换 Pod。

业务 PR [!290](https://gitcode.com/openlibing/openlibing-platform-release/merge_requests/290) 已合入 `master`。该分支基于 `fix_202611_iter2`，同时包含 PR [!288](https://gitcode.com/openlibing/openlibing-platform-release/merge_requests/288) 的评审项与质量门禁缓存变更。

## 验收目标

- 未配置 `APP_VERSION` 的存量部署行为不变，仍按 `stable` 注册、调用，并正常执行定时任务。
- 灰度实例与稳定实例可同时注册并正确暴露版本元数据。
- 下游选择满足“稳定只选稳定、灰度优先同版本、灰度可回退稳定”的规则。
- 灰度实例启动后五个定时任务 Bean 不存在，稳定实例仍正常调度。
- beta/gama/prod 未设置 `NACOS_CONFIG_IMPORT` 时默认导入不变，设置后可覆盖灰度 Data ID 列表。
- 单测覆盖版本条件、负载均衡选择与条件 Bean 注册。

## 评审入口

- [技术设计](design.md) 说明版本注册、负载均衡选择、定时任务隔离、配置覆盖及兼容性。
- [验收场景](specs/gray-release/spec.md) 给出可复现的正向与异常路径。
- [实施清单与验证记录](tasks.md) 区分本地完成项、环境待办和回滚检查。
