# design：upload-ut-action 多仓归因与 ref 口径

- 版本：`1.0.2` → `v1.0.3`
- 关联：[Issue #37](https://gitcode.com/openlibing/upload-ut-action/issues/37)、[PR #27](https://gitcode.com/openlibing/upload-ut-action/pull/27)
- 参考实现：`code-metrics-action` v1.0.7（`src/utils/refKind.ts` 口径）、`upload-sarif-action` v1.0.3

## 1. 输入契约

| 输入         | 必填 | 取值                                              | 校验                                                                  |
| ------------ | ---- | ------------------------------------------------- | --------------------------------------------------------------------- |
| `repository` | 否   | 完整 `.git` URL 或 `owner/name` 短写              | 形态非法即 fail-fast；短写按扫描根 remote（推断不出按平台域名）拼 URL |
| `ref`        | 否   | **只接受分支名**（含 `origin/x`、`refs/heads/x`） | 非法 git 引用不进 git 参数；tag / 40 位 sha / 未知 → 跳过上报         |
| `path`       | 否   | 相对 workspace 的扫描根                           | 不存在、不是目录、解析到工作区外即 fail-fast                          |

三者缺省时：`gitUrl` / `branchName` / `commitId` / OBS 仓名全部取自平台上下文，与 v1.0.2 一致。

## 2. 归因模型

### 2.1 扫描根与 git 根

- `scanRoot` = `path` 解析结果（缺省 `workspace`）；
- `gitRoot` = 从 `scanRoot` 先向上回溯到含 `.git` 的祖先（边界 `workspace`），再向下最多 3 层搜索（跳过 `node_modules` 等）；同层多候选按 remote 身份排序：目标仓 0 → 平台仓 1 → 其余排除；
- `gitRootRelation` 四态：`target`（扫描根即目标仓工作副本）/ `platform`（扫描根即流水线仓）/ `other`（显式目标仓，但工作副本在别处）/ `none`（无 `.git`）。

### 2.2 仓库身份

身份 = 主机 + 完整 `owner/repo`（`repoIdentityOf` / `sameRepoIdentity`）。跨主机同名仓（GitCode vs GitHub）不判为同一仓，不互相借用 HEAD。

### 2.3 多仓判定

满足其一即 `multiRepo=true`：显式 `repository`；或扫描根 remote 身份 ≠ 平台仓身份。

### 2.4 三字段派生

| 字段         | 规则                                                                                                   |
| ------------ | ------------------------------------------------------------------------------------------------------ |
| `gitUrl`     | 显式 `repository` → 用它；否则 `target/platform` 且 remote 可读 → 扫描根 remote；再否则平台 `gitUrl`   |
| `branchName` | 见 §3                                                                                                  |
| `commitId`   | `target` → 目标仓 HEAD；否则 `ref` 为 40 位 sha → 该 sha；否则平台触发 sha（日志 `[commit]` 标注来源） |

## 3. ref 口径（与 code-metrics-action v1.0.7 对齐）

平台按**分支**登记覆盖率记录，因此 `ref` 只接受分支名：

| ref 形态                                                   | 行为                                                                          |
| ---------------------------------------------------------- | ----------------------------------------------------------------------------- |
| 分支名（`main`、`origin/x`、`refs/heads/x`）               | 清单可信时归一为短名后上报；清单不可信时按声明值 best-effort 上报 + WARN      |
| tag / 40 位 commitId / 含非法字符 / 有工作副本但本地查不到 | 完成扫描后**跳过上报**（不 OBS 上传、不回调），`result=success`，日志给出原因 |
| 缺省                                                       | 沿用平台上下文分支（v1.0.2 行为）                                             |

**清单可信条件**：`gitRootRelation ∈ {target, platform}` 且 `needsInventory(ref)`；否则不读清单——避免把 CI 仓的 ref 清单用来判定目标仓分支（目标仓独有分支会被误判 unknown）。

**为什么不猜所属分支**：同一提交可属于多个分支（选哪个都是猜）、浅克隆候选集不全、最坏要一次 `fetch --unshallow`（与零网络冲突）。猜错会把覆盖率挂到别的分支。

## 4. OBS 对象键契约

```
单仓：ut-coverage-action/{repoName}/{yyyyMMdd}.{HH}/{runId|manual}/ut-coverage.json
多仓：ut-coverage-action/{repoName}/{yyyyMMdd}.{HH}/{runId|manual}/{owner}/ut-coverage.json
```

- 单仓：结构、段位、取值来源均不变，与 v1.0.2 逐字符一致；
- 多仓：`runId` 后追加目标仓 owner（净化后）。矩阵各 job 共享 `runId`、对象名固定 `ut-coverage.json`、`repoName` 只取仓名末段，不同 owner 的同名仓会算出同一键（后写覆盖先写）；
- 仓名段不变：`repoName` 仍为纯仓名（末段），不并入 owner；
- 后端兼容依据：coderepo `ObsBucketServiceImpl#downloadToTempFile` 只校验「桶名 + `ut-coverage-action/` 前缀」，不解析键内仓库段、不校验段数。

## 5. 执行流程（`src/index.js`）

1. 读取输入与平台上下文 → 校验 `report_path` 非空（缺失 `result=failed`）；
2. `resolveAttribution` 完成归因（§2、§3），返回 `skipUploadReason`；
3. 扫描报告：每个相对 `report_path` 先按工作目录解析扫描；**扫不到报告**且扫描根 ≠ 工作目录时，按扫描根重扫一次并打印 `[INFO] 工作目录未找到报告，改按扫描根解析: x -> y`；两处都空 → WARN + `result=success`；
4. 解析报告 → 组装标准 JSON（此时日志输出 `lineCoverage` 与文件数）；
5. `skipUploadReason` 非空 → 打印跳过原因 → `result=success` 返回（不 OBS、不回调）；
6. 否则 OIDC 换证 + OBS 上传 + APIG 回调 → 输出 `result=success` 与 `report_url`。

## 6. 日志与安全

- `scrub`：URL 内嵌凭证（`user:pass@`）与 query 一律剥离后再打印；
- `scrubError`：git 报错文本先 `extractCleanGitUrl` 再清洗控制字符并截断 300 字符；
- `logSafe`：所有用户可控字符串（gitUrl / branchName / ref）在日志前过一遍清洗；
- ref / 分支名含控制字符时，上报值同样清洗（防日志行伪造）。

## 7. 兼容性与已知差异

| 项            | v1.0.2   | v1.0.3                                                              |
| ------------- | -------- | ------------------------------------------------------------------- |
| 三输入缺省    | 平台归因 | 同左（零变化）                                                      |
| 多仓 OBS 键   | 不存在   | `runId` 后追加 owner 段                                             |
| `ref`=tag/sha | 无该输入 | 跳过上报（`result=success`）                                        |
| 与 sarif 差异 | —        | sarif 跳过时输出 `result=skipped`，UT 为 `result=success`（待对齐） |

## 8. 验证

- 单测：163 tests 全通过；
- 增量行覆盖率：1115/1115 = 100%（Action 插件仓门槛 100%）；
- pre-commit：全部 Passed；`dist/index.js` 已重建（ncc）；
- 本地预检视：7 子代理 × 16 维度三轮收敛（R1 12 条 → R2 5 条 → R3 零新增实质问题）；
- E2E：`openlibing-test/security-scan-test` 已建 `e2e-ut-single` / `e2e-ut-multi`（16 场景见 `self-test.md`）。

## 9. 影响范围与回滚

- 影响：仅 `upload-ut-action` 自身；回调字段集合不变，单仓键不变，后端无需改动；
- 回滚：把 workflow 引用从 `@v1.0.3` 改回 `@v1.0.2` 即可；多仓键中已产生的 owner 段对象不影响存量读取（后端按前缀取最新）。
