<#
.SYNOPSIS
    Registers Readora as a per-user Windows PDF handler (Open With & Default Apps).
.DESCRIPTION
    Creates reversible HKCU registry keys (no Administrator elevation required)
    pointing to the portable Readora.exe release, then notifies Windows Shell so
    Readora appears immediately in "Open with" and Settings -> Default apps.
    Does not forcibly override Windows UserChoice defaults.
#>
param(
    [string]$ExecutablePath
)

$ErrorActionPreference = 'Stop'

if (-not $ExecutablePath) {
    $repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $ExecutablePath = Join-Path $repoRoot 'export\Release\Windows\Readora.exe'
}

if (-not (Test-Path -LiteralPath $ExecutablePath)) {
    throw "Readora executable not found at: $ExecutablePath"
}

$exe = (Resolve-Path -LiteralPath $ExecutablePath).Path
$command = "`"$exe`" `"%1`""
$icon = "`"$exe`",0"

Write-Host "Registering Readora PDF association (per-user HKCU)..." -ForegroundColor Cyan
Write-Host "  Executable: $exe"

# 1. ProgID: Readora.PDF
$progIdRoot = 'HKCU:\Software\Classes\Readora.PDF'
New-Item -Path "$progIdRoot\DefaultIcon" -Force | Out-Null
New-Item -Path "$progIdRoot\shell\open\command" -Force | Out-Null
Set-ItemProperty -Path $progIdRoot -Name '(Default)' -Value 'Readora PDF Document'
Set-ItemProperty -Path $progIdRoot -Name 'FriendlyTypeName' -Value 'Readora PDF Document'
Set-ItemProperty -Path "$progIdRoot\DefaultIcon" -Name '(Default)' -Value $icon
Set-ItemProperty -Path "$progIdRoot\shell\open" -Name 'FriendlyAppName' -Value 'Readora'
Set-ItemProperty -Path "$progIdRoot\shell\open\command" -Name '(Default)' -Value $command

# 2. .pdf OpenWithProgids
$extProgIds = 'HKCU:\Software\Classes\.pdf\OpenWithProgids'
New-Item -Path $extProgIds -Force | Out-Null
New-ItemProperty -Path $extProgIds -Name 'Readora.PDF' -PropertyType String -Value '' -Force | Out-Null

# Other books
$bookTypes = @('.epub', '.mobi', '.azw', '.azw3', '.fb2', '.fbz', '.cbz', '.cbt', '.md')
$bookRoot = 'HKCU:\Software\Classes\Readora.Book'
New-Item -Path "$bookRoot\DefaultIcon" -Force | Out-Null
New-Item -Path "$bookRoot\shell\open\command" -Force | Out-Null
Set-ItemProperty -Path $bookRoot -Name '(Default)' -Value 'Readora Book'
Set-ItemProperty -Path "$bookRoot\DefaultIcon" -Name '(Default)' -Value $icon
Set-ItemProperty -Path "$bookRoot\shell\open" -Name 'FriendlyAppName' -Value 'Readora'
Set-ItemProperty -Path "$bookRoot\shell\open\command" -Name '(Default)' -Value $command
foreach ($type in $bookTypes) {
    $ids = "HKCU:\Software\Classes\$type\OpenWithProgids"
    New-Item -Path $ids -Force | Out-Null
    New-ItemProperty -Path $ids -Name 'Readora.Book' -PropertyType String -Value '' -Force | Out-Null
}

# 3. Applications\Readora.exe
$appRoot = 'HKCU:\Software\Classes\Applications\Readora.exe'
New-Item -Path "$appRoot\DefaultIcon" -Force | Out-Null
New-Item -Path "$appRoot\shell\open\command" -Force | Out-Null
New-Item -Path "$appRoot\SupportedTypes" -Force | Out-Null
Set-ItemProperty -Path $appRoot -Name 'FriendlyAppName' -Value 'Readora'
Set-ItemProperty -Path "$appRoot\DefaultIcon" -Name '(Default)' -Value $icon
Set-ItemProperty -Path "$appRoot\shell\open\command" -Name '(Default)' -Value $command
New-ItemProperty -Path "$appRoot\SupportedTypes" -Name '.pdf' -PropertyType String -Value '' -Force | Out-Null

foreach ($type in $bookTypes + @('.docx', '.odt', '.rtf', '.txt', '.htm', '.html')) {
    New-ItemProperty -Path "$appRoot\SupportedTypes" -Name $type -PropertyType String -Value '' -Force | Out-Null
}

# 4. Capabilities & RegisteredApplications (for Windows Settings -> Default apps)
$capRoot = 'HKCU:\Software\Readora\Capabilities'
New-Item -Path "$capRoot\FileAssociations" -Force | Out-Null
Set-ItemProperty -Path $capRoot -Name 'ApplicationName' -Value 'Readora'
Set-ItemProperty -Path $capRoot -Name 'ApplicationDescription' -Value 'Readora — Offline-first PDF reader with native bookmarks, markup, and multi-document tabs.'
Set-ItemProperty -Path "$capRoot\FileAssociations" -Name '.pdf' -Value 'Readora.PDF'
foreach ($type in $bookTypes) {
    Set-ItemProperty -Path "$capRoot\FileAssociations" -Name $type -Value 'Readora.Book'
}

$regApps = 'HKCU:\Software\RegisteredApplications'
New-Item -Path $regApps -Force | Out-Null
Set-ItemProperty -Path $regApps -Name 'Readora' -Value 'Software\Readora\Capabilities'

# 5. Notify Windows Explorer of association changes immediately
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class ReadoraShellNotify {
    [DllImport("shell32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern void SHChangeNotify(uint wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);
}
"@ -ErrorAction SilentlyContinue
[ReadoraShellNotify]::SHChangeNotify(0x08000000, 0x0000, [IntPtr]::Zero, [IntPtr]::Zero)

Write-Host "Readora registered successfully for PDFs and books." -ForegroundColor Green
Write-Host "Tip: Right-click any PDF -> 'Open with' -> 'Readora', or set default in Windows Settings -> Apps -> Default apps."
