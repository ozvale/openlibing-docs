# Tasks: go/flag 外部参数展示

## 任务拆分

- [x] T1 列表名称列：`language==='go' && type==='flag'` 时名称后渲染 `el-tag type="warning"` 外部参数标识（位于名称链接内，保持可点击）
- [x] T2 详情弹窗：go/flag 记录切换为"参数详情"窄弹窗（600px），展示参数名/默认值/注释/参数类型 4 属性
- [x] T3 `flagDefaultValue` computed：兼容 `parameters` 对象与数组格式，取 `@default.type` 作为默认值
- [x] T4 双入口打通：名称列点击与操作列"查看详情"均打开参数详情
- [x] T5 Mock 样例：`listenAddr`（默认值 `127.0.0.1:9090`）供本地/CI 验证
- [x] T6 单测：后缀文本与 tag 类型断言、双入口弹窗断言、普通接口回归断言

## 验证动作

- [x] `pnpm exec vitest run`（apps/develop/api）：31 用例全绿
- [x] 增量覆盖率：无 missing
- [x] 本地 mock 模式人工验证（dev server + el-tag 渲染效果确认）

## 完成标准

- go/flag 记录带浅黄"外部参数"标识，详情仅 4 属性；普通接口展示无回归。
