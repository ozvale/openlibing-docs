# 防投毒后端灰度发布

| 项目           | 记录                                                                                                                                                                                          |
| -------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 业务仓         | `openlibing-anti-poison`，Nacos 服务名为 `openlibing-anti-poison`                                                                                                                             |
| 业务及文档分支 | `feat-anti-poison-gray-release` / `spec-openlibing-anti-poison-gray-release`                                                                                                                  |
| 开发基线       | 业务仓 `master@f195859b`，文档仓 `master@dd4480d0`                                                                                                                                            |
| 需求与实现     | [关联 Issue：openlibing-gateway#184](https://gitcode.com/openlibing/openlibing-gateway/issues/184) · [业务 PR !171](https://gitcode.com/openlibing/openlibing-anti-poison/merge_requests/171) |

## 需求背景

灰度发布体系建设要求防投毒服务支持稳定版与灰度版同时在线：两版使用相同的 Nacos 服务名，由网关按用户分流；防投毒在通过 Feign/LoadBalancer 调用其他服务时保持版本亲和；灰度实例不能消费共享的 PR 扫描 MQ 消息，避免尚未放量的代码提前处理正式流量任务。

## 已确认的发布规则

1. 稳定版与灰度版都注册为 `openlibing-anti-poison`。通过 `APP_VERSION` 标记实例版本，未配置或为空时默认 `stable`，灰度部署显式指定 `gray` 等非 `stable` 值。
2. 版本元数据通过 Nacos 实例 `metadata.version` 暴露，供网关分流与其他服务做版本亲和选择。
3. 稳定实例只调用稳定下游实例；若目标服务没有稳定实例，返回无可用实例（fail-fast），不能把稳定流量回退到灰度实例。
4. 灰度实例优先调用同版本下游；没有同版本实例时回退稳定实例；既无同版本也无稳定实例时，降级到全量 Round-Robin 并输出 WARN，保证灰度联调期间业务可用。
5. 仅稳定实例注册和使用 PR 扫描 MQ 监听器 `PrScanMqListener`；灰度实例不消费 PR 扫描 MQ 消息。HTTP 请求处理不受该条件限制。
6. beta/gama/prod 环境支持通过 `NACOS_CONFIG_IMPORT` 覆盖默认 Nacos Data ID 列表，便于灰度实例订阅独立配置；未设置时保持原有 `optional:nacos:application,optional:nacos:anti-poison` 行为。

## 范围边界

本次只调整防投毒后端和启动脚本，不新增外部 API、权限、数据库结构或独立 Nacos 服务名。CCE 灰度工作负载、网关放量比例、双版本联调与回滚由发布流程执行。运行期间不切换实例版本，修改版本需滚动替换 Pod。

同分支还包含两项配套修复，随业务 PR !171 一并交付：

- 修正版本扫描报告详情页路由为 `/apps/versionCheckNew/poisoningresult`。
- 改进 `FileUtil.deleteDirectory`/`deleteFile`：删除目录时使用 `Files.walkFileTree` 且不跟随符号链接，避免误删链接目标。

## 验收目标

- 未配置 `APP_VERSION` 的存量部署行为不变，仍按 `stable` 注册、调用和消费 PR 扫描 MQ 消息。
- 灰度实例与稳定实例可同时注册并正确暴露版本元数据。
- 下游选择满足“稳定只选稳定、灰度优先同版本、灰度可回退稳定”的规则。
- 灰度实例启动后不存在 `PrScanMqListener` Bean，稳定实例仍正常消费。
- 单测覆盖版本条件、负载均衡选择、目录安全删除及报告路由修正。

## 评审入口

- [技术设计](design.md) 说明版本注册、负载均衡选择、MQ 隔离、配置覆盖及兼容性。
- [验收场景](specs/gray-release/spec.md) 给出可复现的正向与异常路径。
- [实施清单与验证记录](tasks.md) 区分本地完成项、环境待办和回滚检查。
