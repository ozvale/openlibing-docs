-- 安全看板：仓库级指标屏蔽（conf / raw / result 三张当前状态表）
-- 仅新增表，不改 dwi/dm/扫描链路。

CREATE TABLE IF NOT EXISTS dim_rd_efc_security_metric_skip_conf (
    `fileurl`      VARCHAR(512) NOT NULL COMMENT "配置文件链接，GitCode blob/raw 均可",
    `project_name` VARCHAR(128) NOT NULL COMMENT "社区名称，标记配置 URL 来源",
    `status`       TINYINT      NOT NULL DEFAULT "1" COMMENT "1=启用 0=停用",
    `create_time`  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT "创建时间"
)
UNIQUE KEY(`fileurl`)
COMMENT "安全看板-仓库指标屏蔽配置源（可配置多个文件链接，SQL 维护）"
DISTRIBUTED BY HASH(`fileurl`) BUCKETS 1
PROPERTIES ("replication_num" = "3");

CREATE TABLE IF NOT EXISTS raw_security_metric_skip_file (
    `source_url`  VARCHAR(512) NOT NULL COMMENT "配置链接（与 conf.fileurl 对应）",
    `raw_content` STRING       NULL COMMENT "原始 YAML 全文（最近一次成功拉取）",
    `etl_time`    DATETIME     NOT NULL COMMENT "入库时间"
)
UNIQUE KEY(`source_url`)
COMMENT "安全看板-仓库指标屏蔽原始 YAML（每个链接只保留最新一份）"
DISTRIBUTED BY HASH(`source_url`) BUCKETS 1
PROPERTIES ("replication_num" = "3");

CREATE TABLE IF NOT EXISTS dim_rd_efc_security_metric_skip (
    `owner`       VARCHAR(128) NOT NULL COMMENT "仓库 owner",
    `repo`        VARCHAR(256) NOT NULL COMMENT "仓库名",
    `metric_code` VARCHAR(64)  NOT NULL COMMENT "18 指标码之一",
    `source_url`  VARCHAR(512) NOT NULL COMMENT "来源链接（与 conf.fileurl 对应）",
    `reason`      VARCHAR(512) NOT NULL COMMENT "屏蔽原因",
    `etl_time`    DATETIME     NOT NULL COMMENT "入库时间（多来源取最新）"
)
UNIQUE KEY(`owner`, `repo`, `metric_code`, `source_url`)
COMMENT "安全看板-仓库指标屏蔽解析结果（仅有效条目，按来源保留）"
DISTRIBUTED BY HASH(`owner`) BUCKETS 1
PROPERTIES ("replication_num" = "3");
