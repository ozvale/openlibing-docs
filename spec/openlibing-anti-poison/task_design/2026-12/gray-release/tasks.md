# 防投毒后端灰度发布实施清单

## 本地实现（已完成并随 PR 提交）

- [x] 新增 `@ConditionalOnStableVersion` 与 `OnStableVersionCondition`，按 `APP_VERSION` 判断是否稳定实例
- [x] 新增 `VersionLoadBalancer`，实现同版本亲和、stable 回退、稳定调用方 fail-fast、灰度全量降级
- [x] 新增 `VersionLoadBalancerConfig` 与 `VersionLoadBalancerRegistration`，注册全局默认 LoadBalancer
- [x] `application.yaml` 增加 Nacos discovery metadata `version: ${APP_VERSION:stable}`
- [x] `start.sh` 透传 `-DAPP_VERSION="${APP_VERSION:-stable}"`
- [x] beta/gama/prod 支持通过 `NACOS_CONFIG_IMPORT` 覆盖 Nacos 导入配置
- [x] `PrScanMqListener` 添加 `@ConditionalOnStableVersion`，灰度实例不消费 PR 扫描 MQ 消息
- [x] 新增/更新单测：`VersionLoadBalancerTest`、`VersionLoadBalancerConfigTest`、`OnStableVersionConditionTest`、`FileUtilTest`
- [x] 配套修复 `ConstantsArgs.OPENLIBING_POISON_VERSION` 为 `/apps/versionCheckNew/poisoningresult`
- [x] 配套修复 `FileUtil.deleteDirectory`/`deleteFile`，删除目录不跟随符号链接
- [x] 本地检视并提交业务 PR [!171](https://gitcode.com/openlibing/openlibing-anti-poison/merge_requests/171)

## 验证与发布（环境待办）

- [ ] 业务 PR !171 流水线与代码检视通过并合入 `master`
- [ ] beta 环境部署稳定实例（不设置 `APP_VERSION`）并确认 Nacos 实例 metadata `version=stable`
- [ ] beta 环境部署灰度实例（`APP_VERSION=gray`、可选独立 `NACOS_CONFIG_IMPORT`）并确认 metadata `version=gray`
- [ ] 验证网关放量后稳定/灰度实例各自收到预期流量
- [ ] 验证稳定实例调用下游时只命中 stable 实例；下游仅灰度时稳定调用快速失败
- [ ] 验证灰度实例调用下游时优先同版本、缺失时回退 stable
- [ ] 验证灰度实例未创建 `PrScanMqListener`，PR 扫描 MQ 消息只由稳定实例消费
- [ ] 验证 `FileUtil.deleteDirectory` 对符号链接目录的安全删除
- [ ] 发布验收后由发布流程归档本 spec 与验证记录

## 回滚检查

- [ ] 删除灰度工作负载，仅保留稳定实例
- [ ] 确认稳定实例未设置非 `stable` 的 `APP_VERSION`
- [ ] 确认稳定实例的 `NACOS_CONFIG_IMPORT` 未指向灰度专用 Data ID
- [ ] 确认 PR 扫描 MQ 消费、版本报告地址及目录清理功能正常
