# 质量策划措施跟踪前端联调

## 背景

质量策划「措施跟踪」由后端从两个来源自动汇总：

1. 公共策划 -> Step1 策划导入 -> 质量策划导入 -> 历史经验导入
2. 公共策划 -> Step2 目标与风险策划 -> 目标策划 -> 目标差距分析及分解

前端需要在质量策划模块中提供措施跟踪列表、手动同步、编辑措施进展的联调页面。

## 验收标准

- 目录树存在「措施跟踪」节点时，右侧渲染措施跟踪表格；英文名 `action_tracking`、中文名「措施跟踪」均可命中。
- 列表按 `milestoneId` 分页拉取 `GET /projects/product-quality/action-trackings/getPage`，默认每页 20 条，切换到无里程碑时展示空数据。
- 工具栏提供「手动同步」，二次确认后调用 `POST /action-trackings/sync`，提示同步条数并刷新列表；无编辑权限或未选里程碑时禁用。
- 表格只支持编辑，不提供新增、删除与多选列。
- 编辑弹窗中「措施」必填，`progress` 取值 0~100 且最多两位小数；来源、实际关闭时间为服务端维护、只读展示。
- 保存调用 `POST /action-trackings/update`，仅提交可编辑字段，不提交 `source`、`sourceId`、`actualCloseTime`、`customFlag`。
- 所有表格与按钮带唯一 id：`qp-action-tracking-table`、`qp-action-tracking-sync-btn`、`qp-action-tracking-row-edit-<rowId>` 等。
