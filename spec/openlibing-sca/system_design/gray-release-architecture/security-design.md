# 安全设计：SCA 灰度发布架构接入

## 1. 资产与信任边界

- **资产**：稳定流量路由、Nacos 版本元数据、部署配置、定时任务执行权和最小运行日志。
- **边界**：部署系统到进程、SCA 到 Nacos、SCA 到被调服务、SCA 到日志系统。
- **实现位置**：`start.sh`、公共及各 profile YAML、`VersionLoadBalancer`、稳定版条件注解。
- **验证**：检查配置 diff、路由测试、任务契约测试及日志字段，不新增信任假设。

## 2. STRIDE 威胁控制

详细威胁表见同目录 `threat-model.md`。编码必须落实：

1. 版本元数据不作为身份凭证。
2. stable 无 stable 候选时返回空响应，避免稳定流量串版。
3. 灰度全量降级必须留下最小 WARN 证据。
4. 未设置版本时默认 stable，避免现存部署行为突变。

## 3. 认证与授权

- **方案**：不修改现有认证授权；Feign 既有拦截器、Nacos 控制面权限和服务网络策略全部复用。
- **限制**：`APP_VERSION` 与 `metadata.version` 只参与实例路由和 Bean 条件，不得被 Controller、Service 或权限逻辑用于放行。
- **凭证生命周期**：本次不签发、存储或轮换新凭证，不新增 Nacos 地址和账号配置。
- **验证**：检查改动仅限指定配置和基础组件，无权限判断新增分支。

## 4. 输入与输出安全

- **输入**：仅接受部署环境提供的 `APP_VERSION` 和 `NACOS_CONFIG_IMPORT`，没有新增 HTTP、消息或文件输入。
- **处理**：本地版本读取后去除首尾空白；空值和空白按 stable。实例元数据按参考实现精确匹配，缺失时按 stable。
- **输出**：不新增业务响应；错误沿用 Feign/LoadBalancer 现有语义。
- **日志**：灰度降级 WARN 仅包含 serviceId、localVersion 和候选实例数量，不记录完整地址、请求体、token 或凭证。
- **验证**：条件及路由单测覆盖空白、缺失和异常版本；自检日志参数。

## 5. 数据保护

- 不新增数据库字段、Mongo 文档、缓存内容或持久化文件。
- 不修改 TLS、证书、密钥库和加解密逻辑。
- 版本元数据属于内部路由标签，不包含用户数据或敏感业务信息。
- 日志采用最小化原则，既有日志保留与审计策略不变。

## 6. 依赖与供应链

- 复用 `openlibing-common` 已传递的 `org.springframework.cloud:spring-cloud-loadbalancer:5.0.3`。
- 不修改 `pom.xml`，不新增第三方依赖、私有仓库或下载脚本；Dockerfile 仅新增 `ENV APP_VERSION=stable` 默认值（对齐 cicd PR #750）。
- 当前依赖检查未包含 Netflix Ribbon，因此不删除旧配置，也不引入 Ribbon 适配代码。
- **验证**：提交前确认 `pom.xml` 无 diff，编译与完整测试通过。

## 7. 部署与运行时安全

- `start.sh` 仅增加 `-DAPP_VERSION="${APP_VERSION:-stable}"`，Dockerfile 仅增加 `ENV APP_VERSION=stable` 默认值；其余 JVM、RASP、证书参数与镜像指令不变。
- 未注入版本时按 stable，属于安全默认值；灰度部署必须由受控部署系统显式注入非 stable 版本。
- `NACOS_CONFIG_IMPORT` 默认值与原 dataId 列表一致，不在仓内保存任何新凭证。
- 容器仍以现有非 root 用户运行，镜像、网络暴露和权限模型不变。
- 可观测性仅新增必要的 stable 快速失败 / 灰度降级 WARN，不增加包含敏感信息的审计或调试日志。
- **验证**：Bash 语法检查、YAML 解析、资源占位符检查和部署环境用户自测。

## 8. 失败模式与应急

| 场景                        | 设计行为                                     | 验证                               |
| --------------------------- | -------------------------------------------- | ---------------------------------- |
| 目标无实例                  | 返回 EmptyResponse                           | VersionLoadBalancerTest            |
| stable 无同版及 stable 候选 | 快速失败并 WARN，不进入其他灰度版本          | VersionLoadBalancerTest            |
| 灰度无同版及 stable 候选    | 全量轮询并 WARN                              | VersionLoadBalancerTest + 日志自检 |
| APP_VERSION 缺失或空白      | 按 stable，任务正常注册                      | 条件与上下文测试                   |
| 灰度启动                    | 9 个任务 Bean 不创建                         | 条件与任务契约测试                 |
| 配置回滚                    | 移除灰度 APP_VERSION 或回滚部署即恢复 stable | 用户部署自测                       |

应急回滚不需要数据库回滚或数据迁移。RabbitMQ 不隔离为已接受剩余风险，若后续要求完整后台任务隔离，应作为独立需求重新评估。配置级缓解路径：部署侧可创建 `sca-gray` Nacos dataId 覆盖 `spring.rabbitmq.*` 指向灰度 vhost/队列，并通过 `NACOS_CONFIG_IMPORT` 追加（cicd PR #750 已验证同类做法），无需改代码。

## 9. 验证计划与闭环

- **单元/上下文测试**：覆盖条件默认值、异常版本、Bean 创建、同版本路由、stable 回退、快速失败、灰度降级及 9 个任务类契约。
- **配置验证**：3 个线上 YAML 可解析，默认导入项不变，占位符在资源处理后保留，启动脚本语法正确。
- **构建验证**：执行 `python scripts/run-mvn.py clean test`，确认未引入新依赖。
- **人工联调**：用户在目标环境验证 Nacos 元数据、Feign 实际路由和 stable/灰度任务行为；AI 不将本地结果声明为部署联调通过。
- **事后审查**：本需求改动面涉及全局路由与 9 个调度任务隔离，进入业务 PR 前执行 `gitcode-security-check`，重点核对 stable 失败策略、日志最小化（灰度降级含 serviceId/localVersion/实例数量，stable 快速失败仅 serviceId）、无敏感配置和变更范围；与同批 github-scan-support 安全设计的门禁口径保持一致。
