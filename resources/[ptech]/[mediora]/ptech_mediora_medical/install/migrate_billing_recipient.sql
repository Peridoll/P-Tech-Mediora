-- 導入先: MedicalとokokBillingが使用するデータベース。
-- 通常はptech_mediora_medical起動時に自動追加するため、手動実行は不要です。
-- 自動追加に失敗した場合、既存のpmediora_ems_billingに対して管理者が実行。
-- 患者ID(patient_id)と請求先ID(payer_id)を区別する。既存データは保持する。
ALTER TABLE pmediora_ems_billing ADD COLUMN IF NOT EXISTS payer_id VARCHAR(64) NULL;
