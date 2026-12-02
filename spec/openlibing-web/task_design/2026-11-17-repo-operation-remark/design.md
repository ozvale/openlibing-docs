# 代码仓不参与运营备注能力 — 前端设计文档

> 需求名称：【openLiBing-coderepo】代码仓不参与运营时增加备注能力
> 基线分支：`openlibing-web` = `master`（实现分支 `dev-chenning-20261130-repos`，fork 开发）
> 关联后端 SPEC：`spec/openlibing-coderepo/task_design/repo-operation-remark/`
> 本文档为 Phase 1.5 归档后开发与覆盖度比对的唯一设计基线。

## 1. 方案设计

### 1.1 影响范围与结论

| 文件                                                             | 结论       | 依据                                                                                                              |
| ---------------------------------------------------------------- | ---------- | ----------------------------------------------------------------------------------------------------------------- |
| `apps/web-openlibing/src/views/Repos/index.vue`                  | 需代码改动 | 新增/编辑弹窗表单、条件必填校验、开关联动、保存入参、列表列与列配置                                               |
| `apps/web-openlibing/src/views/Repos/dialog/batchEditDialog.vue` | 需代码改动 | 批量编辑新增「是否参与运营」编辑项、备注联动、保存前校验与入参                                                    |
| `apps/web-openlibing/src/api/api.ts`（`addRepo` 等）             | 无需改动   | 请求体为透传对象，新增字段随 `data` 上送                                                                          |
| 列表查询 / 导出                                                  | 无需改动   | `queryRepo`（对应接口 `query-repo`）响应新增 `operationRemark` 直接可用；导出列由后端追加，前端只调用现有导出接口 |
| 权限 / 路由 / 菜单                                               | 无需改动   | 复用代码仓编辑权限与现有页面路由                                                                                  |

### 1.2 总体方案

复用现有代码仓新增、编辑、批量编辑、列表能力，不新增接口、不新增页面：

1. 主表单新增 `operationRemark` 字段：默认空串；开关为「否」时展示 textarea（`maxlength=200`、`show-word-limit`）并必填；开关为「是」时隐藏、清空、提交空串。
2. 校验采用 `el-form-item` 级 computed 规则（与现有 `accessToken` 字段一致），避免污染全局静态 `rules`。
3. `watch` 监听 `formData.isParticipateOperation`：切到「是」时清空备注并 `clearValidate`。
4. 保存入参在 `getSavePayload` 中统一收口：开关为「是」时强制 `operationRemark: ''`，为「否」时提交 `trim()` 后的值。
5. 列表 `allColumns` 在「是否参与运营」后新增 `operationRemark`；表格在其列后新增展示列（空值 `--`、`show-overflow-tooltip`），不接入筛选与排序。
6. 批量编辑弹窗在 `schema` 中新增「是否参与运营」单选（`isEditKey: isEditIsParticipateOperation`，`defaultValue: true`）；备注不作为独立字段进入 `schema` / `selectedKeys`，而是在同一 `form-item-wrap` 内条件渲染，随开关一起提交。
7. 批量编辑保存前增加两类拦截：勾选开关且为「否」但备注为空；未勾选开关但所选行存在「否且无备注」。

### 1.3 关键决策

