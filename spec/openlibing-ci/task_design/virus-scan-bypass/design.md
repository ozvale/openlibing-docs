# virus-scan-bypass — 技术设计

## 方案概述

重写 `build/check/virus.sh` 判定与防护逻辑：退出码驱动判定 + 显式扫描上限 + 严格 shell 模式 + 输入校验 + mktemp/trap 生命周期管理，保持调用契约（`$1 repo`、`$2 build_tag`、`SHARE_PATH` 环境变量）不变。

## 架构决策

| 决策                                                                                                             | 原因                                                                  |
| ---------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| 以 clamscan 退出码为准，`rc=2` 时检查日志 `Heuristics.Limits.Exceeded` 区分超限与执行错误                        | 根因①：grep 文本判定无法区分"超限跳过"与"真干净"                      |
| 显式上限 `--max-filesize=2G --max-scansize=4G --max-files=200000 --max-scantime=1800000 --alert-exceeds-max=yes` | 根因②：默认 100M 上限静默跳过大产物；放大上限并告警兜底               |
| `set -euo pipefail`，clamscan 调用段临时 `set +e` 捕获退出码                                                     | 根因③：mkdir/cp/apt 失败被忽略；clamscan 非零不能直接触发 set -e 短路 |
| `repo`/`build_tag` 校验 `^[A-Za-z0-9._-]+$` 且不含 `..`；`SHARE_PATH` 非空目录校验                               | 根因④：防 `rm -rf` 越界删除与 `cp -rf /*` 扩散                        |
| `mktemp -d` + `trap 'rm -rf "$WORK_DIR"' EXIT`                                                                   | 替代固定 `/opt/cirus-san` 路径的手工 rm -rf，任意退出路径均清理       |
| 单次 clamscan，stdout 重定向到日志文件再 cat                                                                     | 根因⑥：双次扫描浪费一倍时间且首次结果被丢弃                           |
| 保留 `apt install -y clamav clamav-freshclam`                                                                    | 用户确认：不改变流水线环境依赖，issue 建议第 5 条暂不采纳             |

## 涉及文件

| 文件                   | 操作 | 说明                                          |
| ---------------------- | ---- | --------------------------------------------- |
| `build/check/virus.sh` | 修改 | 全量重写（约 24 行 → 约 80 行），仅此一个文件 |

## 风险 & 缓解

- 上限参数与 ClamAV 版本兼容性：`--alert-exceeds-max` 等参数在 ClamAV 0.102+ 均支持，环境为 apt 安装的最新版，兼容；
- `--alert-exceeds-max=yes` 会让超限直接 FAIL（配合退出码判定），属预期收紧行为，正是本修复目的；
- 无法本地运行 ClamAV（Windows 环境）做端到端验证：以 `bash -n` 语法检查 + 逻辑走查交付，实际验证依赖流水线执行，用户自测闭环。

## 跨仓影响

无。
