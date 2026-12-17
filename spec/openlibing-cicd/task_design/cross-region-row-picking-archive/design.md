# cross-region-row-picking — 设计说明

## 1. 方案设计

### 背景

黄蓝协同链路（`CrossRegionServiceImpl`）在多处对同坐标（org/repo/PR 或 org/repo）的 `repo_info` / `gitee_pr_info` 记录做单行假设：

- `getRepoAccessToken`：反查得到多行时，若 token 不一致则整体判定为「凭据分歧」并按 #541 安全整改 fail-closed——拒绝仓库级与项目级 token，直接落到全局公共账号；
- `isAutoTriggerEnabled`：同样以「多行取值必须一致」为前提，分歧时不触发 compile 评论；
- `PrController` 两处内部用户判定、`PrServiceImpl#getRepo`、`CrossRegionServiceImpl#updatePrLinkUrl` 仍使用 `selectOne`，多行时抛 `TooManyResultsException`；
- `getPullByNumber` 未判 HTTP 状态码，平台 4xx/5xx 的错误体被当作 JSON 解析成字段全空的 DTO，随后 `Integer.parseInt(getId())` 抛 `NumberFormatException`。

线上表现：有权限的仓被逼到全局公共账号导致 401/403；`TooManyResultsException` 让请求 500；平台错误页触发 NFE。

### 方案

**1）确定性择优替代 fail-closed**

- 反查结果先过滤「不可用行」：`is_deleted=1`、`status=not_exist` 不参与；
- 排序：`status=normal` 优先 → `update_at` 降序（null 排最后）→ `projectId` → `repoId`，结果不随 DB 行序漂移；
- 凭据：在该顺序上取第一个「可用 token」行（`token_status` 仅排除 `invalid`，`unsupported` 的 Gitee 令牌照常使用），避免某行 token 轮换失败就把整仓降级；
- 无可用行时回退：项目公共账号 → 全局公共账号；回退锚点优先候选集首行，全部行不可用（已删除 / not_exist）时退回原始反查首行；
- 分歧可观测：`autoTrigger` 与 `accessToken` 各自做一次一致性检测，不一致时打 WARN，只输出 `projectId` 与 token 指纹（SHA-256 前 8 位），不落明文。

**2）autoTrigger 与凭据共用候选集**

两者共享同一候选集与排序，但各自跳过不满足条件的行（凭据跳过无效 token 行、门控跳过未配置行），因此同一坐标下可能落在不同行——各取最优，不构成选行口径冲突。

**3）同坐标多行查询确定性取首行**

4 处 `selectOne` 改为 `selectList` + 确定性排序取首行；门户用户多行且 `internal_user` 不一致时按「非内部用户」保守拒绝。

**4）平台响应与主键防御**

`getPullByNumber` 改 try-with-resources 并先判 `isOk()`；新增 `parsePullId`；`head/base` 为空时按空分支写入（`sourceBranch` / `targetBranch` 置 null，仍正常 insert/update）；`sendMqsMessage` 仅在响应为空（空串 / null）时兜成 `sendStatus=PARSE_FAILED` 的非空 DTO；非 JSON 响应体当前未在 `sendMqsMessage` 内捕获，JSON 解析异常继续向上抛出（待业务侧补兜底）。

## 2. 实现逻辑设计

| 步骤     | 入口                                                         | 行为                                                   |
| -------- | ------------------------------------------------------------ | ------------------------------------------------------ |
| 反查     | `queryRepoRows(url)`                                         | `resolveByUrl` 兼容快慢路径，空 url 返回空列表         |
| 过滤排序 | `activeRows(rows)`                                           | 过滤 deleted / not_exist；按 4 键排序；顺带打分歧 WARN |
| 取凭据   | `resolveRepoAccessToken(rawRows, url)`                       | 首个可用 token → 项目账号 → 全局账号                   |
| 取门控   | `isAutoTriggerEnabled(candidates)`                           | 首个非空 autoTrigger == "1"                            |
| 多行查询 | `PrController` / `PrServiceImpl#getRepo` / `updatePrLinkUrl` | `orderByAsc` + 取首行                                  |
| 平台拉取 | `getPullByNumber`                                            | 非 2xx 记 WARN 并返回 null；`parsePullId` 兜底非法主键 |

## 3. 类设计

- `CrossRegionServiceImpl`：新增 `queryRepoRows` / `activeRows` / `isActiveRepoRow` / `hasUsableToken` / `resolveRepoAccessToken` / `hasValueConflict` / `tokenFingerprint`；`isAutoTriggerEnabled` 签名改为接收候选集；移除失效的 `pickConsistentValue` / `firstNonBlank`。
- `RepoInfoEntity`：补只读字段 `updateAt` / `status` / `tokenStatus` / `isDeleted`（MyBatis-Plus 自动映射）。
- `PrController`：抽 `queryInternalUser(userId)` 复用内部用户判定。
- `PrServiceImpl#getRepo`：改为 `selectList` + URL 形态防御。

## 4. 数据模型设计

无 DDL 变更。依赖 `repo_info` 既有列：`update_at`、`status`、`token_status`、`is_deleted`（framework / coderepo 侧 changelog 已提供，BETA `information_schema` 实测存在）。

## 5. 性能设计

- 凭据在一次事件内只解析一次（原实现 MQS 消息与标签请求各解析一次）；
- 坐标反查下沉到真正需要的分支，note/close 等提前退出的事件不再多打 SQL；
- 排序只作用于 ≤2 行的候选集，无额外开销。

## 6. API 接口设计

无接口路径 / 入参 / 出参变更。行为变化仅限：

- 同坐标多行时的选行口径；
- 凭据分歧由 fail-closed 改为择优 + WARN；
- 门户用户多行不一致时返回空结果（原为 500）。

## 7. 安全设计

- 告警不落明文：只输出 token 的 SHA-256 前 8 位指纹；
- 鉴权判定方向为「拒绝」（多行不一致按非内部用户处理）；
- 凭据分歧处置由 #541 的 fail-closed 改为确定性择优：**收益**是有权限仓不再被迫整体降级到全局公共账号，减少 401/403；**代价**是放弃了 #541 的 fail-closed 控制，且择优键（`status` → `update_at` → `projectId` → `repoId`）与租户归属无关，同坐标多行时仍可能命中他项目凭据，「用错账号」的概率可能上升而非下降；
- 上述风险作为本次改动引入的残余风险登记：以 WARN + `projectId` + token 指纹留痕；根治需数据侧去重并加唯一约束（`repo_info` / `gitee_pr_info`），或候选集按 tenant 过滤（见 `archive.md`「遗留与后续」第 1 条，上线评审时应确认处置门槛）。
