# gitleaks wrapper 逐文件扫描 + 检出指纹日志增强 — 技术设计

## 方案概述

在 `openlibing/pre-commit-hook-gitleaks` 的 `gitleaks_wrapper.py` 中增强 `main()`：解析命令行时区分 gitleaks **子命令/flag** 与**位置参数（扫描路径/文件）**；当收到多个位置参数（pre-commit `pass_filenames: true` 透传的 PR 变更文件清单）时，对每个文件独立执行 `gitleaks dir <flags> <file>` 并聚合结果，从根本规避 gitleaks `dir` 多参数退化为全仓扫描；同时在逐文件与全量两种模式检出敏感信息时，统一输出"文件 + 规则 ID + 指纹"的可读日志。

## 架构决策

| 决策                   | 选择                                                                   | 理由                                                                                                                           |
| ---------------------- | ---------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| 逐文件 vs 单次全量判定 | 按**位置参数数量**：`len(paths)<=1` 单次透传；`len(paths)>1` 逐文件    | pre-commit 在同一配置下，PR 传变更文件（多）、nightly `dir .`（单 `.`）——数量天然区分增量/全量意图                             |
| 到达方式               | wrapper 内部解析，不动 pre-commit 配置结构                             | 保持 `.pre-commit-config.yaml` 简洁（`args: [dir, --redact, --config, .gitleaks.toml, --no-banner]` + `pass_filenames: true`） |
| 指纹日志               | wrapper 捕获 gitleaks 输出并转发 + 在逐文件间打印分隔标注              | 每个文件扫描结果可追踪；`dir .` 全量也透传 gitleaks 原生输出                                                                   |
| 兼容旧调用             | 无参数时默认 `dir . --verbose`；单路径透传原样                         | 避免破坏尚未迁移仓的既有行为                                                                                                   |
| flags 透传             | 逐文件时每个文件都携带同样 flags（`--config/--redact/--no-banner` 等） | 保证规则集一致                                                                                                                 |

## 涉及文件

| 文件                                        | 操作           | 说明                                                                              |
| ------------------------------------------- | -------------- | --------------------------------------------------------------------------------- |
| `gitleaks_wrapper.py`                       | 修改（核心）   | `main()` 增加参数解析（flags/paths 拆分）与逐文件扫描 + 指纹日志                  |
| `gitleaks_wrapper.py`                       | 修改           | 增加 `_parse_args`、`_run_scan_file`、`_print_findings` 辅助函数                  |
| `.pre-commit-hooks.yaml`                    | 不改           | `entry: gitleaks-wrapper` 不变；`pass_filenames: false` 由各仓 config 覆盖为 true |
| `openlibing-common/.pre-commit-config.yaml` | 修改（验证用） | gitleaks hook 设 `pass_filenames: true`（已改回）                                 |
| `openlibing-sca/.pre-commit-config.yaml`    | 修改（验证用） | 同上（已改回）                                                                    |

## 实现逻辑设计

```
main():
  binary = _find_or_download()
  argv = sys.argv[1:]
  若 argv 为空 → 单次 `gitleaks dir . --verbose`（兼容旧行为）
  否则：
    subcmd, flags, paths = _parse_args(argv)    # 拆分子命令(dir)、flags、位置参数
    若 len(paths) <= 1:
        单次透传 [binary]+subcmd+flags+(paths 或 ["."])      # dir . 全量 / 单文件
        exit(returncode)
    否则（多文件，PR 增量）:
        leaked = []
        for f in paths:
            r = _run_scan_file(binary, subcmd, flags, f)   # print 每文件分隔标注
            若 r 泄漏 → leaked.append(f)
        打印汇总（文件 + 指纹）
        exit(1 if leaked else 0)
```

`_parse_args(argv)`：

- 首遇到非 `-` 且是 `dir`/`git`/`stdin` → 子命令
- `/^-/` 开头 → flag；带值 flag（`--config <x>`、`--log-opts <x>`、`-c`、`-o`、`-s` 等）会吞下一个参数
- 其余 → path 收集

`_run_scan_file` 指纹日志：

- 每个文件执行前打印 `--- gitleaks scanning: <file> ---`
- 执行后按 returncode 打 `--- <file>: LEAKED  (rule=<RuleID> line=<StartLine> fingerprint=<Fingerprint>) ---` 或 `--- <file>: clean ---`
- 通过 `gitleaks --report-format json` 解析命中详情（规则/行号/指纹），或透传 gitleaks stdout

## 数据模型设计

无持久化数据模型。运行时仅需命令行参数分类，常量定义 OPTIONAL_VALUE_FLAGS 集合。

## 性能设计

- **PR 增量（多文件）**：每个文件一次 `gitleaks dir` 进程。PR 变更文件通常 ≤ 几十个，单文件扫描毫秒级，可接受。
- **nightly 全量（单 `.`）**：单次 `gitleaks dir .` 全仓，无逐文件开销。
- 逐文件仅在 `len(paths)>1` 时触发，天然避免全仓文件逐文件化。

## API 接口设计

无对外 API 变化。`gitleaks-wrapper` CLI 语法保持：

```
# 兼容（无参数）：
gitleaks-wrapper
# 单路径（全量 dir . / 单文件）：
gitleaks-wrapper dir <flags...> (.|<file>)
# 多文件（逐文件扫描）：
gitleaks-wrapper dir <flags...> <file1> <file2> ...
```

## 安全设计

- 不新增硬编码凭证；wrapper 只包装 gitleaks 二进制调用
- 指纹日志打印的是 gitleaks 输出的脱敏值（`--redact` 已启用），不打印原始 secret 内容
- 透传路径用 `subprocess` 参数数组（非 shell 拼接），规避注入
- 保持 `.gitleaks.toml` 规则语义不变，逐文件扫描只是执行方式变化

## 风险 & 缓解

| 风险                  | 缓解                                                            |
| --------------------- | --------------------------------------------------------------- |
| 逐文件多进程开销      | 仅在 PR 增量（文件少）时触发；nightly 全量仍是单次              |
| 指纹日志信息过载      | 按文件聚合汇总，末尾打印泄漏文件清单                            |
| CI Windows/Linux 差异 | wrapper 已跨平台（shutil.which / subprocess），保持参数数组方式 |
| 既有仓无参数调用回退  | 保留"无参数 → dir . --verbose"默认分支                          |

## 跨仓影响

- **直接**：`pre-commit-hook-gitleaks` wrapper 增强。
- **联动**：19 仓 `.pre-commit-config.yaml` gitleaks hook 需设 `pass_filenames: true`（common/sca 已改回）；nightly 用 `.pre-commit-nightly-config.yaml` 的 `dir .` 全量。
- **行为**：PR 门禁 gitleaks 从"误退化全量"修正为"真逐文件增量"；检出日志从 `leaks found: N` 升级为按文件/指纹可读输出。
