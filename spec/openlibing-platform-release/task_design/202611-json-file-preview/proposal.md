# JSON 与校验文件内容预览（queryFileContent）

## 需求背景

发布件中的 JSON 文件（如 `updateinfo`、元数据）和 sha256 校验文件
（`.sha256sum` / `.sha256` / `.sum`）体积小、是纯文本，用户此前必须下载后才能查看内容。
本需求在平台内提供 OBS 文件内容在线预览接口 `queryFileContent`。

接口最初只支持 `.json`，后续迭代补充了 `.sha256` / `.sum` 后缀，
并把 `objectKey` / `bucketName` 从 query 参数迁移到 JSON body。

## 需求范围

**范围内**：

- `POST /obsInfo/queryFileContent`：读取 OBS 对象内容并以字符串返回
- 后缀白名单：`.json`、`.sha256sum`、`.sha256`、`.sum`（不区分大小写）
- 大小上限 2MB（按元数据 `contentLength` 判断，流式读取时二次兜底）
- 桶级权限校验：用户须在 `projectId` 下具备该桶的权限
- `objectKey` / `bucketName` 改为 JSON body 传输（commit `0bf5f1fc`）

**范围外**：

- 非文本文件（二进制、压缩包等）的预览
- 大于 2MB 的文件（直接拒绝，不做截断预览）
- 下载接口 `downloadFile` 的行为

## 验收标准

1. 合法 `.json` / `.sha256sum` / `.sha256` / `.sum` 文件返回 200，`data` 为文件内容字符串。
2. 其他后缀返回参数错误"仅支持浏览json、sha256sum、sha256或sum后缀的文件"。
3. 用户无该桶权限返回 `no permission`。
4. 桶在项目下不存在返回"桶信息不存在"；项目信息不存在返回"项目信息不存在"。
5. 文件超过 2MB 返回"文件超过2MB，不支持内容浏览"，且对象流被关闭。
6. `objectKey` 含 `+`、`%` 等字符时可正常读取。
7. `objectKey` 或 `bucketName` 为空返回参数校验失败。
8. OBS 异常返回"OBS操作失败"，其他异常返回"系统异常"，`ObsClient` 始终被关闭。

## 影响范围

- 仓：`openlibing-platform-release`（单仓）
- 模块：`business`（`ObsInfoController` / `ObsInfoServiceImpl` / `ObsFileContentQueryDTO`）
- 调用方：前端需改为 JSON body 调用（不兼容变更，见 design.md）

## 关联

- 业务 PR：[!272](https://gitcode.com/openlibing/openlibing-platform-release/merge_requests/272)（已合入 master）
- 合入提交：`74600daede35e58a295a5110e110b12dd1d7b039`
- 关联 spec：`202611-cve-manager-config`（同一业务 PR 交付）
