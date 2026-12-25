# sbom-action 镜像成分分析（sbom-image-analysis）实现步骤

关联 Issue: https://gitcode.com/openlibing/openlibing-sbom/issues/212

> 实现以 [design.md](design.md) 为基线；业务 PR：[openlibing/sbom-action 第 20 号 PR](https://gitcode.com/openlibing/sbom-action/merge_requests/20)（已合入）、[第 22 号 PR](https://gitcode.com/openlibing/sbom-action/merge_requests/22)（超时保护补齐，待合入）。

## P0 工具选型

- [x] R1 首轮双工具对比（alpine / debian / python / CANN，Windows 本机）
- [x] R2 二次执行验证（8 组扫描全部成功，2026-12-18）
- [x] R3 arm64 MindIE 双镜像决定性实证（cargo 生态检出代差，2026-12-21）
- [x] 选型定案：trivy 定制版，否决 syft（design.md D1）

## 设计

- [x] design.md（工具选型 / 插件改造 / 配置项 / 跨仓影响 / 遗留项）
- [x] design-review.html（领导可视化评审，2026-12-21 对齐 D2 仅本地产物 / D3 单插件开关）
- [x] 本地产物形态实测矩阵（docker-save tar / OCI layout 目录 / OCI archive tar，design.md §2.2）

## sbom-action 插件改造

- [x] `src/index.js`：`scan-mode` / `image-path` 输入解析、形态自动探测（file→tar / dir→OCI layout）、`buildScanArgs` image 分支
- [x] `action.yml`：新增 `scan-mode` / `image-path` 输入声明，version 1.1.0 → 1.2.0，`target-dir` 改 required: false
- [x] `test/*.test.js`：三形态用例 / 互斥校验 / dir 标记校验 / source 回归 / TRIVY_TIMEOUT 优先级用例
- [x] `README.md`：镜像扫描章节 + 示例 workflow
- [x] `dist/index.js`：ncc 重建
- [x] 单元测试 64/64 通过

## 端到端验证（zlib 仓）

- [x] tar 形态 e2e：registry 匿名拉取组装 docker-save tar（13GB CANN 镜像）→ 扫描 → 上报 beta 平台
- [x] OCI layout 形态 e2e：组装 OCI layout → 扫描 → 上报 beta 平台
- [x] 13GB 镜像扫描超时定位与修复：插件内置 trivy `--timeout 30m`，用户 `TRIVY_TIMEOUT` env 配置优先（design.md §2.1）

## 平台侧（openlibing-sbom，跨仓独立交付）

- [ ] 镜像成分报告导出新增「三方工具名称」列 + license 取数口径核对（design.md §5）

## 遗留项

- [ ] trivy 定制构建注入版本号（`--version` 现为 dev，非阻塞）
- [ ] Linux 离线 runner 复测（P0-2，design.md §2.4 / §8）
- [ ] 平台导出 license 取数口径最终确认（declared 主 / concluded 兜底，design.md §5 建议已给）
