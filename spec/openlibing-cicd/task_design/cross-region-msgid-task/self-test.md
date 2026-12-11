# 黄蓝协同安全问题修复 — 本地联调测试报告

- 需求：黄蓝协同安全问题修复（Issue #574）
- 分支 / 提交：`fix-cross-region-msgid-task` @ `490f3ca29`（已 rebase 到 `upstream/master@fc617721e`）
- 业务 PR：https://gitcode.com/openlibing/openlibing-cicd/merge_requests/728
- 测试时间：2026-12-10 ~ 2026-12-11
- 测试人：黄蓝协同修复（AI 辅助）

## 1. 环境说明

| 组件          | 配置                                 | 备注                                                         |
| ------------- | ------------------------------------ | ------------------------------------------------------------ |
| 应用          | `https://127.0.0.1:8077`（自签证书） | Spring profile `local`，IDEA 启动                            |
| 数据库        | BETA `10.0.0.91:3306/openlibing`     | 密码由 `security.part1` + `keys/` 三段密钥 + `rootSalt` 解密 |
| Redis         | `10.0.0.91:6379`（库 1）             | 限流与 webhook 重放防护依赖                                  |
| MQS           | **本地 stub** `127.0.0.1:18080`      | 真实 `apigw-cn-south.huawei.com` 本机无内网 DNS              |
| xxl-job admin | 未连接（指向死地址）                 | 通过 executor 内嵌端口 `10000` 直接触发                      |
| Nacos         | config / discovery 均关闭            | 配置全部来自 `repos/application/*.properties`                |

## 2. 测试流程总览

```
链路 A（原版 webhook，v1）
  GitCode 平台 → POST /apig/webhook/gitcode/pipeline/cross-region
    ├─ 签名校验（HMAC-SHA256 + 重放防护）
    ├─ MR open 事件 → 下发 MQS
    └─ 标签事件（SC-xxx）→ 推进旧表 yellow_region_pipeline

链路 B（新版插件，v2）
  actions 插件 → POST /cross-region/pr-sync/trigger      （落新表，返回 msgId）
    黄区构建 → PUT /cross-region/pipeline-status         （按 msgId 回写状态）
    actions 插件 → POST /cross-region/pipelineInfo       （按 msgId 或 PR 轮询）

链路 C（定时任务）
  xxl-job executor /trigger → cleanPrSyncTaskHandler     （保留期清理）
```

## 3. 链路 A：原版 webhook 接口测试

### A-1 MR open 事件（合法签名）

- 接口：`POST /apig/webhook/gitcode/pipeline/cross-region`
- 请求头：`X-GitCode-Signature-256: sha256=<hex HMAC-SHA256(body, 解密后的 sign-secret)>`
- 请求体（节选）：

```json
{
  "object_kind": "merge_request",
  "project": {
    "namespace": "openlibing-test",
    "name": "test0831",
    "git_http_url": "https://gitcode.com/openlibing-test/test0831.git"
  },
  "object_attributes": {
    "id": 900103,
    "action": "open",
    "title": "e2e v1 retest",
    "iid": 103,
    "source_branch": "feat-retest",
    "target_branch": "master",
    "url": "https://gitcode.com/openlibing-test/test0831/pull/103"
  },
  "merge_request": { "id": 900103, "iid": 103, "title": "e2e v1 retest" },
  "user": { "name": "e2e", "username": "e2e" }
}
```

- 响应：

```json
{
  "code": 200,
  "msg": "success",
  "data": { "msgId": "local-1796906525510", "sendStatus": "SEND_OK" }
}
```

- 结论：✅ 通过。MQS 已下发（stub 返回 SEND_OK）。

### A-2 缺少签名头

- 请求：同上，不带 `X-GitCode-Signature-256`
- 响应：`{"code":500,"msg":"gitcode webhook校验失败","data":null}`
- 结论：✅ 拒绝

### A-3 错误签名

- 请求头：`X-GitCode-Signature-256: sha256=deadbeef`
- 响应：`{"code":500,"msg":"gitcode webhook校验失败","data":null}`
- 结论：✅ 拒绝

### A-4 重放防护

| 场景                           | 行为                                                              |
| ------------------------------ | ----------------------------------------------------------------- |
| 同一 body 在 30 秒宽限期内重放 | 放行（平台投递失败重试语义），响应 `{"code":200,"msg":"success"}` |
| 同一 body 超过 30 秒宽限期重放 | 拒绝，响应 `{"code":500,"msg":"gitcode webhook校验失败"}`         |

- 结论：✅ 与设计一致（`webhook.replay.retry-grace-seconds=30`）