| 决策                   | 结论                                                                                     | 理由                                                                                                                                                                                                                                                         |
| ---------------------- | ---------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 校验方式               | `el-form-item :rules` 绑定 computed 规则，不改动静态 `rules`                             | 与 `accessTokenFormRules` 现有写法一致；条件规则随开关值变化，静态 `rules` 无法表达                                                                                                                                                                          |
| 开关为「是」的备注处理 | 前端清空值并提交空串                                                                     | 与后端「开关为是时忽略并清空」口径一致，避免脏值回显                                                                                                                                                                                                         |
| 列表列筛选 / 排序      | 不接入 `ColumnFilter`、不设置 `sortable`                                                 | 接口明确 `operationRemark` 不参与筛选与排序；备注为长文本，不适合筛选                                                                                                                                                                                        |
| 批量编辑编辑维度       | 复用「是否参与运营」一个维度，备注为该维度的附属输入                                     | 后端仅提供 `isEditIsParticipateOperation` 标记；避免同一备注出现两个编辑入口                                                                                                                                                                                 |
| 批量备注提交           | 勾选开关时 `operationRemark = 开关为否 ? trim 值 : ''`；未勾选时不上送 `operationRemark` | 未勾选时后端保持备注不变；上送空值会误导为清空                                                                                                                                                                                                               |
| 「否且无备注」前置拦截 | 前端基于 `props.selectedList` 做提示，后端仍为最终闸门                                   | 后端 `batchUpdateRepoInfo` 对「否且无备注」本就整批拒绝（后端 SPEC §2.4），前端拦截仅把失败响应提前为可操作提示；删除拦截不会解除限制。注：Issue #301 扩展场景「未勾选时不校验所选仓库原有备注状态」为需求早期描述，与后端归档基线不一致，以后端归档基线为准 |
| 列默认展示             | 合并 `newKeys` 自动补选新列后，同步写回 `repo_column_known_v3_<userId>` 基线             | 仅依赖 `newKeys` 会在每次加载时把已取消勾选的新列自动补回；写回基线后新列只自动补选一次，用户取消勾选可持久生效                                                                                                                                              |
| 主表单表单快照比对     | `buildFormConfig` / `applyLastConfig` 不纳入备注                                         | 备注属于仓库个体信息，与令牌、`remark` 的现有排除口径一致，避免跨项目预填                                                                                                                                                                                    |

### 1.4 兼容性

- 新前端 + 旧后端：`operationRemark` / `isEditIsParticipateOperation` 被旧后端忽略，保存不报错，备注不落库；后端上线后自动生效。
- 旧前端 + 新后端：仅影响存量「否」仓库的编辑保存（后端会提示补充备注），新增仓默认「是」不受影响。
- 批量编辑「是否参与运营」为本迭代新增字段：老用户批量编辑其他属性时不会自动勾选，行为保持不变。

## 2. 实现逻辑设计

### 2.1 主表单数据模型与初始化

文件：`apps/web-openlibing/src/views/Repos/index.vue`

1. `formData` 新增 `operationRemark: ''`（紧随 `isParticipateOperation: true`）。
2. `FORM_FIELD_KEYS` 增加 `'operationRemark'`，避免 `openDialog` 顶部清理非核心字段时被删除。
3. `openDialog('add')` 的重置对象增加 `operationRemark: ''`。
4. `openDialog('edit')` 在 `Object.assign(formData, row)` 后补 `formData.operationRemark = formData?.operationRemark ?? ''`，兼容行数据为 `null` / `undefined`。

### 2.2 主表单校验与开关联动

1. 新增 computed：

```ts
const operationRemarkFormRules = computed(() =>
  formData.isParticipateOperation === false
    ? [
        {
          required: true,
          whitespace: true,
          message: "请填写不参与运营备注",
          trigger: "blur",
        },
      ]
    : [],
);
```

> `whitespace: true` 使 async-validator 把纯空白串按空处理：`required` 对 `'   '` 也会判失败，避免「否 + 空格」通过校验后在 `trim()` 后以空串提交。

2. 在「是否参与运营」表单项后新增表单项（位于原空占位 `el-form-item` 之前）：

```html
<el-form-item
  v-if="formData.isParticipateOperation === false"
  label="不参与运营备注"
  label-width="200px"
  label-position="left"
  prop="operationRemark"
  :rules="operationRemarkFormRules"
>
  <el-input
    v-model="formData.operationRemark"
    type="textarea"
    :rows="3"
    maxlength="200"
    show-word-limit
    placeholder="请输入不参与运营备注"
  />
</el-form-item>
```

