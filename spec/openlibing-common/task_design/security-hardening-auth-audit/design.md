# security-hardening-auth-audit — 技术设计

## 1. 方案设计

### 1.1 目标

本次只修改 `openlibing-common`，解决以下问题：

| Issue              | 问题                                                             | 所属 PR |
| ------------------ | ---------------------------------------------------------------- | ------- |
| #73（common 部分） | `SecurityUtil.decrypt` 失败静默返回 null，调用方无法 fail-closed | PR A    |
| #78                | `InternalAuthFilter` 对垃圾 Token 打印 ERROR 完整堆栈            | PR A    |
| #79                | `internal.auth.path-prefix` 为空时鉴权 fail-open                 | PR A    |
| #77                | 操作日志 `url` 无条件信任 `X-Operation-Request-Path`             | PR B    |
| #80                | 操作日志脱敏遗漏 `ak/sk/appKey/apiKey/sign`                      | PR B    |
| #81                | 无有效 Token 时审计身份回退请求参数                              | PR B    |

### 1.2 总体方案

- **PR A（鉴权/安全工具）**：
  - `SecurityUtil` 增加 `decryptOrThrow`，保留 `decrypt` 兼容并收敛已知运行时异常；
  - `InternalAuthFilter` 使用新 API，启动时校验配置 Token，垃圾 Token 返回 401 且不打堆栈；
  - `path-prefix` 空/空白回退默认 `/internal-server`，不再整体放行。
- **PR B（操作日志）**：
  - `resolveRequestPath` 仅在请求来源命中可信代理 CIDR 且路径头与真实 URI 归一化后满足段边界后缀关系时采用路径头，否则回退真实 URI；
  - 路径比较前统一 URL 解码、折叠重复斜杠、去矩阵参数与尾斜杠，避免编码差异误丢合法网关路径；
  - 脱敏器补充敏感键并统一两处判定；
  - `fillUserFromRequest` 移除请求参数回退，身份只来自验签 JWT。

### 1.3 范围边界

- 只修改 `openlibing-common`；
- 不修改 `openlibing-coderepo`、`openlibing-sbom`、`openlibing-codecheck`；
- 不新增 HTTP 接口、数据库表或字段；
- 不改变 `SecurityUtil.decrypt` 的签名和返回类型；
- 网关签名改造作为 #77 的后续长期方案，不在本次实现。

### 1.4 交付拆分

| PR  | 分支                                          | 关联 Issue                         |
| --- | --------------------------------------------- | ---------------------------------- |
| A   | `fix-security-common-auth-hardening`          | `Refs #73`、`Refs #78`、`Refs #79` |
| B   | `fix-security-common-operation-log-hardening` | `Refs #77`、`Refs #80`、`Refs #81` |

两个 PR 互不依赖，可独立评审、独立回滚。

## 2. 实现逻辑设计

### 2.1 SecurityUtil 解密失败语义

`SecurityUtil` 提供两个 API：

| API                           | 失败行为                  | 适用场景                          |
| ----------------------------- | ------------------------- | --------------------------------- |
| `decrypt(data, part1)`        | 记录安全日志后返回 `null` | 存量调用方，保持兼容              |
| `decryptOrThrow(data, part1)` | 抛受控 `CryptoException`  | 新代码、需要 fail-closed 的调用方 |

实现规则：

1. `decrypt`：
   - 捕获 `CryptoException` → 记录 WARN（不打印密文/密钥）→ 返回 `null`；
   - 捕获 `IllegalArgumentException`、`IndexOutOfBoundsException`（覆盖非法 Base64、短密文）→ 记录 WARN → 返回 `null`；
   - 其他 `RuntimeException` 视为编程错误，继续向上抛出，避免掩盖 Bug；
   - 返回类型标注 `@Nullable`，javadoc 明确“调用方必须判空并按 fail-closed 处理”。
