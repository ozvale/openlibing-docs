# release-description-md — 技术设计

## 1. 方案概述

在发布评审单基础参数校验入口 `ReleaseBaseServiceImpl.validateArtifactInfoList` 中，对每个制品项的 `releaseDescription` 依次执行：

1. 字符数校验：`length <= 30000`；
2. UTF-8 字节数校验：`getBytes(UTF_8).length <= 65535`；
3. XSS 校验：`MarkdownXssValidator.containsXssRisk(releaseDescription)` 返回 `true` 则拒绝。

校验失败直接返回 `DataResult.failureMessage(...)`，不写库；保存草稿与提交评审都会经过该入口。GitCode/Gitee Release 创建链路原有字段透传逻辑不变，发布描述原文发送到社区 Release body。

## 2. 关键决策

### 2.1 校验字段选择

- 实际创建 GitCode Release 的 body 取自 `artifactInfo.getReleaseDescription()`（`ReleaseDecisionServiceImpl`），即 `release_artifact_info.release_description`；
- 前端界面只维护制品项 `releaseArtifactInfoList[].releaseDescription`；
- 评审单顶层 `ReleaseReviewDTO.releaseDescription` 为旧版兼容字段，当前界面不传值，本次不增加校验。

### 2.2 长度阈值

| 校验项       | 阈值  | 依据                                                                 |
| ------------ | ----- | -------------------------------------------------------------------- |
| 字符数       | 30000 | GitCode 发布描述输入框计数上限（页面显示 `2743/30000`）              |
| UTF-8 字节数 | 65535 | MySQL `TEXT` 列容量上限；中文 1 字符 3 字节，30000 中文约 90000 字节 |

字符数先校验，字节数兜底，避免中文长文本通过字符校验后在写库时报 `Data too long`。

### 2.3 XSS 校验策略：拒绝式，不改写原文

- **不做 HTML 清洗或转义**：Markdown 字段直接透传到 GitCode/Gitee 展示，转义或 Jsoup 清洗会破坏代码块、引用、表格，甚至把 `<tag>` 示例错误改写；同时现有 `DefenseXssUtil.htmlStr` 面向 HTML 富文本，纯 Markdown 链接（如 `[x](javascript:...)`）不会被其识别。
- **只做检测拒绝**：检测到危险内容时返回明确失败提示，保留原始 Markdown 入库与透传。
- **安全边界**：前端 Markdown 渲染禁用原始 HTML / 白名单消毒仍是主防线，后端校验作为纵深防御。

### 2.4 MarkdownXssValidator 检测规则

新增工具类 `com.openlibing.platformrelease.common.utils.security.MarkdownXssValidator`：

1. **代码区域放行**
   - 剥离围栏代码块（` ``` ` / `~~~`，含语言标识如 `html`）；
   - 剥离成对行内代码（支持多反引号）；
   - 处理转义反引号（`\``）与未闭合反引号跨行隐藏脚本，避免通过未闭合代码片段绕过检测。
2. **HTML 检测**
   - 使用 Jsoup 解析剩余文本，复用 `DefenseXssUtil.getSafeList()` 白名单；
   - 拒绝非白名单标签、事件属性（`on*` 等）、危险标签与属性；
   - 检测属性值及原始文本中的 `javascript:`、`vbscript:`、`data:text/html`、`data:image/svg+xml`、`expression(` 等危险协议，先做 HTML 实体反转义、移除空白与控制字符、转小写，防止编码混淆绕过。
3. **Markdown 检测**
   - 检测行内链接/图片（`[x](url)`、`![x](url)`）、引用式链接（`[ref]: url`）、自动链接（`<javascript:...>`）中的危险协议；
   - 普通 `http/https` 链接与外链图片放行。

### 2.5 制品项 `releaseArtifactInfoName` 与保存行为

本次未调整保存逻辑与 DTO/VO 字段；`saveReleaseReview` 原有按 `releaseArtifactInfoList[].id` 更新/新增制品项的行为保持不变。未传制品项 `id` 时按新增处理并删除原制品项，测试时需注意。

## 3. 涉及文件

| 文件                                                                                                 | 操作 | 说明                                                                                    |
| ---------------------------------------------------------------------------------------------------- | ---- | --------------------------------------------------------------------------------------- |
| `src/main/java/com/openlibing/platformrelease/common/utils/security/MarkdownXssValidator.java`       | 新增 | Markdown XSS 检测工具，支持代码区域放行与协议编码绕过检测                               |
| `src/main/java/com/openlibing/platformrelease/business/service/impl/ReleaseBaseServiceImpl.java`     | 修改 | 新增长度常量并在 `validateArtifactInfoList` 中串联字符数、字节数、XSS 校验              |
| `src/test/java/com/openlibing/platformrelease/common/utils/security/MarkdownXssValidatorTest.java`   | 新增 | 14 个用例：正常 Markdown、代码块/行内代码放行、原始标签、事件属性、危险协议、编码绕过等 |
| `src/test/java/com/openlibing/platformrelease/business/service/impl/ReleaseBaseServiceImplTest.java` | 修改 | 长度边界 3 个用例 + XSS 拒绝/代码块放行 2 个用例                                        |

## 4. 接口与错误提示

无新增接口；保存/提交评审单接口（`POST /base/saveReleaseReview` 等）通过 `DataResult.failureMessage` 返回校验失败提示：

| 场景             | 提示                                                             |
| ---------------- | ---------------------------------------------------------------- |
| 字符数超限       | `第 N 条制品信息的发布描述不能超过 30000 个字符`                 |
| UTF-8 字节数超限 | `第 N 条制品信息的发布描述过长，UTF-8 编码后不能超过 65535 字节` |
| 含 XSS 风险内容  | `第 N 条制品信息的发布描述包含不安全的 HTML 或脚本内容`          |

## 5. 验证

- `MarkdownXssValidatorTest`：14/14 通过；
- `ReleaseBaseServiceImplTest`：50/50 通过；
- 已执行 `spotless:apply` 格式化；
- Apifox 手工验证：正常 Markdown 保存成功（`code=200, data=394`）；`<script>alert('xss')</script>` 保存失败并返回安全提示。

## 6. 风险与缓解

| 风险                              | 缓解                                                                             |
| --------------------------------- | -------------------------------------------------------------------------------- |
| 现有脚本/事件标签拦截误报正常说明 | 代码块与行内代码放行，安全白名单标签放行；发布说明中的标签示例放入代码块即可通过 |
| 中文 30000 字符超 TEXT 65535 字节 | 增加 UTF-8 字节校验并明确提示；如需支持需将列升级为 MEDIUMTEXT                   |
| 存量超长/危险内容再次保存被拦截   | 产品已知，需人工清理或缩短描述                                                   |
| 平台页面渲染 XSS                  | 与前端确认 Markdown 渲染器关闭原始 HTML/DOM 消毒，后端校验为兜底                 |
