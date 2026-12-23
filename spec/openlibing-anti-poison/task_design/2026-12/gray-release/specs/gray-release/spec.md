# 防投毒后端灰度发布验收场景

## 场景 1：默认实例按 stable 注册

Given 实例未设置 `APP_VERSION` 或设置为空
When 服务启动并注册到 Nacos
Then 实例 `metadata.version` 为 `stable`
And 启动脚本传递的 `APP_VERSION` 取值不影响服务正常启动。

## 场景 2：灰度实例注册版本元数据

Given 部署实例设置 `APP_VERSION=gray`（或 `canary-v1`）
When 服务启动并注册到 Nacos
Then 实例 `metadata.version` 为该值
And 实例与其他版本共用同一 Nacos 服务名 `openlibing-anti-poison`。

## 场景 3：稳定调用方只选择稳定下游

Given 本实例 `APP_VERSION=stable` 或未设置
When 下游同时存在 `stable` 和 `gray` 实例
Then 负载均衡只从 `stable` 实例中选择
And 不会选中 `gray` 实例。

## 场景 4：稳定调用方在无稳定下游时快速失败

Given 本实例为 `stable`
And 下游服务只有非 `stable` 实例（包括 `metadata.version` 为 `gray` 或 `canary-v1`）
When 发起 Feign/LoadBalanced 调用
Then 返回无可用实例，不降级到灰度实例。

## 场景 5：灰度调用方优先选择同版本下游

Given 本实例 `APP_VERSION=gray-x`
When 下游存在 `gray-x` 实例与 `stable` 实例
Then 负载均衡只从 `gray-x` 实例中选择。

## 场景 6：灰度调用方在同版本缺失时回退 stable

Given 本实例 `APP_VERSION=gray-x`
And 下游不存在 `gray-x` 实例，但存在 `stable` 或无 `version` metadata 的实例
When 发起调用
Then 在 `stable` 候选实例之间 Round-Robin 选择
And 不会选择其他非 stable 版本实例。

## 场景 7：灰度调用方无同版本且无 stable 时降级

Given 本实例 `APP_VERSION=gray-x`
And 下游只有其他版本实例（如 `gray-y`）
When 发起调用
Then 在全部下游实例之间 Round-Robin 选择
And 日志输出降级 WARN。

## 场景 8：无任何下游实例

Given 下游服务没有任何可用实例
When 发起调用
Then 返回无可用实例。

## 场景 9：灰度实例不消费 PR 扫描 MQ 消息

Given 实例设置 `APP_VERSION=gray`（或空白以外的非 `stable` 值）
When 应用上下文启动
Then `PrScanMqListener` Bean 不存在
And 该实例不监听 PR 扫描 MQ 队列。

## 场景 10：稳定实例保持 PR 扫描 MQ 消费

Given 实例 `APP_VERSION=stable` 或未设置
When 应用上下文启动
Then `PrScanMqListener` Bean 正常创建
And PR 扫描 MQ 消息仍按原逻辑消费。

## 场景 11：Nacos 配置导入兼容与覆盖

Given 环境变量 `NACOS_CONFIG_IMPORT` 未设置
When 应用启动
Then 仍导入 `optional:nacos:application,optional:nacos:anti-poison`。

Given 灰度实例设置 `NACOS_CONFIG_IMPORT=optional:nacos:application,nacos:anti-poison-gray`
When 应用启动
Then 应用使用指定的灰度 Data ID 列表
And 稳定实例配置不受影响。

## 场景 12：版本扫描报告地址修正

Given 版本扫描任务查询结果已完成
When 后端拼接报告详情地址
Then 前端路由为 `/apps/versionCheckNew/poisoningresult/{scanId}/{projectName}/{repoName}`，可被前端版本检查结果页识别。

## 场景 13：目录删除不跟随符号链接

Given 待删除目录内存在指向目录外文件或目录的符号链接
When 调用 `FileUtil.deleteDirectory`
Then 删除原目录及其内容
And 符号链接指向的外部目标保持存在
And 目录中其他可删除条目正常清理。

## 场景 14：本地单测回归

When 执行以下测试类
Then 用例全部通过：

- `VersionLoadBalancerTest`
- `VersionLoadBalancerConfigTest`
- `OnStableVersionConditionTest`
- `FileUtilTest`
