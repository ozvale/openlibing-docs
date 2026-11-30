# fix-csrf-token-random-replay — 技术设计

## 方案概述

CSRF Token 签发加入 `jti`（UUID 随机因子）+ `iat`；登出侧对齐吊销时效（失效列表 TTL 8h）并立即删除服务端 CSRF 条目，堵住"失效列表过期早于 Token 过期"的重放窗口。

## 架构决策

1. **随机因子选用 `jti` claim（UUID）而非改造存储结构**：auth0 java-jwt 原生支持 `withJWTId`，验签链路无感；`iat` 辅助审计定位签发时刻。HMAC 存储条目（salt:HMAC(token)）机制不变。
2. **登出删除 `UserInfoConstants.CSRF_TOKEN + accountId`**：与 `RedisKeyExpirationListener` 超时登出行为对齐（该监听器已做同样删除），使旧 Token 在 `verifyCsrfToken` 侧立即失配，不依赖失效列表逐条比对。
3. **失效列表 TTL 1h → 8h**：覆盖 CSRF Token 签名有效期全程，防止失效条目先于 Token 过期。密文仍用 `SecurityHelper.encrypt` 存储（decrypt 比对功能正确），本次不做摘要化改造以控制变更面。
4. **空 CSRF 头守卫**：`clientCsrfToken` 为空时跳过失效列表写入（避免 `encrypt(null)` 异常路径），但 CSRF 条目删除仍执行。

## 涉及文件

| 文件                                                                                | 操作 | 说明                                       |
| ----------------------------------------------------------------------------------- | ---- | ------------------------------------------ |
| `src/main/java/com/openlibing/gateway/common/utils/JwtHelper.java`                  | 修改 | `getCsrfToken` 增加 `jti`/`iat`            |
| `src/main/java/com/openlibing/gateway/business/controller/LoginController.java`     | 修改 | logout：空值守卫 + TTL 8h + 删除 CSRF 条目 |
| `src/test/java/com/openlibing/gateway/common/utils/JwtHelperTest.java`              | 修改 | 新增随机性/jti 唯一性测试                  |
| `src/test/java/com/openlibing/gateway/business/controller/LoginControllerTest.java` | 修改 | 新增 logout CSRF 吊销测试                  |

## 风险 & 缓解

- **上线窗口旧 Token 失效列表比对**：旧失效条目为密文格式，新代码比对逻辑未变，无兼容问题。
- **登出时 Redis 异常**：沿用既有 `RedisConnectionFailureException` 处理，不新增分支。

## 跨仓影响

无。仅 `openlibing-gateway` 单仓变更，无接口契约变化。