2. `decryptOrThrow`：
   - `data`/`part1` 为 null 或空白 → 抛 `CryptoException("ciphertext or key is blank")`；
   - 调用 `AESUtil.decrypt(data, AESCipher.getWorkKey(part1))`；
   - `CryptoException` 原样抛出；
   - 已知输入型运行时异常（`IllegalArgumentException`、`IndexOutOfBoundsException`）包装为 `CryptoException("decrypt failed")`；
   - 其他 `RuntimeException` 视为编程错误，继续向上抛出；
   - 异常消息不包含密文、密钥或明文。
3. 配置驱动调用方：
   - `JasyptConfig.decrypt` 使用 `decryptOrThrow`，失败抛 `EncryptionOperationNotPossibleException`，`ENC(...)` 配置损坏在启动期失败；
   - `JwtUtils.init` 使用 `decryptOrThrow`，失败抛 `IllegalStateException`，`jwt.secret` 解密失败在启动期失败。

### 2.2 InternalAuthFilter

#### 2.2.1 启动期初始化

新增 `@PostConstruct init()`，做 **path-prefix 归一化** 与配置缺失提示：

1. 对每个前缀执行 `trim`、去尾斜杠、空白项过滤；
2. 归一化后为空（空列表或全空白）→ 使用默认 `/internal-server`，记录 ERROR；
3. 不再把“空前缀”解释为“全部放行”；
4. `internal.auth.enabled=true` 且 `internal.auth.token` 为空 → 记录一次 ERROR，运行期仍按 401 fail-closed。

**不预解密 `internal.auth.token`**：避免共享库因单点 Token 配置错误阻断所有依赖方启动。配置值变化时缓存自动跟随，但当前 Nacos 普通 `@Value` 默认不自动刷新，热更新需重启或接入 `@RefreshScope` / `Nacos 配置刷新机制` 等机制。Token 解密在请求期进行，失败按 401 fail-closed，不阻断服务启动。

运行期若 `pathPrefixs` 被异常清空，`isInternalServerRequest` 记录一次 ERROR 后返回 `true`，保留 fail-closed 安全网；正常 Spring 生命周期下不会走到该分支。

#### 2.2.2 请求期校验

`isTokenValid(requestToken, expectedToken)` 流程：

1. `resolveExpectedPlainToken(expectedToken)`：
   - 配置值未变化 → 直接返回缓存明文；
   - 配置值变化 → 重新解密并刷新缓存；是否热更新取决于配置中心接入（Nacos 普通 `@Value` 默认需重启/刷新）；
   - 解密失败 → 记录一次 ERROR（configuration invalid），缓存 null，返回 false。
2. 缓存明文为 null → 返回 false；
3. `SecurityUtil.decryptOrThrow(requestToken, part1)`；
4. 使用 `MessageDigest.isEqual` 做常量时间比较；
5. 捕获 `CryptoException` → 返回 false，由调用方统一记录 WARN（不带堆栈）；
6. 捕获其他 `RuntimeException` → 记录 ERROR 堆栈并返回 false，作为过滤器边界兜底。

`isInternalServerRequest` 在 `pathPrefixs` 为空时记录一次 ERROR 并返回 `true`（fail-closed），作为初始化异常情况的最后防线；正常情况下 `init()` 已保证非空。

#### 2.2.3 响应行为

- 无效 Token / 缺失 Token / 配置 Token 为空 → 401，响应体保持不变；
- 无效 Token、配置 Token 解密失败不再产生每请求 ERROR 完整堆栈；配置错误只在缓存刷新时记录一次 ERROR；
- 配置 Token 解密失败不阻断启动，内部请求按 401 fail-closed；
- 运行期 `pathPrefixs` 为空时记录一次 ERROR，全站请求按内部鉴权处理（fail-closed 安全网）。

#### 2.2.4 path-prefix 动态刷新（方案 D）

- 通过 `@EventListener` 监听 `EnvironmentChangeEvent`；
- 任意环境变更都通过 Spring Boot `Binder` 重新绑定 `internal.auth.path-prefix`，归一化后更新 `pathPrefixs`；不依赖事件 key 粒度，兼容不同配置中心的 key 差异；
- 刷新失败或 `Environment` 不可用：保留旧值，记录 ERROR，不向上抛出；
- `spring.cloud.nacos.config.refresh-enabled=false` 时事件不会触发，Filter 继续使用启动值，**不会启动失败**；
- 当前只刷新 `internal.auth.path-prefix`；`internal.auth.token` 与 `security.part1` 的热轮换不在本次范围，仍需重启或单独设计。

