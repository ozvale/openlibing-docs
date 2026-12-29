# fix-oauth-login-state-csrf — 技术设计

## 方案概述

OAuth 网页登录发起时生成随机 nonce：摘要存 Redis（`state` → `sha256(nonce)`），明文通过 HttpOnly cookie 下发给发起浏览器；回调时读取 cookie 计算摘要，与 Redis 值常量时间比对，不一致返回 403。第三方 302 回跳是顶层 GET 导航，`SameSite=Lax` 的 cookie 会随请求带上。

## 关键决策

| 决策          | 选择                                    | 原因                                                                |
| ------------- | --------------------------------------- | ------------------------------------------------------------------- |
| 绑定载体      | HttpOnly cookie                         | 保存 nonce 摘要的 Redis 值不暴露明文；JS 不可读                     |
| Redis 值格式  | 仅存 `sha256(nonce)`                    | 原值等于 `state` 没有被任何逻辑使用                                 |
| cookie 属性   | 复用 `JwtHelper.generateCookie`         | 已有 HttpOnly、Secure、SameSite=Lax、Path=/，与现有 cookie 行为一致 |
| cookie 有效期 | 与 state 一致（10 分钟）                | 超过 state 有效期后 cookie 无意义                                   |
| 校验位置      | 消费 state 之后、换取 access token 之前 | 不通过的回调不会用 `code` 去三方换 token                            |
| 抽象程度      | `LoginController` 内两个私有方法        | 五平台共用；不新建类                                                |
| 失败响应      | 403，与 state 不存在的分支一致          | 不泄露具体原因                                                      |

## 流程

```text
发起：GET /oauth2/authorization/{platform}
  state = 平台登录标记 + 随机串 (+ autoLogin)
  nonce = 随机串
  Redis: SET state sha256(nonce) EX 600
  302 → 三方授权地址，Set-Cookie: oauth_login_nonce=nonce (HttpOnly; Secure; SameSite=Lax; Path=/)

回调：GET /oauth2/authorization/callback/{platform}?code&state
  stateValue = GETDEL state；为空 → 403
  state 以 *_LOGIN 开头 且 cookie nonce 摘要 ≠ stateValue → 403
  换取 access token → 获取用户信息 → 登录 / 绑定 / 插件分支（后两者逻辑不变）
```

## 涉及文件

| 文件                                       | 操作 | 说明                                                                        |
| ------------------------------------------ | ---- | --------------------------------------------------------------------------- |
| `business/controller/LoginController.java` | 修改 | 新增 `buildLoginRedirect`、`matchesLoginNonce`；5 个发起端点和 5 个回调改用 |
| `src/test/.../LoginControllerTest.java`    | 修改 | 发起端点断言改为 nonce 绑定；回调登录用例补 cookie；新增正反向用例          |

## 风险 & 缓解

| 风险                                        | 缓解                                         |
| ------------------------------------------- | -------------------------------------------- |
| 发布瞬间在途登录回调因 Redis 值格式变化被拒 | 影响仅限发布瞬间的在途请求，重新登录即可     |
| 多页签同时登录时 cookie 互相覆盖            | 已知限制，先完成的页签正常，另一个需重新发起 |
| 旧实例写入的 `state` 值等于 `state` 本身    | 新回调按摘要比对不通过，fail closed          |

## 跨仓影响

无。接口路径不变；浏览器侧无感知。
