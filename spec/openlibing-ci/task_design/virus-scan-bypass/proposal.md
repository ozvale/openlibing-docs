# virus-scan-bypass

## 需求背景

Issue #20（https://gitcode.com/openlibing/openlibing-ci/issues/20）指出 `build/check/virus.sh` 病毒扫描门禁存在绕过漏洞：

- 结果判定依赖 `grep "Infected files: 0"` 而非 clamscan 退出码，超限跳过与真干净两种情况输出完全相同；
- 未显式设置扫描上限（ClamAV 默认单文件 100M），超限文件被静默跳过仍 `exit 0`，恶意内容可藏于大文件绕过门禁；
- 同一次检查执行两次 clamscan，第一次退出码被丢弃。

## 功能描述

修复 `build/check/virus.sh` 的判定逻辑与安全缺陷（核心修复范围）：

- 以 clamscan 退出码为准判定结果（0 干净 / 1 发现病毒 / 2 错误，含超限识别）；
- 显式设置扫描上限并开启超限告警（`--max-filesize=2G --max-scansize=4G --max-files=200000 --max-scantime=1800000 --alert-exceeds-max=yes`）；
- `set -euo pipefail` + 变量加引号 + `repo`/`build_tag` 输入校验（仅允许 `[A-Za-z0-9._-]`，禁止 `..` 与 `/`，`SHARE_PATH` 非空且为目录）；
- `mktemp -d` + `trap` 清理，替代固定路径 `rm -rf`；
- 只扫描一次，保留完整日志与 summary。

不做的（用户确认取舍）：

- 不移除脚本内 `apt install clamav`（保持现有流水线环境依赖不变，issue 建议第 5 条暂不采纳）；
- 不迁移 `clamav-action`（issue 建议第 7 条，属可评估项，超出本次范围）。

## 验收标准

- [ ] 超过扫描上限的文件（含 100M+ fat jar）使脚本以非零退出，门禁不再放行；
- [ ] 发现病毒（退出码 1）时脚本非零退出并输出感染详情；
- [ ] 干净文件（退出码 0）时脚本零退出；
- [ ] `repo`/`build_tag` 含 `..`、`/` 或非法字符时直接拒绝，不触碰文件系统；
- [ ] `SHARE_PATH` 未设置/为空/非目录时直接报错退出，不发生 `cp -rf /*`；
- [ ] 脚本只执行一次 clamscan，完整日志输出到控制台；
- [ ] 临时目录通过 `mktemp -d` 创建，脚本任意退出路径均触发清理。

## 影响范围

- `openlibing-ci` 仓 `build/check/virus.sh` 单文件（调用方式不变：`virus.sh <repo> <build_tag>`，环境变量 `SHARE_PATH` 不变）；
- 无跨仓影响，无接口/数据模型变化。
