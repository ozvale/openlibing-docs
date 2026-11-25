# github-accel 共享存储异常韧性与 worker 稳健性 — 归档

## 关联

- 业务 Issue：https://gitcode.com/openlibing/hidevlab-transport-service/issues/128
- 业务 PR：https://gitcode.com/openlibing/hidevlab-transport-service/merge_requests/222
- 合入提交：https://gitcode.com/openlibing/hidevlab-transport-service/commit/88c0116af289732c8cb8f9ae00fe2f73fabd98a8
- docs PR：https://gitcode.com/openlibing/openlibing-docs/merge_requests/1434

## 归档日期

2026-11-25

## 交付概要

- 分支 `fix-github-accel-guard`，43 个业务提交，7 个文件（3 个脚本/模块 + CLI + 测试），`+2581 / −173`。
- 主题分六块：共享写硬化、单一写方、worker 生命周期、选优与配额、凭据与可观测性、评审驱动修正。
- 关键提交（permalink）：
  - tmp 泄漏与有界失败：https://gitcode.com/openlibing/hidevlab-transport-service/commit/fe836952f53a46f4d3051c664659b64b518cea40
  - 子进程不持锁/管道：https://gitcode.com/openlibing/hidevlab-transport-service/commit/264cfdbcfdabb5b99f58cd59d548ddd1205c6134
  - 单一写方：https://gitcode.com/openlibing/hidevlab-transport-service/commit/fff426de3902ae7f32e17ae17c85f3a7d8025953
  - worker 换代与自更新：https://gitcode.com/openlibing/hidevlab-transport-service/commit/0306f58c9f76be2d7c40af4198ff969c03780981
  - meta 单飞缓存：https://gitcode.com/openlibing/hidevlab-transport-service/commit/a0788968ce03e96701178ec7fe5fa4ea313726fb
  - 删除控制面 SSH 换代：https://gitcode.com/openlibing/hidevlab-transport-service/commit/98a7d0b70964064f544c4d6e0b0724b26e0d8ae2
  - 锁 fd 与交接验证：https://gitcode.com/openlibing/hidevlab-transport-service/commit/cb0e92b71fb86e1eea4f90b67bae68c1b294fca8
  - 状态 CLI：https://gitcode.com/openlibing/hidevlab-transport-service/commit/465180733cf4d98709f6e91839170dcbc45cfdab
  - 测试补齐：https://gitcode.com/openlibing/hidevlab-transport-service/commit/8c014a3158a6e639b20dc7535724c3fb706f21b8
  - 两段式探测：https://gitcode.com/openlibing/hidevlab-transport-service/commit/4141fc350bedab26e6aa70c959f8b229db4b5783 、https://gitcode.com/openlibing/hidevlab-transport-service/commit/197c8aaeba840b47f109abc4c00842d4ad67387f

## 用户自测/反馈循环中发现并修复的问题

| #   | 问题                                                                         | 发现方式                                              | 修复                                                                                      |
| --- | ---------------------------------------------------------------------------- | ----------------------------------------------------- | ----------------------------------------------------------------------------------------- |
| D1  | 升级后旧格式凭据（无 `ts`）被当作过期整表清空，唯一写方短时失去全部凭据      | 真实环境首启观察 `creds` 由 338B 变 0B                | `_prune_creds` 对 `ts<=0` 保留并补当前时间（`8296869`）                                   |
| D2  | 共享写的合并程序语法错误（pattern-action 被套进 action 块），每次写 `exit 1` | 隔离路径复现 + 打印真实远端输出                       | 抽出 `_merge_awk_program()`，并用真实 `awk` 单测验证（`8296869`）                         |
| D3  | 无活 IP 但失败计数 < 3（块保留）时状态仍写 `strip`，与实际 hosts 不符        | 真实环境状态文件与容器 hosts 交叉核对                 | 新增 `no-alive` 状态，只有真正剥块才 `strip`（`f219a1d`）                                 |
| F1  | 高并发探测把 5s 预算吃满导致可达 IP 被记 `000`                               | 真实环境一次选优 164 候选全 `000`，同 IP 手工请求 200 | sticky + 两段式 + 多数确认（`4141fc3`、`197c8aa`）；1 小时 20 轮对照 median 91.9s → 12.9s |

## 设计偏差与取舍

- **删除了 worker 侧熔断标记**：周期 1h vs 熔断 TTL 300s，窗口从未生效；且失败已有 `_dirty` 与卡死 pid 去重承担。
- **删除了控制面 SSH 巡检换代**：凭据上限 8 条决定了覆盖范围；换代改为建容器触发 + worker 自更新，不再依赖发布动作。
- **`MAX_CREDITS` 128 → 8**：凭据是物理机 root 口令，最小化留存；代价是从不建容器的机器不会被控制面巡检覆盖。
- **不做 systemd/cron 自愈**：避免引入第二套部署面；worker 缺席依赖「下次建容器」恢复。
- **不做 HTTP 三级降级**：IP 数据仍在共享存储，HTTP 层收益不足以抵消接口/寻址/鉴权成本。
- **worker 脚本仍从本地分发目录读取**：共享副本仅回退；脚本来源问题由 #205 的分发链路承接，本 PR 完成对齐。

## 验证证据

- 本地脚本沙箱 `.ga-sim/run_all.sh`：238 项断言全过（含故障注入：挂起 FIFO、只读目录、陈旧 tmp、锁泄漏、换代、状态语义）。
- 单元测试：`pytest tests/test_github_accel.py tests/scripts_dist -q` → 93 passed / 1 skipped；CI 增量行覆盖率 94%（门禁 60%）。
- CI：ut、build、pre-commit、sca、malicious-code-pr-scan 全绿；平台流水线同仓与 fork 场景均已跑通。
- 真实环境：9 组故障场景（正常周期、共享挂起、写路径 7 项、真实写、meta 单飞、换代、重启持久化、状态 CLI、拉起交接）+ 20 轮探测对照；共发现 3 个代码缺陷（D1–D3）与 1 个性能风险（F1），均在本 PR 内修复。

## 遗留与后续

- 凭据 TTL 6h 的填充点只有多容器创建；长时间没有多创建流量时，共享写会停摆。可选：延长 TTL / 单创建也补 / 手工 seed。
- worker 缺席无自愈（systemd/cron 或服务端轻量补拉），下一轮评估。
- `.ga-sim` 尚未进 CI，建议挑 2–3 个核心场景迁移到 `tests/`。
- `github-accel status` 依赖运维机的主机清单文件；没有清单时不可用。
- 上线运维：发布链路铺脚本后，逐台触发一次换代（建容器或显式重启 worker）；存储侧按运维口径处理 `ping-timeout` / `volume heal`；监控 `MISSING/NO-STATE/STALE-SCRIPT` 与共享目录 tmp 数量。

## 经验

- 「有界等待」必须同时满足三件事：**子进程不继承写端/锁 fd**、**等待用 `/proc/<pid>/stat` 判活而不是 `kill -0`**、**超时后不追加不可回收的孤儿**。
- 单写方是降复杂度的最有效手段：两个写方就意味着一套清理逻辑要维护两遍，且修复永远不齐。
- 故障注入必须用真实命令（真实 `awk`、真实 `cat`、真实 `mv`），stub 掉关键命令会把「语法错」测成「通过」。
