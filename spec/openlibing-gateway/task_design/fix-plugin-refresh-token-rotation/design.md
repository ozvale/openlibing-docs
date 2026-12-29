# fix-plugin-refresh-token-rotation — 技术设计

## 方案概述

插件刷新复用 Web 端已有的 `RedisHelper.compareAndRotate`（Lua 脚本）：仅当 Redis 中主凭证密文仍等于本次读到的值时，才把旧值转入 60 秒宽限期 key 并写入新值，比对与写入原子完成。轮换时传入主 key 的剩余 TTL，不再重置 30 天寿命。

## 关键决策

| 决策         | 选择                                                   | 原因                                                     |
| ------------ | ------------------------------------------------------ | -------------------------------------------------------- |
| 原子化方式   | 复用 `RedisHelper.compareAndRotate`                    | Web 端已验证可用，不新增 Lua 脚本                        |
| 是否加宽限期 | 加，60 秒                                              | 插件并发请求携带旧 token 时不被误登出，与 Web 端语义一致 |
| TTL 处理     | 轮换时传 `getExpire(refreshKey)`，取不到时按 30 天兜底 | 修掉「每次刷新续期 30 天」的问题                         |
| 宽限常量位置 | 从 `AuthFilter` 私有常量提到 `UserInfoConstants`       | 两处共用，避免重复定义                                   |

## 刷新流程

```text
读主凭证 → 与请求 token 比对
  ├─ 不匹配 → 查宽限期 key
  │    ├─ 命中 → 宽限路径：换发 access token，refreshedToken = 当前主凭证
  │    └─ 未命中 → Invalid refreshToken
  └─ 匹配 → compareAndRotate(主key, 旧密文, 新密文, 宽限key, 60, 剩余TTL)
       ├─ 成功 → refreshedToken = 新 token
       └─ 失败（被并发抢先轮换）→ 宽限期 key 与请求 token 匹配则返回当前主凭证，否则 Invalid refreshToken
```

## 涉及文件

| 文件                                                               | 操作 | 说明                                                       |
| ------------------------------------------------------------------ | ---- | ---------------------------------------------------------- |
| `common/constants/UserInfoConstants.java`                          | 修改 | 新增 `PLUGIN_LOGIN_REFRESH_GRACE`、`REFRESH_GRACE_SECONDS` |
| `business/service/impl/LoginServiceImpl.java`                      | 修改 | 重写刷新段的比对与轮换逻辑                                 |
| `business/filter/AuthFilter.java`                                  | 修改 | 删除私有 `REFRESH_GRACE_SECONDS`，改用公共常量             |
| `business/controller/LoginController.java`                         | 修改 | 登出时删除插件宽限期 key                                   |
| `business/controller/UserController.java`                          | 修改 | 登出时删除插件宽限期 key                                   |
| `src/test/.../LoginServiceImplTest.java`                           | 修改 | 更新现有用例，补并发、宽限、TTL 用例                       |
| `src/test/.../LoginControllerTest.java`、`UserControllerTest.java` | 修改 | 登出用例补宽限期 key 删除断言                              |

## 风险 & 缓解

| 风险                                  | 缓解                                              |
| ------------------------------------- | ------------------------------------------------- |
| 已登录的插件用户 Redis 里是旧结构数据 | 主 key 名和值格式不变，只新增宽限期 key，无需迁移 |
| `getExpire` 返回 -1 或 -2             | 按 30 天兜底，与 Web 端一致                       |
| 宽限期内登出                          | 登出路径同步删除宽限期 key                        |

## 跨仓影响

无。接口路径、请求和响应格式均不变。