### 2.3 操作日志路径头校验

`resolveRequestPath` 规则：

1. 取真实 URI `actual = request.getRequestURI()`；
2. 取候选头 `candidate = request.getHeader(OperationLogConstant.REQUEST_PATH_HEADER)`；
3. 候选值为空白，或 `request.getRemoteAddr()` 未命中 `operation-log.trusted-proxy-cidrs` → 使用 `actual`；
4. 对候选头与 `actual` 统一归一化：URL 解码、折叠重复斜杠、去矩阵参数（`;...`）、去尾斜杠；
5. 归一化后两者相同，或候选值以 `/` 为段边界、以 `actual` 结尾 → 使用候选头；
6. 否则 → 使用 `actual`；
7. 对最终值执行控制字符剔除与 500 字符截断。

新增配置：

| 配置键                              | 默认值 | 说明                                                                           |
| ----------------------------------- | ------ | ------------------------------------------------------------------------------ |
| `operation-log.trusted-proxy-cidrs` | 空     | 可信网关来源 IP/CIDR，逗号分隔；空表示不信任任何路径头；非法项记录 WARN 后忽略 |

示例：

| 来源是否可信 | 真实 URI                   | 候选头                             | 结果                              |
| ------------ | -------------------------- | ---------------------------------- | --------------------------------- |
| 是           | `/repo/update`             | `/openlibing-coderepo/repo/update` | 采用候选头（网关路径）            |
| 是           | `/repo/%E6%B5%8B%E8%AF%95` | `/openlibing-coderepo/repo/测试`   | 归一化后采用候选头                |
| 否           | `/repo/update`             | `/internal/admin/repo/update`      | 回退真实 URI                      |
| 否           | `/internal-server/secret`  | `/public/dashboard`                | 回退真实 URI                      |
| 是           | `/repo/update`             | `/evilrepo/update`                 | 回退真实 URI（段边界不匹配）      |
| 是           | `/repo/update`             | `/fake/repo/update`                | 采用候选头，保留真实 URI 作为后缀 |

残余风险：可信 CIDR 配置过宽（如整个集群网段）时，被攻陷的 Pod 仍可伪造前缀；运维应只配置网关命名空间 / 固定出口 IP。彻底解决需要网关对路径头签名，作为后续独立需求。

### 2.4 操作日志脱敏

1. `OperationLogPayloadSanitizer.sensitive` 改为包内可见，供 `OperationLogValidationFailure` 复用；
2. 精确敏感键集合：`ak`、`sk`、`sign`、`appkey`、`apikey`、`accesskey`、`secretkey`、`privatekey`；
3. 保留包含匹配：`password`、`passwd`、`pwd`、`token`、`secret`、`authorization`、`cookie`、`credential`、`accesskey`、`privatekey`；
4. `ak`/`sk`/`sign` 使用精确匹配，避免 `task`、`risk`、`assign` 被误掩码；
5. `CREDENTIAL` 正则补充 `app[_-]?key`、`api[_-]?key`、带词边界的 `ak`/`sk`/`sign`；
6. 新增 `BARE_CREDENTIAL` 正则，覆盖裸 `AKIA...` 与 `sk-live-...`；
7. `ParameterExceptionInfoUtils` 的显式移除列表补充 `appKey`、`apiKey`、`sign`、`ak`、`sk`。

### 2.5 审计身份

`fillUserFromRequest` 规则：

1. 读取 `token` Cookie；
2. 无 Cookie 或空白 → 身份字段保持 null，DEBUG 日志；
3. 有 Token → `JwtUtils.getClaimByName` 验签并取 claims；
4. 验签或取 claim 失败 → 身份字段保持 null，固定文案 WARN（不打印 Token、不打堆栈）；
5. 不再读取 `request.getParameter` 的任何身份字段。

已知限制：只支持 Cookie 中的 Token；使用 Header Token 的客户端身份会为空。该限制写入 PR 说明，不改变现有认证链路。

