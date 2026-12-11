# openlibing-cicd — AI 可复用经验

仅沉淀经过验证且会复用的规则。

## 代码注释规范（2026-12-09 用户口径）

- 代码注释只留**最小化意图说明**；决策过程、数据佐证（次数/占比）、issue 编号等落 commit message 或 spec，不进代码注释。测试注释同理（技术性说明如 mock 线程局部性可保留）。

## 冗余清理判定（#573）

- 冗余日志删除前必须确认链路终点（GlobalExceptionHandler / MQ 消费者顶层 catch / 吞异常 catch）已有同堆栈日志；`throw` 不写日志，删的只是 log 语句；本地参数是守卫日志独有信息时，先写入异常 message/cause 再删（异常对象是参数载体）。
- 接口下线五步法：消费方枚举 → 代码级零引用核查 → CCE 运行时证据终审（**观察窗口 ≥3 个月**，月频调用方短窗口漏检——recordPipelineInfo 旧路径曾以「近一月零流量」误判，3 个月窗口发现 3 条真实调用后一度回退暂缓，再由调用方终审确认该流量来源流水线将禁用、恢复删除）→ 功能去留确认（零流量 ≠ 可删）→ 用户终审 + 每端点独立删除单元（可单点回退）。
- 方法学全文：`spec/openlibing-cicd/task_design/clean-redundant-log/`（design.md 第 6 章五步法、design-review.html 判定链路、analysis/ 端点矩阵）。

## AOM 异常监控口径（#573 扩展分析）

- exception_count 的 className 归属是**打日志的 logger 所在类**，不是异常抛出点；NONE 类型 = error 日志未传异常对象（实测占 54.8%），AOM 上全部丢失堆栈。
- 合入前后基线对比必须同图同窗：24h 仪表盘卡片聚合与 30 天 rank 导出口径不一致（9,697 vs 日均 30,632），跨口径直接比会得出错误结论。
- APM 异常页面导出的 rank CSV 消息列带实体 ID（pipelineId / project / login / url），top 异常可直接点名根因（实例：残留 webhook 23 万次/30 天由消息列的 pipelineId 定位）；30 天 rank 的 top 4 曾占总量 82%——异常治理先看集中度再逐条分类（预期业务失败 / 环境配置 / 日志噪音 / 缺陷候选）。
- 同一失败两处日志会表现为**两个序列计数完全相同**（JsonUtils 与 HcClient 各 4,613）——监控侧识别双打冗余的特征信号。

## Liquibase

- 已执行（history 表有记录）的 changeset **严禁修改内容**（checksum 校验失败会阻断服务启动）；结构变更必须另起新 changeset + preConditions 幂等守卫。
- 本项目 history 表名是自定义的 `LIQUIBASE_DATABASE_CHANGELOG`（application.yaml `database-change-log-table`），不是默认的 `DATABASECHANGELOG`。
- checksum 冲突 DB 直修法：先把表结构手工迁移到目标版本，再 `UPDATE LIQUIBASE_DATABASE_CHANGELOG SET MD5SUM='<当前部署包算出的新值>' WHERE ID=... AND AUTHOR=...`，重启即通过。
- 2026-09 实例：changeset `20260904-create-sec-option-filing` 被反复改写（V1→record_id→package_path）导致 401 环境启动失败。

## GitCode CLI

- 本机安装形态：pip 包 `gitcode-cli 0.5.5`，可执行文件 `C:\Users\admin\AppData\Local\Python\pythoncore-3.14-64\Scripts\gitcode.exe`（不在 PATH，用绝对路径调用；GC_TOKEN 已配置）。

## pre-commit（Windows 本机）

