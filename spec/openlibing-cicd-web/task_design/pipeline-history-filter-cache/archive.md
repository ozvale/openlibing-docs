# pipeline-history-filter-cache — 归档

## 关联

- 业务 Issue: https://gitcode.com/openlibing/openlibing-cicd-web/issues/168
- 业务 PR: https://gitcode.com/openlibing/openlibing-cicd-web/merge_requests/205
- 设计 PR（Phase 1.5）: https://gitcode.com/openlibing/openlibing-docs/merge_requests/1312
- docs PR: https://gitcode.com/openlibing/openlibing-docs/merge_requests/1360

## 交付历程

- commit `3619384`: feat(pipeline-detail): 按 pipelineId 用 sessionStorage 缓存执行历史查询条件、页码与排序，恢复时做归属与字段校验
- commit `1c3c107`: fix(pipeline-detail): 缓存状态含非法枚举时整组回落空数组，避免脏值进入查询入参
- commit `eb759de`: fix(pipeline-detail): 加固恢复边界（userId 未就绪延迟恢复、getItem 纳入 try/catch、日期区间校验、表头排序指示同步）
- commit `c4652f0`: fix(pipeline-detail): 缓存页码越界时按 total 回落最大页码并重新查询
- commit `53f6c11d`: docs(spec/openlibing-cicd-web): 归档执行历史筛选缓存 spec（proposal + tasks）
- 本次提交: docs(spec/openlibing-cicd-web): 补齐归档偏差记录、刷新恢复验收项并新增 design-review.html

## 用户自测反馈

- 缓存状态含非法枚举值（如 `UNKNOWN`）会进入查询参数 → 修复为整组回落 `[]`，commit `1c3c107`
- 用户信息晚于项目就绪、隐私模式 `getItem` 异常、`[null, null]` 日期污染、排序表头指示不同步 → 逐项加固，commit `eb759de`
- 执行记录减少后恢复的缓存页码越界，页面空白且越界值被反复写回 → 按 total 回落最大页码并重查，commit `c4652f0`

## 最终验证

- `pnpm exec prettier --check src/views/pipeline/PipelineDetail/History.vue`：通过
- `pnpm exec eslint --config eslint.config.js src/views/pipeline/PipelineDetail/History.vue`：无 error / warning
- 自动化测试：仓库无组件级测试基建，说明原因后跳过；改为手工验证以下场景
  - 设置时间范围 + 状态/Merge ID + 翻页后切换 tab 再切回，条件与页码保留
  - 刷新页面后条件与页码仍可恢复；关闭标签页后缓存清除（sessionStorage 生命周期内，恢复路径与切 tab 相同，由 projectInfo watch(immediate) 触发）
  - 不同流水线缓存互不干扰
  - 外链带 `status` 参数跳入时以 URL 为准且回到第 1 页
  - 登出切换账号后不恢复上一用户条件
  - 隐私模式下不报错、静默降级
  - 手动查询仍回到第 1 页

## 设计偏差与取舍

- 设计已于 Phase 1.5 通过 PR #1312 归档到 master，本次归档不再重复提交 design.md，保持与 master 设计基线一致。
- 排序恢复方式与设计稿不同：设计定为"恢复排序但不绑定 el-table default-sort"，最终实现新增 `tableDefaultSort` 计算属性绑定 `default-sort`，让表头箭头与恢复的排序一致；`default-sort` 仅在挂载时读取一次，不会触发二次请求，故风险可控。
- 页码越界处置与设计基线不同：design.md「边界条件」定为"越界页与现有任意越界页行为一致（后端返回空列表 + 最新 total），不特殊处理"；最终实现按 `maxPage = Math.max(Math.ceil(total / pageSize), 1)` 回落最大页码并重新发起查询（commit `c4652f0`）。取舍理由：恢复的越界页码会被写回缓存反复生效，页面持续停在空白页，与"恢复上次有效查询状态"的缓存语义矛盾；回落重查让用户直接看到最后一页有效数据。
- 归属校验（owner）口径比设计基线更严：design.md 定为"双方齐全且不匹配才删除缓存并放弃恢复，缺失一方跳过校验（兼容旧缓存，口径同 pipeline.vue）"；最终实现三处收紧——拿不到 userId 不写缓存、拿不到 userId 不恢复、owner 不匹配即删除（首个业务 commit `3619384` 起即该形态），属有意加强，无 owner 的旧缓存不再兼容。附带限制：非 wujie 独立运行模式下 `app.user` 恒为空，该模式下缓存功能整体不生效（不写也不恢复）。
- 写入时机选择挂在查询唯一入口 `getPipelineRunHistory()`，而非逐个 `watch` 字段：好处是覆盖翻页、排序、页大小切换等全部状态，代价是"只改条件但未触发查询"的状态不会写入缓存。取舍理由是该状态并未生效，缓存语义定义为"上次实际生效的查询条件"。
- 缓存读写在组件内完成，未抽取公共工具：当前仅一处使用，抽象收益不足，与 `pipeline.vue` 保持同一量级的实现方式。

## 可复用经验

- tab 通过 `v-if` 互斥渲染时，组件级筛选状态应落在组件外的会话存储（按业务主键键控），而不是改造渲染方式或提升全部状态。
- 会话级缓存的恢复必须视为不可信输入：归属校验（owner）+ 逐字段类型/枚举/范围校验缺一不可，否则登出切换账号或脏数据会直接污染查询入参。
- 缓存中的分页页码需要按服务端返回的 total 做越界回落，否则历史数据减少后会出现空白页且越界值被反复写回。
- 前端"存储不可用"（隐私模式、配额耗尽）必须静默降级，读写两侧都要 try/catch，避免阻断首屏查询。

## 归档日期

2026-11-16
