# 质量评估各模块补充应用场景字段

## 背景

`/projects/quality-assessment/assessments/getPage` 聚合了 DFX 可靠性、性能、网络安全、兼容性与资料 5 个评估模块。此前应用场景（`applicationScenario`）只在 `dfx_reliability` 模块建表并落库，其余 4 个模块既无该列也不在保存/查询链路中处理，导致分页查询对部分模块不返回有效应用场景数据。

## 需求

1. 为性能、网络安全、兼容性、资料 4 张评估表新增 `application_scenario` 列。
2. 同步模型、Mapper、保存请求、响应与模块服务，使 4 个模块支持应用场景的新增、修改与查询返回。
3. 统一分发服务 `QaAssessmentService` 按 `itemCode` 透传应用场景，保证 5 个模块行为一致。
4. 同步更新质量评估相关接口文档。

## 验收标准

- 5 个模块通过 `/assessments/add`、`/assessments/update` 保存应用场景后可回读，`/assessments/getPage`、`/assessments/get` 均返回 `applicationScenario`。
- 未传应用场景时保存为空，不影响既有评估结论、人工修改标记、日志与点灯卷积逻辑。
- 相关单元测试通过，接口文档字段说明与实际实现一致。

## 影响范围

- `openlibing-ops`：建表脚本、4 个模块的模型/Mapper/请求/响应/服务、统一分发服务、单元测试。
- `openlibing-docs`：`assessment-api.md`、4 个模块接口文档、`design.md`。
