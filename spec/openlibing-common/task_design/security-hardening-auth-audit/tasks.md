# security-hardening-auth-audit — 实现任务

## 进度: 22/26 complete

## PR A：鉴权 / 安全工具（#73 common + #78 + #79）

- [x] Task A1: `SecurityUtil` 新增 `decryptOrThrow`，覆盖空值、非法 Base64、短密文、GCM 失败、密钥缺失，统一抛受控 `CryptoException`。
- [x] Task A2: `SecurityUtil.decrypt` 保持签名，补 `@Nullable` 与 fail-closed javadoc；捕获 `IllegalArgumentException`、`IndexOutOfBoundsException` 返回 null。
- [x] Task A3: `InternalAuthFilter` 增加 `@PostConstruct init()`，只做 `path-prefix` 归一化；空/空白回退 `/internal-server`，不预解密 Token、不阻断启动。
- [x] Task A4: `InternalAuthFilter.isTokenValid` 改用 `decryptOrThrow` 解密请求 Token 与配置 Token，失败返回 false；调用方 WARN 无堆栈并返回 401。
- [x] Task A5: `InternalAuthFilter` 归一化 `path-prefix`，空/空白回退 `/internal-server`，`isInternalServerRequest` 空集合按 fail-closed 处理。
- [x] Task A6: 补充 `SecurityUtilTest` 与 `InternalAuthFilterTest` 用例（垃圾 Token 三类输入、path-prefix 空值、启动校验）。
- [x] Task A7: `InternalAuthFilter` 监听 `EnvironmentChangeEvent`，通过 `Binder` 重新绑定 `internal.auth.path-prefix`，刷新失败保留旧值。
- [x] Task A8: 补充 `InternalAuthFilterTest` 动态刷新用例（刷新生效、任意环境事件重绑定）。

## PR B：操作日志（#77 + #80 + #81）

- [x] Task B1: `OperationLogRecorder.resolveRequestPath` 增加可信代理 CIDR 校验、URI 归一化与路径头后缀一致性校验，不可信回退真实 URI，保留控制字符剔除与截断。
- [x] Task B2: `OperationLogPayloadSanitizer.sensitive` 改为包内可见，增加 `ak/sk/sign/appkey/apikey` 等精确敏感键。
- [x] Task B3: 扩展 `CREDENTIAL` 正则，新增 `BARE_CREDENTIAL` 覆盖裸 `AKIA...` / `sk-live-...`。
- [x] Task B4: `OperationLogValidationFailure.isSensitive` 复用 `OperationLogPayloadSanitizer.sensitive`，删除重复名单。
- [x] Task B5: `ParameterExceptionInfoUtils` 显式移除列表补充 `appKey/apiKey/sign/ak/sk`。
- [x] Task B6: `OperationLogRecorder.fillUserFromRequest` 移除 `request.getParameter` 身份回退，无有效 Token 时身份置 null；无 Cookie 用 DEBUG，验签失败用固定文案 WARN。
- [x] Task B7: 补充 `OperationLogRecorderTest`、`OperationLogPayloadSanitizerTest` 用例（可信/不可信路径头、编码路径、控制字符/截断、身份 null、敏感键掩码、正常字段不误掩）。
- [x] Task B8: 新增 `operation-log.trusted-proxy-cidrs` 配置（默认空、IPv4/IPv6 CIDR、非法项告警忽略），并在测试中覆盖可信/回退分支。

## 验证与交付

- [x] Task V1: 运行 PR A 相关单测（`SecurityUtilTest`、`InternalAuthFilterTest`）。
- [x] Task V2: 运行 PR B 相关单测（`OperationLogRecorderTest`、`OperationLogPayloadSanitizerTest`）。
- [x] Task V3: 运行 `mvn test` 相关模块，确认无回归。
- [x] Task V4: 用 `.agents/scripts/incremental_coverage.py --repo <repo-path>` 实测增量行覆盖率，确认 ≥80%。
- [ ] Task V5: 更新 Issue #73/#77/#78/#79/#80/#81 的实现进展评论（如用户要求）。
- [ ] Task V6: 在 Issue #73 补充消费方交接说明（coderepo / sbom / codecheck 不在本次范围）。
- [x] Task V7: 提交 PR A 与 PR B，均打 `ai-assisted` 标签，使用 `Refs` 关联 Issue。

## 交付后

- [ ] Task D1: 用户自测 / 反馈循环。
- [x] Task D2: Phase 4 业务 PR 交付。
- [ ] Task D3: Phase 5 归档（用户触发）。
