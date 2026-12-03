# fix-verification-code-body

## 需求背景

安全漏洞报告：gateway 接口使用 GET 方式传递验证码。

根因：网关 `check-verification-code` / `modify-email` 两个接口的 `verificationCode` 通过 `@RequestParam` 从 URL 取值，前端 axios 把验证码放在 `params`（query string）中发送。验证码会出现在 URL、访问日志、代理日志、浏览器历史与 Referer 中，存在泄露风险。

同时发现前端 `deleteAccountAxios` 使用 `apiClient.get` 调用注销接口，而网关 `/delete-account` 早已是 `@PostMapping` + `@RequestBody DeleteAccountDTO`，两端 method 不一致，一并修正。

## 功能描述

做什么：

- 网关：新增 `VerificationCodeDTO`（`verificationCode` 字段，`@NotBlank(groups = Default)`），`checkVerificationCode` / `modifyEmail` 入参改为 `@Validated(ValidationGroups.Default.class) @RequestBody VerificationCodeDTO`，与 `/delete-account` 既有模式一致。
- 前端 `openlibing-web`：`deleteAccountAxios` 由 `get` 改为 `post`；`Login.vue` / `EmailControl.vue` / `AccountSecurity.vue` 三处调用点由 `{ params: { verificationCode } }` 改为 `{ data: { verificationCode } }`（JSON 请求体）。

不做什么：

- 不改动 `UserService` / `UserServiceImpl` 中 `checkVerificationCode` / `modifyEmail` 的服务层签名与业务逻辑。
- 不改动验证码的生成、发送、校验规则。
- 不改动其他接口的传参方式。

## 验收标准

- [ ] `POST /user/check-verification-code` 与 `POST /user/modify-email` 从 JSON 请求体读取 `verificationCode`，URL 中不再出现验证码
- [ ] 请求体缺失或 `verificationCode` 为空白时返回 400 / 参数错误，不进入业务逻辑
- [ ] 请求体携带正确验证码时，绑定邮箱 / 修改邮箱流程结果与改动前一致（成功后重新签发 JWT、写 cookie）
- [ ] 前端绑定邮箱（登录页）、修改邮箱（个人中心）、注销账号三个入口均通过请求体发送验证码
- [ ] `UserControllerTest`、`UserServiceImplTest` 通过；`pnpm lint` 通过

## 影响范围

- `openlibing-gateway`：`UserController`、新增 `VerificationCodeDTO`、`UserControllerTest`
- `openlibing-web`：`api/api.ts`、`views/Login.vue`、`views/UserInfo/EmailControl.vue`、`views/UserInfo/AccountSecurity.vue`
- 兼容性：**两端必须同时发布**。旧前端 + 新网关：验证码走 query、请求体为空 → 400；新前端 + 旧网关：请求体 JSON 无法绑定 `@RequestParam` → 400。
