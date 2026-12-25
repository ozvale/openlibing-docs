# SCA 灰度发布架构接入 — 实现任务

## 进度: 0/8 complete

- [ ] Task 1: 先添加稳定版条件与 Spring 上下文测试，覆盖未设置、stable、空白、canary、任意非 stable 和兼容分支。
- [ ] Task 2: 实现 `ConditionalOnStableVersion` 与 `OnStableVersionCondition`，运行 Task 1 测试通过。
- [ ] Task 3: 先添加 `VersionLoadBalancerTest`，再实现版本 LoadBalancer、子上下文配置和全局注册；验证同版本、stable 回退、无元数据、快速失败、灰度降级和空实例。
- [ ] Task 4: 为 9 个 `@Scheduled` 任务类增加稳定版条件，并添加 SCA 任务契约测试防止遗漏。
- [ ] Task 5: 在公共配置注册版本元数据；将 beta、gama、prod 的 Nacos import 改为 `NACOS_CONFIG_IMPORT` 占位符，local 保持不变。
- [ ] Task 6: 在 `start.sh` 传递 `${APP_VERSION:-stable}`，不改变其他 JVM 和 RASP 参数。
- [ ] Task 7: 校验 YAML、资源占位符和启动脚本，执行 `python scripts/run-mvn.py clean test`；记录真实环境联调仍需用户完成。
- [ ] Task 8: 按生成前约束检查变更范围、日志、依赖和本地无关文件，只暂存本次文件并提交一轮业务 commit；不创建业务 PR。

## 安全约束映射

- Task 2：版本条件仅用于 Bean 创建，不作为认证或授权逻辑；由条件测试验证。
- Task 3：stable 无 stable 候选必须快速失败；灰度降级日志不得包含凭证、请求体或完整实例地址；由路由测试和代码自检验证。
- Task 5：仅修改非敏感导入配置，默认 dataId 不变；由 YAML 与资源检查验证。
- Task 6：版本默认 stable，确保未注入配置的现有部署安全回退；由脚本检查验证。
- Task 7：不得新增依赖或用本地测试替代真实 Nacos 联调结论；由依赖 diff、测试输出和交付说明验证。

## 生成前约束

- [ ] 只修改 `openlibing-sca` 本设计列出的文件及已批准的 `openlibing-docs` spec。
- [ ] 沿用仓内包名、版权头、日志、异常和测试风格，不做无关重构或 Ribbon 清理。
- [ ] 不修改用户现有 RedisConfig、本地 Controller、properties、证书和工具目录。
- [ ] 不新增硬编码凭证、敏感信息、危险默认值或外部输入。
- [ ] 行为变化必须有匹配测试；真实部署行为明确留给用户自测。
