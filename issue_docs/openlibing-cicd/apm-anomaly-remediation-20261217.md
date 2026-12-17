# openlibing-cicd 生产 APM 异常定位与修复（2026-12-17）

## 背景

以 2026-12-17 生产环境 APM 异常统计数据（25 类，最高单日 4320 次）为输入，结合 cicd 最新 master 代码定位每一类异常的根因，完成代码修复与运维项分流。本文档归档本次工作的完整结论，供后续排障与验收参考。

## 定位结论总表

| 次数/天 | 异常                                                        | 根因定性                                                                              | 处置                                                                                                                |
| ------- | ----------------------------------------------------------- | ------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| 4320    | gitcode invitations 403                                     | project 300073 公共账号 PAT 失效                                                      | 运维：已反馈，待 PAT 换新                                                                                           |
| 1857    | WebHookEvent 参数异常                                       | 流水线已删但 GitCode 仓 webhook 残留（knowledge-engine/knowledge-scaffold）           | 运维：webhook 已线下删除；代码防复发见 PR [#736](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/736) |
| 1080    | verify repo webhook 失败                                    | dialing-test 流水线 webhook 仓配置组织名过期（openlibing→openlibing-test 迁移未同步） | 已修正配置                                                                                                          |
| 410     | cross-region task not found                                 | 黄蓝协同回调链路问题                                                                  | 移交黄蓝协同                                                                                                        |
| 402     | SWR 获取镜像 tags 失败                                      | 误推多级仓库名 `atlas-release/mindcluster-test/vc-scheduler`                          | 运维：待仓主删仓                                                                                                    |
| 67+67   | 华为云接口返回非 JSON                                       | 华为云侧瞬时/接口持续异常                                                             | 观察；SDK 层日志降级待 PR [#741](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/741) 上线后决策      |
| 25      | get sig user 失败                                           | sig-user 无 cann/catccos 数据，PR 管理模块功能                                        | 随 PR 管理模块下线                                                                                                  |
| 24      | build job 4404419 分析失败                                  | recordId 只写库不回填内存，null 传 SDK                                                | **[PR #741](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/741)**                                    |
| 18      | 产物 URL 下载失败（invalid-url）                            | 构建日志 URL 后跟空格尾巴                                                             | **[PR #741](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/741)**（空白截断+logId 定位）             |
| 18      | base branch 404                                             | PR 的 base 分支不存在                                                                 | 随 PR 管理模块下线                                                                                                  |
| 11      | build job 4404926 分析失败                                  | obs_urls varchar(2000) 装不下产物 JSON                                                | **[PR #739](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/739)**                                    |
| ≤3      | 各类日志级别不当（405/缺参/删除竞争/重试拒绝/残留详情查询） | 预期行为被记 ERROR                                                                    | **[PR #736](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/736)**                                    |
| 1       | 怪物 URL（多 URL 无分隔拼接）                               | 贪婪正则整段提取日志中相邻的多个 URL                                                  | **[PR #742](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/742)**                                    |
| —       | 其他瞬时/一次性（OBS 抖动、超时等）                         | 无需处理                                                                              | 归档                                                                                                                |

## 代码修复（4 个 PR，均无相互依赖）

| PR                                                                                                                                                                  | 内容                                    | 根因与修法                                                                                                                                                                                                                                       |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| [openlibing-cicd#736](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/736)（[issue #582](https://gitcode.com/openlibing/openlibing-cicd/issues/582)） | 已删流水线事件防护 + 7 处日志降级       | webhook 事件查不到流水线时记 WARN 并按成功返回（防残留 webhook 复发刷错）；业务拒绝/幂等竞争/4xx 客户端误用等预期行为从 ERROR 降 WARN                                                                                                            |
| [openlibing-cicd#739](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/739)（[issue #584](https://gitcode.com/openlibing/openlibing-cicd/issues/584)） | obs_urls 列 varchar(2000)→varchar(4000) | 产物 JSON 长度分布卡在 2000 腰部（生产 1382 条贴墙、日增 11 次失败）；同 2 字节长度前缀区间内扩容走 INPLACE 仅改元数据不锁表，sqlCheck 幂等                                                                                                      |
| [openlibing-cicd#741](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/741)（[issue #586](https://gitcode.com/openlibing/openlibing-cicd/issues/586)） | 产物分析卡死三件套                      | ① recordId 回填内存实体（null 传 SDK 根治）；② 分析异常兜底落 ANALYZE_FAILED 终态（可重试，不再永久卡 ANALYZING——存量 37240 行、日增约 117 行的根源）；③ 产物 URL 空白截断 + 失败日志补 logId（单表反查项目/流水线/执行记录/子任务，零新增查询） |
| [openlibing-cicd#742](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/742)（[issue #587](https://gitcode.com/openlibing/openlibing-cicd/issues/587)） | 日志 URL 提取拼接截断                   | `https?://[^\s]+` 贪婪匹配在日志行多 URL 无空白相邻时整段吃下，拼接串经"查看检查结果"外链与 PR 门禁评论送达用户，前端把 query 中拼接串当 projectId 透传导致接口报错；提取后检测第二个协议头截断取第一个完整 URL                                  |

## 剩余运维项

| 项                                                     | 状态             | 闭环条件                                     |
| ------------------------------------------------------ | ---------------- | -------------------------------------------- |
| invitations 403（project 300073 公共账号 PAT）         | 已反馈运维待回复 | PAT 换新后自愈                               |
| SWR 脏仓 `atlas-release/mindcluster-test/vc-scheduler` | 待联系仓主       | SWR 删仓后下轮同步自动归档本地记录           |
| pipeline_obs_product 存量 37240 行 ANALYZING           | 决定不动         | 新代码上线后不再新增（存量接受"分析中"显示） |

## 上线观察项

1. ANALYZING 日增归零（当前约 117 行/天）
2. WARN `Concatenated urls detected` / `Url contains whitespace` 频率（脏日志真实发生率）
3. logback 将 `com.huaweicloud.sdk` 降 WARN：待 PR [#741](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/741) 合入观察一轮后执行（届时失败由 [ALERT]+状态记录覆盖，不丢监控）
4. 产物 URL"完全非法输出"的插件定位：按 PR [#741](https://gitcode.com/openlibing/openlibing-cicd/merge_requests/741) 增强的 ERROR 日志中 logId 反查
5. 超过 varchar(4000) 的极端产物任务（若有）：以 ANALYZE_FAILED 可见后再评估扩容

## 排障方法备忘（可复用）

- **ANALYZING 卡死状态机**：xxl-job 只捞 INITIALIZED/TOO_MANY_REQUEST 状态行发分析事件；任何漏网异常都会让状态停在 ANALYZING 永不再被扫描——排查产物分析类问题时先查 `status` 分布
- **maskUrl 的 `<invalid-url>` 占位**：日志中 URL 显示为 `<invalid-url>` 表示原始串无法被 `new URL()` 解析（空/含空格/非 URL 文本），不是字面量数据
- **APM 异常次数是聚合口径**：同一 logger+异常类型按天聚合计数，消息中的 ID（如 build job 4404419）只是代表之一，不代表同一对象重复失败
- **MySQL 同类型扩列不锁表**：utf8mb4 下 varchar 在同一长度前缀区间（2 字节）内扩长走 INPLACE 纯元数据变更；跨类型（varchar→TEXT）才需要 COPY 重建表
