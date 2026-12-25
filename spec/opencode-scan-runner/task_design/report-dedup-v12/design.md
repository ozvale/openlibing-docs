# opencode-scan-runner 实现设计

阶段一用结构化解析器读 YAML，保留原本旧报告的逐份分析路径。阶段二复用区间距离、历史复核和审计，新增匹配依据。阶段三只处理新增项，结果校验和归档同步支持新字段。

## 契约和风险

- 输入 history.json 增加 confirm_status、cwe_ids，保留确认状态中文和主 CWE。job.json 版本 2 使用 line_strong_threshold 与 line_review_threshold，默认 5 和 20。窗口包含边界，恢复用原任务快照。
- 结果沿用数组和原字段，扩展 cwe_ids、title、cvss_score、cvss_severity、cvss_vector 和 dedup_match。纯去重不加 verification，抑制模式保留原裁决。非法报告头不得静默降级为旧报告。
- 严格限制解析大小、路径和输入类型。行号未知不匹配，关联位置不跨点合并。错误及恢复保留可查证据。新旧版本先部署兼容读取及可空列，再切换镜像。回退时先回退生产端，保留新增列和原始单值，防止历史丢失。