3. `watch` 联动（新增独立 watcher，不与平台切换 watcher 合并）：

```ts
watch(
  () => formData.isParticipateOperation,
  (val) => {
    if (val === true) {
      formData.operationRemark = "";
      nextTick(() => formRef.value?.clearValidate("operationRemark"));
    }
  },
);
```

4. 存量仓库进入编辑时开关为「否」且无备注：备注项展示且为空，点击保存时由 `required` 规则拦截；补充后可正常保存。

### 2.3 保存入参

`getSavePayload()` 返回值追加统一收口（覆盖展开的 `formData.operationRemark`）：

```ts
operationRemark:
  formData.isParticipateOperation === false
    ? String(formData.operationRemark ?? '').trim()
    : '',
```

`submit()` 的 `formRef.validate` 会执行备注必填校验（含 `whitespace: true`，纯空白串在校验阶段即被拦截）；校验通过后才进入一致性比对与保存，因此 `getSavePayload` 中 `trim()` 后必为非空串，无需额外二次判空分支。

### 2.4 列表「不参与运营备注」列

1. `allColumns` 在 `{ label: '是否参与运营', prop: 'isParticipateOperation' }` 之后插入：

```ts
{ group: '仓库配置', label: '不参与运营备注', prop: 'operationRemark' },
```

2. 表格在「是否参与运营」列之后插入：

```html
<el-table-column
  v-if="checkedColumnKeys.includes('operationRemark')"
  prop="operationRemark"
  label="不参与运营备注"
  width="200px"
  show-overflow-tooltip
>
  <template #default="{ row }">
    <span>{{ row.operationRemark || '--' }}</span>
  </template>
</el-table-column>
```

3. 不接入 `ColumnFilter`、不设置 `sortable="custom"`，列表查询与筛选入参不变。
4. 老用户默认展示：`getStoredColumnKeys` 会把不在 `knownColumnsBaseline` 中的新字段自动并入已选列；`getStoredColumnOrder` 会把缺失字段按 `allColumns` 定义顺序插入到相邻已知列位置，即「是否参与运营」之后。
5. 新列基线写回：合并 `newKeys` 完成本次自动补选后，把 `operationRemark` 写回 `repo_column_known_v3_<userId>` 基线，使新列仅在升级后自动补选一次；用户随后在列配置中取消勾选，刷新后不再被自动补回（否则与 proposal 验收标准「可在列配置中取消勾选」冲突）。

### 2.5 批量编辑弹窗

文件：`apps/web-openlibing/src/views/Repos/dialog/batchEditDialog.vue`

1. `schema` 末尾新增：

```js
{
  key: 'isParticipateOperation',
  label: '是否参与运营',
  type: 'radio',
  isEditKey: 'isEditIsParticipateOperation',
  defaultValue: true,
  desc: '标记该代码仓是否参与运营统计；关闭后需填写不参与运营备注。',
  options: [
    { label: '是', value: true },
    { label: '否', value: false },
  ],
},
```

2. `formValues` 初始化后补 `formValues.operationRemark = ''`；备注不进入 `schema` / `selectedKeys`，左侧字段列表只出现一个「是否参与运营」。
3. 右侧渲染：在 `v-for="key in selectedKeys"` 的 `form-item-wrap` 内，主表单项之后条件追加备注表单项：

```html
<el-form-item
  v-if="key === 'isParticipateOperation' && formValues.isParticipateOperation === false"
  label="不参与运营备注"
  prop="operationRemark"
  :rules="formRules.operationRemark"
>
  <el-input
    v-model="formValues.operationRemark"
    type="textarea"
    :rows="3"
    maxlength="200"
    show-word-limit
    placeholder="请输入不参与运营备注"
  />
</el-form-item>
```