### A-5 标签事件（旧链路状态推进）

- 接口：同上
- 请求体关键字段：

```json
{
  "object_kind": "merge_request",
  "object_attributes": {
    "id": 9439334,
    "action": "update",
    "update_reason": "update label",
    "iid": 40
  },
  "changes": {
    "labels": {
      "previous": [{ "title": "SC-RUNNING" }],
      "current": [{ "title": "SC-FAIL" }]
    }
  }
}
```

- 响应：`{"code":200,"msg":"success","data":null}`
- 数据库校验（`yellow_region_pipeline`，id=13303）：

| 字段        | 执行前  | 执行后                 |
| ----------- | ------- | ---------------------- |
| status      | success | **failure**            |
| fail_reason | NULL    | 流水线任务返回结果失败 |

- 结论：✅ 旧链路标签驱动状态推进正常

## 4. 链路 B：新版接口测试

### B-1 触发（首次）

- 接口：`POST /cross-region/pr-sync/trigger`
- 请求参数：

```json
{
  "platform": "gitcode",
  "orgName": "openlibing-test",
  "repoName": "test0831",
  "prNumber": 507,
  "prId": 32000507,
  "triggerEvent": "comment",
  "commitId": "new-507-a",
  "account": "e2e",
  "sourceBranch": "feat-e2e-v2",
  "targetBranch": "master"
}
```

- 响应：

```json
{
  "code": 200,
  "msg": "success",
  "data": { "msgId": "local-1796961029863", "sendStatus": "SEND_OK" }
}
```

- 数据库：新增 1 行，`status=start`，`build_status/mr_status/end_time` 均为 NULL
- 结论：✅ 通过

### B-2 幂等（同 event + commitId 重复触发）

- 请求：与 B-1 完全相同
- 响应：`{"code":200,"data":{"msgId":"local-1796961029863","sendStatus":"SEND_OK"}}`（**同一个 msgId**）
- 数据库：未新增行
- 结论：✅ 幂等命中

### B-3 同 PR 不同 commitId

- 请求：`commitId` 改为 `new-507-b`
- 响应：返回**新的** msgId（`local-…` 与 B-1 不同）
- 数据库：新增 1 行
- 结论：✅ 新提交不被去重吞掉

### B-4 状态字段缺失（新增校验）

| 场景                    | 请求体                                         | 响应                                                                |
| ----------------------- | ---------------------------------------------- | ------------------------------------------------------------------- |
| 缺 `mrStatus`           | `{"msgId":"…","buildProjectStatus":"FAILURE"}` | `{"code":500,"msg":"mrStatus is required"}`                         |
| 缺 `buildProjectStatus` | `{"msgId":"…","mrStatus":"SUCCESS"}`           | `{"code":500,"msg":"buildProjectStatus is required"}`               |
| 两侧都缺                | `{"msgId":"…"}`                                | `{"code":500,"msg":"buildProjectStatus and mrStatus are required"}` |

- 数据库：三种情况记录均不变
- 结论：✅ 缺失即拒绝，让黄区重试/修正

### B-5 缺 msgId

- 请求：`{"buildProjectStatus":"SUCCESS","mrStatus":"SUCCESS"}`
- 响应：`{"code":500,"msg":"msgId is required"}`
- 结论：✅ 拒绝

### B-6 正常回调 SUCCESS

- 接口：`PUT /cross-region/pipeline-status`
- 请求参数：

```json
{
  "msgId": "local-1796961029863",
  "buildProjectStatus": "SUCCESS",
  "mrStatus": "SUCCESS",
  "mrLink": "https://gitcode.com/openlibing-test/test0831/pull/507",
  "extension": { "a": 1 }
}
```

- 响应（节选）：

```json
{
  "code": 200,
  "msg": "success",
  "data": {
    "id": 21,
    "status": "success",
    "pipelineStatus": "SUCCESS",
    "endTime": "2026-12-11 11:50:31",
    "extension": "{\"a\":1}",
    "msgId": "local-1796961029863"
  }
}
```

- 数据库：`status=success`、`mr_status=SUCCESS`、`mr_url` 已写入、`extension={"a": 1}`
- 结论：✅ 状态迁移与元数据落库正确

### B-7 查询（带 msgId）

- 接口：`POST /cross-region/pipelineInfo`
- 请求：`{"platform":"gitcode","owner":"openlibing-test","repo":"test0831","prNumber":507,"msgId":"local-1796961029863"}`
- 响应：

