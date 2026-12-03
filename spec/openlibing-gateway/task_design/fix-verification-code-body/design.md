# fix-verification-code-body — 技术方案

## 方案

验证码改由 JSON 请求体传递，网关侧复用 `/delete-account` 已有的 DTO + 分组校验模式，不引入新机制。

### 网关（openlibing-gateway，分支 `release_20261130`）

| 文件                                                    | 改动                                                                                                                                                                                                                                                      |
| ------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `business/dto/account/VerificationCodeDTO.java`（新增） | `@Data @AllArgsConstructor @NoArgsConstructor`，`Serializable`；字段 `verificationCode` 标注 `@NotBlank(groups = ValidationGroups.Default.class, message = "验证码不能为空")`                                                                             |
| `business/controller/UserController.java`               | `checkVerificationCode`：`@NotBlank @RequestParam String verificationCode` → `@Validated(ValidationGroups.Default.class) @RequestBody VerificationCodeDTO`，方法内取 `getVerificationCode()`，保留原有 `StringUtils.isBlank` 守卫；`modifyEmail` 同样处理 |

- 入参位置保持不变（`checkVerificationCode(request, dto, response)` / `modifyEmail(request, response, dto)`），减少测试与可读性改动。
- 请求体缺失或字段为空白时由参数校验拦截（400），不会把空验证码传入服务层。

### 前端（openlibing-web，分支 `fix-verification-code-body`）

| 文件                                 | 改动                                                        |
| ------------------------------------ | ----------------------------------------------------------- |
| `api/api.ts`                         | `deleteAccountAxios`：`apiClient.get` → `apiClient.post`    |
| `views/Login.vue`                    | `checkEmailCode({ params: {...} })` → `{ data: {...} }`     |
| `views/UserInfo/EmailControl.vue`    | `updateEmail({ params: {...} })` → `{ data: {...} }`        |
| `views/UserInfo/AccountSecurity.vue` | `deleteAccountAxios({ params: {...} })` → `{ data: {...} }` |

`ApiClient` 统一设置 `Content-Type: application/json; charset=UTF-8` 并透传 `axiosConfig`，`data` 会被 axios 序列化为 JSON 请求体，无需改动 `ApiClient`。

## 影响范围

- 服务层（`UserService` / `UserServiceImpl`）签名不变。
- 无数据库、配置、依赖变更。
- 部署耦合：网关与前端需同窗口发布，详见 proposal.md「兼容性」。

## 测试

- 网关：`UserControllerTest` 四处调用改为传 `VerificationCodeDTO`；新增 `checkVerificationCode_emptyCode_returnsParamError`（请求体验证码为空返回参数错误且不触达服务层）。
- 前端：app 内无单测文件，依赖 `pnpm lint` + 类型检查 + 手工自测三个入口。
