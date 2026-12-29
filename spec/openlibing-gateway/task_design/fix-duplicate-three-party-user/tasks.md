# fix-duplicate-three-party-user — 实现任务

## 进度: 6/7 complete

### 数据侧（已完成，非本次代码交付）

- [x] 清理 `user_info_uniportal` 重复行，五张表按 `account_id` 复核无重复。
- [x] 五张 `user_info_*` 表建立 `account_id` 唯一索引。
- [x] 决策：不引入 Liquibase 变更。

### openlibing-gateway

- [x] Task 1: `RedisHelper` 新增 `setIfAbsent(key, value, time)`，补充单测（true / false / null / 连接故障）。
- [x] Task 2: `UserInfoConstants` 新增 `SAVE_USER_INFO_LOCK_PREFIX`。
- [x] Task 3: `saveThreePartUserInfo` 加互斥占位（`finally` + `deleteIfValueMatches` 释放），新增 `DuplicateKeyException` 幂等兜底。
- [x] Task 4: `UserServiceImplTest` 存量用例补占位 stub；新增未抢到占位、占位释放、唯一键冲突（存在 / 不存在）用例。
- [x] Task 5: 验证：`spotless:apply` + `UserServiceImplTest`、`RedisHelperTest`（200 个用例通过）。

### openlibing-web

- [ ] Task 6: `PrivacyPolicyDialog.vue` 新增 `confirming` 状态与按钮 `:loading`，`confirm` 改为 `async` + `try/finally`；eslint 通过，`type-check` 结果见交付说明。

### 交付物

- 数据清理 SQL 与复核方式：见 `design.md`“数据侧”小节。
