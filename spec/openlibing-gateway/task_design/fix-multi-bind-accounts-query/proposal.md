# fix-multi-bind-accounts-query

## 需求背景

同一 openlibing 用户在同一三方平台可存在多条绑定记录（历史数据或其他入口产生）。网关按 `user_id + platform` 查询绑定账号的 Mapper 方法 `queryByUserIdAndAccountPlatform` 是单行返回，多行时 MyBatis 抛出 `TooManyResultsException`，导致以下入口报错：

- `GET /platform/query/already/bind/accounts`：返回 `Failed to query bound account information`，前端账号绑定页列表不渲染。
- `POST /user/set-check-platform`（设为门禁账户）：gitee/gitcode 多绑定时报错；且只按查到的第一条设置门禁标识。
- 绑定发起接口（5 个平台）与 `GET /user/check-account-bind`：不再返回“已绑定”提示而是报错。

## 功能描述

做：

1. `queryByUserIdAndAccountPlatform` 返回类型由单实体改为 `List`，SQL 不变。
2. 已绑定账号查询按平台取全量列表，同平台多条全部返回。
3. `isAccountBound` 按“列表非空”判断。
4. `setCheckPlatform` 对所选平台的全部绑定账号设置门禁标识，对另一平台的全部绑定账号清除门禁标识。

不做：

- 不修改接口响应结构（仍为 `{currentUserInfo: [...], userInfos: [...]}`）。
- 不修改前端（`AccountBind.vue` 为扁平表格，同平台多条显示为多行；解绑按行传 `accountId`，不受影响）。
- 不新增数据库变更。
- 不放开前端“同平台只能绑定一个账号”的限制。

## 验收标准

- [ ] 同平台绑定多条账号时，`GET /platform/query/already/bind/accounts` 返回 200，`userInfos` 包含该平台全部账号，当前登录账号在 `currentUserInfo` 中且仅一条。
- [ ] 同平台绑定多条账号时，`POST /user/set-check-platform` 返回成功，所选平台全部账号带门禁标识，另一平台全部账号门禁标识被清除。
- [ ] 同平台绑定多条账号时，绑定发起接口返回“已绑定”提示，`GET /user/check-account-bind` 正常返回。
- [ ] 单绑定与未绑定场景行为与修改前一致。
- [ ] 账号绑定页解绑功能正常（按行解绑）。
- [ ] 相关单测通过。

## 影响范围

| 仓                 | 模块 / 文件                                                                   | 说明                          |
| ------------------ | ----------------------------------------------------------------------------- | ----------------------------- |
| openlibing-gateway | `ThreePartyUserInfoMapper`、`LoginServiceImpl`、`UserServiceImpl`             | 单行查询改为列表，调用方适配  |
| openlibing-gateway | `LoginServiceImplTest`、`UserServiceImplTest`、`ThreePartyUserInfoMapperTest` | 存量用例适配 + 新增多绑定用例 |
| openlibing-web     | 无需修改                                                                      | 展示与解绑逻辑兼容            |

## Issue 关联

- Issue：https://gitcode.com/openlibing/openlibing-gateway/issues/183 （跨仓引用）
- 业务 PR：https://gitcode.com/openlibing/openlibing-gateway/merge_requests/258 （跨仓引用）
