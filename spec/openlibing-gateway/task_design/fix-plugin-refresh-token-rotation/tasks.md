# fix-plugin-refresh-token-rotation — 实现任务

## 进度: 7/7 complete

- [x] Task 1: `UserInfoConstants` 新增 `PLUGIN_LOGIN_REFRESH_GRACE` 和公共常量 `REFRESH_GRACE_SECONDS`，`AuthFilter` 改用公共常量
- [x] Task 2: `LoginServiceImpl.generatePluginAuthByRefreshToken` 改用 `compareAndRotate` 原子轮换，轮换不重置 TTL
- [x] Task 3: 实现宽限期路径（宽限命中返回当前主凭证；并发轮换失败时按宽限期语义回落或拒绝）
- [x] Task 4: `LoginController`、`UserController` 登出时删除插件宽限期 key
- [x] Task 5: 更新 `LoginServiceImplTest` 现有用例，补充并发轮换、宽限期命中、重放拒绝、TTL 不重置用例
- [x] Task 6: 更新 `LoginControllerTest`、`UserControllerTest` 登出用例的宽限期 key 删除断言
- [x] Task 7: 运行相关测试与构建，提交 commit（`2c74bb1b`）
