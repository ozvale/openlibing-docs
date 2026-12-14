-- 已建过旧版 dim_rd_efc_security_metric_skip（owner/repo）的环境使用。
-- 开发/未上线环境可直接 DROP 后重新执行 V20261209__security_metric_skip.sql。
-- 生产执行前请 DBA 审核，并先备份旧表。

CREATE TABLE IF NOT EXISTS dim_rd_efc_security_metric_skip_v2 (
    `repo_url`    VARCHAR(512) NOT NULL COMMENT "仓库地址（与 sdi_repo_info.repo_url 对齐）",
    `metric_code` VARCHAR(64)  NOT NULL COMMENT "18 指标码之一",
    `source_url`  VARCHAR(512) NOT NULL COMMENT "来源链接（与 conf.fileurl 对应）",
    `reason`      VARCHAR(512) NOT NULL COMMENT "屏蔽原因",
    `etl_time`    DATETIME     NOT NULL COMMENT "入库时间（多来源取最新）"
)
UNIQUE KEY(`repo_url`, `metric_code`, `source_url`)
COMMENT "安全看板-仓库指标屏蔽解析结果（v2 repo_url）"
DISTRIBUTED BY HASH(`repo_url`) BUCKETS 1
PROPERTIES ("replication_num" = "3");

INSERT INTO dim_rd_efc_security_metric_skip_v2
    (repo_url, metric_code, source_url, reason, etl_time)
SELECT
    i.repo_url,
    s.metric_code,
    s.source_url,
    s.reason,
    s.etl_time
FROM dim_rd_efc_security_metric_skip s
JOIN sdi_repo_info i
  ON i.platform = 'gitcode'
 AND LOWER(REPLACE(REGEXP_EXTRACT(i.repo_url, 'gitcode\\.com/(.*)', 1), '.git', ''))
     = LOWER(CONCAT(s.owner, '/', s.repo));

-- 确认 v2 数据行数正确后再执行切换：
-- DROP TABLE dim_rd_efc_security_metric_skip;
-- ALTER TABLE dim_rd_efc_security_metric_skip_v2 RENAME dim_rd_efc_security_metric_skip;
