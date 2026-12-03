# tools-requirements-full-pin

## 需求

`tools/OSSinfo_extraction` 与 `tools/license-scanner` 的 `requirements.txt` 原先只声明直接依赖（合计 18 条），Trivy 的 pip 分析器无法解析 Python 传递依赖，SCA 依赖成分分析遗漏全部间接依赖。本次将两份文件重写为全量 `==` pin 清单（直接依赖 + 传递依赖，80 / 83 个包），由 `uv pip compile` 以容器实际环境（openEuler 24.03-LTS-SP1 + Python 3.11.6 / linux，清华 PyPI 源）解析生成，并同步将 `tools/OSSinfo_extraction/pyproject.toml` 的 chardet 范围声明收敛为固定版本，使 Trivy 等扫描器可直接基于该文件完成依赖成分分析，镜像构建顺带变为可复现。

业务 Issue：openlibing/openlibing-sca#177（PR 标题引用）。

交付 PR：openlibing/openlibing-sca#401（已合并，ms_python → master，https://gitcode.com/openlibing/openlibing-sca/merge_requests/401）。

## 背景

- Trivy 的 pip 分析器不解析传递依赖：requirements.txt 只含直接依赖时（OSSinfo_extraction 2 条、license-scanner 16 条），依赖成分分析遗漏全部间接依赖，开源合规口径不完整。
- 原清单存在范围声明（如 `chardet>=3.0.0`），实际安装版本随时间漂移，扫描结论与镜像实际内容可能不一致。
- Dockerfile 存在手工 pin 层运行时约束（`pluggy<1.7.0`、`pdfminer.six==20260107`、`fingerprints==1.0.3`），与 requirements.txt 分离维护，缺少单一事实来源。

## 验收标准

- [x] `tools/OSSinfo_extraction/requirements.txt` 重写为 80 个包的全量 `==` pin，`tools/license-scanner/requirements.txt` 重写为 83 个包的全量 `==` pin
- [x] 原 18 条直接依赖全部保留且版本不变（`PyYAML` / `GitPython` / `pdfminer.six` 等包名规范化为小写规范名，版本不变）
- [x] 重解析验证：两份文件作为 `uv pip compile` 输入重新解析，pin 集合与文件 100% 一致（80/80、83/83），无冲突、无缺失
- [x] 运行时约束校验：`pluggy==1.6.0`（满足 <1.7.0）、`pdfminer-six==20260107`、`fingerprints==1.0.3`，与 Dockerfile 手工 pin 层一致
- [x] `tools/OSSinfo_extraction/pyproject.toml` 的 chardet 由 `>=3.0.0` 收敛为 `==7.7.0`，与 requirements.txt 直接依赖一致
- [x] 头注释记录直接依赖清单、运行时约束来源、一致性校验 / 升级命令，并说明解析必须使用容器实际版本 3.11.6（soupsieve>=3.0.2 要求 Python>=3.11.5，按 3.11.0 解析会回退到含 CVE-2026-126190 / CVE-2026-126191 的 soupsieve==2.10）
- [x] Dockerfile 安装命令不变（仍为 `pip3 install -r requirements.txt`），构建期既有 `pip3 check && scancode --version` 校验继续兜底
- [x] pre-commit 门禁全部通过（trailing-whitespace / gitleaks / spotless / checkstyle / spotbugs / pmd）

## 影响范围

- openlibing-sca 仓 `tools/` 目录：`tools/OSSinfo_extraction/requirements.txt`、`tools/license-scanner/requirements.txt`、`tools/OSSinfo_extraction/pyproject.toml`；Dockerfile 不修改，安装命令不变
- 接口契约变化：无（纯依赖清单变更，无代码 / 接口 / 数据模型 / 行为变化）；效果是镜像依赖内容固化、构建可复现、Trivy 成分分析覆盖传递依赖
