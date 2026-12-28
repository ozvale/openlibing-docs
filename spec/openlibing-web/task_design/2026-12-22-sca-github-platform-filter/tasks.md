# 实现任务：SCA 版本扫描/PR扫描代码平台新增 GitHub 类型（前端）

## 代码修改

- [x] #1 版本扫描：`componentAnalysis/index.vue` `platformOptions` base 增加 `github`（顶部"平台"下拉 + 列表"代码平台"表头筛选项同源生效）
- [x] #2 PR 扫描：`PRComponentAnalysis/components/openSourceCompliance/index.vue` `platformOptions`（详情态下拉）与 `platformFilters`（列表态表头筛选）base 增加 `github`
- [x] #3 共享平台下拉：`component/communityRepoSelect/index.vue` `platformOptions` 增加 `github`（PR 扫描详情弹窗；合规度量随动）
- [x] #4 PR 扫描详情跳转：`PRComponentAnalysis/components/openSourceCompliance/analysisTable.vue` import `GITHUB_BASE_URL`、新增 `PLATFORM_BASE_URL_MAP`、`openReposUrl` 改映射取值（未知平台回落 gitcode）
- [x] #5 合规详情页跳转：`personalScandTaskInfor/analysisTable.vue` 同 #4 方式改造 `openReposUrl`

## 验证

- [x] 5 个修改文件 ESLint 校验通过（exit 0，无告警）
- [x] `GITHUB_BASE_URL` 常量存在于 `src/assets/js/config.json`（L8）
- [x] 全局残留检查：sca 目录下平台白名单 4 处均含 `github`；`platform === 'gitee' ?` 三元跳转 0 处残留
- [x] diff 核对：改动仅限 5 个目标文件，未触碰 vite.config.mts 等既有未提交改动
- [ ] 页面走查（依赖后端 github 树数据 / 测试环境）：github 选项展示、筛选、跳转三项交互（本次本地无后端数据，留待联调自测）

## 交付约束

- [x] 仅本地修改不提交（分支 `feature-sca-wt`，不 commit / 不 push / 不建 PR）
- [x] spec 文档落盘 `openlibing-docs/spec/openlibing-web/task_design/2026-12-22-sca-github-platform-filter/`（同样仅本地，不提交）