### 2.6 兼容性处理

| 变化                            | 兼容性影响                                       | 处理                                                                          |
| ------------------------------- | ------------------------------------------------ | ----------------------------------------------------------------------------- |
| `decrypt` 捕获更多运行时异常    | 非法密文从“抛异常”变为“返回 null”                | 方法签名不变；javadoc 说明；调用方仍需判空                                    |
| `InternalAuthFilter` 请求期解密 | 配置 Token 错误时不阻断启动，请求期记录 WARN     | 避免共享库把配置错误放大为服务启动失败；内部接口按 401 fail-closed            |
| path-prefix 空值回退默认        | 原本“空配置放行”变为“强制鉴权”                   | 安全修复；如需关闭鉴权使用 `internal.auth.enabled=false`                      |
| 操作日志身份为空                | 无 Token 请求的审计身份为 null                   | 审计查询需兼容 null；不再使用请求参数伪造                                     |
| 路径头默认不受信                | 新增 `operation-log.trusted-proxy-cidrs`，默认空 | 未配置时路径头被忽略，`url` 为真实 URI；需保留网关路径的服务配置网关来源 CIDR |
| 路径头归一化校验                | 编码/重复斜杠/矩阵参数不再导致合法网关路径被丢弃 | 比较前统一归一化；不可信来源仍回退真实 URI                                    |

## 3. 类设计

| 类                              | 变更                                                                                                                                                     |
| ------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `SecurityUtil`                  | 新增 `decryptOrThrow`；`decrypt` 增加 `@Nullable`、javadoc、已知运行时异常收敛                                                                           |
| `InternalAuthFilter`            | 新增 `init()` 归一化 path-prefix；请求期解密并缓存配置 Token 明文；`@EventListener` 动态刷新 path-prefix；改造 `isTokenValid`、`isInternalServerRequest` |
| `JasyptConfig`                  | `decrypt` 改用 `decryptOrThrow`，失败抛 `EncryptionOperationNotPossibleException`                                                                        |
| `JwtUtils`                      | `init` 改用 `decryptOrThrow`，失败抛 `IllegalStateException`                                                                                             |
| `OperationLogRecorder`          | 改造 `resolveRequestPath`（可信代理 CIDR + URI 归一化 + 后缀校验）、`fillUserFromRequest`                                                                |
| `OperationLogPayloadSanitizer`  | 调整 `sensitive` 可见性、敏感键集合、`CREDENTIAL`/`BARE_CREDENTIAL`                                                                                      |
| `OperationLogValidationFailure` | `isSensitive` 复用 `OperationLogPayloadSanitizer.sensitive`                                                                                              |
| `ParameterExceptionInfoUtils`   | 显式移除列表补充敏感键                                                                                                                                   |

```mermaid
classDiagram
    class SecurityUtil {
        +decrypt(data, part1) String
        +decryptOrThrow(data, part1) String
    }
    class InternalAuthFilter {
        +init()
        -isTokenValid(requestToken, expectedToken) boolean
        -isInternalServerRequest(uri) boolean
    }
    class OperationLogRecorder {
        -resolveRequestPath(request) String
        -fillUserFromRequest(log, request) void
    }
    class OperationLogPayloadSanitizer {
        +sensitive(name) boolean
        +json(value, maxBytes) String
        +text(value) String
    }
    class OperationLogValidationFailure {
        +isSensitive(name) boolean
    }
    class ParameterExceptionInfoUtils {
        +getParameterExceptionInfo(...) LogsDetailVO
    }
    InternalAuthFilter --> SecurityUtil
    OperationLogValidationFailure --> OperationLogPayloadSanitizer
    OperationLogRecorder --> OperationLogPayloadSanitizer
```

## 4. 数据模型设计

不新增表、字段或迁移。

