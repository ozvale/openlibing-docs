# gitleaks wrapper 逐文件扫描 + 检出指纹日志增强

## 需求背景

组织内 19 仓的 gitleaks 自定义规则推广中，发现 gitleaks `dir` 子命令只接受**单个路径参数**（源码 `cmd/directory.go`：`len(args)==1` 才设扫描路径，传 ≥2 个文件会退化为全仓扫描）。而 pre-commit 的 `pass_filenames: true` 会把 PR 变更文件清单全部透传给 hook：

- **PR 增量门禁**：pre-commit 传多个变更文件 → gitleaks dir 退化全仓扫描 → 存量误报阻塞 PR，且无法做真正的"只查本次 diff"
- **现象溯源**：
  1. 官方 hook（`git --pre-commit --staged`）在 CI 空扫 0 字节（无 staged 内容）；
  2. `git --log-opts origin/master..HEAD` 遭 CI merge commit 语义混用 + 同一命中两种模式重复屏蔽问题，均不可取

**结论**：增强自研 wrapper `openlibing/pre-commit-hook-gitleaks`，实现"逐文件扫描"模式，让 `pass_filenames: true` 真正生效（PR 扫增量、nightly 扫全量），并在检出敏感信息时在日志明确打印是哪个文件/哪条指纹。

## 功能描述（做什么）

1. **wrapper 逐文件扫描**：`gitleaks_wrapper.py` main() 解析多个位置参数（文件清单）时，对每个文件独立执行 `gitleaks dir <file>` 并聚合结果（任一文件泄漏 → exit 1），规避 gitleaks dir 多参数退化全量。
2. **单路径 `dir .` 全量**：仍单次扫描整仓（nightly/全量场景），不逐文件。
3. **检出日志指纹**：**无论逐文件增量还是 `dir .` 全量**，只要检出敏感信息，日志明确打印是哪个文件有问题（含规则 ID / 行号 / 指纹）。
4. **兼容旧调用**：无参数时仍默认 `gitleaks dir . --verbose`，兼容尚未迁移的仓。

## 功能描述（不做什么）

- 不改 gitleaks 默认规则与 `.gitleaks.toml` 语义
- 不做 19 仓自动批量迁移（本次聚焦 wrapper 本体 + common/sca 验证）
- 不引入额外的扫描源（不改 gitleaks 版本等）

## 验收标准

- [ ] pre-commit `pass_filenames: true` 传 ≥2 个文件时，wrapper 逐文件扫描，不退化全仓
- [ ] 多文件场景任一文件泄漏，整体 exit 1，且日志打印泄漏文件清单（文件路径 + 指纹）
- [ ] `dir .` 全量扫描检出时，日志同样打印泄漏文件 + 指纹
- [ ] 无参数调用仍默认 `dir . --verbose`，行为不回退
- [ ] common / 19 仓接入后 PR 增量只扫变更文件、nightly 全量扫全仓（common/sca 验证）

## 影响范围

- `openlibing/pre-commit-hook-gitleaks`（wrapper 本体，功能增强）
- `openlibing-common` 等 19 仓 `.pre-commit-config.yaml`（启用 `pass_filenames: true`）
- 夜间/PR 流水线 gitleaks 行为（增量/全量分流 + 检出日志可读性）

## 关联

- 业务 Issue：https://gitcode.com/openlibing/pre-commit-hook-gitleaks/issues/2
- 前置调研文档：
  - `D:\Notes\现网开发经验教训\PR 与 nightly 用不同 pre-commit 配置区分 gitleaks 检查对象（增量 vs 全量）.md`
  - `D:\Notes\CS-common\pre-commit 参数与行为模式详解.md`
  - `D:\Notes\CS-common\gitleaks 扫描逻辑与配置详解.md`
