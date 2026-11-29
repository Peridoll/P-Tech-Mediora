-- 導入先: Coreが使用するoxmysql接続先のデータベース。
-- 手順: 通常はCore起動時に自動作成。CREATE権限がない場合のみ管理者がこのSQLを実行する。
-- 注意: 既存データは削除しない。既存テーブルの列変更は行わないため、構造不一致はサーバーログで確認する。
CREATE TABLE IF NOT EXISTS `ptech_mediora_core_accounts` (
    `citizenid` VARCHAR(50) NOT NULL,
    `mp_balance` BIGINT NOT NULL DEFAULT 0,
    `mp_earned` BIGINT NOT NULL DEFAULT 0,
    `duty_seconds` BIGINT NOT NULL DEFAULT 0,
    PRIMARY KEY (`citizenid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `ptech_mediora_core_point_log` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `citizenid` VARCHAR(50) NOT NULL,
    `delta` BIGINT NOT NULL,
    `balance_after` BIGINT NOT NULL,
    `action` VARCHAR(16) NOT NULL,
    `source_resource` VARCHAR(64) NOT NULL,
    `reason` VARCHAR(255) NOT NULL,
    `actor_citizenid` VARCHAR(50) NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `citizen_time` (`citizenid`, `created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `ptech_mediora_core_activity_stats` (
    `citizenid` VARCHAR(50) NOT NULL,
    `metric_key` VARCHAR(64) NOT NULL,
    `total` DOUBLE NOT NULL DEFAULT 0,
    PRIMARY KEY (`citizenid`, `metric_key`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `ptech_mediora_core_activity_log` (
    `job` VARCHAR(50) NOT NULL DEFAULT '',
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `citizenid` VARCHAR(50) NOT NULL,
    `metric_key` VARCHAR(64) NOT NULL,
    `amount` DOUBLE NOT NULL,
    `source_resource` VARCHAR(64) NOT NULL,
    `reason` VARCHAR(255) NOT NULL DEFAULT '',
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `citizen_metric_time` (`citizenid`, `metric_key`, `created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- 以下は業務画面の永続データ。Core起動時に自動作成する。既存履歴は削除しない。
CREATE TABLE IF NOT EXISTS `ptech_mediora_core_expenses` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `citizenid` VARCHAR(50) NOT NULL,
    `job` VARCHAR(50) NOT NULL,
    `name` VARCHAR(120) NOT NULL,
    `category` VARCHAR(16) NOT NULL,
    `metric` VARCHAR(64) NOT NULL DEFAULT '',
    `title` VARCHAR(120) NOT NULL,
    `crime` VARCHAR(40) NULL,
    `scale` VARCHAR(32) NULL,
    `vehicle` VARCHAR(120) NOT NULL DEFAULT '',
    `occurred_at` BIGINT NOT NULL,
    `body` TEXT NOT NULL,
    `amount` BIGINT NOT NULL,
    `state` VARCHAR(16) NOT NULL DEFAULT 'pending',
    `reason` TEXT NULL,
    `history` LONGTEXT NOT NULL,
    `revision` INT NOT NULL DEFAULT 1,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `owner_job_state` (`citizenid`, `job`, `state`),
    KEY `review_job_state` (`job`, `state`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `ptech_mediora_core_duty_log` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `citizenid` VARCHAR(50) NOT NULL,
    `job` VARCHAR(50) NOT NULL,
    `started_at` BIGINT NOT NULL,
    `ended_at` BIGINT NOT NULL,
    `seconds` INT NOT NULL,
    PRIMARY KEY (`id`),
    KEY `period_job` (`job`, `started_at`, `ended_at`),
    KEY `owner_period` (`citizenid`, `started_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `ptech_mediora_core_bonus_batches` (
    `id` VARCHAR(64) NOT NULL,
    `job` VARCHAR(50) NOT NULL,
    `started_at` BIGINT NOT NULL,
    `ended_at` BIGINT NOT NULL,
    `fixed_amount` BIGINT NOT NULL,
    `pool` BIGINT NOT NULL,
    `actor` VARCHAR(50) NOT NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `job_period` (`job`, `started_at`, `ended_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `ptech_mediora_core_bonus_awards` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `batch` VARCHAR(64) NOT NULL,
    `citizenid` VARCHAR(50) NOT NULL,
    `job` VARCHAR(50) NOT NULL,
    `name` VARCHAR(120) NOT NULL,
    `points` DOUBLE NOT NULL DEFAULT 0,
    `fixed_amount` BIGINT NOT NULL,
    `share` BIGINT NOT NULL,
    `carry` BIGINT NOT NULL DEFAULT 0,
    `amount` BIGINT NOT NULL,
    `state` VARCHAR(16) NOT NULL DEFAULT 'approved',
    PRIMARY KEY (`id`),
    UNIQUE KEY `batch_owner` (`batch`, `citizenid`),
    KEY `owner_job_state` (`citizenid`, `job`, `state`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `ptech_mediora_core_payouts` (
    `reference` VARCHAR(80) NOT NULL,
    `citizenid` VARCHAR(50) NOT NULL,
    `job` VARCHAR(50) NOT NULL,
    `amount` BIGINT NOT NULL,
    `stage` VARCHAR(24) NOT NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`reference`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
