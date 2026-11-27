# security-hardening-auth-audit

## 需求背景

内部安全系统对 `openlibing-common` 扫描后输出 5 份待确认报告，另有既有安全 Issue #73。经源码核对与动态验证：

- **属实并纳入本次整改**：#77、#78、#79、#80、#81；
- **#73 纳入 common 侧整改**：`SecurityUtil.decrypt` 失败语义与 `InternalAuthFilter` 调用点；
- **不纳入**：`openlibing-coderepo`、`openlibing-sbom`、`openlibing-codecheck` 的 #73 消费方修复，由各仓负责人处理。

本次只修改 `openlibing-common`，按两个 PR 交付：

- **PR A**：#73（common 部分）+ #78 + #79，鉴权/安全工具；
- **PR B**：#77 + #80 + #81，操作日志。

## 功能描述

### PR A：鉴权与安全工具

- 新增 `SecurityUtil.decryptOrThrow`，解密失败统一抛受控 `CryptoException`；
- 保留 `SecurityUtil.decrypt` 兼容，补 `@Nullable`/javadoc，并把已知运行时异常收敛为 `null`；
- `InternalAuthFilter` 改用新 API，垃圾 Token 返回 401 且不打印 ERROR 堆栈；
- `InternalAuthFilter` 启动时校验配置 Token，空/空白 `path-prefix` 回退默认 `/internal-server`，不再 fail-open。

### PR B：操作日志

- `OperationLogRecorder.resolveRequestPath` 仅在请求来源命中可信代理 CIDR 且路径头与真实 URI 归一化后满足段边界后缀关系时采用路径头，否则回退真实 URI；
- 脱敏键名单补充 `appKey`、`apiKey`、`sign`、`ak`、`sk`，并统一 `OperationLogPayloadSanitizer` / `OperationLogValidationFailure` 的判定；
- 移除 `fillUserFromRequest` 的请求参数身份回退，无有效 Token 时身份字段置空。

### 不做什么

- 不修改 `openlibing-coderepo`、`openlibing-sbom`、`openlibing-codecheck`；
- 不新增 HTTP 接口、数据库表或字段；
- 不改变 `SecurityUtil.decrypt` 的方法签名与返回类型；
- 不引入网关签名改造（作为 #77 的后续长期方案）。

## 验收标准

- [ ] #73 common：`decryptOrThrow` 对非法 Base64、短密文、GCM 失败、密钥缺失均抛受控异常；`decrypt` 对上述输入返回 null。
- [ ] #78：非法 Base64、短密文、GCM 失败三类请求均返回 401，不产生 ERROR 完整堆栈。
- [ ] #79：`internal.auth.path-prefix` 为空/空白时，`/internal-server/**` 仍进入 Token 校验，不再整体放行。
- [ ] #77：不可信来源（未命中 `operation-log.trusted-proxy-cidrs`）的 `X-Operation-Request-Path` 回退真实 `RequestURI`；可信网关路径归一化后仍可保留。
- [ ] `operation-log.trusted-proxy-cidrs` 默认空时路径头不生效；配置可信 CIDR 后网关路径保留，非法 CIDR 仅告警不阻断。
- [ ] #80：`ak`、`sk`、`appKey`、`apiKey`、`sign` 在 Map、DTO、Query 参数中均被掩码，`task`/`risk` 等正常字段不被误掩码。
- [ ] #81：无有效 Token 时，请求参数不再写入审计身份字段；有效 Token 仍从验签 claims 取值。
- [ ] 相关单元测试通过，增量行覆盖率 ≥80%。

## 影响范围

| 维度   | 内容                                                                                                       |
| ------ | ---------------------------------------------------------------------------------------------------------- |
| 仓库   | `openlibing-common`                                                                                        |
| 模块   | `security/security`、`filter`、`aspect/operationlog`、`utils`                                              |
| 兼容性 | `decrypt` 保持签名；`InternalAuthFilter` 启动校验、path-prefix 空值行为有变化；操作日志身份字段可能为 null |
| 跨仓   | #73 消费方（coderepo/sbom/codecheck）仅交接，不在本次修改                                                  |
