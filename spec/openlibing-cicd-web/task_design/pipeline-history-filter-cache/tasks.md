# Tasks: 执行历史 Tab 筛选条件临时缓存

## 实现步骤

- [x] 1. History.vue：新增缓存常量与 getStorageKey（pipelineId 键控）
- [x] 2. History.vue：新增 saveFilterCache（条件快照 + owner + try/catch 降级），getPipelineRunHistory 首行调用
- [x] 3. History.vue：新增 restoreFilterCache（owner 归属校验 + 字段合法性校验 + restoredCacheKey 去重）
- [x] 4. History.vue：projectInfo watch 初始加载分支重写（URL 带 status 参数优先并重置页码；否则恢复缓存；searchTable 改为直接 getPipelineRunHistory 以保留恢复页码）
- [x] 5. 验证：Prettier --check 与 ESLint（仓库 pre-commit 同款规则）通过；仓库无组件级测试基建，说明原因后跳过自动化测试

## 验证记录

- pnpm exec prettier --check src/views/pipeline/PipelineDetail/History.vue → 通过
- pnpm exec eslint --config eslint.config.js src/views/pipeline/PipelineDetail/History.vue → 无 error/warning
- 业务仓 commit：dev-chenning-20261116 分支 3619384
