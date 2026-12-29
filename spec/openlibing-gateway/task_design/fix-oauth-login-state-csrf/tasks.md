# fix-oauth-login-state-csrf — 实现任务

## 进度: 5/5 complete

- [x] Task 1: `LoginController` 新增 `buildLoginRedirect`（生成 nonce、写 Redis 摘要、下发 cookie）和 `matchesLoginNonce`（读 cookie、常量时间比对）
- [x] Task 2: 五个平台发起端点改用 `buildLoginRedirect`
- [x] Task 3: 五个回调在登录分支增加 nonce 校验，放在换取 access token 之前
- [x] Task 4: 更新 `LoginControllerTest` 受影响用例，补充无 cookie 被拒、cookie 错误被拒、cookie 正确放行（覆盖五个平台）
- [x] Task 5: 运行相关测试与构建，提交 commit
