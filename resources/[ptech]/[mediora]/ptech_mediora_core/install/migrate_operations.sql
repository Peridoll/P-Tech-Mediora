-- 導入先: Coreで使用するDB。Core起動時の自動ALTER権限がない場合のみDB管理者が実行する。
-- install/schema.sqlを先に実行する。既存列があればSELECT 1のみ実行し、データは削除しない。
SET @mediora_job_migration = IF(
    EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema=DATABASE() AND table_name='ptech_mediora_core_activity_log' AND column_name='job'),
    'SELECT 1',
    'ALTER TABLE ptech_mediora_core_activity_log ADD COLUMN job VARCHAR(50) NOT NULL DEFAULT '''''
);
PREPARE mediora_migration_stmt FROM @mediora_job_migration;
EXECUTE mediora_migration_stmt;
DEALLOCATE PREPARE mediora_migration_stmt;
SET @mediora_metric_migration = IF(
    EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema=DATABASE() AND table_name='ptech_mediora_core_expenses' AND column_name='metric'),
    'SELECT 1',
    'ALTER TABLE ptech_mediora_core_expenses ADD COLUMN metric VARCHAR(64) NOT NULL DEFAULT '''''
);
PREPARE mediora_migration_stmt FROM @mediora_metric_migration;
EXECUTE mediora_migration_stmt;
DEALLOCATE PREPARE mediora_migration_stmt;
