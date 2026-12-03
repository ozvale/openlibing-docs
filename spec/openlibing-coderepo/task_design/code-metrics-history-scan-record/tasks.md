# 代码度量新增历史扫描记录页 — 实现任务

## 进度：0/9 complete

- [ ] Task 1：为 `code_metrics_record` 补充历史分页查询所需索引，并为 `repo_branch` 增加 `metrics_snapshot_meta`、迁移旧时间列后删除旧列。
- [ ] Task 2：实现 `/metrics/code/report` 的 `recordId` 预生成/复用、Redis pending 标记、MQ 透传及稳定 `detailLink`。
- [ ] Task 3：实现历史扫描记录分页接口，按 `repoId` 完成先鉴权后查询并返回 `retentionDays`。
- [ ] Task 4：改造三个详情接口，以 `recordId` 优先定位并区分入库中、已清理/不存在状态。
- [ ] Task 5：维护 `metrics_snapshot_meta` 三条原子写路径，保证指标值、更新时间和来源记录同源。
- [ ] Task 6：实现历史记录面板、五指标页签、分支指标 recordId 下钻、相对时间与入库中间态页面。
- [ ] Task 7：实现 DB/OBS 清理任务、孤儿对象低频清理及 dry-run、阈值、桶和前缀白名单、共存校验。
- [ ] Task 8：补齐后端与前端测试，覆盖重试复用、越权、pending、迁移、并发写、相对时间边界和清理保护。
- [ ] Task 9：在测试环境验证迁移数据、流水线历史链接、列表与详情同源、清理 dry-run 统计及回滚方案。

## 验证清单

- [ ] `recordId` 全链路按字符串处理，19 位雪花 ID 不发生精度损失。
- [ ] `metrics_snapshot_meta` 所有 JSON 写入均对空列使用 `COALESCE`，缺失子键按设计显式清理。
- [ ] 历史分页和 recordId 详情均先完成项目权限校验。
- [ ] 每个分支最新一条记录不会被定期清理。
- [ ] OBS 删除仅作用于配置桶集合中的 `code-metrics-action/` 前缀。
- [ ] 前端原有详情表格、排序、筛选、分页和行点击交互保持不变。