`formRules.operationRemark = [{ required: true, whitespace: true, message: '请填写不参与运营备注', trigger: 'blur' }]`（仅在备注项渲染时参与校验；`whitespace: true` 与主表单口径一致，纯空白串按空拦截）。`confirm()` 中按开关分支提交：勾选且为「否」时先经表单校验再 `trim()`，不存在空白串放行路径。同一 `el-form` 下沿用 `label-width="auto"`，两行标签自动对齐到同一宽度。

4. `watch(selectedKeys)`：
   - 移除 `isParticipateOperation` 时：`formValues.operationRemark = ''` 并 `clearValidate('operationRemark')`；
   - 新增 `isParticipateOperation` 时：使用 `schema` 的 `defaultValue: true`，无需额外处理。
5. `watch(() => formValues.isParticipateOperation)`：值为 `true` 时清空 `formValues.operationRemark` 并清除校验态。
6. `confirm()`：
   - 保存前若未勾选 `isParticipateOperation`，检查 `props.selectedList` 是否存在 `isParticipateOperation === false` 且 `operationRemark` 去空格后为空的行；存在则 `ElMessage.warning('所选仓库中存在不参与运营但未填写备注的仓库，请先勾选「是否参与运营」并选择「否」补充备注')` 并 `return`；
   - 该拦截与后端 `batchUpdateRepoInfo` 的既有口径一致（后端 SPEC §2.4：未勾选开关时所选仓库存在「否且无备注」同样整批拒绝），前端拦截只是把失败响应提前为可操作提示；拦截覆盖未勾选场景的全部请求（与后端一致），不按本次编辑字段收窄。注：Issue #301 扩展场景「未勾选时不校验所选仓库原有备注状态」为需求早期描述，与后端归档基线不一致，以后端归档基线为准；
   - 现有 `schema.forEach` 已生成 `repoDTO.isParticipateOperation` 与 `isEditField.isEditIsParticipateOperation`；
   - 勾选开关时补：`repoDTO.operationRemark = formValues.isParticipateOperation ? '' : String(formValues.operationRemark ?? '').trim()`；
   - 未勾选开关时不写入 `repoDTO.operationRemark`，后端保持原备注不变。
7. 「全选」逻辑不变：`operationRemark` 不在 `schema` 中，不会被当作独立字段选中。

### 2.6 边界与异常

| 场景                                         | 处理                                                                               |
| -------------------------------------------- | ---------------------------------------------------------------------------------- |
| 备注仅空白字符                               | 主表单 / 批量编辑规则含 `whitespace: true`，空白串按空拦截；保存入参再做 `trim()`  |
| 备注超过 200 字                              | 输入框 `maxlength="200"` 限制；后端长度校验兜底                                    |
| 备注含控制字符                               | 前端不额外处理，后端 `@Pattern` 拒绝并返回提示                                     |
| 编辑时开关由「否」改「是」再改回「否」       | 改「是」时已清空，改回「否」需重新填写                                             |
| 编辑存量「否」仓库无备注，仅改其他字段       | 保存时备注必填校验拦截，提示补充备注                                               |
| 批量编辑未勾选开关，所选行存在「否且无备注」 | 前端保存前拦截并提示（与后端整批拒绝口径一致）；后端同样拒绝                       |
| 批量编辑勾选开关为「是」                     | 备注输入框隐藏，提交空串，后端清空所选仓库备注                                     |
| 列表行备注为空 / `null`                      | 展示 `--`                                                                          |
| 老用户本地已保存列配置                       | 新列通过 `newKeys` 自动补选一次并写回 known 基线，之后在列配置中取消勾选可持久生效 |

## 3. 类设计（前端组件与函数）

### 3.1 `index.vue`（代码仓管理页）

