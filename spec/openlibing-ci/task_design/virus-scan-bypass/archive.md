# virus-scan-bypass — 最终归档（Phase 5）

归档时间：2026-12-07
关联业务 Issue：https://gitcode.com/openlibing/openlibing-ci/issues/20
关联业务 PR：https://gitcode.com/openlibing/openlibing-ci/merge_requests/74（已合入 master，merge commit `6b21f02`）

## 变更摘要

- **build/check/virus.sh**（commit `b35b886`，+83/-24 重写）：
  1. 结果判定改为 clamscan 退出码（0 放行 / 1 发现病毒 / 2 错误并区分超限与执行错误），替换 grep "Infected files: 0" 文本判定；
  2. 显式扫描上限（max-filesize 2G / scansize 4G / max-files 200000 / scantime 1800000）+ `--alert-exceeds-max=yes`，超限由静默跳过改为拦截；
  3. `set -euo pipefail`（clamscan 段临时 set +e 捕获退出码）；
  4. repo/build_tag 白名单校验（`[A-Za-z0-9._-]` 且禁 `..`）+ SHARE_PATH 非空目录校验，堵路径穿越与 `cp -rf /*`；
  5. `mktemp -d` + `trap EXIT` 替换固定路径 + 手工 rm；
  6. 单次扫描替代双重扫描，完整日志输出。
- **build/build.sh**（commit `a1e4f25` + `d115726`，用户改动）：build_npm 新增 `openlibing-vulnerability-hunting-web`、`openlibing-repos-web` 两个构建分支 + 缩进对齐。

## 验证结果

- `bash -n` 语法检查通过；6 个参数校验分支模拟测试全部符合预期；
- 2026-12-07 流水线实测（openlibing-ci master）端到端通过：
  - 病毒扫描 stage 成功：Data read 175.84 MiB（fat jar），Data scanned 820.95 MiB（解压比 4.67:1），耗时 663s，退出码判定生效（`[virus-scan] 扫描成功，未发现病毒。`）；
  - 修复前该 jar 因 100M 默认上限被静默跳过——实测确认绕过路径已关闭。

## 经验教训 / 遗留优化项（暂不做，已评估）

- clamscan 单线程且每次运行重载 360 万签名库，175MB fat jar 实扫约 11 分钟属正常量级；大产物需关注 30 分钟 scantime 上限与流水线 stage 超时配置；
- 扫描范围含克隆的 CI 仓自身（SHARE_PATH 结构所致），可用 `--exclude-dir=.git` 排除；clamscan.log 应放扫描目录外；`tee` 可实现实时日志。均为小补丁，收益有限暂缓；
- 后续升级项：clamd 常驻 + clamdscan（预计 3-5 倍提速，需 CI 环境改造立项）；扫描移至产物入库时/Nightly 批量（架构级）。

## 复用经验沉淀

见 `spec/openlibing-ci/ai_memory.md`（DOCKER_BUILDKIT 与 ClamAV 耗时两条经验）。
