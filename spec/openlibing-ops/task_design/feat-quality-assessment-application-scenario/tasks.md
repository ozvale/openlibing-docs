# 任务清单：质量评估各模块补充应用场景字段

- [x] 建表脚本为 `qa_performance_assessment`、`qa_security_assessment`、`qa_compatibility_assessment`、`qa_documentation_assessment` 新增 `application_scenario` 列
- [x] 4 个评估模型新增 `applicationScenario` 字段
- [x] 4 个 Mapper 补充结果映射、查询列、插入列/值与更新 `SET`
- [x] 4 个 `*SaveReq` 新增字段及长度校验
- [x] 4 个 `*Resp` 新增字段
- [x] 4 个模块服务的写入与响应回填补充应用场景
- [x] `QaAssessmentService` 的请求转换与响应转换透传应用场景
- [x] `QaAssessmentSaveReq` 说明调整为 5 模块通用
- [x] 补充 `QaAssessmentServiceTest` 应用场景透传断言
- [x] 同步 `assessment-api.md`、4 个模块接口文档与 `design.md`
- [x] 运行相关单元测试并通过
