# 代码仓运营指标与代码仓展示优化

> FE 需求名称：代码仓运营指标与代码仓展示优化
>
> 关联 Issue：https://gitcode.com/openlibing/openlibing-repos-web/issues/14
>
> 文档状态：设计评审稿（未进入开发）

## 需求背景

代码仓运营页（openlibing-repos-web 子应用）面向社区运营、代码仓管理员和平台管理者，提供跨项目的仓库 / 分支 / Tag 三个只读视图。页面沿用代码仓管理页的列集与展示口径，但在指标时效、异常指标和代码仓展示三处与管理页不一致，影响运营判断和跨页签对照效率。

## 现状与问题

1. 分支视图的 7 个指标列只展示数值，没有每个指标各自的更新时间；管理页分支列表已在指标值旁展示更新时间。
2. 无法计算的指标（函数总数为 0 等）在运营分支视图显示后端快照负哨兵 `-1`；管理页展示「不适用」。
3. 仓库、分支视图的「代码仓」列显示带 host 的完整地址；Tag 视图显示仓库别名；三个页签口径不一致，且与管理页 `owner/repo` 短路径不一致。

## 目标

- 分支视图 7 个指标列补充各自更新时间，展示口径与管理页分支列表一致。
- 快照负哨兵 `-1` 展示为「不适用」，与管理页一致。
- 仓库 / 分支 / Tag 三个页签「代码仓」列统一展示 `owner/repo` 短路径，链接仍指向仓库地址。
- 不改变现有查询、分页、下钻、列设置和权限边界；Tag 代码仓列仅同步调整排序 / 筛选口径。

## 范围

### 做

- 后端 `openlibing-coderepo`：branch-list 响应新增 `metricUpdateTimes`、`serverTime`；Tag 列表新增 `repoUrlLike` 筛选参数、`repoUrl` 排序字段。
- 前端 `openlibing-repos-web`：分支指标单元格更新时间、不适用展示、代码仓短路径展示、Tag 代码仓列排序 / 筛选对齐。
- 相关单元测试与设计文档。

### 不做

- 不新增 / 修改数据库表、字段、索引；不做 Liquibase 迁移。
- 不修改管理页（openlibing-repos-web 的代码仓管理 / 分支管理 / Tag 管理页签）的展示逻辑。
- 不修改 gateway / framework / common / openlibing-web 宿主。
- 不新增菜单、权限、路由、导出、同步等能力。
- 不改变运营页三个页签的列集、列顺序、列设置分组（Tag 代码仓列的 prop 切换除外）。

## 验收标准

- [ ] 分支视图 7 个指标列在值旁展示各自更新时间；相对时间规则与管理页一致；无值或无时间时不展示时间占位。
- [ ] 分支视图快照负哨兵 `-1` 展示「不适用」，不显示 `-1`，不提供下钻；更新时间仍展示。
- [ ] 仓库 / 分支 / Tag 三个页签「代码仓」列展示 `owner/repo` 短路径，不出现带 host 的完整地址；链接指向仓库地址。
- [ ] Tag 页签「代码仓」列排序按 `repoUrl`；新增「代码仓」路径筛选（`repoUrlLike`），原「代码仓别名」筛选保留。
- [ ] 现有筛选、排序、分页、下钻、列设置、权限范围不受影响；前后端单测与构建通过。

## 影响范围

- 前端：openlibing-repos-web
- 后端：openlibing-coderepo
- 文档：openlibing-docs
- 不涉及：数据库、Nacos、网关、菜单权限、MQ、Redis、OBS。

## 关联与参考

- 业务 Issue：https://gitcode.com/openlibing/openlibing-repos-web/issues/14
- 原运营模块需求：https://gitcode.com/openlibing/openlibing-coderepo/issues/332
- 管理页指标时间 + serverTime 参考实现：https://gitcode.com/openlibing/openlibing-coderepo/issues/330
- not_applicable 语义来源：https://gitcode.com/openlibing/openlibing-coderepo/issues/295
- Tag 代码仓列口径相关：https://gitcode.com/openlibing/openlibing-repos-web/issues/13
