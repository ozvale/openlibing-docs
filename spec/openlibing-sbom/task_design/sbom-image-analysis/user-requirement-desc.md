【特性背景】
1、当前sbom支持C/C++,JAVA等主流语言构建出的软件包产物的分析，暂不支持对镜像成分的分析。
【特性价值】
支持对镜像的成分分析，归在openlibing-sbom页面展示
【特性详情】
1、支持镜像的成分分析，具体分析工具选型可以考虑使用syft，trivy 中选择，分析选择
2、通过gitcode acition流水线适配改造，改造sbom-action，支持扫描镜像，并上传sbom数据
3、支持在sbom中导出镜像的成分分析报告，报告中至少包含：三方工具名称、licence、version、purl

【调研评审点】
1、工具选型：第一你要先对syft，trivy 等分析工具进行评估，选择一个更符合需求的工具。目前我已经在本地电脑的：C:\Users\z30087221\Desktop\sbom-image-analysis-p0 目录下测试了这两个工具，请你进行二次执行继续评估，给出选型建议，结果需要呈现在设计文档中。
2、sbom-action 插件中要扫描的用户的镜像怎么获取？你也请给出业界较好的方案。是在docker中生成，还是从用户本地拉取？

【结果】
1、请你生成设计文档，包含工具选型、sbom-action 插件的改造方案、sbom-action 插件的配置项等。
2、同步生成：design-review.html,需要和领导进行可视化评审。
