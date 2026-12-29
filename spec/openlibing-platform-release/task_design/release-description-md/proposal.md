# release-description-md（通用发布 releaseDescription 支持 Markdown 长文本与安全校验）

- 日期：2026-12-29
- 目标仓：`openlibing/openlibing-platform-release`
- 开发分支：`dev_202611_iter2`
- 流程模式：Standard

## 1. 背景

通用发布流程的发布描述前端已改为 Markdown 输入框，GitCode 发布描述输入框显示上限为 30000 字符。后端保存链路存在以下问题：

1. **长度未校验**：`release_artifact_info.release_description` 数据库侧已调整为 `TEXT`（不属于本次代码提交），但后端未限制长度；超过 30000 字符要等到创建 GitCode Release 时才失败，且中文内容在 `TEXT` 的 65535 字节上限下更容易先触发数据库异常。
2. **XSS 风险**：Markdown 内容若包含 `<script>`、事件属性、`javascript:` 链接等危险内容，会在平台展示 Markdown 时形成存储型 XSS 风险。
3. **字段确认**：创建 GitCode/Gitee Release 的 body 实际取自制品项 `releaseArtifactInfoList[].releaseDescription`（`ReleaseDecisionServiceImpl`），界面当前也只编辑制品项描述；评审单顶层 `ReleaseReviewDTO.releaseDescription` 为旧版兼容字段，界面未使用。

## 2. 目标

1. 在保存/提交发布评审单前校验每个制品项的 `releaseDescription`：
   - 字符数不超过 30000（与 GitCode 发布描述输入框上限对齐）；
   - UTF-8 编码后字节数不超过 65535（与 MySQL `TEXT` 上限对齐，避免 30000 个中文字符触发数据库异常）。
2. 增加拒绝式 Markdown XSS 校验：发现危险 HTML 标签、事件属性、危险协议时直接返回失败提示，不改写原文。
3. 放行围栏代码块（` ``` ` / `~~~`）和行内代码中的 `<tag>`、`<script>` 等示例，避免误杀发布说明中的代码片段；安全白名单 HTML 标签（如 `<b>`、`<br>`）继续放行。
4. 补充长度校验与 XSS 校验单元测试。

## 3. 非目标

- 不修改数据库列/Liquibase（`release_description` 字段已由数据库侧调整为 `TEXT`）。
- 不校验评审单顶层 `ReleaseReviewDTO.releaseDescription`（当前界面不使用）。
- 不做前端 Markdown 渲染安全改造（前端渲染层仍是 XSS 主防线）。
- 不对发布描述中的图片做特殊处理（外链图片放行）。
- 不改动 GitCode/Gitee Release 创建请求构造，发布描述保持原样透传。

## 4. 验收标准

- [x] 制品项 `releaseDescription` 字符数大于 30000 时保存/提交失败，提示 `第 N 条制品信息的发布描述不能超过 30000 个字符`。
- [x] 制品项 `releaseDescription` UTF-8 编码后超过 65535 字节时保存/提交失败，提示 `第 N 条制品信息的发布描述过长，UTF-8 编码后不能超过 65535 字节`。
- [x] 制品项 `releaseDescription` 包含危险 HTML 标签、事件属性或危险协议时保存/提交失败，提示 `第 N 条制品信息的发布描述包含不安全的 HTML 或脚本内容`。
- [x] 围栏代码块、行内代码中的 `<tag>` / `<script>` 示例校验通过；`<b>`、`<br>` 等白名单标签校验通过。
- [x] 校验位于 `validateArtifactInfoList`，草稿保存与提交评审均会触发；校验失败不写库。
- [x] `MarkdownXssValidatorTest`、`ReleaseBaseServiceImplTest` 相关单测通过。

## 5. 约束与风险

- 校验为拒绝式，不改写 Markdown，保证发到 GitCode 的 Markdown 内容不被 HTML 转义破坏。
- 平台页面展示 Markdown 仍需前端禁用原始 HTML 或使用白名单消毒，后端校验作为防御纵深。
- `TEXT` 最大 65535 字节，30000 个中文约 90000 字节会先被字节校验拦截；若后续产品要求支持 30000 个中文，需将列升级为 `MEDIUMTEXT`。
- 存量超长或包含危险标签的历史发布描述再次编辑保存时会被校验拦截。
