# Tasks: 执行历史 Tab 筛选条件临时缓存

## 实现步骤

- [x] 1. History.vue：新增缓存常量与 getStorageKey（pipelineId 键控）
- [x] 2. History.vue：新增 saveFilterCache（条件快照 + owner + try/catch 降级），getPipelineRunHistory 首行调用
- [x] 3. History.vue：新增 restoreFilterCache（owner 归属校验 + 字段合法性校验 + restoredCacheKey 去重）
- [x] 4. History.vue：projectInfo watch 初始加载分支重写：URL 带 status 参数时以 URL 为准并重置页码，否则恢复缓存后由该分支直接调用 getPipelineRunHistory 以保留恢复的页码；手动查询入口 searchTable 保持 pageNum = 1 的重置行为不变
- [x] 5. 静态检查：Prettier --check 与 ESLint（仓库 pre-commit 同款规则）通过
- [x] 6. 功能验证：仓库无组件级测试基建，说明原因后跳过自动化测试，改为手工自测，场景与结论见 archive.md「最终验证」

## 验证记录

### 静态检查

- pnpm exec prettier --check src/views/pipeline/PipelineDetail/History.vue → 通过
- pnpm exec eslint --config eslint.config.js src/views/pipeline/PipelineDetail/History.vue → 无 error/warning

### 功能验证（手工自测，非自动化）

仓库无组件级测试基建，上述静态检查不覆盖运行时行为，功能结论以手工自测为准，场景清单与结果记录在 archive.md「最终验证」：

- 设置条件并翻页后切换 tab 再切回：条件与页码保留
- 不同流水线缓存互不干扰
- 外链带 status 参数跳入：以 URL 为准并回到第 1 页
- 登出切换账号：不恢复上一用户条件
- 隐私模式下 sessionStorage 不可用：不报错、静默降级
- 手动查询：仍回到第 1 页

### 业务仓 commit

- dev-chenning-20261116 分支：3619384、1c3c107、eb759de、c4652f0
