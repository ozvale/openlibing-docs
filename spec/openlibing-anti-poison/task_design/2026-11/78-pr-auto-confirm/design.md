# PR 评论触发机器人自动确认 — 技术设计

## 方案概述

新增独立机机接口 `POST /open/review/auto-confirm`，控制器只做参数校验与异常转换，业务编排放到新增的 `AutoConfirmService`，底层复用 `ScanResultDetailOperation` / `ShieldResultDetailOperation` 的既有读写方法。

流程 = 参数与 URL 安全校验 → 定位最近完成扫描 → 评论反查 → 关键词门禁 → committer 门禁 → 批量提审 → 批量批复。

## 接口契约

```http
POST /open/review/auto-confirm
Content-Type: application/json

{
  "prUrl": "https://gitcode.com/owner/repo/pull/123",
  "commentId": "12345678"
}
```

成功：

```json
{
  "code": "0",
  "message": "success",
  "data": {
    "scanId": "68f0...",
    "total": 12,
    "confirmed": 9,
    "remaining": 3
  }
}
```

失败统一走仓内既有的 `MultiResponse` / 业务错误码风格，不抛裸异常：

| 场景                                                | 返回                                |
| --------------------------------------------------- | ----------------------------------- |
| `prUrl` / `commentId` 为空                          | 参数错误                            |
| `prUrl` 非法（非白名单平台 / 字符集 / PR 号非数字） | 参数错误                            |
| 无扫描记录                                          | 业务失败「未找到该 PR 的扫描记录」  |
| `commentId` 不属于该 PR                             | 403                                 |
| 评论内容不含关键词                                  | 403                                 |
| 评论人非 committer                                  | 403                                 |
| 机器人账号未配置                                    | 业务失败（配置错误，记 ERROR 日志） |
| 无待确认问题                                        | 成功，`total = 0`                   |

`total` = 本次扫描的问题总数，`confirmed` = 本次从 0 变为 2 的数量，`remaining` = 结束后仍非 2 的数量。

## 门禁顺序（不可调整）

顺序即安全边界，先做便宜的本地校验，再做外部调用：

1. **参数非空**：`prUrl`、`commentId` 均非空白。
2. **prUrl 归一化 + 白名单**（防 SSRF）：
   - 复用 `PoisonPRController` 既有校验口径：平台域名白名单、owner/repo 字符集、PR 号纯数字；
   - 归一化规则：去掉末尾 `/`、去掉 `.git` 后缀，保留 `scheme://host/owner/repo/pull/{n}` 结构；
   - 任何不通过直接返回参数错误，**不发起外部请求**。
3. **定位最近扫描**：`poison_pr_task` 中 `pr_url` 忽略大小写精确匹配 `execution_status = 2`，按 `create_time` 倒序取第一条。
4. **评论反查**：按任务的 `projectId` 取项目公共账号 token（沿用 `PoisonPRServiceImpl.getGitcodeOrGiteePrInfo` 的取 token 方式），调 `{v5}/repos/{owner}/{repo}/pulls/{n}/comments?page=&per_page=100`，最多 10 页；命中 `commentId` 才算归属该 PR，取 `user.login` 与 `body`。
5. **关键词门禁**：`body` 含 `anti-poison-review-pass`（配置项，默认值即此）。
6. **committer 门禁**：`commentLogin` 是否为该仓 committer。由 `task.projectId` + `task.repoId` 反查 `productId`，调 framework `/select/get-committer`，`gitcodeName` 精确匹配；异常一律 403。
7. **批量提审**：该 `scanId` 下 `status = "0"` 的明细 → `status = "1"`，写 `Revision`（申请人 = `anti.poison.robot.apply.account`）并落 `shield_pr_result_detail`。
8. **批量批复**：以 `anti.poison.robot.audit.account` 身份 → `status = "2"`，`reviewerStatus = "2"`，写 `auditResult` / `auditOpinion` / `auditDate`，并更新任务 `solveCount` / `issueCount`。

## 涉及文件