- python 实际路径 `C:\Users\admin\AppData\Local\Python\pythoncore-3.14-64\python.exe`；不在 PATH 时 local 钩子（`python scripts/run-mvn.py`）报 cmd 9009。
- Maven 钩子需要用户级环境变量 `openlibing_mvn_repo_username` / `openlibing_mvn_repo_password`（缺失 exit 2）；本地离线验证可用 `mvn -o` 等价复刻钩子 goals。
- gitleaks 钩子做全工作区扫描，`.idea/workspace.xml`、`src/main/resources/openlibing.pfx`、`target/` 为仓库既有命中，与当次改动无关（属遗留治理项）。
- `spotless:apply` 会直接改写文件，产生的格式化差异需确认后随 commit 落库。

## MQS 消息契约（PR 同步/编译）

- PR 同步主动触发走 `req_type=compile`；触发人只用统一 `account` 字段（不建平台账号组）；`br_name`=目标分支、`tgt_branch`=源分支；整体字段与 coderepo `MqsMessageSenderImpl#buildMessage` 契约对齐。

## Common 升级（Boot 3→4 / Jackson 2→3）

- Boot 3 时代 starter 的自动配置类引用 Boot 3 内部类（Boot 4 模块化移包），运行期 NoClassDefFoundError 且构建期不报错：redisson-spring-boot-starter（手动装配场景拆用 redisson core）、springdoc 2.x（拆钉扎走 BOM 3.1.1）、pagehelper 2.x（升 4.x）。
- `@WebMvcTest` 在 Boot 4 拆到独立构件 `spring-boot-starter-webmvc-test`（test scope，无版本号走 Boot BOM），import 迁至 `org.springframework.boot.webmvc.test.autoconfigure`。
- Jackson 2→3：core/databind 包名 `com.fasterxml.jackson` → `tools.jackson`，annotation 包保留原名；`JsonDeserializer` → `ValueDeserializer`；`JsonProcessingException` → `JacksonException`（unchecked）；yaml 配 `spring.jackson.use-jackson2-defaults: true` 保持 Jackson 2 序列化默认行为。
- mybatis-plus 3.5.17 的 `AbstractWrapper.in()` 在构建期即解析 Lambda 列名，纯 Mockito 单测需 `TableInfoHelper.initTableInfo(...)` 初始化实体元数据，否则报 "can not find lambda cache"。
- spring-rabbit 4.1.1 移除 `RetryInterceptorBuilder.maxAttempts(int)`，改用 `maxRetries(int)`，总尝试 = 1 + maxRetries（`maxAttempts(3)` 等价 `maxRetries(2)`）。

## 三段式密钥（keys/*.ks，一次性消费）

