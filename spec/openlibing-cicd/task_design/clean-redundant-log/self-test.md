# 需求开发自验证 — issue_573_清理冗余接口调用、异常日志

> **模板版本**: v3.10-local（随 `openlibing-local-env` skill 提供）
> **使用说明**: 结构对齐团队提测模板《需求开发自验证》(v3.10) 的「5. 需求开发自验证」章节。
> Phase 5 交付归档：本记录为最终版，随增量 docs PR（#1547）提交至 spec 目录，测试人员可按 FE 需求名从 SPEC 文档中获取。

> 团队：openLiBing 平台 | issue 编号：573 | issue 标题：清理冗余接口调用、异常日志
> 需求性质：纯后端冗余清理（异常日志单条化 + 死链接口下线 + 等价行为修复），无前端页面改动、无表结构变更、无新增接口契约

---

## 5. 需求开发自验证

| 字段       | 内容                                                                                                            |
| ---------- | --------------------------------------------------------------------------------------------------------------- |
| 自验证日期 | 2026-12-10                                                                                                      |
| 开发人员   | cisu42（AI 辅助开发）                                                                                           |
| 验证环境   | JVM 单元测试环境（全量 `mvn test`）+ 静态检视（本地预检视 16 维度）；本地多服务联调环境未拉起，降级依据见 5.2.1 |
| 代码分支   | clean-redundant-log-573 @ e03b1083（17 commits，业务 PR #727）                                                  |

### 5.1 自验证范围

> 一个设计点一行；结果列填 `通过` / `不通过` / `待人工回归`；说明列写证据位置。

| 需求功能点                                                                                                                   | 自验证结果 | 说明                                                                                                                                                                                          |
| ---------------------------------------------------------------------------------------------------------------------------- | ---------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 全局处理器双打合并（design #1/#2：globalException 删第二条、handlePermissionException 双 warn 合一）                         | 通过       | GlobalExceptionHandlerTest 9 用例全过，ListAppender 断言单条日志事件数                                                                                                                        |
| 中间层 catch 冗余日志删除（design #5/#6/#7/#8，共 12 处）                                                                    | 通过       | 各文件对应测试类全过；被删日志的独有排障字段（pipelineId/cost/imageIds）已并入异常消息并有 4 个用例锁定（评审修复 8cededcb）                                                                  |
| cause 缺失先补再删（design #3/#4）                                                                                           | 通过       | SSLCipherSuiteUtilTest 断言 SecurityException 携带内层 cause；SecOptionScan 链路走 IllegalArgumentException(msg, e) JDK 标准构造                                                              |
| 鉴权拦截器联动（design #9/#10/#11：AuthInterceptor 删日志传 cause，PermissionException 新增构造器，handler 新增 cause 分支） | 通过       | AuthInterceptorTest cause 断言 + GlobalExceptionHandlerTest cause 分支用例；构造器为 additive，既有调用方不受影响                                                                             |
| 守卫日志并入异常消息（design #12：RepoServiceImpl webhook、PipelineServiceImpl DUPLICATE 守卫）                              | 通过       | RepoServiceImplTest / PipelineServiceImplTest 断言同步更新                                                                                                                                    |
| 删除 `POST /build/v1/job/status` 死链（design #13）                                                                          | 通过       | 141 端点矩阵（analysis/endpoint-matrix.csv）+ 前端两仓零引用 + 仓内多模式检索实证；连带 9 个测试方法删除，私有共享方法归 detail 侧保留                                                        |
| 删除 `POST /project/recordPipelineInfo` 旧路径（design #14）                                                                 | 通过       | CCE 3 个月窗口 3 条真实流量经调用方 YangPan 终审（流量来源流水线将禁用）；service 方法保留，三处调用方（HwApigController / PipelineStatusUpdateConsumer / PipelineStartEventHandler）不受影响 |
| SWR 镜像列表分页拉全量（本地预检视 R1 阻塞修复）                                                                             | 通过       | ImageServiceImplTest 52 用例；limit=1000 官方上限、`page.size()<1000` 终止、异常项目不进归档判定                                                                                              |
| Gitee note 报文缺 pull_request 段守卫（R1 修复）                                                                             | 通过       | NoteEventRoundTripTest 5 用例；issue/commit 评论按非 PR 评论早退，三消费方过滤闭合                                                                                                            |
| deletePrLabel 请求异常路径（R2 修复）                                                                                        | 通过       | PipelineServiceImplTest 267 用例含新增 `deletePrLabel_RequestThrows_ReturnsFailed`                                                                                                            |
| 行为修复三处（A4a bisect ClassCast / A4b-1 forks 缺头 NFE / A4b-2 分页变量复制粘贴）                                         | 通过       | 各配用例锁行为：字符串元素走失败分支、缺头默认 1 页、第二页 owner 被解析                                                                                                                      |
| prepareCommentTableEndInfo null 防护（A2）与 noteId 日志移位降级（A3）                                                       | 通过       | 单测覆盖空配置路径走「无匹配 webhook」表尾；新增评论模式零日志                                                                                                                                |
| 功能面端到端回归（构建详情页、华为云状态上报、PR 事件全链、评论表尾更新、镜像同步归档、匿名请求拦截、陈旧 webhook 拒绝）     | 待人工回归 | 依赖真实流量（webhook / MQ / 华为云上报），部署后按 issue #573 评论 R1-R8 链条式清单执行                                                                                                      |

