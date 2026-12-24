# openlibing-platform-release 灰度发布实施清单

## 本地实现（已完成并随 PR 提交）

- [x] 新增 `@ConditionalOnStableVersion` 与 `OnStableVersionCondition`，按 `APP_VERSION` 判断是否稳定实例
- [x] 新增 `VersionLoadBalancer`，实现同版本亲和、stable 回退、稳定调用方 fail-fast、灰度全量降级
- [x] 新增 `VersionLoadBalancerConfig` 与 `VersionLoadBalancerRegistration`，注册全局默认 LoadBalancer
- [x] `PlatformWorkJobs`、`SyncIssueOwnerJobs`、`UpdateAutomationJobs`、`LtsScanTaskJobs`、`DashboardReportSchedule` 添加 `@ConditionalOnStableVersion`
- [x] `application.yaml` 增加 Nacos discovery metadata `version: ${APP_VERSION:stable}`
- [x] `start.sh` 透传 `-DAPP_VERSION="${APP_VERSION:-stable}"`
- [x] beta/gama/prod 的 `spring.config.import` 支持通过 `NACOS_CONFIG_IMPORT` 覆盖，默认值保持 `optional:nacos:application,optional:nacos:platform-release`
- [x] 新增单测：`VersionLoadBalancerTest`、`OnStableVersionConditionTest`、`ConditionalSchedulingTest`，20 个用例通过
- [x] 本地检视、pre-commit、YAML 语法校验通过
- [x] 业务 PR [!290](https://gitcode.com/openlibing/openlibing-platform-release/merge_requests/290) 已合入 `master`

## 验证与发布（环境待办）

- [ ] beta 环境部署稳定实例（不设置 `APP_VERSION`）并确认 Nacos 实例 metadata `version=stable`
- [ ] beta 环境部署灰度实例（`APP_VERSION=gray` 或 `canary-v1`）并确认 metadata 版本正确，且与稳定实例共用服务名 `openlibing-platform-release`
- [ ] 验证网关放量后稳定/灰度实例各自收到预期流量
- [ ] 验证稳定实例调用下游时只命中 stable 实例；下游仅灰度时稳定调用快速失败
- [ ] 验证灰度实例调用下游时优先同版本、缺失时回退 stable、两者皆无时降级并输出 WARN
- [ ] 验证灰度实例未创建五个定时任务 Bean，稳定实例定时任务调度正常
- [ ] 验证灰度实例通过 `NACOS_CONFIG_IMPORT` 订阅独立 Data ID，稳定实例配置不受影响
- [ ] 发布验收后由发布流程归档本 spec 与验证记录

## 回滚检查

- [ ] 删除灰度工作负载，仅保留稳定实例
- [ ] 确认稳定实例未设置非 `stable` 的 `APP_VERSION`
- [ ] 确认稳定实例的 `NACOS_CONFIG_IMPORT` 未指向灰度专用 Data ID
- [ ] 确认稳定实例定时任务调度及灰度期间业务数据正常