- `ReadFileUtils` 读取 `keys/tcpFile|tcsFile|tcwFile.ks` 后**立即删除**（防泄露设计）；仅当 JVM 系统属性 `spring.profiles.active` **精确等于** `local`（`-D` 参数，非 yaml 配置）时读后不删。
- 本地反复启动/跑测试被"密钥消失"卡住的解法：IDEA VM options 加 `-Dspring.profiles.active=local`；或启动前从备份 `config\keys-backup\*.ks` 拷回 `keys\`。
- ⚠️ **上述旁路仅限本机 IDE 调试**：严禁把 `-Dspring.profiles.active=local` 或 keys-backup 拷贝流程带入 CI/测试/生产环境（含 `JAVA_TOOL_OPTIONS`、部署脚本），否则三段式密钥读后不删、长期明文常驻运行节点磁盘，抵消防泄露设计；验证完成后应确认 `keys\` 已清空。
- 跑过单测（真实触发 `SecurityUtil.decrypt` 的用例）也会消费密钥，"测试过了但下次启动报 Decrypt work key error"即此原因。

## CI 与本地 spotless 行为分歧

- CI 环境解析不到 `openlibing-common:1.0.21.2` POM → `expandWildcardImports` 禁用 + google-java-format 行为与本地有差异：**本地 spotless:apply 判定干净的文件，CI mvn-spotless 仍可能改写并判 Failed**。
- 可靠解法：绕过 spotless，直接用同版本格式化器处理（guava 需 33.x，14.0-rc1 会 NoSuchMethodError）。在 **cmd.exe** 下执行（类路径分隔符为 `;`），`--add-exports` 须逐包一个参数：
  ```bat
  java --add-exports jdk.compiler/com.sun.tools.javac.util=ALL-UNNAMED --add-exports jdk.compiler/com.sun.tools.javac.file=ALL-UNNAMED --add-exports jdk.compiler/com.sun.tools.javac.parser=ALL-UNNAMED --add-exports jdk.compiler/com.sun.tools.javac.tree=ALL-UNNAMED --add-exports jdk.compiler/com.sun.tools.javac.api=ALL-UNNAMED --add-exports jdk.compiler/com.sun.tools.javac.code=ALL-UNNAMED --add-exports jdk.compiler/com.sun.tools.javac.main=ALL-UNNAMED --add-exports jdk.compiler/com.sun.tools.javac.jvm=ALL-UNNAMED --add-exports jdk.compiler/com.sun.tools.javac.processing=ALL-UNNAMED -cp "google-java-format-1.35.0.jar;guava-33.6.0-jre.jar" com.google.googlejavaformat.java.Main -replace <文件...>
  ```
- 推送前用该命令跑一遍改动文件，可消除 CI pre-commit 的反复打回。

## 并行合并的静默回退（PipelineServiceImplTest 案例）

- 长生命周期分支（基于旧基线拉出、隔天才合并）合入主线时，若他人已向同一测试文件提交改动（如 5a32715d 把 exportBuildLog 调用改 7 参），Git 自动合并可能把该区域判为"origin 侧回退"而**静默采用旧版**——无冲突告警、Maven 增量编译不重编译未变文件也不暴露，只有 IDEA Rebuild 全量编译才报"参数长度不同"。
- 防范：合并涉及共享测试文件后，对自己此前新增的测试特征 `git grep` 核对仍在；合并后跑 `mvn test`（含 test-compile）而非只 `compile`。

## GitCode CLI 传参禁忌（gitcode.cmd 垫片）

- `gitcode.cmd` 是 cmd 垫片：`-b/--body` 内容含**换行、管道符 `|`、ASCII 双引号 `"`** 时会被 cmd 拆参（too many arguments / 内容截断）。
- 可靠方案：python `subprocess.run([r'C:\Users\admin\AppData\Roaming\npm\gitcode.cmd', 'issue', 'comment', '490', ..., '-b', body], capture_output=True)`——list 传参由 python 负责转义，长 Markdown/代码片段完整送达。
- CLI 无 `pr edit`/`pr comments` 子命令时的替代：PR 关联 issue 用 `PATCH /pulls/{n}` 的 `issue_nums` 字段（需伴随 title 等允许字段一起提交）；逐线程 resolve 走 `PUT /pulls/{n}/comments/{discussion_id}`，token 放 `Authorization: Bearer <token>` 请求头（token 在 `C:\Users\admin\.gitcode\config.json`）。⚠️ **严禁把 token 拼进 URL query（`?access_token=`）**——令牌会落代理/网关/平台侧访问日志，正是红线 7.1.11 与 #335/#361 整改禁止的模式。

## 权限组（framework 实现，issue 挂 cicd）

- 成员数类统计必须与用户可见页面同源同口径（权限组列表 vs 成员管理页 query-project-user）：独立口径必然漂移；正确做法是复用列表页口径（PROJECT 角色行数 + join user_basic_info 排除孤儿行 + 默认组并入 project_user_role_info 外部账号），distinct 去重也无法对齐（漏外部账号且口径不同）。
- 操作级菜单拆分（operation_log v2 操作名区分）配置顺序：先为新菜单配置角色授权，再清理旧菜单下重复 URL 记录；顺序颠倒会直接导致所有相关接口全员 403。
- 操作日志定长列（resource_name/ex_message）拼接列表值时统一模式：200 字符上限 + 超限回退条数摘要（`共N个资源，明细已省略`），避免超列长写入失败。
- 资源展示名随请求由前端传递（id 本就前端传入），后端不做跨库反查资源主表——分库分表规划下不可依赖 framework 直查 pipeline_info。
