# 仓库级指标屏蔽 — 实现任务

## 进度: 13/14 complete

- [x] T1 Doris DDL：conf / raw / result 三张表
- [x] T2 Python 单任务：查配置、URL 归一化、HTTP 拉取、raw 写入
- [x] T3 Python 解析：YAML 校验、配置仓库映射 repo_url、result 替换、停用清理（白名单由看板过滤）
- [x] T4 ops skip 数据层：Mapper、Snapshot、60s 缓存
- [x] T5 ops 有效分重算：`scoreRule/scoreAll/light` 覆盖值
- [x] T6 Mapper XML：`repoListFrom` / `whitelistProjectAggJoin` / `selectNodeMetricRows`
- [x] T7 ops Service：仓库/项目/社区/矩阵/明细/雷达透传与叠加
- [x] T8 Response/Aggregate：`skipReason` / `skippedRepoCount`
- [x] T9 前端类型与单元格映射
- [x] T10 前端指标表原因、矩阵 tooltip、抽屉展示原因与原始问题数据
- [x] T11 后端单测：skip snapshot、有效分、节点状态、XML 解析
- [x] T12 前端测试：cell/light-status/indicator-table
- [x] T13 DS 任务部署与 GitCode 出网联调（3 张表已建，任务已执行成功）
- [ ] T14 页面端到端验收（2026-12-14 接口验证：服务 200；skip 未生效，result 的 `repo_url` 与看板白名单 `repo_url` 不一致）

## 验证命令

```bash
# openlibing-ops
mvn "-Dtest=com.openlibing.ops.app.service.security.*Test,com.openlibing.ops.domain.mapper.security.*Test" test

# openlibing-ops-web
npx vitest run src/views/dashboard/engineering-security/__tests__/light-status.test.ts \
  src/views/dashboard/engineering-security/__tests__/small-components.test.ts
npx eslint src/types/engineering-security.ts \
  src/views/dashboard/engineering-security/config/light-status.ts \
  src/views/dashboard/engineering-security/components/metric-cell.vue \
  src/views/dashboard/engineering-security/components/indicator-table.vue \
  src/views/dashboard/engineering-security/components/metric-detail-drawer.vue

# Python
python -m py_compile metric_skip_sync.py
```

## 备注

- `npm run type-check` 当前仓库存在大量与本次改动无关的 `vue-tsc` 自动导入报错，不能作为本次门禁；已用 ESLint + Vitest 覆盖改动文件。
- DS Python 任务脚本与 DDL 归档在 `scripts/`，部署时上传到 DS 资源中心。
