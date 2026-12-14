$ErrorActionPreference = "Stop"
$script = Join-Path $PSScriptRoot "..\..\Scripts\Run-IsolatedTests.ps1"
& $script @args
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
