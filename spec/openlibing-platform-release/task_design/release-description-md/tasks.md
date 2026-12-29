# release-description-md — 实现任务

## 进度: 全部完成

- [x] 确认实际发 GitCode 的字段为制品项 `releaseArtifactInfoList[].releaseDescription`，顶层 `releaseDescription` 界面未使用
- [x] 确认 `release_description` 数据库字段已调整为 `TEXT`，本次无需 Liquibase 变更
- [x] `ReleaseBaseServiceImpl` 新增 `MAX_RELEASE_DESCRIPTION_LENGTH = 30000`、`MAX_RELEASE_DESCRIPTION_BYTES = 65535`
- [x] `validateArtifactInfoList` 增加字符数校验、UTF-8 字节数校验
- [x] 新增 `MarkdownXssValidator`：代码块/行内代码放行、HTML 白名单检测、危险协议与编码绕过检测
- [x] `validateArtifactInfoList` 接入 `MarkdownXssValidator.containsXssRisk` 拒绝式校验
- [x] `MarkdownXssValidatorTest` 新增 14 个用例
- [x] `ReleaseBaseServiceImplTest` 补充长度边界 3 个用例、XSS 拒绝/代码块放行 2 个用例
- [x] 定向单测与 Spotless 验证通过
- [x] 提交代码到 `dev_202611_iter2`：`7262feff`（长度校验）、`2ad49d7d`（XSS 校验）
- [x] 归档 spec 文档到 `openlibing-docs`

## 验证命令

```powershell
# 定向单测
mvn test -Dtest=MarkdownXssValidatorTest,ReleaseBaseServiceImplTest
# 格式化
mvn spotless:apply
```