| 文件                                                  | 操作 | 说明                                                                                                                                        |
| ----------------------------------------------------- | ---- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| `business/controller/OpenReviewController.java`       | 新增 | `@RestController @RequestMapping("/open/review")`，仅 `POST /auto-confirm`，无应用内鉴权（与 `PoisonVersionOpenController` 一致，机机接口） |
| `business/dto/open/AutoConfirmPo.java`                | 新增 | `prUrl`、`commentId`                                                                                                                        |
| `business/vo/open/AutoConfirmResultVo.java`           | 新增 | `scanId`、`total`、`confirmed`、`remaining`                                                                                                 |
| `business/service/AutoConfirmService.java`            | 新增 | 接口，`autoConfirm(AutoConfirmPo)`                                                                                                          |
| `business/service/impl/AutoConfirmServiceImpl.java`   | 新增 | 门禁编排 + 提审/批复                                                                                                                        |
| `business/service/OpenlibingFrameworkClient.java`     | 修改 | 新增 `@PostMapping("/select/get-committer")`                                                                                                |
| `business/vo/permission/QueryCommitterInputDto.java`  | 新增 | `userId`、`projectId`、`repoId`、`productId`                                                                                                |
| `business/vo/permission/CommitterUserInfoDto.java`    | 新增 | `userId`、`userName`、`gitcodeName`、`giteeName`                                                                                            |
| `business/operation/PoisonTaskOperation.java`         | 修改 | 新增 `queryLatestFinishedTaskByPrUrl(String prUrl)`                                                                                         |
| `business/operation/ScanResultDetailOperation.java`   | 修改 | 新增 `getPRScanResultByScanIdAndStatus(String scanId, String status)`                                                                       |
| `business/operation/ShieldResultDetailOperation.java` | 修改 | 新增按详情 ID 列表批量批复的方法（若现有方法仅支持单条）                                                                                    |
| `common/util/PlatformCommentUtil.java`                | 新增 | 评论分页反查，等价 sca 同名类；含 URL 校验、最大页数保护                                                                                    |
| `business/enmu/CollectionTableName.java`              | 不改 | 复用现有集合常量                                                                                                                            |

## 安全设计

| 威胁                                   | 控制                                                                                                                                    |
| -------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| 伪造身份调用                           | **不接受调用方传入的用户身份**，评论人一律由平台 API 反查                                                                               |
| 伪造 `commentId`（跨 PR 引用他人评论） | `commentId` 必须在「该 PR 的评论列表」中命中才采信，不调单条评论接口（单条接口不返回归属）                                              |
| SSRF / 内网探测                        | prUrl 走平台白名单 + 字符集 + PR 号数字校验，HTTP 客户端禁重定向                                                                        |
| 越权确认（非 committer 触发）          | framework `get-committer` 精确匹配 `gitcodeName`，异常按 403 处理                                                                       |
| 误触发关键词（PR 正文/描述含关键词）   | 只读 PR **评论**列表，不读描述；关键词需门禁前置全部通过才生效                                                                          |
| 凭证泄露                               | 机器人账号从配置中心读取（`security.part1` 解密），日志脱敏，不打印 token                                                               |
| 自提自批绕过审批                       | 仅限本机机接口内部：申请人 = `robot.apply.account`，审核人 = `robot.audit.account`，两账号职责隔离；页面端仍保留「审核人 ≠ 申请人」校验 |
| 重复调用                               | 已是 1/2 的明细不再处理，接口幂等                                                                                                       |
| 评论分页拉取过多                       | 最多 10 页（1000 条），超出直接 403                                                                                                     |

## 关键决策

1. **不复用 `poisonPRApply` / `problemPRAudit`**：前者按 `detailsId` 单条操作且带「审核人 ≠ 申请人」校验，语义与本需求相反。改为在 operation 层新增批量方法，service 层独立编排。
2. **不复用 sca 的全局 token**：anti-poison 既有做法是按 `projectId` 查项目公共账号 token，保持一致，避免引入跨仓全局凭证。
3. **新增独立 `PlatformCommentUtil`**：sca 的实现依赖其自身的 `PlatformUtil` / `repoId` 体系，直接复制会带入不兼容依赖，按 anti-poison 的 mapper 与配置重写。
4. **注入 `MongoTemplate`（`poisonMongoTemplate`）**：仓内既有 operation 全部走 `MongoTemplate`，无 MongoRepository，保持一致。
5. **配置项命名**：`anti.poison.robot.apply.account` / `anti.poison.robot.audit.account`、`anti.poison.auto.confirm.keyword`（默认 `anti-poison-review-pass`）。

## 风险与缓解

| 风险                                          | 缓解                                                               |
| --------------------------------------------- | ------------------------------------------------------------------ |
| 机器人账号在平台未注册，提审时查不到用户      | 启动/首次调用时校验账号可查，缺失则返回明确配置错误并记 ERROR 日志 |
| `create_time` 为 String，倒序依赖字典序正确性 | 沿用 `queryPRByPrNum` 的既有排序口径，不引入新格式假设             |
| 一次扫描问题量很大，批量写库耗时              | 分批（每批 200）提交，接口整体异步风险不在本期解决                 |
| `pr_url` 历史数据格式不一致                   | 归一化后做忽略大小写匹配，并对常见变体（尾斜杠、`.git`）做兼容     |

## 跨仓影响

- `openlibing-framework`：只新增调用方，其 `/select/get-committer` 已存在，无需改动
- `openlibing-sca`：只读参考，无改动
- 前端：无改动
