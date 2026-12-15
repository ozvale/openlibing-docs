# 任务清单

## PR #167（dsq-20261203，进行中）

- [x] task-1: is_scan 一致生命周期（写入侧统一，放弃查询侧过滤）— c1cc241
- [x] task-2: PR 结果分组恢复未过滤查询 — 0bc6536 / faa2f73
- [x] task-3: 重扫复用初始任务记录（去重）— e9e5f89
- [x] task-4: SDK 升级 1.0.21.8 — 3fcc1ae
- [x] task-5: http get retry 日志分支测试 — d287b46
- [x] task-6: 结果分组测试对齐业务过滤 — df1eac1
- [x] task-7: 日志降级 WARN（retry HTTP 错误 / 全局异常）— f0c05c8 / ced75a2
- [x] task-8: AGENTS 指南 Apollo → Nacos — 2dfd9ff
- [ ] task-9: PR #167 合入 master + CI 全绿 — 待评审合入

## master 已合入（2026-12）

- [x] task-10: gate 文件存在时不静默通过 — 5d31c4a
- [x] task-11: PR 扫描优先项目级 gitcode token — a6bdc3c
- [x] task-12: pullPr / pullGiteeVersion 凭证 access token 优先 — c4461df / 420c9ab
- [x] task-13: jgit 凭证单元测试 — e3ff390
- [x] task-14: 初始 PR 任务记录回填 repo_url / repo_id / project_id / task_id / source_branch / executor — 7741143 / 5812713 / fa026e1 / 0c4f830
- [x] task-15: repo url 统一 .git 后缀 + 明细鉴权 trim 反引号 — e1bb7bd / fb436db / 6eafa22
- [x] task-16: PR 下载路径与扫描工具输入路径对齐 — e363c05
- [x] task-17: 规则元数据 lookup 为空时保留扫描明细 — cf5067b
- [x] task-18: #78 自动确认申请人/评审人语义对齐 + 关键词对齐 — 5f6a514 / e27bbd3
- [x] task-19: 安全整改（bandit 消音 / 移除 actuator shutdown） — 550ee46 / 7fd8e31 / b45672c
- [x] task-20: git 凭证取自项目公共账号表 — 1bdf02d
