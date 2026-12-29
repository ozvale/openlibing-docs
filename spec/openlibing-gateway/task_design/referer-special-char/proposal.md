# referer-special-char

## 需求背景

网关 `AuthFilter.isRefererHostTrusted` 使用 `java.net.URI` 严格解析 Referer 取 host。浏览器不会对 query 中的 `|` 做百分号编码，`java.net.URI` 遇到即抛 `URISyntaxException`，同站请求被误判为 CSRF 攻击，会话被清除并返回 401，用户被踢出登录。

引入点：

- 网关 `63bfb34d`（2026-10-27）：`referer.contains(domainName)` 改为精确匹配 host
- 前端 openlibing-web `c1e058afa`（2026-11-23）：sbom 组成分析页用 `|` 拼接筛选值回写 URL

11-30 版本发布后暴露。

## 功能描述

做：

- 放宽 `isRefererHostTrusted` 对 Referer query / fragment 的解析，query 中含 `|`、`[]`、`^` 等浏览器不做编码的字符时仍能正确取到 host

不做：

- 前端 URL 编码（openlibing-web）
- `LoginController` 中 redirect 参数的同类 `new URI` 解析
- 请求 URL 自身 query 含特殊字符时的处理

## 验收标准

- [ ] query 含 `|`、`[]`、`^` 的同站 Referer 判定为可信，用户不再被踢出登录
- [ ] `https://openlibing.com.evil.com/...`、`https://evil.com/?r=www.openlibing.com` 等伪装 host 仍判定为不可信
- [ ] 含反斜杠、控制字符、空格的 Referer 仍判定为不可信
- [ ] 静默刷新路径（`isCsrfRefererTrusted`）行为一致
- [ ] `AuthFilterTest` 全部通过

## 影响范围

- `openlibing-gateway`：`AuthFilter.isRefererHostTrusted` 及其单元测试
- 业务 Issue：https://gitcode.com/openlibing/openlibing-gateway/issues/180
