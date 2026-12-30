# openlibing-develop-web AI Memory

本仓 AI 开发记忆：沉淀跨需求验证过的可复用规则，来源见各需求 `archive.md`。

## 仓库定位

openlibing 平台前端仓（`apps/develop/api` 为 API 管理域子应用），Vue 3 + Vite + Element Plus + Pinia，vitest 单测，请求统一走网关前缀。

## 稳定规则

- 提交前：`apps/develop/api` 下全量 `pnpm exec vitest run`、增量覆盖率、`pre-commit run --all-files`。
- 本地 mock 联调改动（ApiClient 拦截、mock 开关、代理与 token 注入）一律不提交，用显式 `git add <文件>` 提交。
- PR 走 fork 中转（eamon_xue fork → openlibing 官方仓）。

## 常见 AI 错误与规避

| 错误模式                        | 规避规则                                                                                                  | 来源需求               |
| ------------------------------- | --------------------------------------------------------------------------------------------------------- | ---------------------- |
| el-* 组件测试未 stub            | 渲染测试必须注册 el-* stub 并做 props 映射，否则挂载失败/无法断言                                         | go-flag-external-param |
| mock 数据写了但页面无数据       | mock 文件需在 ApiClient 请求层拦截生效；开 mock 前先确认拦截链路已接                                      | go-flag-external-param |
| dev server Network 域名无法访问 | beta/gamma 平台域名在 Chrome HSTS 预加载列表，自签证书不可绕过；本地验证一律用 `https://localhost:<port>` | go-flag-external-param |
| 直连后端 8083 与平台网关混用    | vite 代理 rewrite 仅对 localhost target 去网关前缀；指向平台入口（8071 等）必须保留完整路径               | go-flag-external-param |

## 最佳实践

### 兼容性统计口径

- 概览计数用 `compatibility` 字段（与详情下钻、PR 评论口径一致），`severity` 仅用于卡片配色/排序；两字段无强映射关系（tbl_rules 可独立配置）。