```json
{
  "code": 200,
  "data": {
    "status": "success",
    "pipelineStatus": "SUCCESS",
    "targetMrUrl": "https://gitcode.com/openlibing-test/test0831/pull/507",
    "startTime": "2026-12-11 11:50:30",
    "endTime": "2026-12-11 11:50:31",
    "duration": "1s",
    "extension": { "a": 1 }
  }
}
```

- 结论：✅ 唯一键命中

### B-8 查询（不带 msgId，兼容旧插件）

- 请求：`{"platform":"gitcode","owner":"openlibing-test","repo":"test0831","prNumber":507}`
- 响应：同上（按 PR 取最新一条）
- 结论：✅ 兼容路径正常

### B-9 首轮回调 `WAIT_START`（目标状态无合法前驱）+ mrLink

- 请求：`{"msgId":"…","buildProjectStatus":"WAIT_START","mrStatus":"WAIT_START","mrLink":"https://…/pull/508"}`
- 响应：`{"code":200,"data":{"status":"start",…}}`
- 数据库：

| 字段   | 值                                                                |
| ------ | ----------------------------------------------------------------- |
| status | `start`（保持）                                                   |
| mr_url | `https://gitcode.com/openlibing-test/test0831/pull/508` ✅ 已落库 |

- 结论：✅ 状态不推进，但链接不丢失

### B-10 未知状态值 + 只带 extension

- 请求：`{"msgId":"…","buildProjectStatus":"WEIRD_STATE","mrStatus":"WEIRD_STATE","extension":{"x":9}}`
- 响应：`{"code":200,"data":{"status":"start",…}}`
- 数据库：

| 字段      | 执行前       | 执行后                            |
| --------- | ------------ | --------------------------------- |
| status    | start        | start（不推进）                   |
| mr_url    | `…/pull/508` | **保持 `…/pull/508`**（未被回退） |
| extension | NULL         | `{"x": 9}`                        |

- 结论：✅ fail-soft 生效，且元数据补丁不覆盖未变更列

### B-11 `merge` 事件

- 请求：`{"platform":"gitcode","orgName":"openlibing-test","repoName":"test0831","prNumber":509,"prId":32000509,"triggerEvent":"merge","account":"e2e"}`
- 响应：`{"code":200,"data":{"msgId":"local-…","sendStatus":"SEND_OK"}}`
- 查询响应：

```json
{
  "code": 200,
  "data": {
    "status": "cancel",
    "pipelineStatus": null,
    "startTime": "2026-12-11 11:50:43",
    "endTime": "2026-12-11 11:50:43",
    "failReason": "merge 事件不产生门禁结论",
    "duration": "0s",
    "extension": null
  }
}
```

- 结论：✅ 落库即终态，不再豁免幂等与限流

### B-12 重复回调（终态不可逆）

- 对 B-6 的记录再回调 `FAILURE/FAILURE`
- 响应：`{"code":200,"data":{"status":"success",…}}`（保持 success）
- 结论：✅ 白名单 CAS 生效

### B-13 状态机 `running → success → 回退 running`

| 步骤 | 回调                          | 结果 status           |
| ---- | ----------------------------- | --------------------- |
| 1    | `RUNNING/RUNNING`             | `running`             |
| 2    | `SUCCESS/SUCCESS`             | `success`             |
| 3    | `RUNNING/RUNNING`（回退尝试） | `success`（拒绝回退） |

- 结论：✅ 与状态机定义一致

## 5. 链路 C：定时任务测试

- 触发方式（admin 不可用时的替代路径）：

```
POST http://127.0.0.1:10000/trigger
Headers: XXL-JOB-ACCESS-TOKEN: <accessToken 明文>
         XXL-JOB-APPNAME: openlibing-cicd-executor
Body:    TriggerParam{"jobId":1001,"executorHandler":"cleanPrSyncTaskHandler","glueType":"BEAN",...}
```

- 触发响应：`{"code":200,"msg":"Success"}`

### C-1 保留期删除

| 数据             | start_time             | 执行前 | 执行后        |
| ---------------- | ---------------------- | ------ | ------------- |
| `job-retest-old` | 2026-11-01（超 30 天） | 存在   | **已删除** ✅ |
| `job-retest-new` | 2026-12-11（当天）     | 存在   | 保留 ✅       |

- 结论：✅ 按 `start_time` 无状态删除（含 `start` 非终态记录）

### C-2 执行摘要写入 xxl-job 调度日志

文件：`/opt/app/openlibing/logs/2026-12-11/1001.log`

```
xxl-job job execute start ---- Param:
deleted=1, batches=1, batchSize=1000, retentionDays=30,
cutoff=2026-11-11T11:50:54.255277600, capped=false
xxl-job job execute end(finish) ---- Result: handleCode=200, handleMsg = null
```

