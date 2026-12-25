# gitleaks wrapper 逐文件扫描 + 检出指纹日志增强 — 归档

## 关联

- 业务 Issue: https://gitcode.com/openlibing/pre-commit-hook-gitleaks/issues/2
- 业务 PR: https://gitcode.com/openlibing/pre-commit-hook-gitleaks/merge_requests/5
- 前置调研:
  - `D:\Notes\现网开发经验教训\PR 与 nightly 用不同 pre-commit 配置区分 gitleaks 检查对象（增量 vs 全量）.md`
  - `D:\Notes\CS-common\pre-commit 参数与行为模式详解.md`
  - `D:\Notes\CS-common\gitleaks 扫描逻辑与配置详解.md`

## 交付历程

- `5d23a1b` feat(wrapper): support per-file scan with finding-level logs — wrapper 初版：`_parse_args` 拆分 子命令/flags/位置参数；`len(paths)>1` 逐文件扫描；`dir .` 全量单次透传；临时 JSON 报告解析指纹日志；无参数兼容 `dir . --verbose`
- `940974c` fix(wrapper): address review findings #6 #7 #8 — 修复 committer 检视意见：
  - #6：`loc = f.get("file") or paths_hint`（原 `paths_hint or file` 在全量 `dir .` 下恒打印 `-> .`，泄漏文件名永不显现）
  - #7：补全 `_VALUE_FLAGS`（`--enable-rule` 等 strings 值 flag）
  - #8：`--report-path` 显式报告仍提取指纹；逐文件剥离显式报告用独立临时报告防覆写

## 用户自测反馈

-（待补，见 PR 检视处理记录）

## 最终验证

- [x] `_parse_args` 单测：子命令/flags/等号形式/带值 flag/git log-opts
- [x] `dir .` 全量：打印真实泄漏文件 + 规则/行号/指纹（s ca 存量 4 条）
- [x] 逐文件：多文件 2 泄漏 + 1 干净，仅泄漏文件报出，末尾汇总文件清单，exit=1
- [x] 显式 `--report-path` 场景指纹仍输出
- [x] 无参数默认 `dir . --verbose`
- [x] common/sca 接入 `pass_filenames: true` 后 PR 增量 / nightly 全量分流

## 设计偏差与取舍

- **放弃 git --log-opts 增量方案**（曾尝试，遭 CI merge commit 语义混用 + 同命中双模式重复屏蔽）→ 回到 `dir + pass_filenames: true`，由 wrapper 逐文件扫描实现真增量
- **nightly 全量用 `.pre-commit-nightly-config.yaml`（`dir .` 单次）+ PR 用单配置 `pass_filenames: true`**，避免单配置双 hook 的 stage 副作用

## 可复用经验

- gitleaks `dir` 只接受单个路径参数：pre-commit `pass_filenames: true` 透传多文件会退化为全仓扫描
- `.gitleaksignore` 需 LF 行尾 + 纯指纹行（CRLF/注释导致豁免失效）；两种扫描模式 StartLine 基准不同（git diff 增量 vs dir 物理文件行号），需分别登记
- CI forked PR 的 merge ref / `git log <base>..HEAD` 范围语义与本地不同，不宜作为增量基准；应让 wrapper 接收 pre-commit 文件清单做逐文件扫描

## 归档日期

2026-10-31
