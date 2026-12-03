# fix-csrf-token-random-replay — 实现任务

## 进度: 5/5 complete

- [x] Task 1: `JwtHelper.getCsrfToken` 增加 `jti`（UUID）与 `iat` 随机因子
- [x] Task 2: `LoginController.logout` 增加 CSRF 空头守卫、失效列表 TTL 对齐 8h、删除服务端 CSRF 条目
- [x] Task 3: `JwtHelperTest` 新增 Token 唯一性 / jti 唯一性测试
- [x] Task 4: `LoginControllerTest` 新增 logout CSRF 吊销相关测试
- [x] Task 5: 运行相关单测 + 构建（`python scripts/run-mvn.py test`），提交 commit
