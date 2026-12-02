# Proposal: 执行历史 Tab 筛选条件临时缓存

## 需求背景

流水线详情页的三个 tab（流水线详情/执行历史/排队列表）使用 `v-if` 互斥渲染，切换 tab 会销毁重建组件实例。用户在「执行历史」tab 设置了时间范围、状态筛选、Merge ID 等条件并翻页后，切到其他 tab 再切回，所有条件丢失并回到默认值（最近一个月 + 第 1 页），需要重新设置，体验差。

流水线列表页（pipeline.vue）已有同场景的 sessionStorage 筛选缓存实践，本次将该模式复用到执行历史 tab。

## 需求描述

1. 执行历史 tab 的查询条件在组件销毁重建后自动恢复：
   - 时间范围（searchDateValue）
   - 状态筛选（searchStatusValue）
   - Merge ID 筛选（searchMergeIdValue）
   - 页码与每页条数（pagination.pageNum / pageSize）
   - 排序字段与方向（sortField / sortType）
2. 缓存按 pipelineId + 当前登录用户共同键控/校验：不同流水线互不干扰；恢复时校验缓存归属（owner），owner 与当前登录用户不一致即删除缓存并放弃恢复（登出切换账号后不恢复上一用户的条件）
3. 缓存为临时缓存：sessionStorage 生命周期，标签页关闭即失效
4. 外链跳转（URL 带 status 参数）行为保持不变：以 URL 参数为准，不恢复缓存

## 验收标准

- [x] 设置时间范围 + 状态/Merge ID 筛选 + 翻到第 N 页 → 切到详情/排队 tab 再切回 → 条件与页码原样保留，列表按恢复的条件查询
- [x] 刷新页面后条件与页码仍可恢复；标签页关闭后缓存清除（sessionStorage 生命周期）
- [x] 不同流水线之间缓存互不干扰
- [x] 从消息通知等外链带 status 参数跳入时，仍以 URL 参数为准并回到第 1 页（原有行为不回归）
- [x] 登出后切换账号进入，不恢复上一用户的筛选条件
- [x] 隐私模式等 sessionStorage 写入失败场景不报错，功能静默降级为不缓存
- [x] 用户手动执行查询时仍回到第 1 页（原有交互不变）

## 影响范围

- 业务仓：`openlibing-cicd-web`，仅 `src/views/pipeline/PipelineDetail/History.vue` 单文件
- 无接口变化、无数据模型变化、无新增依赖
