# sbom-action 镜像成分分析（sbom-image-analysis）需求提案

关联 Issue: https://gitcode.com/openlibing/openlibing-sbom/issues/212

> 原始需求记录见同目录 [user-requirement-desc.md](user-requirement-desc.md)（留痕）；本文为整理后的需求背景与验收标准。技术方案见 [design.md](design.md)，评审串讲材料见 [design-review.html](design-review.html)，工具选型实证复核见 [user-tool-select-analyze.md](user-tool-select-analyze.md)。

## 1. 需求背景

openlibing-sbom 平台当前支持 C/C++、Java 等主流语言构建出的软件包产物分析，暂不支持容器镜像的成分分析；sbom-action 插件（v1.1.0）仅有源码/制品目录扫描（`trivy fs`）一种模式。

## 2. 特性价值

支持对容器镜像的成分分析，结果归入 openlibing-sbom 页面展示，并支持导出镜像成分分析报告。

## 3. 需求详情

1. **工具选型**：在 syft、trivy 中评估选择更符合需求的镜像成分分析工具；用户已完成本地首轮 P0 测试，要求二次执行继续评估，选型结论呈现在设计文档中。
2. **插件改造**：通过 GitCode Action 流水线适配改造 sbom-action，支持扫描镜像并上传 SBOM 数据。
3. **报告导出**：支持在 sbom 中导出镜像的成分分析报告，报告至少包含三方工具名称、license、version、purl。

## 4. 调研评审点

1. 工具选型：对 syft、trivy 等分析工具进行评估（含二次执行验证），给出选型建议，结果呈现在设计文档。
2. 镜像获取：被扫描镜像如何获取（docker 中生成 / 从用户本地拉取），给出业界较好方案。

## 5. 交付与验收标准

| #   | 验收项       | 说明                                                                         | 结论                                                                                                                                                                                                                          |
| --- | ------------ | ---------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | 设计文档     | 包含工具选型（含实证数据）、插件改造方案、配置项，列出具体执行脚本           | design.md 交付（§2 实证数据 / §2.3 插件改造 / §3 配置项 / §2.5 执行脚本清单）                                                                                                                                                 |
| 2   | 评审串讲材料 | design-review.html 可视化评审（与领导评审）                                  | 已完成（2026-12-21 评审对齐 D2 仅本地产物 / D3 单插件开关）                                                                                                                                                                   |
| 3   | 插件兼容性   | 改造不影响 sbom-action 正常功能，兼容老版本 workflow                         | `scan-mode` 缺省 `source`，存量 workflow 零改动（design.md §3.1）                                                                                                                                                             |
| 4   | 插件交付     | `scan-mode=image` 支持 docker-save tar 与 OCI layout 目录两种本地产物形态    | 业务 PR [openlibing/sbom-action 第 20 号 PR](https://gitcode.com/openlibing/sbom-action/merge_requests/20)（已合入）+ [第 22 号 PR](https://gitcode.com/openlibing/sbom-action/merge_requests/22)（超时保护补齐）；单测 64/64 |
| 5   | 端到端验证   | zlib 仓 tar / OCI layout 两条 e2e 流水线扫描 13GB 级 CANN 镜像上报 beta 平台 | 已完成（两形态均成功上报并页面展示）                                                                                                                                                                                          |
| 6   | 报告导出     | 镜像成分报告含三方工具名称、license、version、purl 列                        | openlibing-sbom 仓导出扩展（design.md §5），跨仓待实施                                                                                                                                                                        |

## 6. 边界

- 镜像获取仅支持本地产物（docker-save tar / OCI layout 目录），不提供 registry 引用直拉（2026-12-21 领导评审拍板，design.md D2）。
- 平台侧报告导出列扩展属 openlibing-sbom 仓独立交付，不阻塞插件改造合入。