| 字段/数据                                                                                  | 变化                                                                            |
| ------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------- |
| `log_operation.url`                                                                        | 仍为 VARCHAR(500)；可信来源且归一化后后缀校验通过时保留网关路径，否则写真实 URI |
| `log_operation.user_id` / `user_name` / `account_id` / `account_platform` / `account_name` | 语义不变，允许为 null；无有效 Token 时不再用请求参数填充                        |
| `log_operation.params`                                                                     | 仍为 JSON 字符串；`ak/sk/appKey/apiKey/sign` 等键被掩码                         |
| 数据湖操作日志                                                                             | 与 `log_operation` 同源，脱敏规则一致                                           |

## 5. 性能设计

- `decryptOrThrow` 与 `decrypt` 共用 AES-GCM 解密路径，无额外加解密开销；
- 配置 Token 在首次请求时解密并缓存，配置值变化时才重新解密，避免每请求解密配置 Token；
- 路径头校验为 O(n) 字符串比较，n 为 URI 长度，可忽略；
- 敏感键判定使用 `Set` + 短字符串匹配，O(1)；
- 脱敏正则只作用于受 500 字符/32KB 限制的 params，无新增 I/O；
- 无效 Token 日志从 ERROR + 堆栈降为 WARN，显著降低日志量；
- 无新增缓存、线程池、数据库访问。

## 6. API接口设计

### 6.1 Java API

```java
public final class SecurityUtil {
    @Nullable
    public static String decrypt(String data, String part1);

    public static String decryptOrThrow(String data, String part1) throws CryptoException;
}
```

- `decrypt` 签名不变；
- `decryptOrThrow` 为新增方法，二进制/源码兼容；
- 无新增 HTTP 接口，无请求/响应结构变化。

### 6.2 行为变化

| 场景                                      | 变化前                                         | 变化后                                                        |
| ----------------------------------------- | ---------------------------------------------- | ------------------------------------------------------------- |
| 非法 Base64 Token                         | `InternalAuthFilter` 抛运行时异常 → ERROR 堆栈 | 401，WARN 无堆栈                                              |
| 配置 Token 解密失败                       | 每请求 ERROR 堆栈                              | 启动成功；配置错误 ERROR 一次，内部请求 401                   |
| `JasyptConfig` 的 `ENC(...)` 配置损坏     | `decrypt` 返回 null，运行期静默失效            | 启动期抛 `EncryptionOperationNotPossibleException`，fail-fast |
| `jwt.secret` 解密失败                     | `decrypt` 返回 null，运行期才报错              | 启动期抛 `IllegalStateException`，fail-fast                   |
| `path-prefix` 空/空白                     | 全部放行                                       | 回退 `/internal-server`，继续鉴权                             |
| Nacos 刷新开启（`refresh-enabled=true`）  | `path-prefix` 使用启动值                       | `EnvironmentChangeEvent` 触发重新绑定，新前缀立即生效         |
| Nacos 刷新关闭（`refresh-enabled=false`） | `path-prefix` 使用启动值                       | 不触发刷新，继续使用启动值；不会启动失败                      |
| 运行期 `pathPrefixs` 为空                 | 无日志，全站请求进入内部鉴权                   | 记录一次 ERROR，保留 fail-closed 安全网                       |
| 操作日志路径头不可信                      | 直接采用                                       | 不可信来源回退真实 URI；可信来源归一化后仍不匹配也回退        |
| 未配置 `trusted-proxy-cidrs`              | —                                              | 默认不信任路径头，`url` 为真实 URI                            |
| 无有效 Token 的审计身份                   | 使用请求参数                                   | null                                                          |
| `ak/sk/appKey/apiKey/sign`                | 明文落库                                       | 掩码 `***`                                                    |

## 7. 安全设计

### 7.1 鉴权

- `/internal-server/**` 鉴权保持 fail-closed：
  - 配置 Token 为空 → 401；
  - 配置 Token 解密失败 → 启动成功，配置错误 ERROR 一次，内部接口 401；
  - 请求 Token 非法 → 401；
  - `path-prefix` 为空/空白 → 回退默认前缀，不再放行。
- `JasyptConfig` / `JwtUtils` 的配置解密失败在启动期 fail-fast，避免配置错误静默降级。
- `internal.auth.enabled=false` 是唯一显式关闭鉴权的开关。

### 7.2 敏感信息

