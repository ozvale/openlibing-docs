# proposal：ref 为 tag / commitId 时归因到所属分支

- 关联业务 Issue：https://gitcode.com/openlibing/code-metrics-action/issues/89（【openLiBing】openlibing插件支持CI仓配置运行）
- 关联 PR：https://gitcode.com/openlibing/code-metrics-action/pull/61（feat-multi-repo-scan，v1.0.7）
- 变更目录：`spec/code-metrics-action/task_design/ref-branch-attribution/`
- 需求日期：2026-12-08

## 一、需求背景

v1.0.7 的 README 第 266 行把一项**可修复的缺陷**写成了使用限制：

> **平台约束**：服务端按**分支**注册扫描记录——`ref` 为 tag 或 commitId 时，checkout 与插件归因字段（gitUrl / branchName / commitId）均正确，但上报会收到「当前分支未录入平台」提示、不新建记录；需按 tag/commit 维度归档时请先在平台建立对应分支视图。

用户 2026-12-08 明确指出这一点不可接受：**当 `ref` 是 tag 或 commitId 时，插件也应把该提交推断到它所属的具体分支并回传服务端，不能要求用户为每个 tag 手动建分支视图**。

根因在插件侧，不在服务端：

1. `ref` 输入显式传入时，`src/main.ts:291-294` 直接 `branchName = refInput`，tag 名 / sha 原样进入上报 payload；
2. `ref` 缺省时，`resolveRefFromGit()`（`src/utils/multiRepo.ts:169-191`）在 detached HEAD 下把精确匹配的 tag 名、或短 sha 作为 `branchName`；
3. 服务端按分支注册记录，上述两个值都不是分支 → 提示「当前分支未录入平台」且不建记录。

也就是说：插件明明能从本地 git 历史判断「这个提交属于哪个分支」，却把 tag/sha 直接上报了。

## 二、需求定位

| 项       | 结论                                                                                                                               |
| -------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| 能力归属 | code-metrics-action 插件内部行为修正（服务端不改）                                                                                 |
| 影响范围 | 仅 `branchName` 字段的取值逻辑；`gitUrl` / `commitId` / `pipelineRunId` / `runNumber` / `pipelineName` 保持现状                    |
| 姊妹仓   | security-compilation-options-action **不改**——其上报 payload 无 `branchName` 字段（`src/uploaders/CicdUploader.js`），不存在该问题 |
| 兼容性   | 分支形态 `ref`（绝大多数场景）零变化；PR 事件回落平台目标分支的既有行为必须保留（PR 检出的是合并提交，不属于任何分支，不得解析）   |
| 版本     | 仍在 v1.0.7 范围内（PR #61 追加提交，不新增版本号）                                                                                |

## 三、验收标准

1. **tag 形态**：`ref` 为 tag（显式传入，或 checkout 检出 tag）时，上报 `branchName` 为该提交所属的**分支名**，服务端正常建记录。
2. **commitId 形态**：`ref` 为完整 / 短 commit sha 时，同样解析到所属分支后上报。
3. **选取规则确定**：同一提交属于多个分支时按「分支顶端命中 → 默认分支 → 字典序」选取，并在日志列出全部候选分支，便于复核。
4. **解析失败可解释**：拿不到分支信息（浅克隆 / 无分支引用）时回落默认分支并打告警，明确告知「ref=X 未解析到所属分支，已回落 Y」；默认分支也取不到时保留原值并告警，不静默失败。
5. **分支形态零回归**：`ref` 是分支名时直接上报该分支，不触发任何解析逻辑。
6. **PR 事件零回归**：`pull_request` 事件检出合并提交（detached、无 tag）仍回落平台目标分支，不得解析为短 sha 或任意分支。
7. **文档同步**：README 删除「平台约束」限制段落，改为「分支归因」说明（含选取规则、降级行为、浅克隆前提），`ref` 输入描述与输入参数表同步更新。
8. **测试**：新增解析逻辑单测 + main 接线单测，增量行覆盖率 100%（Action 插件仓门槛）。

## 四、非目标

- 不改服务端「按分支注册记录」的数据模型，也不新增「按 tag 归档」的视图类型。
- 不改 `commitId` 语义：`commitId` 始终是目标仓真实 HEAD，不因归因而改变。
- 不引入 `fetch-depth: 0` 到模板（2026-12-08 用户选择：依赖平台默认全量克隆，浅克隆按降级处理并在 README 说明）。
- 不改 security-compilation-options-action（无该字段）。
- 不允许通过平台 API 反查分支（插件原则：走本地 git 对象与 git 自身网络操作，不调用平台 REST；浅克隆形态允许 `fetch --unshallow` 补一次历史与 `ls-remote` 探测默认分支，均带 60s 超时、失败降级，详见 design.md §1.3）。