| 对象 / 函数                                      | 改动                                                                                                     |
| ------------------------------------------------ | -------------------------------------------------------------------------------------------------------- |
| `formData`                                       | 新增 `operationRemark: ''`                                                                               |
| `FORM_FIELD_KEYS`                                | 新增 `'operationRemark'`                                                                                 |
| `openDialog(type, row)`                          | add 分支初始化空串；edit 分支 `?? ''` 反显                                                               |
| `operationRemarkFormRules`（新增）               | 开关为「否」时返回 `required` 规则，为「是」时返回空数组                                                 |
| `watch(formData.isParticipateOperation)`（新增） | 切到「是」清空备注并 `clearValidate`                                                                     |
| `getSavePayload()`                               | 按开关值收口 `operationRemark`（是→空串，否→trim 值）                                                    |
| `allColumns`                                     | 「是否参与运营」后新增「不参与运营备注」列定义                                                           |
| 列配置初始化（`getStoredColumnKeys` 链路）       | 合并 `newKeys` 自动补选后，把 `operationRemark` 写回 `repo_column_known_v3_<userId>`，使取消勾选持久生效 |
| 表格模板                                         | 「是否参与运营」列后新增展示列（`show-overflow-tooltip`、空值 `--`）                                     |

### 3.2 `batchEditDialog.vue`（批量编辑属性弹窗）

| 对象 / 函数                                        | 改动                                                                                |
| -------------------------------------------------- | ----------------------------------------------------------------------------------- |
| `schema`                                           | 新增 `isParticipateOperation` 单选字段（`isEditKey: isEditIsParticipateOperation`） |
| `formValues`                                       | 新增 `operationRemark: ''`（附属值，不进入 `schema`）                               |
| `formRules`                                        | 新增 `operationRemark` 必填规则                                                     |
| `watch(selectedKeys)`                              | 移除开关时清空备注并清除校验                                                        |
| `watch(formValues.isParticipateOperation)`（新增） | 切到「是」清空备注并清除校验                                                        |
| 右侧模板                                           | 开关表单项内条件渲染备注 textarea，与开关同容器展示                                 |
| `confirm()`                                        | 未勾选开关时的「否且无备注」前置拦截；勾选开关时补充 `repoDTO.operationRemark`      |

### 3.3 接口封装

`@/api/api` 中的 `addRepo`、`updateRepo`、`batchUpdateRepo` 无需改动，新增字段随 `data` 透传。

## 4. 数据模型设计

### 4.1 主表单 `formData`

| 字段                     | 类型      | 默认值 | 说明                                                |
| ------------------------ | --------- | ------ | --------------------------------------------------- |
| `isParticipateOperation` | `boolean` | `true` | 是否参与运营，已有字段，语义不变                    |
| `operationRemark`        | `string`  | `''`   | 不参与运营备注，仅开关为「否」时有意义，最多 200 字 |

### 4.2 列表行数据（`query-repo` 响应 `data.list[]`）

| 字段                     | 类型             | 说明                                              |
| ------------------------ | ---------------- | ------------------------------------------------- |
| `isParticipateOperation` | `boolean`        | 是否参与运营                                      |
| `operationRemark`        | `string \| null` | 不参与运营备注；仅开关为「否」时有值，空展示 `--` |

### 4.3 保存 / 批量提交入参字段

| 场景               | 字段                                                                                             | 规则                                                         |
| ------------------ | ------------------------------------------------------------------------------------------------ | ------------------------------------------------------------ |
| 新增 / 编辑        | `operationRemark`                                                                                | 开关为「否」：必填、trim、≤200；开关为「是」：固定空串       |
| 批量编辑（勾选）   | `repoDTO.isParticipateOperation`、`repoDTO.operationRemark`、`isEditIsParticipateOperation=true` | 开关为「否」必填备注；为「是」备注空串                       |
| 批量编辑（未勾选） | 不提交 `repoDTO.operationRemark`                                                                 | 后端保持开关与备注不变，并对「否且无备注」的所选仓库整批拒绝 |

### 4.4 前端本地存储

| 存储键                            | 变化                                                                    |
| --------------------------------- | ----------------------------------------------------------------------- |
| `repo_column_setting_v3_<userId>` | 老用户首次加载时由 `newKeys` 自动补入 `operationRemark`                 |
| `repo_column_order_v3_<userId>`   | 按 `allColumns` 定义顺序把新列插入到「是否参与运营」之后                |
| `repo_column_known_v3_<userId>`   | 首次迁移时把 `operationRemark` 并入并写回，使新列取消勾选后不再自动补回 |

