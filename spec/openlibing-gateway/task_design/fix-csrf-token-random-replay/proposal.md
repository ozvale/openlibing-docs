# fix-csrf-token-random-replay

## 需求背景

安全漏洞报告：【安全】【CSRF】使用 JWT 生成的 CSRF Token 缺少随机因子，CSRF Token 缓存处理不当导致已失效的 CSRF Token 可重复使用。

两个缺陷：

1. **CSRF Token 缺少随机因子**：`JwtHelper.getCsrfToken` 仅包含 `exp`（签发时刻+8h）与 `accountId` 两个 claim，同一秒内为同一账号签发的 Token 完全相同，Token 可由 (accountId, 签发秒) 确定性重构，无法区分历史签发实例，吊销与审计无法定位唯一 Token。
2. **失效 Token 缓存处理不当**：登出时将 CSRF Token 写入失效列表 `Csrf-Token-Open-Li-Bing_failure:<accountId>`，但 TTL 仅 1 小时，而 Token 签名有效期 8 小时；且登出未删除 Redis 中该账号的 CSRF HMAC 条目（`verifyCsrfToken` 侧仍校验通过）。1 小时后失效条目过期，用户重新登录建立新会话后，已登出吊销的旧 CSRF Token 在剩余窗口内可重新通过校验（重放）。另：登出时 `clientCsrfToken` 可能为 null 却直接 `encrypt()`。

## 功能描述

做什么：

- CSRF Token 签发时加入随机因子（`jti` UUID + `iat`），保证每次签发唯一。
- 登出时：CSRF 失效列表 TTL 与 Token 有效期对齐（1h → 8h）；`clientCsrfToken` 为空时跳过写入失效列表；同时删除 Redis 中该账号的 CSRF 条目（对齐 `RedisKeyExpirationListener` 超时登出的既有做法）。

不做什么：

- 不改动 `token_failure`（access token 黑名单）的加密比对存储方式。
- 不改动 CSRF 校验主链路（`isCsrfAttack` / `verifyCsrfToken` HMAC 列表机制）。

## 验收标准

- [ ] 同一账号连续两次调用 `getCsrfToken` 产生不同 Token（含不同 `jti`）
- [ ] 登出后服务端立即删除该账号 CSRF 条目，旧 Token 无法通过 `verifyCsrfToken`
- [ ] CSRF 失效列表 TTL 为 8 小时，覆盖 Token 全部签名有效期
- [ ] 登出请求无 CSRF 头时不再调用 `encrypt(null)`，流程正常完成
- [ ] 相关单元测试通过，`mvn` 构建通过

## 影响范围

- `openlibing-gateway`：`JwtHelper`、`LoginController`（logout）、对应单元测试
- 兼容性：旧格式 CSRF Token（无 `jti`）验签不受影响（验签不校验 `jti`），上线窗口内旧 Token 自然过期（≤8h）