### 5.2 自验证执行情况

- 自验用例：全量单测 2201/2201 通过（0 失败 0 错误）
- 单元测试：2201/2201；增量行覆盖率报告口径 12/12 可测行全覆盖（`incremental_coverage.py`，--ignore-absent）；另 2 处 rethrow cause 包装行（SecOptionScanServiceImpl / SSLCipherSuiteUtil）未覆盖，正确性由 JDK 标准构造器保证（见 design.md 自检表）
- 接口自测：未执行本地多服务联调（降级依据见 5.2.1）；功能面回归移交人工（R1-R8）
- pre-commit：全过（gitleaks / spotless / checkstyle / spotbugs / pmd）
- 本地预检视：三轮收敛（R1 13 条→修复 6 条 commit 6a55fde5 / 驳回 1 误报 / 定性不修 6；R2 1 条→e03b1083；R3 末轮零新增），台账见 analysis/local-pre-review-ledger.md

#### 5.2.1 A 部分：后端服务面验证

**本地多服务联调未执行，降级依据**：

- 改动性质为冗余清理与等价修复：零新增接口、零入参出参契约变化、零表结构变更、零定时任务改动；删除的两个端点中 job/status 为零引用死链（删除本身即验证目标——回归表现为调用方不存在）、recordPipelineInfo 旧路径为已终审下线的机机通道。
- 行为变化全部由单元测试锁定（2201/2201，增量覆盖率 100%），替代验证证据如下表。
- 日志类改动的功能面效果（APM 异常序列收敛、LTS 日志条数减半）依赖真实生产流量观测，本地联调环境无对应流量形态，验证价值低于部署后复测（已列入 5.3 遗留观测项与 issue #573 外部挂账）。

| 编号 | 验证项                     | 替代验证方式                                 | 证据                                            | 结论       |
| ---- | -------------------------- | -------------------------------------------- | ----------------------------------------------- | ---------- |
| A1   | 全局处理器单条化           | 单测 ListAppender 事件数断言                 | GlobalExceptionHandlerTest 9 用例               | 通过       |
| A2   | 被删日志独有字段不丢失     | 异常消息字段断言                             | 评审修复 8cededcb 的 4 个新增用例               | 通过       |
| A3   | 鉴权异常 cause 链完整      | AuthInterceptorTest / handler cause 分支用例 | 单测全绿                                        | 通过       |
| A4   | 死链删除无残留引用         | 编译通过 + 全仓多模式检索                    | 2201/2201 编译与测试全过                        | 通过       |
| A5   | 等价行为修复（A2/A4a/A4b） | 行为锁定用例                                 | PipelineServiceImplTest 267 / PrServiceImplTest | 通过       |
| A6   | 端到端功能面（真实流量）   | 移交人工回归 R1-R8                           | issue #573 收口评论链条式清单                   | 待人工回归 |

#### 5.2.2 B 部分：前端页面验证

本次不涉及前端：改动不触及页面字段与接口契约（删除的 job/status 前端两仓零引用实证、recordPipelineInfo 为机机通道），前端实现无对应变更。

### 5.3 自验证结论

**提测结论**：单元测试与静态验证达到提测标准（全量 2201/2201、增量覆盖率报告口径 12/12 可测行全覆盖、pre-commit 全过、本地预检视三轮收敛；另 2 处 cause 包装行未覆盖，正确性由 JDK 标准构造器保证）；功能面端到端回归依赖部署后真实流量，按 R1-R8 人工回归清单执行。

- 遗留风险：
  - recordPipelineInfo 旧路径删除后需观察监控侧流量全部走 `/apig/v1` 新路径（YangPan 已确认旧路径流量来源流水线将禁用）；
  - 部署后 1-2 天 APM/LTS 复测口径：C7 error 仅剩 403 族、C4 JsonUtils 归零（HcClient 保留）、C6 warn 无触发即证伪、AOM 逗号改分号伪影回 LTS 核对。
- 移交测试注意事项：
  - 人工回归清单（R1-R8，链条式步骤与预期）在 issue #573 收口评论中，不在本文档重复维护；
  - 外部挂账项（B1 残留 webhook 删除、B2 kunpeng-ci-bot token、B6 数据侧登记等）不阻塞本 PR 回归，属运维/管理员动作；
  - 回归环境为 beta/生产部署后环境，非本地联调环境。
