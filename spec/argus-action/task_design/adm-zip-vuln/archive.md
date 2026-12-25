# argus-action adm-zip 开源漏洞修复 — 归档

## 关联

- 业务 Issue（复用现有 CVE issue）:
  - https://gitcode.com/openlibing/vulnerability-hunting-action/issues/4 (CVE-2026-77301)
  - https://gitcode.com/openlibing/vulnerability-hunting-action/issues/5 (CVE-2026-76845)
  - https://gitcode.com/openlibing/vulnerability-hunting-action/issues/6 (CVE-2026-102282)
  - https://gitcode.com/openlibing/vulnerability-hunting-action/issues/7 (CVE-2026-39244)
- 业务 PR: https://gitcode.com/openlibing/vulnerability-hunting-action/merge_requests/11
- docs PR: https://gitcode.com/openlibing/openlibing-docs/merge_requests/1311

## 交付历程

- commit `cfba207` (fix(deps)): `adm-zip` `^0.5.16` → `^0.6.1`，修复 oss-version-scan 报告的 5 个 HIGH + 2 个 MEDIUM 漏洞；重建 `package-lock.json` 与 `argus-action.zip`
- commit `6d9cae9` (ci(workflows)): 新增 `.gitcode/workflows/oss-pr-scan.yml`（PR 门禁）与 `oss-version-scan.yml`（手动触发），接入 openlibing/trivy-action 开源扫描
- commit `bc1923d` (chore(pre-commit)): gitleaks 从公共仓切换到 `openlibing/pre-commit-hook-gitleaks` 组织 hook，新增仓库自定义 `.gitleaks.toml`（继承默认规则 + 组织定制安全规则），并将打包产物目录加入 allowlist

## 用户自测反馈

- 用户在 Phase 3 后追加两项配置改动：oss 扫描 workflow（PR）与 gitleaks 组织 hook + 自定义规则，均纳入本次交付。
- dist/index.js 全量 gitleaks 命中的 3 条假阳性（ncc 内联 ws 作者邮箱 ×2、OIDC SDK 字段名 ×1），经用户确认按 allowlist 排除打包产物目录处理。

## 最终验证

- `npm ci`：通过，lockfile 锁定 adm-zip `0.6.1`（engines node>=14）
- `npm run build`（复现 CI prepare 步骤）：ncc 858kB + zip 正常
- 本地 UT：2/2 通过（c8 覆盖率与基线一致）
- `pre-commit run --all-files`：全绿，gitleaks 全量 0 命中
- `npm audit` 生产依赖：adm-zip C/H=0/0（剩余未修复项均为 devDependencies 链：undici/@fastify/busboy、minimatch，不进入 oss 生产扫描门禁）
- 远端 push hooks：PASSED

## 设计偏差与取舍

- 本次未新建业务 Issue，复用 openLiBingCI 自动创建的 CVE Issue #4/#5/#6/#7（跨仓 PR body 放置完整 URL 完成系统关联）。
- CVE-2026-76845（MEDIUM，符号链接任意文件覆盖）上游无修复版本，属 MEDIUM 且低于门禁 medium 限值（1000），确认放行不阻塞；等待上游版本修复后可再升级。
- adm-zip 仅由 `zip.js` 在打包期使用（未内联到 ncc 产物），升级后 Action 运行行为不变。

## 可复用经验

- GitCode Actions oss-version-scan 门禁只扫生产依赖（日志 `Suppressing dependencies for development and testing`），devDependencies 链中的 npm audit 漏洞不进门禁。
- ncc 打包产物（dist/index.js）会内联第三方库的 PII 字段（作者邮箱、SDK 属性名），组织 gitleaks 自定义规则需将 `dist/` 产物目录加入 allowlist 避免假阳性；此类产物不宜用规则级 allowlist 逐条放行。
- GitCode 跨仓 PR 用 `--head publisher:branch`，`--fork` 参数无效（AGENTS.md 踩坑验证）。

## 归档日期

2026-11-07
