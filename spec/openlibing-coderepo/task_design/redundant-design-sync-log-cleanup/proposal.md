# proposal：清理冗余接口调用、异常日志

- 需求名称（逐字）：`【openlibing】SRE-清理冗余接口调用、异常日志`
- 目标仓：`openlibing/openlibing-coderepo`
- 关联 Issue：openlibing/openlibing-coderepo#336
- 变更目录：`redundant-design-sync-log-cleanup`

## 1. 需求背景

生产环境 openlibing-coderepo 持续向 openlibing-design-api-management 发起 `update-repo` 调用并稳定报错。基于 LTS 近 24 小时（2026-12-06 11:33 — 2026-12-07 11:31）日志统计：

- 命中 1588 条，其中 ERROR 1533 条；
- `update-repo` 401 = 1373 条，429 = 159 条，`add-repo` 401 = 1 条；
- 22/24 小时稳定 60 条/小时（约 1 次/分钟，两实例交替），60s 间隔出现 1354 次；
- 09:44–09:51 出现 5s 重试尖峰（12–14 次/分钟，该小时 429=91），429 是 401 高频重试的次生结果。

补充 7 天窗口复核（2026-12-02 12:32 — 2026-12-07 11:52，命中 8 万条上限）：update-repo 401 稳定 1,240–1,460 条/天（约 1 次/分钟），update-repo 429 为 80–370 条/天；add-repo 429 有 11,606 条集中在 2026-12-03 21:49–22:24，属于一次性批量新增触发的限流风暴，本期不纳入；其他错误族（ubmc token、GitCode API 401、Not Found Project）链路不同，另行跟踪。7 天结论与 24h 样本一致，本期范围不变。

根因有两点：一是 `RepoServiceImpl#executePostUpdateActions` 在每次 `update-repo` 请求后无条件调用 `syncDesignProject`，与设计同步无关的字段更新也会触发远程调用；二是 `syncDesignProject` 的 catch 块吞掉异常，只打印 message，缺少定位字段，且可预期失败与真实异常一律记为 ERROR。

## 2. 功能描述

仅修改 `openlibing-coderepo`，聚焦调用治理与日志规范化：

1. **更新链路按字段差异跳过设计同步**：新增仓库（add）保持必调；编辑仓库（update）仅在 design 同步相关字段发生实际变化时调用 `updateRope`，相关字段包括 repoUrl、platform、repoName、repoLanguage、projectId、projectName、platformOwner、autoTriggerDesignScan，以及本次编辑了 accessToken。无变化时跳过调用并记录 DEBUG 日志。
2. **异常日志规范化**：捕获 Feign 异常并按 HTTP 状态分级——401/403/429 记为 WARN，其余异常保持 ERROR；统一补充 repoId、projectId、type、status。
3. **范围外（不做）**：不修改鉴权协议与令牌获取/解密逻辑；不新增 429 退避、重试或 Feign fallback；不调整 design 服务超时配置；不引入日志节流组件。

## 3. 验收标准

- [ ] 同一仓库仅修改与设计同步无关的字段时，不再调用 design 的 `update-repo` 接口；LTS 中该接口的周期性调用与 401/429 日志显著下降（预期趋近 0）
- [ ] design 相关字段（repoUrl/platform/repoName/repoLanguage/projectId/projectName/platformOwner/autoTriggerDesignScan/accessToken）发生变更时，仍正常触发 `update-repo`
- [ ] add-repo 链路仍正常触发设计同步
- [ ] 设计同步失败日志包含 repoId、projectId、type、HTTP 状态；401/403/429 为 WARN，其他异常为 ERROR
- [ ] 本地编译通过，相关单测与 pre-commit 检查通过
- [ ] 未改动鉴权协议、令牌逻辑，未引入重试/退避/fallback

## 4. 遗留风险

design 侧 401 的根因（令牌失效/权限不足）不在本期修复范围，本期仅消除冗余调用与日志噪声。若后续真实发生设计同步调用，401 仍会以 WARN 形式出现，需另行通过令牌轮换或权限治理处理。
