# tools-requirements-full-pin — 技术设计

## 方案概述

三处改动构成同一目标——让 requirements.txt 成为镜像依赖的唯一事实来源：

1. **两份 requirements.txt 全量重写**：以原清单为输入，`uv pip compile --python-version 3.11.6 --python-platform linux --no-annotate --index-url https://pypi.tuna.tsinghua.edu.cn/simple/` 一次性解析出直接依赖 + 传递依赖闭合并输出全 `==` pin（OSSinfo_extraction 80 包、license-scanner 83 包），直接依赖版本全部保持原值。
2. **头注释固化维护契约**：每份文件头部记录直接依赖清单、运行时约束来源（Dockerfile 手工 pin 层）、一致性校验命令（重解析不升不降）与升级路径（重建临时输入文件后 `uv pip compile -U`），以及 `--python-version 3.11.6` 的必要性说明。
3. **pyproject.toml 同步收敛**：`tools/OSSinfo_extraction/pyproject.toml` 的 `chardet>=3.0.0` 改为 `chardet==7.7.0`，与 requirements.txt pin 保持一致。

## 关键决策

1. **用 `uv pip compile` 生成而非手工枚举**：传递依赖达 80 / 83 个包且约束关系复杂，手工枚举易漏易错；以原 requirements.txt 为输入可一轮解析出完整闭合，且"以产物为输入重解析结果不变"提供了机器可校验的自洽性。
2. **解析目标锁定容器实际版本 3.11.6 而非 3.11**：soupsieve>=3.0.2（CVE-2026-126190 / CVE-2026-126191 修复线）要求 Python>=3.11.5，按 3.11（=3.11.0）解析会回退到含漏洞的 soupsieve==2.10；容器（openEuler 24.03-LTS-SP1）实际 Python 为 3.11.6，按实际版本解析保证 pin 与镜像安装结果一致，头注释明确警示这一点。
3. **Dockerfile 手工 pin 层并入解析输入**：`pluggy<1.7.0`、`pdfminer.six==20260107`、`fingerprints==1.0.3` 作为约束参与解析（产物中固化为 `pluggy==1.6.0` 等），requirements.txt 与镜像实际安装环境一致，避免 Trivy 扫描误报；license-scanner 的 pdfminer.six 本身即直接依赖，注释中单独说明。
4. **只补传递依赖、不动直接依赖版本**：license-scanner 继续 pin `scancode-toolkit==31.0.1`、`spdx-tools==0.7.0a3`、`packaging==21.3`、`attrs==22.1.0`、`click==8.1.7` 等原版本（与 OSSinfo_extraction 的 `scancode-toolkit==32.5.0` 不同版本并存），行为回归风险控制在最小。
5. **pyproject.toml 的 chardet 收敛为 `==7.7.0`**：范围声明 `>=3.0.0` 与 pin `==7.7.0` 并存会让"pyproject 口径"与"requirements 口径"给出不同结论；统一为固定版本，保持单一事实来源。
6. **Dockerfile 安装命令不变**：仍为 `pip3 install -r requirements.txt`，构建期既有 `pip3 check && scancode --version` 兜底校验继续生效；全量 pin 顺带使镜像构建可复现。

## 涉及文件

| 文件                                      | 操作 | 说明                                                                                                                                                                                               |
| ----------------------------------------- | ---- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| tools/OSSinfo_extraction/requirements.txt | 重写 | 2 条直接依赖（scancode-toolkit==32.5.0、chardet>=3.0.0）扩展为 80 包全量 == pin；头注释记录直接依赖（与 pyproject.toml 一致）、运行时约束、uv pip compile 校验 / 升级命令与 soupsieve 解析注意事项 |
| tools/license-scanner/requirements.txt    | 重写 | 16 条直接依赖扩展为 83 包全量 == pin；直接依赖版本全部保留（PyYAML / GitPython / pdfminer.six 等包名规范化为小写规范名）；头注释同上（pdfminer.six==20260107 本身即直接依赖）                      |
| tools/OSSinfo_extraction/pyproject.toml   | 修改 | dependencies 中 chardet>=3.0.0 收敛为 chardet==7.7.0，与 requirements.txt pin 一致                                                                                                                 |

## 风险 & 缓解

- 传递依赖为当前最新解析结果，相对原先未 pin 状态属正常升级，可能引入新版本缺陷：镜像构建期 `pip3 check && scancode --version` 兜底，异常时构建直接失败，不带病上线。
- 全量 pin 提高后续升级成本（`-U` 无法突破输入 pin，需按"直接依赖 + 运行时约束"重建临时输入文件后重新编译）：属可接受维护成本，换来成分分析完整与可复现构建；升级路径已写入头注释。
- 基础镜像 / Python 版本未来升级时 pin 可能漂移：头注释已固化解析目标（3.11.6 / linux / 清华源），环境升级时按注释重建。

## 跨仓影响

无代码跨仓影响；本 spec 归档到 openlibing-docs 仓（docs PR 提交）。
