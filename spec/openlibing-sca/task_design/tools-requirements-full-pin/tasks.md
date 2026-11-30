# tools-requirements-full-pin — 实现任务

## 进度: 5/5 complete

- [x] Task 1: tools/OSSinfo_extraction/requirements.txt 重写为 80 包全量 == pin，头注释记录直接依赖（scancode-toolkit==32.5.0、chardet==7.7.0）、运行时约束来源与 uv pip compile 一致性校验 / 升级命令
- [x] Task 2: tools/license-scanner/requirements.txt 重写为 83 包全量 == pin，16 条直接依赖版本全部保留（包名规范化为小写规范名），头注释同上
- [x] Task 3: 解析目标锁定容器实际环境（--python-version 3.11.6 / --python-platform linux / 清华 PyPI 源），并叠加 Dockerfile 手工 pin 层约束（pluggy==1.6.0、pdfminer-six==20260107、fingerprints==1.0.3），规避 soupsieve 回退到含 CVE 版本
- [x] Task 4: tools/OSSinfo_extraction/pyproject.toml 的 chardet 由 >=3.0.0 收敛为 ==7.7.0，与 requirements.txt 直接依赖一致
- [x] Task 5: 验证——重解析 pin 集合与文件 100% 一致（80/80、83/83）、原 18 条直接依赖齐全、运行时约束校验通过、pre-commit 门禁全部通过

## 交付记录

- PR：openlibing/openlibing-sca#401（https://gitcode.com/openlibing/openlibing-sca/merge_requests/401）
- 分支：ms_python → master，已合并
- 标签：ai-assisted / lgtm / approved
- 变更规模：+186 -16，3 文件（4 commits）
