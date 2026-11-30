# 技术方案：质量评估各模块补充应用场景字段

## 数据模型

在 `V20261118__quality_assessment.sql` 的 4 张评估表中新增列，位置与可靠性表保持一致（`description_modify_flag` 之后）：

```sql
`application_scenario` TEXT COMMENT '应用场景',
```

涉及表：`qa_performance_assessment`、`qa_security_assessment`、`qa_compatibility_assessment`、`qa_documentation_assessment`。脚本由 DBA 评审后执行。

## 应用层

| 层       | 改动                                                                          |
| -------- | ----------------------------------------------------------------------------- |
| 模型     | 4 个评估模型新增 `applicationScenario` 字段                                   |
| Mapper   | `resultMap` 映射、查询列、插入列/值、更新 `SET` 均补充 `application_scenario` |
| 请求     | 4 个 `*SaveReq` 新增 `applicationScenario`，`@Size(max = 65535)` 校验         |
| 响应     | 4 个 `*Resp` 新增 `applicationScenario`                                       |
| 模块服务 | `applyAssessment` 写入请求值，`toAssessmentResponse` 回填响应                 |
| 统一分发 | `QaAssessmentService` 的 4 组 `to*Req` / `toResp` 透传应用场景                |

## 兼容性

- 新增字段可空，不影响已有数据与既有接口行为。
- 评估结论计算、人工修改标记保留逻辑、操作日志与点灯卷积不变。
- `QaAssessmentSaveReq` 的应用场景说明由“仅可靠性使用”调整为“按模块独立保存与返回”。

## 测试

- `QaAssessmentServiceTest` 补充性能模块新增与分页场景的应用场景透传断言。
- 运行质量评估相关单元测试（`QaAssessmentServiceTest` 及 4 个模块服务测试）。
