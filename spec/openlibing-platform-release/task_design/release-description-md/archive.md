# release-description-md — 归档

- 归档日期：2026-12-29
- 目标仓：`openlibing/openlibing-platform-release`
- 分支：`dev_202611_iter2`
- 关联 PR：[!302](https://gitcode.com/openlibing/openlibing-platform-release/merge_requests/302)（合并提交 `840ff915`）

## 1. 交付摘要

通用发布发布描述改为 Markdown 输入框后，后端补齐制品项 `releaseDescription` 的长度校验与 Markdown XSS 校验，并通过单元测试与 Apifox 手工验证。`release_artifact_info.release_description` 已由数据库侧调整为 `TEXT`，本次无数据库脚本变更。

## 2. 提交记录

| 提交                                                                                                                     | 说明                                                                                                                             |
| ------------------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------- |
| [`7262feff`](https://gitcode.com/openlibing/openlibing-platform-release/commit/7262feff9b70ea8ea450fa0634e14eaa6841c36e) | `fix(release): validate release description length` — 增加 30000 字符 / 65535 UTF-8 字节校验                                     |
| [`2ad49d7d`](https://gitcode.com/openlibing/openlibing-platform-release/commit/2ad49d7d6ac70a539fb75495dfadabf9d0db4c8a) | `feat(release): reject xss risk in artifact release description` — 新增 `MarkdownXssValidator` 并接入 `validateArtifactInfoList` |

## 3. 验证结果

- `MarkdownXssValidatorTest`：14/14 通过
- `ReleaseBaseServiceImplTest`：50/50 通过
- Spotless 格式化通过
- Apifox 手工验证：正常 Markdown 保存成功（`code=200, data=394`）；含 `<script>alert('xss')</script>` 的描述被拒绝并返回安全提示

## 4. 遗留与后续

- 平台页面 Markdown 渲染安全（禁用原始 HTML 或 DOMPurify 消毒）由前端保证，后端校验作为纵深防御。
- `TEXT` 列 65535 字节上限下，30000 个中文字符会被字节校验拦截；若后续需要支持，需升级为 `MEDIUMTEXT` 并同步调整字节校验上限。
- 存量超长或包含危险标签的发布描述再次编辑保存时会被校验拒绝，需业务侧清理。
