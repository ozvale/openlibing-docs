# EDEVOPS 设计文档 — fix-product-rename-guard

## 需求名称

修复空 packageId 查询异常并加固改名门禁等系列异常处理

## 需求背景

openlibing-sbom 生产环境暴露 7 类运行时异常：漏洞查询空 packageId 抛 IAE/NPE（生产堆栈）、制品改名与在途任务数据失配、batch create\* 事务 PG 40001 序列化冲突、quartz 撞锁回滚污染外层事务、VCS 外部服务抖动中断主流程、UVP 单条严重度解析失败整批中断、SPDX 许可证列表在线拉取 I/O 告警。本次以一次交付完成全部加固：将外部输入异常/并发竞争/外部服务抖动从"中断主流程的 5xx 异常"降级为"可观测的空结果或显式业务拒绝"；同时下线 SbomController 中 6 个无调用方的冗余入口（querySbomPackageList / querySbomPackages / exportSbomFile / exportSbom / exportPackageSbom / exportAllPackageSbom），收敛攻击面与维护成本。

## 领域模型

| 实体/概念                                     | 说明                                             | 本次变化                                                                 |
| --------------------------------------------- | ------------------------------------------------ | ------------------------------------------------------------------------ |
| Product                                       | SBOM 产品（名称唯一），改名续跑发生在 addProduct | 无 schema 变化；新增改名门禁行为约束                                     |
| RawSbom                                       | 解析任务记录（taskStatus 状态机）                | 无 schema 变化；新增悲观锁 + 状态投影查询                                |
| RawSbomStatusRef                              | raw_sbom 状态校验投影（id + taskStatus）         | 新增查询投影接口（非实体，不落表）                                       |
| QuartzLock                                    | quartz 分布式锁（lock_name 主键）                | 无 schema 变化；acquireLock 改为单语句原子 upsert（受影响行数 0/1 判定） |
| VulScore                                      | 漏洞评分（scoringSystem/score/vector/severity）  | 无 schema 变化；持久化改为逐条容错                                       |
| PublishSbomResponse / queryVulnerability 出参 | 对外契约                                         | 结构零变化；异常路径行为变化（见下）                                     |

## 数据流与契约变化

```
queryVulnerability（HTTP，前端调用）：
  packageId 空串/空白：IllegalArgumentException(500) / NPE
    → 归一 null，正常返回该产品全部漏洞（200，"不传包=查整个产品"语义）

addProduct（HTTP/APIG）：
  同社区同 attr 新名重复上报 + 存在非安全状态 raw_sbom：
    改名（在途任务 findByName 落空失败）→ AddProductException 显式拒绝（可重试）
  安全状态定义：全部 raw_sbom ∈ {WAIT, FINISH, FAILED_FINISH}（null 视为安全）

batch create*（内部）：SERIALIZABLE 40001 → READ_COMMITTED（防重由任务占用 tryOccupy CAS + 运行中执行检查保证）
quartz acquireLock（内部）：UnexpectedRollbackException → 单语句原子 upsert，行数 0 = 被持有且未过期
VCS getRepoInfo/License（内部→外部）：异常中断任务 → 空/null 兜底 + warn
UVP persistVulScores（内部）：单条异常整批中断 → 跳过该条继续
SPDX 许可证识别（内部）：在线拉取 TOC I/O 告警 → jar 内置数据离线加载
SbomController 冗余入口（HTTP）：
  /openlibing-sbom/sbom-api/{querySbomPackageList, querySbomPackages,
  exportSbomFile, exportSbom, exportPackageSbom, exportAllPackageSbom}
    → 6 个无调用方入口移除，路径返回 404
  （对外正式通道 ApigController /sbom-api/* 与内部通道 InternalController
    的同名接口不受影响）
```

无新增外部依赖调用；无新增数据库表/索引；在用接口路径与出入参结构零变化（SbomController 6 个无调用方入口下线属冗余清理，不涉及任何在用契约）。

## 安全设计

