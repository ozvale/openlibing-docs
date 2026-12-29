| issueID | issue名称                                                                     | 责任人     | 评审结果 |
| ------- | ----------------------------------------------------------------------------- | ---------- | -------- |
| #213    | feat(sbom): 支持社区配置任意制品维度                                          | Chenmingxu | 通过     |
| #214    | 【openlibing】灰度环境搭建和切换：openlibing-sbom 灰度架构接入                | xuezh1679  | 通过     |
| #215    | 【openlibing-sbom】记录SBOM数据来源                                           | xsyj       | 通过     |
| #221    | fix(sbom): 清理残留 running step 防止解析任务重试空转，放宽流水线链接字段限制 | xsyj       | 通过     |
| #222    | 统一接入 SpotBugs include 白名单并停用 spotbugs:check hook                    | LinYP300   | 通过     |
| #223    | 修复漏洞刷新与制品改名并发导致 raw_sbom 卡在 VUL_REFRESHING                   | xsyj       | 通过     |

> 注：以下 7 个合入 master 的 PR 不列入本表：
>
> - !236 fix(operation-log): 区分建品写入与同名查询并限制快照字段（xiezhiqiang，2026-12-24）：无关联 issue，对应跨仓 spec openlibing-framework/task_design/operation-log-large-data
> - !237 refactor(mq): simplify MQ config with always-on TLS and required port（Chenmingxu，2026-12-24）：关联本仓 issue #201，已在上期发布文档 release_20261215_iter1 中登记，本期不重复列出
> - !238 ci(code-metrics): 升级 code-metrics-action 引用至 v1.1.0（yanzhaohong，2026-12-25）：关联跨仓 issue openlibing/code-metrics-action#93，非本仓 issue
> - !239 【openLiBing】openlibing后端服务鉴权提供统一方案：sbom menuUrl 动态获取（Yang-Pan，2026-12-25）：关联跨仓 issue openlibing/openlibing-coderepo#368，非本仓 issue
> - !242 chore(ci): 升级 argus-action 至 v1.0.5（LinYP300，2026-12-28）：关联跨仓 issue openlibing/vulnerability-hunting-action#15，非本仓 issue
> - !243 chore(deps): 升级 openlibing-common 至正式版本 1.0.21.9（xiezhiqiang，2026-12-28）：关联跨仓 issue openlibing/openlibing-common#85，非本仓 issue
> - !244 ci(nightly): add image build and scan job to nightly workflow（LinYP300，2026-12-29）：关联跨仓 issue openlibing/openlibing-framework#241，非本仓 issue
