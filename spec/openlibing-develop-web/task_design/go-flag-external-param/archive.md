# Archive: go/flag 外部参数展示

## 最终结果

已合入 openlibing-develop-web master（2026-12-28）：

| 提交     | 内容                                                                                |
| -------- | ----------------------------------------------------------------------------------- |
| f006cfb8 | feat(interface): go/flag 外部参数展示支持（后缀+参数详情弹窗+双入口+mock样例+单测） |
| 6471949d | feat(interface): 外部参数标识调整为浅黄色 tag（el-tag warning）                     |

## 设计偏差记录

1. 标识形态演进：最初按需求实现纯文本后缀 `  【外部参数】`（两个空格分隔），用户 UI 验证后要求改为浅黄色 tag——采用 `el-tag type="warning"`（浅黄底 #fdf6ec），文字简化为 `外部参数`。
2. 提交流程：经 PR #59（fork 中转）完成评审提交，功能分支 feat/go-flag-external-param 合入 master。
3. 本地联调期间为 mock 数据打通 ApiClient 请求拦截（ApiClient.ts/mockService.ts/apiConfig.ts/vite.config.js），按约定这些运行时开关**不提交**，仅留本地。

## 验证方式

- vitest 全量 31 用例（含新增 5 个）；增量覆盖率无缺口；pre-commit 全过。
- 本地 dev server（mock 模式）人工确认：名称列浅黄标识、两入口均弹"参数详情"（参数名/默认值/注释/参数类型）、普通接口详情无回归。

## 可复用经验

- el-* 组件的渲染测试必须 stub 并做 props→class/文本映射（如 type="warning" → 浅黄类），否则无法断言组件形态。
- 名称与后缀间距用 `&nbsp;&nbsp;` 保持两个空格（HTML 折叠空白）。
- 自签 HTTPS dev server 的 Network 域名（beta.openlibing.com）受 Chrome HSTS 预加载限制不可访问，验证一律用 `https://localhost:<port>/...`。