- `decrypt`/`decryptOrThrow` 的日志和异常消息不包含密文、密钥、明文；
- 操作日志脱敏覆盖 `ak/sk/appKey/apiKey/sign`、`accessKey`、`password`、Token、Bearer 等；
- 审计身份不再使用请求参数，避免攻击者伪造身份；
- 路径头只在来源命中 `operation-log.trusted-proxy-cidrs` 且归一化后后缀一致时采用，避免审计路径被直连请求替换。

### 7.3 硬编码

- 不新增硬编码密钥、Token、密码；
- 仅新增敏感键名字符串常量；
- 默认前缀 `/internal-server` 沿用现有常量。

### 7.4 审计日志

- `url` 采用“可信来源 + 归一化后缀一致性”校验，保留网关路径的同时防止路径被直连请求替换；
- 身份只来自验签 JWT claims；
- 无效 Token、无效路径头、身份未解析均使用 WARN/DEBUG，不打完整堆栈；无 Token Cookie 为 DEBUG，验签失败为固定文案 WARN；
- `params` 脱敏后落库/入湖；
- 日志量在垃圾 Token 场景显著下降，降低日志洪水风险。

### 7.5 残余风险

| 风险                        | 说明                                                   | 后续动作                                             |
| --------------------------- | ------------------------------------------------------ | ---------------------------------------------------- |
| 路径头伪造前缀              | 可信 CIDR 配置过宽时仍可添加假前缀，但无法替换真实路径 | 最小化可信 CIDR；后续由网关对路径头签名，common 验签 |
| #73 消费方仍可能 fail-open  | coderepo/sbom 直接透传解密结果                         | 由各仓负责人按 codecheck #407 模式修复               |
| Header Token 客户端身份为空 | 当前只读取 Cookie Token                                | 记录为已知限制；如需支持，另行设计                   |
| `decrypt` 仍返回 null       | 存量调用方可能继续 fail-open                           | 新代码使用 `decryptOrThrow`；后续逐步迁移            |

### 7.6 兼容与回滚

- PR A / PR B 可独立回滚；
- `decrypt` 保持签名，回滚风险低；
- `InternalAuthFilter` 的“配置错误不阻断启动、内部接口 401”与 path-prefix 回退属于行为变化，发布说明需明确；
- `path-prefix` 在 Nacos `refresh-enabled=true` 时通过 `EnvironmentChangeEvent` 动态刷新；关闭刷新时继续使用启动值，不影响启动；
- `JasyptConfig` / `JwtUtils` 的配置解密失败改为启动期 fail-fast，发布前需确认配置完整性；
- 操作日志路径头默认不受信，未配置 `operation-log.trusted-proxy-cidrs` 的服务 `url` 会变成真实 URI，发布说明需提示；
- 操作日志身份为 null 可能影响审计查询，发布前需确认查询侧兼容；
- 两个 PR 都补单元测试，增量行覆盖率 ≥80%；PR A 实测可执行行覆盖率 93.90%（77/82），PR B 87.04%（94/108）。

## 附录 A：`decrypt` API 方案对比

| 维度           | `decryptOrThrow`（选用）               | `Optional<String>`   | 仅 javadoc + `@Nullable` |
| -------------- | -------------------------------------- | -------------------- | ------------------------ |
| 失败语义       | 抛受控异常，强制处理                   | 返回 empty，可被忽略 | 仅约定，无强制           |
| 编译期约束     | 强                                     | 弱                   | 无                       |
| 失败原因       | 可携带 message/cause                   | 丢失原因             | 无                       |
| 兼容性         | 新增方法，兼容                         | 新增方法，兼容       | 完全兼容                 |
| 与现有代码风格 | 与 `AESUtil` 的 `CryptoException` 一致 | 需引入 Optional 风格 | 无变化                   |
| 结论           | **采用**                               | 暂不引入             | 作为辅助说明保留         |

选择理由：项目已有受检 `CryptoException`，`decryptOrThrow` 能在编译期强制调用方处理失败；`Optional` 仍允许调用方忽略空值，安全约束较弱；`javadoc + @Nullable` 不足以解决 #78 的异常逃逸。
