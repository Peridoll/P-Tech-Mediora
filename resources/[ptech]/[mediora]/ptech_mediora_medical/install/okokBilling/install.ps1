# 導入先: 実際に稼働するokokBillingフォルダーを-TargetResourceで指定します。
# 例: & '.\install.ps1' -TargetResource 'D:\server\resources\[okok]\okokBilling'
# 先に-WhatIfで確認できます。対象が取得元と異なる場合は中止し、未確認の差分を保護します。
# 適用後、okokBilling→ptech_mediora_medicalの順に再起動してください。
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)][string]$TargetResource)
$ErrorActionPreference = 'Stop'
$targetFile = Join-Path $TargetResource 'sv_utils.lua'
$sourceFile = Join-Path $PSScriptRoot 'sv_utils.lua'
$resolvedTarget = (Resolve-Path -LiteralPath $targetFile).Path
$currentHash = (Get-FileHash -LiteralPath $resolvedTarget -Algorithm SHA256).Hash
$patchedHash = (Get-FileHash -LiteralPath $sourceFile -Algorithm SHA256).Hash
if ($currentHash -eq $patchedHash) {
    Write-Output '同じEMS分配連携がすでに導入されています。'
    return
}
$baselineHash = ((Get-Content -LiteralPath (Join-Path $PSScriptRoot 'source.sha256') -Raw) -split '\s+')[0]
if ($currentHash -ne $baselineHash) {
    throw '取得元からファイルが変更されています。上書きせず中止しました。既存の変更と手動で統合してください。'
}
if ($PSCmdlet.ShouldProcess($resolvedTarget, '既存ファイルをバックアップし、EMS請求の支払後分配連携を適用')) {
    $backupFile = $resolvedTarget + '.mediora-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
    Copy-Item -LiteralPath $resolvedTarget -Destination $backupFile
    Copy-Item -LiteralPath $sourceFile -Destination $resolvedTarget
    Write-Output "適用しました。バックアップ: $backupFile"
    Write-Output 'okokBilling → ptech_mediora_medical の順に再起動してください。'
}
