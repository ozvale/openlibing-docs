# 质量门禁保存前检查（202612-quality-gate-check）

## 背景

发布评审单在**保存前**缺少"质量门禁"自检入口：发起人只能在保存并触发异步统计后才能看到质量关键问题与 SCA 合规待处理数，无法在提交评审前预判门禁结果（issue #146 通用发布质量闭环的一部分）。

同时本 spec 汇总 2026-12 已交付但尚未归档的配套变更：openlibing-common SDK 升级 1.0.21.8 引发的 okhttp 双版本冲突修复、发布决策统计触发时机调整、clamav/openEuler/docker 基础设施修复。

> 范围边界：12 月上旬的"制品仓分支字段与 SCA 合法合规统计"（branch_name 列、保存填分支、commit 异步解析、合规统计接入）已由 [artifact-branch-sca-compliance](../artifact-branch-sca-compliance/proposal.md) 归档（docs PR #1563 已合入），本 spec 不重复。

关联业务 Issue：https://gitcode.com/openlibing/openlibing-platform-release/issues/146
关联业务 PR：https://gitcode.com/openlibing/openlibing-platform-release/pulls/282（feat-quality-gate-check，进行中）

## 需求

1. **质量门禁检查 API**：`POST /quality/gateCheck`，前端传 userId/projectId + repos[{repoId, repoUrl, branch}]（代码仓发行版与源码仓均支持），实时返回门禁检查结果（质量关键问题数 + SCA 合规待处理数），复用异步统计的同源逻辑。
2. **返回结构对齐**：gate check 返回 summary vo，与现有质量汇总接口（queryCriticalIssuesSummary）的返回结构保持一致。
3. **commitId 场景支持**：branch 传 commitId 时，复用平台 API 解析 commit 所属分支后再统计。
4. **SDK 升级配套**：openlibing-common 1.0.21.7 → 1.0.21.8，并修复升级引入的 okhttp 4/5 双版本 classpath 冲突。
5. **配套修复**（12 月 master 已合入）：
   - 发布执行前移除合规统计触发（统计只在保存/发起评审/重试链路触发）；
   - clamav 病毒库切换 OBS 私有镜像 + 构建期 freshclam DatabaseMirror；
   - openEuler CVE 公告检查空响应守卫、job 配置 null 守卫；
   - 全局异常处理器 404 降级为 WARN（不打堆栈）；
   - docker 运行用户授予 rpm db 读权限（gpg 校验可用）；
   - README 配置中心说明 Apollo → Nacos。

## 验收标准

1. 传多仓 repoId+branch 时按每仓返回质量/合规指标并累加总数；repoId/branch 缺失时返回失败提示。
2. SCA 异常时各仓合规数与总数均返回 -1，不影响接口成功返回；保存前场景实时计算不写缓存。
3. branch 传 commitId 时能解析出分支并完成统计，解析失败不阻塞（该仓合规按 -1 计）。
4. 依赖树中 okhttp 仅保留本仓 4.11.0 单版本（无 okhttp 5.x / okhttp-jvm 5.x），UT 全绿。
5. PR #282 合入后 CI 流水线通过。
