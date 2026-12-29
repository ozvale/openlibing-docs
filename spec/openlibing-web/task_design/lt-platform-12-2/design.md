# lt-platform-12-2 技术设计

## 1. 评审专家下拉回显（publishTable.vue / reviewField.vue / reviewSummary.vue）

### 问题

评审详情返回 `reviewerIds`（userId 数组）与专家列表 `config/queryUserList` 返回的 `userId` 类型不一致（数字 / 字符串），el-select 按严格相等匹配失败，初始值兜底显示原始 id；且专家列表接口返回晚于详情接口时，下拉挂载时 options 为空。

### 方案

1. **类型规范化**：`publishTable` 专家下拉选项 `:value="String(item.userId)"`，绑定改为受控模式 `:model-value="formatSelectValue(row[column.prop])"` + `@update:model-value` 回写；`formatSelectValue` 将存储值统一规范化为字符串（null/undefined/'' 保持为空），保证选择与保存闭环类型一致。
2. **渲染门控**：`reviewSummary.vue` 新增 `expertListReady` 标记，专家列表接口返回后再渲染评审领域表格（`reviewField`），保证下拉首次挂载时 options 与 value 同时就绪，规避异步加载时序导致的 label 回显失败。
3. **当前用户禁选**：专家列表不再过滤当前登录用户（避免已存值不在候选集），改为下拉选项中当前用户 `disabled` 置灰，保证已保存值始终可匹配显示。

## 2. 评审详情信息架构（reviewDetail.vue / reviewSummary.vue）

- 「发布评审」fieldset 从原「评审信息」模块移至「评审概要」part 内 `reviewSummary` 之后（`v-if="dataList.haveReview === 1 && dataList.reviewStatus !== -1"`），原「评审信息」模块整体删除。
- 发布评审 `publishReviewField` 展示类型列，评审按钮逻辑改按 `userId` 比对判断当前用户是否已评审。
- 通知/注释文案同步更新，避免指向已删除模块。

## 3. release 描述长度限制与防抖（releaseArtifacts.vue）

- `MAX_RELEASE_DESC_LENGTH = 30000`；`getPlainText` 提取纯文本长度校验，超过时提示（2 秒内仅一次）并截断回写，保留段落结构（每行转义后拼接 `<p>`，防 `<>&"` 被当标签解析）。
- `handleDescriptionChange` 为 `_.debounce(300ms)`，避免每击键重建整表数据；配合 WangEditor 内容过滤缓存。

## 4. 软件包路径跨桶去重（releaseArtifacts.vue / softwarePath.vue / obsDetails.vue）

- 选择软件包路径时以「桶名称（obsBucketName）+ filePath」复合键去重，替代原单 filePath 判断，支持跨 OBS 桶场景；选择弹窗数据缓存，已选列表自动勾选。

## 5. 评审历史时间格式（config.ts）

- `publishHistoryColumns` 操作时间列 formatter 统一为 `dayjs().format('YYYY-MM-DD HH:mm:ss')`。

## 6. 评审领域表格（reviewField.vue / publishReviewField.vue / reviewItemTable.vue）

- 评审领域表格新增「类型」列（要求/推荐，`getMandatoryTypeTxt` 共享映射）；`configReview` 场景下拉初始无值通过列 `key` 携带 `selectOptions` 长度触发重渲染修复。

## 影响范围

| 维度 | 说明                                                                                                                         |
| ---- | ---------------------------------------------------------------------------------------------------------------------------- |
| 文件 | 17 个，+737 / -242（publishReview 目录为主）                                                                                 |
| 接口 | 无新增；复用 `queryReleaseReviewDetail`、`config/queryUserList`                                                              |
| 数据 | 无 schema 变化；release 描述上限 30000 对齐后端                                                                              |
| 安全 | release 描述截断回写逐行 HTML 转义防注入；无鉴权变更                                                                         |
| 风险 | 评审专家回显涉及下拉受控绑定改造，需回归编辑/批量修改/保存后刷新全链路；发布评审模块迁移涉及详情页结构，需回归非草稿状态展示 |

## 验证

- prettier / eslint / SFC 编译校验通过
- 手工自测路径见 proposal.md 验收标准
