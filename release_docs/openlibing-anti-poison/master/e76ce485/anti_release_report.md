| issueID | issue名称                                                                                                    | 责任人         | 评审结果 | 发布日期   |
| ------- | ------------------------------------------------------------------------------------------------------------ | -------------- | -------- | ---------- |
| #86     | queryPRByScanId: regex match on scan_id bypasses index, causing full collection scan                         | disiqi         | 通过     | 2026-12-30 |
| #87     | 防投毒 PR 扫描队列参数对齐 SCA                                                                               | disiqi         | 通过     | 2026-12-30 |
| #85     | 统一接入 SpotBugs include 白名单并停用 spotbugs:check hook                                                   | LinYP300       | 通过     | 2026-12-30 |
| #241    | [CI] 镜像构建与扫描接入 nightly-schedule-scan 流水线                                                         | LinYP300       | 通过     | 2026-12-30 |
| #15     | [缺陷]: 从nightly的argus扫描结果跳转到openlibing，跳转不到具体的漏洞详情页                                   | LinYP300       | 通过     | 2026-12-30 |
| #93     | 工作流统一升级 code-metrics-action 引用至 v1.1.0                                                             | yanzhaohong    | 通过     | 2026-12-30 |
| #184    | [需求]: 【灰度建设】openlibing框架4个服务灰度发布搭建，gateway服务接口异常告警，vul清理异常日志              | disiqi         | 通过     | 2026-12-30 |
| #235    | fix(operation-log): 优化资源变更日志的采集与批量记录能力                                                     | xiezhiqiang    | 通过     | 2026-12-30 |
| #459    | [缺陷]: nightly流水线配置防投毒扫描，查看扫描报告，点击跳转不是目标页面                                      | disiqi         | 通过     | 2026-12-30 |
| #84     | PR 门禁高并发扫描超时、结果串扰，Git 拉取瞬时失败导致门禁偶发失败                                            | disiqi         | 通过     | 2026-12-30 |
| #78     | feat(review): 新增 PR 评论触发机器人自动确认接口 /open/review/auto-confirm                                   | disiqi         | 通过     | 2026-12-30 |
| #82     | feat(ci): add nightly virus scan task                                                                        | LinYP300       | 通过     | 2026-12-30 |
| #80     | fix: PR 下载目录与扫描工具输入目录路径错位导致扫描无结果                                                     | disiqi         | 通过     | 2026-12-30 |
| #81     | [缺陷]:防投毒的门禁和版本级扫描的屏蔽接口由用户名和userid拼接问题，导致审批人找不到                          | disiqi         | 通过     | 2026-12-30 |
| #222    | [CI] nightly 流水线补充 build 环节（24 仓分批落地）                                                          | LinYP300       | 通过     | 2026-12-30 |
| #20     | 高危漏洞紧急修复--长期                                                                                       | disiqi         | 通过     | 2026-12-30 |
| #73     | [缺陷]: 调用framework查询权限接口缺少projectId接口报错                                                       | Richard-bean   | 通过     | 2026-12-30 |
| #75     | [需求]: openLiBing-防投毒接入统一监控平台/插件支持防投毒扫描提交屏蔽                                         | Richard-bean   | 通过     | 2026-12-30 |
| #405    | [需求]: 【openlibing】ICSL安全送检安全问题修复和加固                                                         | LinYP300       | 通过     | 2026-12-30 |
| #72     | gama/prod 环境 MongoDB TLS 连接失败（合并引入回归）                                                          | Richard-bean   | 通过     | 2026-12-30 |
| #79     | 【安全】修复 CVE-2026-53914 并按环境启用 MongoDB SSL                                                         | Richard-bean   | 通过     | 2026-12-30 |
| #77     | [CI] nightly UT 覆盖率 job 因 setup-jdk 写 /opt/tools/cache 报 EACCES 失败                                   | LinYP300       | 通过     | 2026-12-30 |
| #76     | [全量检查] 接入 SpotBugs / Gitleaks / UT 夜间全量检查                                                        | Yubing0_0      | 通过     | 2026-12-30 |
| #74     | pre-commit 流水线下线标签任务并升级 pre-commit-action 至 v1.1.0                                              | Yubing0_0      | 通过     | 2026-12-30 |
| #68     | [CI] openlibing-anti-poison 接入 UT/build 门禁并升级 pre-commit 门禁                                         | disiqi         | 通过     | 2026-12-30 |
| #69     | <安全漏洞>:测试                                                                                              | disiqi         | 通过     | 2026-12-30 |
| #58     | 【安全】【arugs漏洞挖掘问题】【【M-0002】CI工作流pull_request_target触发且授予id-token写权限无PR作者白名单】 | disiqi         | 通过     | 2026-12-30 |
| #54     | 【安全】【arugs漏洞挖掘问题】【问题屏蔽审批接口使用客户端可控userId导致越权审批】                            | disiqi         | 通过     | 2026-12-30 |
| #51     | 【安全】【arugs漏洞挖掘问题】【规则更新接口客户端控制用户ID导致授权绕过】                                    | disiqi         | 通过     | 2026-12-30 |
| #45     | 【安全】【arugs漏洞挖掘问题】【规则管理接口缺少认证机制导致任意用户身份伪造】                                | disiqi         | 通过     | 2026-12-30 |
| #49     | 【安全】【arugs漏洞挖掘问题】【项目管理员权限校验依赖客户端传入userId导致授权绕过】                          | disiqi         | 通过     | 2026-12-30 |
| #32     | 【不安全密码算法】秘钥管理和证书的验证                                                                       | disiqi         | 通过     | 2026-12-30 |
| #50     | 【安全】【arugs漏洞挖掘问题】【规则创建接口客户端控制用户ID导致授权绕过】                                    | disiqi         | 通过     | 2026-12-30 |
| #57     | 【安全】【arugs漏洞挖掘问题】【【M-0001】Nacos配置中心明文传输且敏感配置无客户端鉴权】                       | disiqi         | 通过     | 2026-12-30 |
| #43     | 【安全】【arugs漏洞挖掘问题】【防投毒扫描端点信任客户端userId参数绕过认证】                                  | disiqi         | 通过     | 2026-12-30 |
| #46     | 【安全】【arugs漏洞挖掘问题】【问题屏蔽接口缺少身份认证导致权限绕过】                                        | disiqi         | 通过     | 2026-12-30 |
| #53     | 【安全】【arugs漏洞挖掘问题】【对外接口缺少授权检查导致任意用户可调用】                                      | disiqi         | 通过     | 2026-12-30 |
| #48     | 【安全】【arugs漏洞挖掘问题】【ActionPR接口无权限验证可被滥用触发扫描】                                      | disiqi         | 通过     | 2026-12-30 |
| #47     | 【安全】【arugs漏洞挖掘问题】【对外接口无认证保护可导致资源滥用与信息泄露】                                  | disiqi         | 通过     | 2026-12-30 |
| #71     | 删除 4 个已废弃且无权限控制的查询接口                                                                        | disiqi         | 通过     | 2026-12-30 |
| #70     | 任务规则集更新接口缺少规则集归属社区一致性校验                                                               | disiqi         | 通过     | 2026-12-30 |
| #42     | 【安全】【arugs漏洞挖掘问题】【Action PR扫描端点缺乏认证导致资源滥用和未授权访问】                           | disiqi         | 通过     | 2026-12-30 |
| #44     | 【安全】【arugs漏洞挖掘问题】【PR扫描端点缺少认证保护导致未授权访问和拒绝服务】                              | disiqi         | 通过     | 2026-12-30 |
| #1      | 【openlibing-sbom】gitcode-action插件形式实现sbom扫描任务                                                    | z_awei         | 通过     | 2026-12-30 |
| #14     | openLiBing代码仓全面接入代码度量扫描插件                                                                     | yanzhaohong    | 通过     | 2026-12-30 |
| #56     | 添加 开源漏洞和license扫描 相关插件配置                                                                      | LinYP300       | 通过     | 2026-12-30 |
| #223    | 【openLiBing】数据级权限管控能力建设                                                                         | zhuangzt       | 通过     | 2026-12-30 |
| #120    | 【openLiBing】全局操作日志能力建设                                                                           | zhuangzt       | 通过     | 2026-12-30 |
| #119    | pre-commit 流水线 checkout 被 PR 安全策略拦截（CHECKOUT.00010012）                                           | disiqi         | 通过     | 2026-12-30 |
| #37     | feat(api-scan): 接入接口兼容性扫描 workflow                                                                  | eamon_xue      | 通过     | 2026-12-30 |
| #29     | [缺陷]:防投毒版本扫描的替换成各个社区的token，不再使用配置中心的token                                        | disiqi         | 通过     | 2026-12-30 |
| #28     | Bump pre-commit action to v1.0.1                                                                             | Yubing0_0      | 通过     | 2026-12-30 |
| #26     | [缺陷]: 修改MongoDB的配置                                                                                    | disiqi         | 通过     | 2026-12-30 |
| #27     | codeql 下线                                                                                                  | disiqi         | 通过     | 2026-12-30 |
| #24     | Replace pre-commit secret detection tool with gitleaks                                                       | Yubing0_0      | 通过     | 2026-12-30 |
| #63     | [需求]: 新增AGENTS.md文档                                                                                    | Richard-bean   | 通过     | 2026-12-30 |
| #23     | [缺陷]:高危漏洞修复&&fastjson开启safamode                                                                    | LinYP300       | 通过     | 2026-12-30 |
| #141    | [需求]: codeql试点落地                                                                                       | Yubing0_0      | 通过     | 2026-12-30 |
| #21     | [缺陷]: 废弃接口下线                                                                                         | qq_39751731    | 通过     | 2026-12-30 |
| #19     | [缺陷]: 命令注入漏洞修复                                                                                     | Richard-bean   | 通过     | 2026-12-30 |
| #6      | [需求]: 归档master                                                                                           | wurq           | 通过     | 2026-12-30 |
| #16     | OpenLiBing落地开源代码检查能力                                                                               | disiqi         | 通过     | 2026-12-30 |
| #12     | 迭代代码归档回合master-长期                                                                                  | Richard-bean   | 通过     | 2026-12-30 |
| #39     | 迭代代码归档master-长期                                                                                      | codechentao    | 通过     | 2026-12-30 |
| #11     | [需求]: 可疑组件删除修改文件权限，三方组件https连接，apollo连接                                              | fengchen201805 | 通过     | 2026-12-30 |
| #9      | [需求]: openLibing-防投毒模块功能增强，增加权限管控                                                          | fengchen201805 | 通过     | 2026-12-30 |
| #7      | [需求]: 全链路https整改                                                                                      | gcw_cSCqezXA   | 通过     | 2026-12-30 |
| #2      | [需求]: 【框架】鉴权框架支持配置免鉴权接口白名单                                                             | codechentao    | 通过     | 2026-12-30 |
