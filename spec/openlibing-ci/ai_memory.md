# openlibing-ci — 可复用经验（ai_memory）

仅沉淀经过验证且会复用的规则。

## 构建链路（build.sh / docker build）

- **master 构建必须带 `export DOCKER_BUILDKIT=0`**（docker login 之后、docker build 之前）。缺失时 CI 容器内 buildx 插件的 default 实例（docker-container driver）接管 docker build：读不到 daemon 本地镜像缓存与 daemon.json 加速源（强制访问 Docker Hub → 无法外网节点 i/o 超时），且产物不落本地 daemon 导致 tag/push 失败。legacy builder 直读本地缓存、产物直接进 daemon，与 SWR 推送链路兼容。源自 Issue #21 / PR #75 实测验证（2026-12-07，gamma05 节点）。
- 个人开发分支（如 zq_20260717）上的修复必须及时合入 master，否则流水线切换到 master 分支构建时问题复现（2026-12-07 构建失败即此因，两任务 j_zL1Q0J6D 成功 / j_OkX8sP4Q 失败的唯一变量）。

## 病毒扫描（virus.sh / ClamAV）

- ClamAV 实扫 fat jar 的耗时量级：175 MB jar（解压后 820 MiB 扫描量，4.67:1）约 11 分钟（~1.27 MiB/s）。clamscan 单线程且每次运行重载 360 万签名库，此速度属正常，勿误判为卡死（输出重定向到日志文件时扫描期间控制台静默）。大产物需确认 `--max-scantime`（当前 30 分钟）与流水线 stage 超时均留有余量。
- 绝不能用 `grep "Infected files: 0"` 做门禁判定：文件超限被跳过时该文本照样出现（Issue #20 的绕过根因）。必须按退出码判定：0 干净 / 1 发现病毒 / 2 错误（可检索日志 `Heuristics.Limits.Exceeded` 区分超限）。
