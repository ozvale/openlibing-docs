# fix-verification-code-body — 实现任务

## 进度: 6/6 complete

- [x] Task 1: 网关新增 `VerificationCodeDTO`（`verificationCode` + `@NotBlank(groups = Default)`）
- [x] Task 2: 网关 `UserController.checkVerificationCode` / `modifyEmail` 入参改为 `@Validated @RequestBody VerificationCodeDTO`
- [x] Task 3: 网关 `UserControllerTest` 调用点改为 DTO，新增空验证码用例
- [x] Task 4: 网关 `spotless:apply` + `UserControllerTest` / `UserServiceImplTest` 通过（131 tests, 0 failures）并提交 commit `3551bb80`
- [x] Task 5: 前端 `api.ts` `deleteAccountAxios` 改 post，三处调用点 `params` → `data`，`pnpm lint` 通过（0 errors）并提交 commit `b19ba5930`
- [x] Task 6: 用户自测三个入口（登录页绑定邮箱 / 个人中心修改邮箱 / 注销账号）
