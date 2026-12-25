# argus-action adm-zip 开源漏洞修复

## 需求背景

`oss-version-scan` 门禁（openlibing/trivy-action run `2169b1d05ed0433d97250784e20c585e`）检测到依赖 `adm-zip@0.5.18` 存在开源漏洞，门禁判定失败：

```
vuln C/H=0/5(limits 0/0), license C/H=0/0(limits 50/50) → scan not passed
```

漏洞明细（5 HIGH + 3 MEDIUM）：

| CVE / GHSA                                                       | 严重级 | 修复版本 |
| ---------------------------------------------------------------- | ------ | -------- |
| CVE-2026-102282 权限提升（setuid 位未过滤）                      | HIGH   | 0.6.1    |
| CVE-2026-39244 解压内存放大 DoS                                  | HIGH   | 0.6.0    |
| CVE-2026-77301 未校验解压大小导致内存耗尽                        | HIGH   | 0.6.1    |
| GHSA-8238-w5pm-2374 async DEFLATE 未捕获异常崩溃（DoS）          | HIGH   | 0.6.1    |
| GHSA-rcw4-f5rp-g42v 解压炸弹防护绕过（uncompressed size=0 声明） | HIGH   | 0.6.1    |
| CVE-2026-76845 符号链接任意文件覆盖                              | MEDIUM | 无修复版 |
| GHSA-c6fg-446q-cg94 getDataAsync 绕过 maxOutputLength 限制       | MEDIUM | 0.6.1    |
| GHSA-p634-w6r4-rjp2 重复 ZIP 条目名解析不一致                    | MEDIUM | 0.6.1    |

升到 `^0.6.1` 可修复 7/8；`CVE-2026-76845` 上游无修复版本、属 MEDIUM，低于门禁 medium 限值（1000）不阻塞。

## 功能描述

- 将 `package.json` 依赖 `adm-zip: ^0.5.16` 升级为 `^0.6.1`
- 重新生成 `package-lock.json` 锁定 `0.6.1`，消除 C/H 高危漏洞
- 不做其他依赖或代码行为变更

不做什么：

- 不升级其他依赖（避免引入无关变更）
- 不迁移 adm-zip 到 devDependencies（`zip.js` 打包期使用，但保持现状最小改动）
- 不处理无修复版本的 CVE-2026-76845（MEDIUM，限值内放行）

## 验收标准

- [ ] `package.json` 中 adm-zip 为 `^0.6.1`，`package-lock.json` 锁定 `0.6.1`
- [ ] 本地 `npm install`、`npm run build`（ncc + zip）通过
- [ ] 重新触发 oss-version-scan：C/H=0/0，门禁通过（或本地 trivy 复查无 HIGH）

## 影响范围

| 文件                             | 操作 | 说明                         |
| -------------------------------- | ---- | ---------------------------- |
| `package.json`                   | 修改 | adm-zip `^0.5.16` → `^0.6.1` |
| `package-lock.json`              | 修改 | 重新生成锁定 0.6.1           |
| docs 仓 `proposal.md / tasks.md` | 新增 | 本次 Standard 交付文档       |

关联现有 CVE Issue（复用，不新建）：

- https://gitcode.com/openlibing/vulnerability-hunting-action/issues/4 (CVE-2026-77301)
- https://gitcode.com/openlibing/vulnerability-hunting-action/issues/5 (CVE-2026-76845)
- https://gitcode.com/openlibing/vulnerability-hunting-action/issues/6 (CVE-2026-102282)
- https://gitcode.com/openlibing/vulnerability-hunting-action/issues/7 (CVE-2026-39244)