## 5. 性能设计

| 项         | 评估                                                               |
| ---------- | ------------------------------------------------------------------ |
| 列表渲染   | 新增 1 列纯文本，无额外请求、无计算属性循环，渲染开销可忽略        |
| 表单校验   | computed 规则仅依赖开关布尔值，切换时一次性重建，开销可忽略        |
| 列配置读写 | 复用现有 `localStorage` 机制，仅在初始化时读写一次                 |
| 批量编辑   | 前置校验为一次 `Array.some` 线性扫描，规模等于已选行数，无额外请求 |
| 网络请求   | 保存与查询入参仅多一个字符串字段，QPS 与耗时不变                   |

结论：无性能风险，无需额外优化或缓存。

## 6. API 接口设计

前端不新增接口，仅对接既有接口的新增字段（完整契约见接口说明文档）。

### 6.1 新增代码仓 `POST /project-repo/add-repo`

| 字段              | 类型     | 必填     | 说明                                                                   |
| ----------------- | -------- | -------- | ---------------------------------------------------------------------- |
| `operationRemark` | `string` | 条件必填 | `isParticipateOperation=false` 时必填，最多 200 字；为 `true` 时传空串 |

### 6.2 编辑代码仓 `POST /project-repo/update-repo`

字段同上。生效开关优先取本次提交值，未提交取仓库现值；开关为「是」时前端传空串，后端清空备注。

### 6.3 批量编辑代码仓 `POST /project-repo/batch-update-repo`

| 字段                             | 类型      | 必填     | 说明                                                                              |
| -------------------------------- | --------- | -------- | --------------------------------------------------------------------------------- |
| `repoDTO.isParticipateOperation` | `boolean` | 条件必填 | `isEditIsParticipateOperation=true` 时必填                                        |
| `repoDTO.operationRemark`        | `string`  | 条件必填 | 勾选且开关为「否」时必填，最多 200 字；勾选且开关为「是」时传空串；未勾选时不上送 |
| `isEditIsParticipateOperation`   | `boolean` | 否       | 是否批量修改「是否参与运营」                                                      |

### 6.4 查询代码仓列表 `POST /project-repo/query-repo`

响应 `data.list[]` 新增 `operationRemark`，前端直接用于编辑弹窗反显与列表列展示，不参与筛选、排序。

### 6.5 导出代码仓列表 `POST /project-repo/export-repo`

入参不变；导出 Excel 由后端追加「不参与运营备注」列（空值 `--`），前端调用逻辑不变。

## 7. 安全设计

| 风险点     | 措施                                                                                   |
| ---------- | -------------------------------------------------------------------------------------- |
| XSS        | 备注使用 `{{ }}` 文本插值渲染，不使用 `v-html`；输入内容不会被解析为 HTML              |
| 输入长度   | 输入框 `maxlength="200"` 前端限制，后端 `@Size(max=200)` 兜底                          |
| 非法字符   | 前端不信任用户输入，控制字符由后端 `@Pattern` 拒绝；前端展示后端返回的失败提示         |
| 越权       | 不新增权限锚点，复用代码仓编辑权限；批量编辑沿用现有「已选行权限校验」逻辑             |
| 敏感信息   | 备注为业务文本，非凭证/个人敏感信息；不写入 `localStorage`，不打印日志正文，不上报埋点 |
| 公式注入   | 导出由后端处理并沿用转义逻辑，前端无需额外处理                                         |
| 参数篡改   | 前端校验仅提升体验，后端为最终闸门，绕过前端直接调接口仍会被拦截                       |
| 依赖与配置 | 不新增第三方依赖、不新增环境变量或接口地址，无供应链与配置泄露风险                     |
