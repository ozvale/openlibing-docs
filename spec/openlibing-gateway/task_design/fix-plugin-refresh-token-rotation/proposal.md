# fix-plugin-refresh-token-rotation

## 需求背景

安全扫描报告 `openlibinggateway-20261201012150-004.md`（编号 M-0005）指出：IDE 插件通过 `/login/token`（`LoginServiceImpl.generatePluginAuthByRefreshToken`）用旧 refreshToken 换发新令牌时，服务端的「读取 → 比对 → 写入」不是原子操作。

- 两个携带同一旧 refreshToken 的并发请求都能通过比对并各自换发新 token，旧 token 的重放未被真正阻止。
- 每次刷新都把 refreshToken 的 TTL 重置为 30 天，持续活跃的会话永不过期（报告 P1）。

Web 端刷新（`AuthFilter`）已经用 `RedisHelper.compareAndRotate` 解决了同样的问题，插件端没有复用。

业务 Issue：https://gitcode.com/openlibing/openlibing-gateway/issues/181

## 功能描述

做什么：

1. 插件刷新改用 `compareAndRotate` 原子完成比对和轮换。
2. 轮换只换值不重置 TTL，refreshToken 寿命从登录时刻起算 30 天封顶。
3. 新增插件宽限期 key（60 秒）：并发请求携带旧 token 时，宽限期内换发 access token 并返回当前主凭证。
4. 登出时同步删除插件宽限期 key。
5. 60 秒宽限常量提升为公共常量，`AuthFilter` 与插件刷新共用。
6. 补充并发、宽限期、TTL 相关单元测试。

不做什么：

- 登录时写入 refreshToken 的路径
- Web 端刷新逻辑
- 插件客户端
- 报告中的 M-0003、M-0004（已确认无需修复）

## 验收标准

- [ ] 两个携带相同 refreshToken 的请求并发时，只有一个换发出新 refreshToken；另一个要么在宽限期内拿到当前主凭证，要么被拒绝
- [ ] 连续刷新不会重置 30 天寿命
- [ ] 登出后旧 refreshToken 与宽限期 key 均失效
- [ ] 相关单元测试与构建通过

## 影响范围

仓库：`openlibing-gateway`

| 文件                                                              | 说明                             |
| ----------------------------------------------------------------- | -------------------------------- |
| `business/service/impl/LoginServiceImpl.java`                     | 插件刷新主逻辑                   |
| `business/constants/UserInfoConstants.java`                       | 新增插件宽限期 key、公共宽限常量 |
| `business/filter/AuthFilter.java`                                 | 改用公共宽限常量                 |
| `business/controller/LoginController.java`、`UserController.java` | 登出时删除插件宽限期 key         |
| `LoginServiceImplTest.java` 等测试                                | 补充与更新用例                   |
