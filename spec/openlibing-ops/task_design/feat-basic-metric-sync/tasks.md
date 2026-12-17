# feat-basic-metric-sync — 实现任务

## 进度: 10/10 complete

- [x] Task 1: 新增 `BasicMetricSyncReq` 请求对象（默认昨天）
- [x] Task 2: 新增 `PqBasicMetric` 实体 + `PqBasicMetricMapper` 接口 + XML（batchInsertOrUpdate）
- [x] Task 3: 新增 `ProductQualityBasicMetricSyncService`（取数/映射/点灯/落库）
- [x] Task 4: 新增 `ProductQualityBasicMetricSyncController`（POST /sync）
- [x] Task 5: 新增点灯规则与格式化单元测试
- [x] Task 6: 构建验证 + spotless/checkstyle/spotbugs/pmd + 提交推送
- [x] Task 7: 新增 `CommonDetailFeignClient` + 安全看板 12 个指标同步（社区汇总→项目清单→按 metricCode 匹配回填 score/light）
- [x] Task 8: 重构拆分 `sync()`（fetchEfficiencyRows/fetchSecurityRows/copyDefinitionFields），BATCH_SIZE 500→2000
- [x] Task 9: recalculateStatus 支持安全指标"小于目标值红灯"重算 + 安全同步单测（45 个用例通过，spotless/checkstyle/pmd 通过）
- [x] Task 10: 检视修复——`sync()` 指标定义分流改 EFFICIENCY/SECURITY 双集合判定（集合外 warn 跳过）+ 远程取数移出事务（`writeRows()` 经 TransactionTemplate 短事务落库）+ 社区汇总 includeMetrics=false（47 用例通过，spotless/checkstyle/spotbugs/pmd 通过）
