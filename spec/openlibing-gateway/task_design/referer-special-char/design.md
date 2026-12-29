# referer-special-char — 技术设计

## 方案概述

取 Referer host 时不再用 `java.net.URI` 整体解析，只截取 `://` 到首个 `/`、`?`、`#` 之间的 authority，去掉 userinfo 与端口后与 `domainName` 做忽略大小写全等比较。

## 架构决策

- **只解析 authority**：query 与 fragment 的内容不参与解析，任何字符（现存的 `|`、将来的其他字符）都无法影响判定结果，也无需维护特殊字符白名单。
- **保留精确 host 匹配**：延续 `63bfb34d` 的防护目标，不做子串匹配回退。
- **显式拒绝危险形态**：Referer 含控制字符、空格或反斜杠时直接判为不可信。浏览器不会发出这类 Referer，只有手工构造的请求才会出现，拒绝不影响正常流量。

## 涉及文件

| 文件                                                                       | 操作 | 说明                                                  |
| -------------------------------------------------------------------------- | ---- | ----------------------------------------------------- |
| `src/main/java/com/openlibing/gateway/business/filter/AuthFilter.java`     | 修改 | `isRefererHostTrusted` 改为 authority 截取 + 全等比较 |
| `src/test/java/com/openlibing/gateway/business/filter/AuthFilterTest.java` | 修改 | 补充特殊字符、伪装 host、危险形态用例                 |

## 风险 & 缓解

| 风险                       | 缓解                                                                                  |
| -------------------------- | ------------------------------------------------------------------------------------- |
| 放宽解析后放过伪装 host    | 补充 `evil.com/?r=www.openlibing.com`、`openlibing.com.evil.com`、userinfo 伪装等用例 |
| 反斜杠造成 host 误读       | Referer 含 `\` 直接拒绝                                                               |
| 空串 / 无 `://` 的 Referer | 截取不到 host 时判为不可信                                                            |

## 跨仓影响

无。openlibing-web 的 URL 编码问题另行跟踪。
