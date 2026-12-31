| issueID                                                                                  | issue名称                                                             | 责任人      | 评审结果 | 发布日期   |
| ---------------------------------------------------------------------------------------- | --------------------------------------------------------------------- | ----------- | -------- | ---------- |
| [openlibing-sbom-action#13](https://gitcode.com/openlibing/sbom-action/issues/13)        | feat(sbom-action): 多仓 nightly SBOM 插件升级与制品归属跟踪           | Chenmingxu  | 通过     | 2026-12-31 |
| [openlibing-coderepo#375](https://gitcode.com/openlibing/openlibing-coderepo/issues/375) | 缺陷：APIG 分支度量原始指标「重复文件数」分子分母口径与平台展示不一致 | qq_25027825 | 通过     | 2026-12-31 |

## 关联合并请求

- https://gitcode.com/openlibing/openlibing-coderepo/merge_requests/438 ：ci(nightly): upgrade sbom-action to v1.2.0（关联 openlibing/sbom-action 第 13 号 Issue）
- https://gitcode.com/openlibing/openlibing-coderepo/merge_requests/439 ：fix(metrics): derive duplicatedFileCount from file detail identical groups（修复缺陷 openlibing-coderepo 第 375 号，父需求第 373 号）

## 说明

- release_20261231_bugfix 为主干快照（头 d672cf53），相对上一发布 release_20261229_iter2 的增量仅为上述 2 个合并请求；其余已合并内容见 release_20261229_iter2 发布文档。
