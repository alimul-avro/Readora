# Copies the framework-independent tests into tooling/outline_check/test and
# rewrites them to use package:test and relative imports. The generated copies
# are disposable; never edit them by hand.
param(
    [string]$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'
$harness = Join-Path $PSScriptRoot 'outline_check'
$target = Join-Path $harness 'test'
New-Item -ItemType Directory -Force -Path $target | Out-Null

Get-ChildItem -Path $target -Filter '*.dart' -File -ErrorAction SilentlyContinue |
    Remove-Item -Force

$tests = @(
    'outline_writer_test',
    'outline_snapshot_test',
    'safe_copy_test',
    'safe_save_test',
    'fixture_pdf_test',
    'reading_history_test',
    'reader_database_test',
    'reader_database_upgrade_test',
    'workspace_layout_test',
    'bookmark_tree_state_test',
    'bookmark_destinations_test',
    'bookmark_move_engine_test',
    'android_channel_contract_test'
)

foreach ($name in $tests) {
    $source = Join-Path $ProjectRoot "test\$name.dart"
    if (-not (Test-Path $source)) {
        throw "Missing test file: $source"
    }
    $content = Get-Content -Raw -LiteralPath $source
    $content = $content -replace 'package:flutter_test/flutter_test\.dart', 'package:test/test.dart'
    $content = $content -replace 'package:readora/', '../../../lib/'
    $destination = Join-Path $target "$name.dart"
    Set-Content -LiteralPath $destination -Value $content -Encoding UTF8
}

Write-Host "Synced $($tests.Count) isolated tests into $target" -ForegroundColor Green
