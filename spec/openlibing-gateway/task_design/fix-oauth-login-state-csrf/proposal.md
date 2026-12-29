# fix-oauth-login-state-csrf

## 需求背景

安全扫描报告 `openlibinggateway-20261201012150-001.md`（编号 M-0001，CWE-352，中危）指出：gitee、gitcode、github、uniportal、openubmc 五个 OAuth 网页登录入口的 `state` 没有和发起登录的浏览器会话绑定，可被利用做登录 CSRF（会话交换）。

- 发起端点只做 `redisHelper.set(state, state, 10分钟)`，302 响应没有下发任何用于关联的 cookie。
- 回调端点只做 `redisHelper.getAndDelete(state)`，只证明 `state` 由网关签发且未被消费。
- 攻击者可用自己的三方账号拿到回调 URL，诱导受害者点击，让受害者以攻击者账号登录。

业务 Issue：https://gitcode.com/openlibing/openlibing-gateway/issues/182

## 功能描述

做什么：

1. 五个平台发起端点生成随机 nonce，Redis 中 `state` 的值改为 nonce 的 SHA-256 摘要，302 响应下发 nonce cookie。
2. 五个回调在登录分支校验 nonce cookie 摘要，缺失或不一致返回 403；校验放在换取 access token 之前。
3. 发起和回调各抽一个私有方法，五个平台共用。
4. 补充单元测试。

不做什么：

- 插件登录入口（其 `state` 由插件生成并自行校验）
- 账号绑定流程（已有会话绑定校验）
- 报告中的 P2 审计与监控

## 验收标准

- [ ] 回调不带 nonce cookie 或摘要不匹配时返回 403，不换取 access token，不签发任何 token cookie
- [ ] 携带正确 nonce cookie 的合法回调可正常登录
- [ ] 账号绑定流程与插件登录流程行为不变
- [ ] 五个平台行为一致，相关单元测试与构建通过

## 已知影响

- 发布瞬间正在进行的 OAuth 登录回调会返回 403，需要重新登录。
- 同一浏览器同时打开两个登录页签时，后打开的 nonce cookie 覆盖先打开的，先完成的页签回调会被拒绝。

## 影响范围

仓库：`openlibing-gateway`

| 文件                                           | 说明                                 |
| ---------------------------------------------- | ------------------------------------ |
| `business/controller/LoginController.java`     | 5 个发起端点、5 个回调、2 个私有方法 |
| `business/controller/LoginControllerTest.java` | 更新受影响用例，补充新用例           |
