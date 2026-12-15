# 任务清单

## PR #282（feat-quality-gate-check，进行中）

- [x] task-1: gate check API（POST /quality/gateCheck，实时计算质量指标 + SCA 合规，不写缓存）— df0ed472
- [x] task-2: commitId 分支解析支持（复用 resolveBranchByCommit）— f45a0e62 / 8974345b
- [x] task-3: gate check 返回 summary vo 与汇总接口对齐 — 39fc7a82
- [x] task-4: 升级 openlibing-common-sdk 至 1.0.21.8 — 3498e0f5 / 96eb211f
- [x] task-5: 排除 SDK 传递的 okhttp 5.x 双版本冲突（UT 1354/1354 全绿）— a87e665b
- [x] task-6: release-tag 空响应检查适配 okhttp 5 — 1ed56b5f
- [ ] task-7: PR #282 合入 master + CI 流水线全绿 — 待评审合入

## master 已合入（2026-12）

- [x] task-8: 发布执行前移除统计触发 — 8df0c2da
- [x] task-9: clamav 病毒库切 OBS 私有镜像 + DatabaseMirror — 07c07fbe / a6915571
- [x] task-10: openEuler CVE 公告空响应与 job 配置守卫 — 1bb612e9 / fe0a9859
- [x] task-11: 全局异常 404 降级 WARN — d9c79136
- [x] task-12: docker 运行用户 rpm db 读权限 — 9b85177a
- [x] task-13: README 配置中心 Apollo → Nacos — f2c9323b
