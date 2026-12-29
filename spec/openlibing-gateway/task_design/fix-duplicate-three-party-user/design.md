# fix-duplicate-three-party-user — 技术设计

## 方案概述

两层代码防护 + 一层已落地的数据约束：前端防连点（减少重复请求）→ 网关按账号加 Redis 互斥占位（拦截并发写入）→ 数据库唯一索引（最终兜底，已人工建立）。

## 架构决策

| 决策                               | 选择                                                 | 理由                                                                                      | 否决方案                                                |
| ---------------------------------- | ---------------------------------------------------- | ----------------------------------------------------------------------------------------- | ------------------------------------------------------- |
| 并发防护手段                       | Redis `SET NX EX` 互斥占位                           | 仓内已有 `StringRedisTemplate` 与原子比对删除工具；多实例部署下 JVM 锁无效                | MySQL `INSERT IGNORE`：会掩盖真实冲突；乐观锁：无版本列 |
| 占位粒度                           | `accountId-accountPlatform`                          | 与待保存 key `pending_user_info:<accountId>-<accountPlatform>` 一一对应，不同账号互不阻塞 | 全局锁：无谓串行化                                      |
| 占位释放                           | `finally` + `deleteIfValueMatches`（值 = 随机 UUID） | 只删自己持有的占位，避免超时后误删他人占位                                                | 无条件 `del`                                            |
| 占位 TTL                           | 30 秒                                                | 覆盖单次保存耗时，持有方异常退出后自动恢复                                                | 无 TTL：异常时永久阻塞                                  |
| 未抢到占位的返回                   | 返回失败 “save user info request is in progress”     | 不谎报成功：首个请求可能失败                                                              | 返回成功：会掩盖首个请求的失败                          |
| 唯一键冲突的返回                   | 重新按 `account_id` 查询，存在才返回成功             | `DuplicateKeyException` 也可能来自 `account_login` 等唯一约束，那种是真实冲突，不能当成功 | 一律返回成功                                            |
| `account_login` 唯一索引（四张表） | 不加                                                 | 用户名可修改、大小写不固定                                                                | —                                                       |
| Liquibase                          | 不新增变更                                           | 生产数据与索引已人工处理；新增 changeset 会与已建索引的 checksum/命名产生额外风险         | 自动去重 changeset：部署时隐式删生产数据                |

## 涉及文件

| 仓      | 文件                                                           | 操作 | 说明                                                                                 |
| ------- | -------------------------------------------------------------- | ---- | ------------------------------------------------------------------------------------ |
| gateway | `common/utils/redis/RedisHelper.java`                          | 修改 | 新增 `setIfAbsent(key, value, time)`；连接故障记 ERROR 并返回 false（fail-closed）   |
| gateway | `common/constants/UserInfoConstants.java`                      | 修改 | 新增 `SAVE_USER_INFO_LOCK_PREFIX = "save_user_info_lock"`                            |
| gateway | `business/service/impl/UserServiceImpl.java`                   | 修改 | `saveThreePartUserInfo` 加互斥占位、`finally` 释放、`DuplicateKeyException` 幂等兜底 |
| gateway | `UserServiceImplTest.java`、`RedisHelperTest.java`             | 修改 | 新增分支用例；存量用例补占位 stub                                                    |
| web     | `apps/web-openlibing/src/views/Policy/PrivacyPolicyDialog.vue` | 修改 | `confirming` 状态 + 按钮 `:loading`                                                  |

## 关键流程

```text
参数校验 → 查库已存在则直接成功
→ setIfAbsent(save_user_info_lock:<accountId>-<accountPlatform>, <uuid>, 30s)
   未抢到：WARN 日志，返回 failure("save user info request is in progress")
→ try {
     读 pending_user_info → 解密 → 解析 → insert
       catch DuplicateKeyException：重新按 account_id 查询
                                   存在 → 删 pending key，返回成功
                                   不存在 → 返回 failure（真实冲突）
       catch JSONException | DataAccessException：保持原行为
   } finally {
     deleteIfValueMatches(lockKey, uuid)
   }
```

## 数据侧（已完成，供追溯）

- 清理：删除 `user_info_uniportal` 重复行（保留 `MIN(id)`，仅删除各列一致的行），复核 SQL 按 `account_id` 分组返回 0 行。
- 索引：五张 `user_info_*` 表建立 `account_id` 唯一索引。
- 注意：若后续任一环境仍存在重复数据，建索引会失败并阻止应用启动；上线前需用查重 SQL 复核。

## 安全设计（Full 模式，含威胁建模）

### 资产与信任边界

| 资产                           | 分类 | 说明                                |
| ------------------------------ | ---- | ----------------------------------- |
| `user_info_*` 三方账号绑定关系 | 敏感 | 三方账号与平台用户的映射            |
| Redis `pending_user_info:*`    | 敏感 | 加密后的待保存用户信息              |
| Redis `save_user_info_lock:*`  | 内部 | 占位 token（随机 UUID，无业务含义） |

信任边界：浏览器 → 网关（HTTPS，已登录态）→ Redis / MySQL（内网）。本次未新增边界或外部接口。

### STRIDE 评估

| 类别       | 风险                                 | 等级 | 缓解                                                    |
| ---------- | ------------------------------------ | ---- | ------------------------------------------------------- |
| S 身份伪造 | 无新增入口，接口鉴权逻辑不变         | 无   | —                                                       |
| T 篡改     | 占位 key 由请求参数 `accountId` 拼接 | 低   | 与既有 pending key 拼接方式一致；进入占位前不写业务数据 |
| R 抵赖     | 未抢到占位、唯一键冲突无记录         | 低   | 两处均打 WARN 日志（账号经 `sanitizeForLog` 处理）      |
| I 信息泄露 | 日志/返回值暴露内部细节              | 低   | 返回通用文案，不含 SQL 或堆栈                           |
| D 拒绝服务 | 对同一账号反复调用占位               | 低   | TTL 30 秒、`finally` 必然释放                           |
| E 越权     | 无权限模型变更                       | 无   | —                                                       |

### 各维度约束

1. 认证授权：不变更。
2. 输入输出：`accountPlatform` 仍走白名单枚举 `Platform`；日志沿用 `sanitizeForLog`。
3. 数据保护：占位值不含用户信息；删除/查询语句不含凭证。
4. 依赖供应链：不新增依赖。
5. 部署运行时：无 changelog 变更；应用启动不依赖本次代码以外的数据库变更（索引已人工建立）。
6. 失败模式：Redis 连接故障时 `setIfAbsent` 返回 false → 保存失败（fail-closed）；未抢到占位返回失败而非成功。
7. 验证计划：单测覆盖未抢到占位、占位释放、唯一键冲突两种分支；编码后可由 `gitcode-security-check` 复核。

## 风险 & 缓解

| 风险                      | 缓解                                                              |
| ------------------------- | ----------------------------------------------------------------- |
| 其他环境未建唯一索引      | 代码层占位已能拦截大部分并发；建议各环境按同样 SQL 复核并补索引   |
| 占位 TTL 小于实际保存耗时 | 30 秒远大于单次插入耗时；超时后仅退化为“无占位”，仍有唯一索引兜底 |
| 前端无组件测试基础设施    | 防连点为纯 UI 状态，采用 lint + 人工自测验证                      |

## 跨仓影响

| 仓              | 影响                                                    |
| --------------- | ------------------------------------------------------- |
| openlibing-web  | 仅 `PrivacyPolicyDialog.vue` 交互状态变化，接口契约不变 |
| openlibing-docs | 新增本 spec 目录                                        |
