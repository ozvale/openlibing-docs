# JSON 与校验文件内容预览 — 技术设计

## 方案概述

`ObsInfoServiceImpl#queryFileContent` 在桶权限校验、后缀白名单、桶归属校验之后，
通过 OBS SDK `getObject` 读取对象，先按元数据 `contentLength` 判断是否超过 2MB，
再流式读取为 UTF-8 字符串返回；读取过程中再次按累计字节数兜底。

## 架构决策

### 1. `objectKey` / `bucketName` 放在 JSON body

`objectKey` 是任意文件名，可能包含 `+`、`%` 等字符。放在 URL query 中时，
裸 `+` 会被 Tomcat 解码为空格，OBS 服务端收到错误对象名返回 404 NoSuchKey；
代理层也可能对 query 做二次解码。因此新增 `ObsFileContentQueryDTO`，
两个字段均 `@NotBlank`，通过 `@RequestBody` 传输（commit `0bf5f1fc`）。
`userId` / `projectId` 仍走 query 参数，与 `@ProjectPermission` 保持一致。

### 2. 后缀白名单，不做内容类型判断

只允许 `.json`、`.sha256sum`、`.sha256`、`.sum`，比较前对 `objectKey` 转小写，
避免 `.SHA256`、`.SUM` 被拒绝。白名单只限定预期为纯文本的后缀，后缀本身不能保证对象内容类型，
内容侧安全由前端渲染方式约束（见风险章节）。

### 3. 大小上限的双重判断

- 第一层：`obsObject.getMetadata().getContentLength() > 2MB` 时直接拒绝。
- 第二层：`readObjectContent` 在读取过程中累计字节数，超过上限返回 `null`，
  用于元数据缺失或长度不准的情况。

### 4. 超限提前返回前显式关闭对象流

`getObject` 返回的对象流占用 SDK 连接。第一层判断命中时如果不关流就返回，
反复浏览大文件会耗尽 OBS 连接池。实现在返回前显式 `close()`，
`ObsClient` 在 `finally` 中关闭（commit `11be0844`）。

### 5. 取对象时使用数据库查出的桶名

桶归属校验用入参 `bucketName + projectId` 查 `queryObsInfo`，
查询 SQL 本身带 `bucket_name` 和 `project_id` 双条件，因此不存在跨项目越权；
`getObject` 仍改用查询结果里的桶名，而不是未校验的入参（commit `74600dae`）。

## 调用链路

```
入口 @ProjectPermission（userId、projectId）
→ checkBucketPermission(userId, projectId)，无权限返回 no permission
→ bucketName / objectKey 非空校验
→ 后缀白名单
→ queryHwProjectInfo(projectId)，取项目华为云信息
→ queryObsInfo(bucketName, projectId)，取桶记录与区域
→ getObsClient → getObject(桶名, objectKey)
→ contentLength 判断 → readObjectContent → 返回字符串
```

## 涉及文件

- `src/main/java/com/openlibing/platformrelease/business/controller/ObsInfoController.java`：修改，新增 `queryFileContent`
- `src/main/java/com/openlibing/platformrelease/business/dto/base/ObsFileContentQueryDTO.java`：新增
- `src/main/java/com/openlibing/platformrelease/business/service/ObsInfoService.java`：修改，新增方法定义
- `src/main/java/com/openlibing/platformrelease/business/service/impl/ObsInfoServiceImpl.java`：修改，新增实现
- 测试：`ObsInfoControllerTest`、`ObsInfoServiceImplTest`

源码 permalink（以合入提交为准）：

- [ObsInfoController.java](https://gitcode.com/openlibing/openlibing-platform-release/blob/74600daede35e58a295a5110e110b12dd1d7b039/src/main/java/com/openlibing/platformrelease/business/controller/ObsInfoController.java)
- [ObsFileContentQueryDTO.java](https://gitcode.com/openlibing/openlibing-platform-release/blob/74600daede35e58a295a5110e110b12dd1d7b039/src/main/java/com/openlibing/platformrelease/business/dto/base/ObsFileContentQueryDTO.java)
- [ObsInfoServiceImpl.java](https://gitcode.com/openlibing/openlibing-platform-release/blob/74600daede35e58a295a5110e110b12dd1d7b039/src/main/java/com/openlibing/platformrelease/business/service/impl/ObsInfoServiceImpl.java)

## 跨仓影响

- 前端：`queryFileContent` 的 `objectKey` / `bucketName` 由 query 参数改为 JSON body，
  旧调用方式会因参数为空而失败，前端需同步调整。
- 接口文档：Apifox 接口文档不在本仓，需确认已同步。

## 风险 & 缓解

- **不兼容变更**：参数位置变化影响所有调用方，需与前端同版本上线。
- **响应体大小**：最大 2MB 文本放进 JSON 响应，前端渲染大文件时可能有性能开销，
  当前以 2MB 上限控制。
- **仅按后缀判断**：后缀在白名单内的对象内容不保证是纯文本，统一按 UTF-8 读取，可能出现乱码；
  若内容含 HTML/JS 片段且前端以 HTML 方式插入 DOM（如 innerHTML / v-html），
  会形成由产物内容驱动的存储型 XSS。前端预览必须以纯文本方式渲染（textContent，
  或后端返回 text/plain），不得按 HTML 渲染。
