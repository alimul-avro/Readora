<#
.SYNOPSIS
    Removes Readora's per-user Windows PDF association entries cleanly.
.DESCRIPTION
    Reverses Register-Readora-PDF.ps1 by removing Readora's HKCU ProgID,
    OpenWithProgids entry, Applications\Readora.exe entry, Capabilities, and
    RegisteredApplications reference, then notifies Windows Shell.
#>
$ErrorActionPreference = 'Stop'

Write-Host "Unregistering Readora PDF association (per-user HKCU)..." -ForegroundColor Cyan

$pathsToRemove = @(
    'HKCU:\Software\Classes\Readora.PDF',
    'HKCU:\Software\Classes\Readora.Book',
    'HKCU:\Software\Classes\Applications\Readora.exe',
    'HKCU:\Software\Readora'
)

foreach ($path in $pathsToRemove) {
    if (Test-Path -LiteralPath $path) {
        Remove-Item -LiteralPath $path -Recurse -Force
        Write-Host "  Removed $path"
    }
}

$extProgIds = 'HKCU:\Software\Classes\.pdf\OpenWithProgids'
if (Test-Path -LiteralPath $extProgIds) {
    Remove-ItemProperty -LiteralPath $extProgIds -Name 'Readora.PDF' -ErrorAction SilentlyContinue
    Write-Host "  Removed OpenWithProgids\Readora.PDF"
}

foreach ($type in @('.epub', '.mobi', '.azw', '.azw3', '.fb2', '.fbz', '.cbz', '.cbt', '.md')) {
    $ids = "HKCU:\Software\Classes\$type\OpenWithProgids"
    if (Test-Path -LiteralPath $ids) {
        Remove-ItemProperty -LiteralPath $ids -Name 'Readora.Book' -ErrorAction SilentlyContinue
    }
}

$regApps = 'HKCU:\Software\RegisteredApplications'
if (Test-Path -LiteralPath $regApps) {
    Remove-ItemProperty -LiteralPath $regApps -Name 'Readora' -ErrorAction SilentlyContinue
    Write-Host "  Removed RegisteredApplications\Readora"
}

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class ReadoraShellNotify {
    [DllImport("shell32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern void SHChangeNotify(uint wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);
}
"@ -ErrorAction SilentlyContinue
[ReadoraShellNotify]::SHChangeNotify(0x08000000, 0x0000, [IntPtr]::Zero, [IntPtr]::Zero)

Write-Host "Readora PDF association removed." -ForegroundColor Green