- 结论：✅ admin 任务日志可直接看到删除量、批数、截止时间与是否触顶

## 6. 数据库验证

| 项                 | 结果                                                                                                                         |
| ------------------ | ---------------------------------------------------------------------------------------------------------------------------- |
| `uk_msg_id` 唯一性 | 20 行 / 20 个唯一 `msg_id` / 0 个 NULL ✅                                                                                    |
| 索引               | `PRIMARY(id)`、`uk_msg_id(msg_id)`、`idx_pr(platform,org_name,repo_name,pr_number,id)` ✅                                    |
| 引擎与字符集       | `InnoDB` / `utf8mb4_0900_ai_ci` ✅                                                                                           |
| 中文写入完整性     | `fail_reason` char_length=15 / 33 bytes（`merge 事件不产生门禁结论`）✅                                                      |
| v2 不写旧表        | PR 507–509 在 `yellow_region_pipeline` 0 行 ✅                                                                               |
| v1 不写新表        | PR 40 在 `cross_region_pr_sync_task` 0 行 ✅                                                                                 |
| 时区一致性         | DB `now()` 为 UTC（比本地慢 8h），应用统一用 JVM 本地时间写 `start_time` 与算 cutoff，两者同源；**不要用 DB `now()` 写该列** |

典型数据（`cross_region_pr_sync_task`）：

| id  | pr_number | trigger_event | status  | mr_status | mr_url     | extension  |
| --- | --------- | ------------- | ------- | --------- | ---------- | ---------- |
| 21  | 507       | comment       | success | SUCCESS   | …/pull/507 | `{"a": 1}` |
| 22  | 508       | comment       | start   | NULL      | …/pull/508 | `{"x": 9}` |
| 23  | 509       | merge         | cancel  | NULL      | NULL       | NULL       |

## 7. 质量闸门结果

| 项                                     | 结果                                        |
| -------------------------------------- | ------------------------------------------- |
| 全量单元测试                           | 2302 个通过，0 失败（1 个既存 `@Disabled`） |
| 增量行覆盖率                           | 94.88%（315/332）                           |
| spotless / checkstyle / pmd / spotbugs | 全部 PASS                                   |
| 本地预检视                             | 4 轮收敛，末轮零新增阻塞/重要意见           |

## 8. 未覆盖项与已知限制

| 项               | 说明                                                                                  |
| ---------------- | ------------------------------------------------------------------------------------- |
| 真实 MQS         | 本机无内网 DNS（`apigw-cn-south.huawei.com` 不可解析），使用本地 stub，黄区未真实参与 |
| 黄区真实构建     | 未跑通端到端，黄区回调为手工模拟                                                      |
| 插件侧行为       | `pr-sync-action` 尚未识别 `cancel` 终态、轮询未携带 `msgId`（下一轮改造）             |
| APIG 授权        | `/cross-region/pipeline-status` 是否仅授权黄区身份，需环境侧确认（H-0005 的真实防线） |
| 定时任务调度频率 | 配在 xxl-job 后台，本机不可见；建议日级或小时级，避免"每轮过期行很少 → 每轮全扫"      |

## 9. 复现方式

```powershell
# 1. 造过期数据
insert into cross_region_pr_sync_task (msg_id, platform, org_name, repo_name, pr_number,
  trigger_event, status, start_time)
values ('job-retest-old','gitcode','openlibing-test','test0831',520,'comment','start','2026-11-01 10:00:00');

# 2. 触发接口
POST https://127.0.0.1:8077/cross-region/pr-sync/trigger
body: {"platform":"gitcode","orgName":"openlibing-test","repoName":"test0831",
       "prNumber":520,"prId":32000520,"triggerEvent":"comment","commitId":"x","account":"e2e"}

# 3. 黄区回写
PUT https://127.0.0.1:8077/cross-region/pipeline-status
body: {"msgId":"<上一步返回>","buildProjectStatus":"SUCCESS","mrStatus":"SUCCESS"}

# 4. 轮询
POST https://127.0.0.1:8077/cross-region/pipelineInfo
body: {"platform":"gitcode","owner":"openlibing-test","repo":"test0831","prNumber":520,"msgId":"<msgId>"}

# 5. 触发清理任务
POST http://127.0.0.1:10000/trigger
Headers: XXL-JOB-ACCESS-TOKEN / XXL-JOB-APPNAME
body: {"jobId":1001,"executorHandler":"cleanPrSyncTaskHandler","glueType":"BEAN",...}
```
