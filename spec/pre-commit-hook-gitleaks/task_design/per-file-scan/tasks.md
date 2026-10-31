# gitleaks wrapper 逐文件扫描 + 检出指纹日志增强 — 实现任务

## 进度: 0/5 complete

- [ ] Task 1: `gitleaks_wrapper.py` 增加 `_parse_args`（拆分 子命令/flags/位置参数；带值 flag 集合常量化）
- [ ] Task 2: `main()` 增加"多文件逐文件扫描"分支（每个文件独立 `gitleaks dir`，聚合 exit 码）
- [ ] Task 3: 指纹日志增强——逐文件打印 `scanning/LEAKED/clean` 标注；`dir .` 全量透传 gitleaks 原生输出；统一末尾"泄漏文件清单"
- [ ] Task 4: 本地验证（多文件增量 + 单路径全量 + 无参数默认三场景）
- [ ] Task 5: common/sca `.pre-commit-config.yaml` 复核（`pass_filenames: true` 与 wrapper 联动），创建 wrapper 业务 PR
