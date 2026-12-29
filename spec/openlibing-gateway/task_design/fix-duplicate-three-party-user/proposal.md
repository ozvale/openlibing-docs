# fix-duplicate-three-party-user

## 需求背景

线上（部署版本 `release-20261126`）`user_info_uniportal` 表出现两条重复数据（id `104920` / `105313`，`account_id`、`account_login`、`account_name`、`user_id`、`create_time` 完全一致，仅 id 不同）。

根因：`POST /user/save-three-party-user-info` → `UserServiceImpl.saveThreePartUserInfo` 采用“先查后插”，没有并发防护；前端隐私政策弹窗的“确定”按钮没有防连点，双击会发出两个相同请求。两个请求同时通过存在性检查并同时插入，产生重复行。

影响：

- `queryByAccountIdAndAccountPlatform` 是无 LIMIT 的单行查询，重复行会让 MyBatis 抛出 TooManyResultsException，涉及 12 处调用（鉴权过滤器、用户服务、个人中心），该账号的登录/鉴权会失败（代码推断，未经访问日志证实）。
- 唯一索引若带着重复数据建立会失败，导致应用启动失败。

## 功能描述

做：

1. 数据清理与唯一索引（已完成）：`user_info_uniportal` 重复行已清理，五张 `user_info_*` 表的 `account_id` 唯一索引已建立。本次不引入 Liquibase 变更。
2. 网关：`saveThreePartUserInfo` 按 `accountId-accountPlatform` 加 Redis 互斥占位（`SET NX EX`），未抢到占位的请求直接返回失败；唯一索引冲突时重新查询，记录已存在则按成功幂等返回。
3. 前端：`PrivacyPolicyDialog` 确定按钮加 loading 防连点。

不做：

- 不新增/修改 Liquibase changelog（数据与索引已人工处理）。
- 不给四张表的 `account_login` 加唯一索引（Gitee/GitCode 用户名可修改且大小写不固定）。
- 不改动其他查询调用方式。

## 验收标准

- [x] 生产五张 `user_info_*` 表按 `account_id` 无重复（已人工清理）。
- [x] 五张表均存在 `account_id` 唯一索引（已人工建立）。
- [ ] 同一账号并发调用保存接口，仅写入一行；未抢到占位的请求返回失败而不是重复写入。
- [ ] 绕过占位直接触发唯一键冲突时，接口按“已存在”返回成功，并清理待保存的 Redis key。
- [ ] 冲突来自其他唯一约束（如 `account_login`）且查不到记录时返回失败。
- [ ] 前端快速双击“确定”只发出一次保存请求。
- [ ] 网关单测覆盖新增分支，改动行覆盖率满足 CI 差异覆盖率门禁（≥60%）。

## 影响范围

| 仓                 | 模块 / 文件                                           | 说明                  |
| ------------------ | ----------------------------------------------------- | --------------------- |
| openlibing-gateway | `RedisHelper`、`UserServiceImpl`、`UserInfoConstants` | 互斥占位 + 幂等兜底   |
| openlibing-web     | `PrivacyPolicyDialog.vue`                             | 防连点                |
| 生产数据           | 五张 `user_info_*` 表                                 | 已清理 + 已建唯一索引 |

## Issue 关联

本次暂不关联业务 Issue（用户决定），PR 将带 `needs-issue` 标签。