| 维度       | 评估                                                                                                                                                                    |
| ---------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 鉴权       | 无权限面变化（未新增接口/路由）                                                                                                                                         |
| 输入       | queryVulnerability 的 packageId 空串/空白归一 null（原为未校验直传 UUID.fromString）；非法 UUID 输入返回 400 显式校验错误                                               |
| 注入       | 悲观锁走 JPQL 参数绑定（@Param），无拼接；无新增 SQL 面                                                                                                                 |
| 越权       | 改名门禁在 addProduct 既有鉴权路径内，无新入口                                                                                                                          |
| 数据暴露面 | queryVulnerability 空 packageId 由 500 变 200：鉴权与 productId 作用域不变；返回数据与既有逐包查询的并集一致（repository 对 null 条件跳过过滤属既有语义），未扩大越权面 |
| 凭证       | 无新增凭证；gitleaks 门禁通过                                                                                                                                           |
| 降日志     | VCS/Apig 业务异常 error → warn/info，不泄露响应体内容（仅 message + org/repo 标识）                                                                                     |

## 可观测性

- 漏洞查询：无日志新增（异常消除本身就是信号消失）。
- 改名拒绝：`logger.warn`（旧名/新名/raw sbom id/状态）+ AddProductException 消息含白名单，可直接定位被哪个任务卡住。
- quartz 抢锁：行数 0 → info 级 "acquire lock failed, lock held by other instance and not expired"（预期竞争）；行数 1 → "acquire lock success"；仓库真异常 error 补堆栈。
- VCS 兜底：warn（含异常 message 与 org/repo）；UVP 单条失败：error（type/score/scoreValue 三元组）。
- SPDX：离线加载后 TOC I/O 告警消失。

## 部署与发布影响

| 项       | 说明                                                                                                                                                                                                              |
| -------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 配置     | 新增源树文件 `sbom-web/src/main/resources/resources/spdx-java-library.properties`（嵌套 resources 为 java-spdx-library 固定 classpath 路径 `/resources/spdx-java-library.properties`，随 jar 部署，非运行时配置） |
| 数据库   | 无迁移、无索引变更（悲观锁复用现有 raw_sbom 行锁）                                                                                                                                                                |
| 服务依赖 | 无新增；对 spdx.org 的出网依赖消除（离线加载）                                                                                                                                                                    |
| 发布顺序 | 单服务发布；无前后端联动、无插件联动                                                                                                                                                                              |
| 插件     | sbom-action 无需发版                                                                                                                                                                                              |
| 回滚     | 单 commit 回滚即恢复原行为；无数据不可逆操作                                                                                                                                                                      |

## 回滚方案

- 整包回滚即恢复全部原行为（含 6 个冗余入口重新可访问）；无数据迁移、无状态不可逆操作，回滚零副作用。
- 回滚后恢复的风险 = 原缺陷（IAE/改名失配/40001 等）重现 + 6 个冗余入口重新暴露，属可接受（回滚通常为应急）。
- spdx-java-library.properties 回滚后恢复在线拉取告警（生产不出网时仅噪音，不影响功能）。

## 兼容性矩阵

| 行为                    | 改动前                         | 改动后                                                   | 消费方影响                     |
| ----------------------- | ------------------------------ | -------------------------------------------------------- | ------------------------------ |
| queryVulnerability 空参 | 500 IAE / NPE                  | 200，返回产品全部漏洞                                    | 前端空态正常渲染（原报错）     |
| addProduct 改名         | 无条件放行（在途任务后续失败） | 非安全状态拒绝（AddProductException，可重试）            | 上报方收到显式错误而非静默失败 |
| batch 并发启动          | 40001 噪音（重试后通常成功）   | 无 40001（防重由任务占用 CAS + 运行中检查保证）          | 无                             |
| quartz 撞锁             | UnexpectedRollbackException    | 返回 false（单语句原子 upsert，行数 0 = 被持有且未过期） | 无                             |
| VCS 拉取失败            | 任务失败                       | 空值降级 + warn                                          | 语言/许可证列可能为空          |
| UVP 单条解析失败        | 整批中断                       | 跳过该条                                                 | 该漏洞评分缺失                 |
| SbomController 6 入口   | 可访问（无调用方，冗余暴露）   | 404（入口移除）                                          | 无（对外走 APIG 通道不受影响） |
