# 发布服务灰度发布验收场景

验收依据为[需求说明](../../proposal.md)和[技术设计](../../design.md)。下表描述期望结果，执行进度见[任务清单](../../tasks.md)。

## 启动与服务注册

| 编号 | 给定条件                                                                                           | 执行动作                                  | 期望结果                                                                                                        |
| ---- | -------------------------------------------------------------------------------------------------- | ----------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| R1   | 未设置 `APP_VERSION`                                                                               | 通过 `start.sh` 启动并查看 Nacos 注册信息 | 启动参数传入 `-DAPP_VERSION=stable`，实例以服务名 `openlibing-platform-release` 注册，metadata `version=stable` |
| R2   | 设置 `APP_VERSION=` 空值或纯空白                                                                   | 启动并查看 Nacos 注册信息                 | 视为稳定实例，metadata `version=stable`，定时任务正常创建                                                       |
| R3   | 部署灰度实例，设置 `APP_VERSION=gray` 或 `APP_VERSION=canary-v1`                                   | 启动并查看 Nacos 注册信息                 | 实例可使用同一 Nacos 服务名注册，metadata `version` 为设置值，不与稳定实例冲突                                  |
| R4   | 灰度实例与稳定实例同时运行                                                                         | 对比两者 Nacos metadata、网关路由与日志   | 版本标识可区分，HTTP 接口均能正常处理请求                                                                       |
| R5   | 灰度实例设置 `NACOS_CONFIG_IMPORT=optional:nacos:application,optional:nacos:platform-release-gray` | 启动并检查加载的 Nacos Data ID            | 使用指定的灰度 Data ID 列表，稳定实例仍使用默认 `application`、`platform-release` 不受影响                      |
| R6   | 未设置 `NACOS_CONFIG_IMPORT`，分别使用 beta/gama/prod profile                                      | 启动并检查 `spring.config.import`         | 默认值保持 `optional:nacos:application,optional:nacos:platform-release`，与改造前一致                           |

## 服务调用

| 编号 | 给定条件                                                                             | 执行动作                     | 期望结果                                                                   |
| ---- | ------------------------------------------------------------------------------------ | ---------------------------- | -------------------------------------------------------------------------- |
| F1   | 本实例 `APP_VERSION=stable`，下游同时存在 stable 与 gray 实例                        | 发起 Feign/LoadBalanced 调用 | 只在 stable（含无 version metadata）实例间 Round-Robin，不选中 gray 实例   |
| F2   | 本实例为 stable，下游仅有 gray 等非 stable 实例                                      | 发起调用                     | 返回无可用实例（`EmptyResponse`），不降级到灰度实例，负载均衡拒绝误路由    |
| F3   | 本实例 `APP_VERSION=gray-x`，下游存在 gray-x 与 stable 实例                          | 发起调用                     | 优先只在 gray-x 实例间 Round-Robin 选择                                    |
| F4   | 本实例 `APP_VERSION=gray-x`，下游无 gray-x，但存在 stable 或无 version metadata 实例 | 发起调用                     | 回退到 stable（含无 metadata）实例间 Round-Robin，不选择其他非 stable 版本 |
| F5   | 本实例 `APP_VERSION=gray-x`，下游只有其他版本如 gray-y 实例                          | 发起调用                     | 降级到全量实例 Round-Robin，并输出降级 WARN 日志                           |
| F6   | 下游服务没有任何可用实例                                                             | 发起调用                     | 返回无可用实例（`EmptyResponse`），无空指针或越界异常                      |

## 定时任务隔离

| 编号 | 给定条件                                   | 执行动作                          | 期望结果                                                                                                                                |
| ---- | ------------------------------------------ | --------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| J1   | 实例 `APP_VERSION=gray` 或任意非 stable 值 | 启动应用上下文并检查定时任务 Bean | `PlatformWorkJobs`、`SyncIssueOwnerJobs`、`UpdateAutomationJobs`、`LtsScanTaskJobs`、`DashboardReportSchedule` 均不创建，定时任务不调度 |
| J2   | 实例 `APP_VERSION=stable`、空串或未设置    | 启动应用上下文并检查定时任务 Bean | 五个定时任务 Bean 正常创建并按原 cron 调度                                                                                              |
| J3   | 灰度实例运行期间                           | 触发 HTTP 接口请求                | HTTP 业务接口正常处理，不因定时任务条件装配被禁用                                                                                       |

## 单元测试回归

| 编号 | 执行动作                            | 期望结果                                                                                      |
| ---- | ----------------------------------- | --------------------------------------------------------------------------------------------- |
| U1   | 执行 `VersionLoadBalancerTest`      | 版本亲和、stable 回退、灰度降级、稳定 fail-fast、空实例场景全部通过                           |
| U2   | 执行 `OnStableVersionConditionTest` | stable/未设/空串/空白匹配，canary 等非 stable 不匹配，空 context/environment 放行场景全部通过 |
| U3   | 执行 `ConditionalSchedulingTest`    | 未设/stable 时条件 Bean 存在，canary 时不存在，全部通过                                       |
| U4   | 执行上述三组灰度单测                | 20 个用例全部通过                                                                             |

## 回滚验收

| 编号 | 给定条件                       | 执行动作                                            | 期望结果                                                                      |
| ---- | ------------------------------ | --------------------------------------------------- | ----------------------------------------------------------------------------- |
| B1   | 灰度实例运行中                 | 删除灰度工作负载，仅保留稳定实例                    | 网关流量全部回到稳定实例，Nacos 中灰度实例摘除，稳定实例定时任务正常执行      |
| B2   | 稳定实例曾配置灰度专用覆盖变量 | 核对稳定实例 `APP_VERSION` 与 `NACOS_CONFIG_IMPORT` | `APP_VERSION` 为未设或 `stable`，`NACOS_CONFIG_IMPORT` 不指向灰度专用 Data ID |
