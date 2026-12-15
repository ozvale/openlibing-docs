# 技术方案

## 1. gate check 接口（QualityController → QualityServiceImpl）

- `POST /quality/gateCheck`，入参 userId/projectId + `repos[{repoId, repoUrl, branch}]`。
- `checkQualityGate`：各仓质量指标复用 `computeCriticalIssues`（实时计算，不读评审单缓存——保存前场景无 reviewId 缓存 key，第一版不写缓存）；SCA 合规复用 `fetchScaPendingNum`（抽取自 queryCompliancePendingNum 的公共逻辑）。
- SCA 失败/异常时合规数返回 -1，不影响其他指标与接口成功返回。

## 2. commitId 分支解析

- 入参 branch 为 commitId（40 位 hex）时，复用 `ReleaseRepoTagHandleServiceImpl.resolveBranchByCommit`（artifact-branch-sca 变更已交付：GitCode 用分支列表匹配分支头 sha，Gitee 走 v5 `commits/{sha}/branches` 端点）解析出真实分支再统计；解析失败记 WARN、该仓合规按 -1。

## 3. summary vo 对齐（refactor）

- gate check 返回结构重构为与质量汇总接口一致的 `QualitySummaryVo`（含每仓明细 + 累加总数），避免前端两套渲染逻辑；对应提交 `39fc7a82 refactor(quality): gate check returns summary vo`。

## 4. okhttp 双版本冲突（关键决策）

**现象**：SDK 升级 1.0.21.8 后 PR CI 3 个 UT 失败（空响应体用例），本地 `dependency:tree` 出现 okhttp 4.11.0 与 okhttp 5.5.1 并存。

**根因**：

- SDK 1.0.21.8 BOM 传递引入 okhttp 5.x；Maven 仲裁只对**同名 artifact** 生效，`okhttp-jvm` 是 okhttp 5.x KMP 拆分的 JVM 实体（artifactId 不同）漏网进入 classpath，且 5.5.1 类先生效；
- okhttp 5 中 `Response.Builder` 不设 body 时 `body()` 返回**非 null 空体**（okhttp 4 返回 null），空体判断分支行为反转 → UT 失败。

**方案**：本仓 pom 在 `openlibing-common` 直接依赖上 exclusions 排除 `com.squareup.okhttp3:okhttp` 与 `okhttp-jvm`，恢复本仓 okhttp 4.11.0 单版本（与 master 行为一致）。选择排除而非升级到 5.5.1——后者需改 18 个文件 API 兼容性 + 3 个测试语义 + 空 body 错误码行为，超出本变更范围。

**安全性验证**：SDK 1.0.21.8 jar 81 个类字节码扫描零 okhttp3 引用 → 排除传递依赖对 SDK 运行时零影响。

**后续提交**：`1ed56b5f fix(release-tag): adapt empty response checks to okhttp 5`——分支上后续对空响应判断做了 okhttp 5 兼容适配（若后续整仓统一升级 okhttp 5 可平滑迁移）。

## 5. 统计触发时机调整

- `refactor(decision): remove statistics trigger before release execution`（master 8df0c2da）：发布执行前不再触发合规统计预热，统计触发收敛到保存/发起评审/失败重试链路，避免发布关键路径上的外部调用（SCA Feign）放大延迟与失败面。

## 6. 基础设施修复（master 已合入，12-10）

| 修复                  | 提交                | 说明                                              |
| --------------------- | ------------------- | ------------------------------------------------- |
| clamav OBS 私有镜像   | 07c07fbe            | 病毒库运行时更新切 OBS 私有镜像源                 |
| clamav DatabaseMirror | a6915571            | 构建期 freshclam 配置加 DatabaseMirror            |
| openEuler CVE 守卫    | 1bb612e9 / fe0a9859 | 公告检查空响应守卫、job 配置 null 守卫 + 日志降级 |
| 404 降级 WARN         | d9c79136            | 全局异常处理器 404 不打堆栈                       |
| docker rpm db 权限    | 9b85177a            | 运行用户授予 rpm db 读权限，gpg verify 可用       |

## 7. 影响范围

| 文件/模块                                | 变更                                              |
| ---------------------------------------- | ------------------------------------------------- |
| business/controller/QualityController    | +gateCheck 端点                                   |
| business/service/impl/QualityServiceImpl | +checkQualityGate、fetchScaPendingNum 抽取        |
| business/vo/quality/QualitySummaryVo     | 复用为 gate check 返回结构                        |
| pom.xml                                  | SDK 1.0.21.8 + okhttp/okhttp-jvm exclusions       |
| ReleaseRepoTagHandleServiceImpl          | 复用 resolveBranchByCommit（无新改动）            |
| Dockerfile / clamav / openEuler 模块     | 基础设施修复                                      |
| 对应测试                                 | gate check 用例 + okhttp 修复后全量回归 1354/1354 |
