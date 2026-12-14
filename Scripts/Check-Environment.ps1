# Readora environment checker. Inspects only; installs nothing.
param(
    [string]$ProjectPath = (Join-Path $PSScriptRoot '..\Readora-Source')
)

$ErrorActionPreference = 'Continue'
$script:blocked = 0
$script:missing = 0
$script:warnings = 0

function Write-Status {
    param([string]$Status, [string]$Message)
    $color = switch ($Status) {
        'PASS' { 'Green' }
        'WARNING' { 'Yellow' }
        'MISSING' { 'Yellow' }
        'BLOCKED' { 'Red' }
        default { 'Gray' }
    }
    Write-Host ("[{0,-7}] {1}" -f $Status, $Message) -ForegroundColor $color
    if ($Status -eq 'BLOCKED') { $script:blocked++ }
    if ($Status -eq 'MISSING') { $script:missing++ }
    if ($Status -eq 'WARNING') { $script:warnings++ }
}

function Test-Command {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

Write-Host "Readora environment check" -ForegroundColor Cyan
Write-Host "-------------------------" -ForegroundColor Cyan

# Windows
$os = [System.Environment]::OSVersion.Version
if ($os.Major -ge 10) {
    Write-Status PASS ("Windows {0}" -f [System.Environment]::OSVersion.VersionString)
} else {
    Write-Status BLOCKED ("Windows 10 or newer is required (found {0})" -f $os)
}

# Project files
$required = @(
    'pubspec.yaml',
    'pubspec.lock',
    'lib\main.dart',
    'android\gradlew.bat',
    'android\gradle\wrapper\gradle-wrapper.jar',
    'windows\runner\main.cpp',
    'test\reader_database_test.dart',
    'integration_test\app_test.dart'
)
if (-not (Test-Path $ProjectPath)) {
    Write-Status BLOCKED "Project folder not found: $ProjectPath"
} else {
    $missingFiles = @($required | Where-Object { -not (Test-Path (Join-Path $ProjectPath $_)) })
    if ($missingFiles.Count -eq 0) {
        Write-Status PASS "Project source is complete at $ProjectPath"
    } else {
        Write-Status BLOCKED ("Missing project files: {0}" -f ($missingFiles -join ', '))
    }
}

# Toolchain commands
foreach ($tool in @('flutter', 'dart', 'git')) {
    if (Test-Command $tool) {
        $version = try { (& $tool --version 2>&1 | Select-Object -First 1) } catch { 'unknown' }
        Write-Status PASS ("{0}: {1}" -f $tool, $version)
    } else {
        Write-Status BLOCKED ("{0} not found on PATH" -f $tool)
    }
}

# Visual Studio / MSVC / Windows SDK / CMake / Ninja
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vsPath = $null
$msvc = $null
if (Test-Path $vswhere) {
    $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
}
if ($vsPath) {
    Write-Status PASS ("Visual Studio C++ tools: {0}" -f $vsPath)
    $msvcRoot = Join-Path $vsPath 'VC\Tools\MSVC'
    if (Test-Path $msvcRoot) {
        $msvc = Get-ChildItem $msvcRoot -Directory | Sort-Object Name -Descending | Select-Object -First 1
        Write-Status PASS ("MSVC: {0}" -f $msvc.FullName)
    } else {
        Write-Status BLOCKED "MSVC toolset folder not found under Visual Studio"
    }
} else {
    Write-Status BLOCKED "Visual Studio with Desktop development with C++ not found"
}

$sdkRoot = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10'
$sdkInclude = Join-Path $sdkRoot 'Include'
if (Test-Path $sdkInclude) {
    $sdk = Get-ChildItem $sdkInclude -Directory | Sort-Object Name -Descending | Select-Object -First 1
    Write-Status PASS ("Windows SDK: {0}" -f $sdk.Name)
} else {
    Write-Status BLOCKED "Windows SDK 10 not found"
}

$cmakeCandidates = @()
if (Test-Command 'cmake') { $cmakeCandidates += (Get-Command cmake).Source }
if ($vsPath) {
    $cmakeCandidates += (Join-Path $vsPath 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe')
}
$cmake = $cmakeCandidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if ($cmake) { Write-Status PASS ("CMake: {0}" -f $cmake) } else { Write-Status BLOCKED "CMake not found (install the C++ CMake tools component)" }

$ninjaCandidates = @()
if (Test-Command 'ninja') { $ninjaCandidates += (Get-Command ninja).Source }
if ($vsPath) {
    $ninjaCandidates += (Join-Path $vsPath 'Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja\ninja.exe')
}
$ninja = $ninjaCandidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if ($ninja) { Write-Status PASS ("Ninja: {0}" -f $ninja) } else { Write-Status BLOCKED "Ninja not found" }

# Java / Android
if ($env:JAVA_HOME -and (Test-Path (Join-Path $env:JAVA_HOME 'bin\java.exe'))) {
    Write-Status PASS ("JAVA_HOME: {0}" -f $env:JAVA_HOME)
} elseif (Test-Command 'java') {
    Write-Status WARNING "Java is on PATH but JAVA_HOME is not set; Gradle may still work"
} else {
    Write-Status BLOCKED "No JDK found (install Android Studio's JBR or a JDK 17+, set JAVA_HOME)"
}

$androidSdk = $env:ANDROID_HOME
if (-not $androidSdk) { $androidSdk = $env:ANDROID_SDK_ROOT }
if (-not $androidSdk) { $androidSdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
if ($androidSdk -and (Test-Path $androidSdk)) {
    Write-Status PASS ("Android SDK: {0}" -f $androidSdk)
    if (Test-Path (Join-Path $androidSdk 'platform-tools\adb.exe')) {
        Write-Status PASS "Android platform-tools (adb) found"
    } else {
        Write-Status BLOCKED "Android platform-tools missing (sdkmanager `"platform-tools`")"
    }
    $buildTools = Join-Path $androidSdk 'build-tools'
    if (Test-Path $buildTools) {
        $bt = Get-ChildItem $buildTools -Directory | Sort-Object Name -Descending | Select-Object -First 1
        Write-Status PASS ("Android build-tools: {0}" -f $bt.Name)
    } else {
        Write-Status BLOCKED "Android build-tools missing"
    }
    if (Test-Path (Join-Path $androidSdk 'platforms')) {
        Write-Status PASS "Android platform SDK installed"
    } else {
        Write-Status BLOCKED "No Android platform SDK (sdkmanager `"platforms;android-36`")"
    }
} else {
    Write-Status BLOCKED "Android SDK not found (set ANDROID_HOME)"
}

# Release signing
if (Test-Path (Join-Path $ProjectPath 'android\key.properties')) {
    Write-Status PASS "android/key.properties found (release signing configured)"
} else {
    Write-Status BLOCKED "android/key.properties missing; release Android builds need your own keystore"
}

# Disk space
Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Free -ne $null } | ForEach-Object {
    $freeGb = [math]::Round($_.Free / 1GB, 1)
    if ($freeGb -lt 15) {
        Write-Status WARNING ("Drive {0}: {1} GB free (Windows build needs ~15 GB)" -f $_.Name, $freeGb)
    } else {
        Write-Status PASS ("Drive {0}: {1} GB free" -f $_.Name, $freeGb)
    }
}

Write-Host ""
Write-Host ("Summary: {0} blocked, {1} missing, {2} warnings" -f $script:blocked, $script:missing, $script:warnings) -ForegroundColor Cyan
if ($script:blocked -gt 0) {
    Write-Host "Resolve BLOCKED items before building. This script installed nothing." -ForegroundColor Yellow
    exit 1
}
Write-Host "Environment looks ready. This script installed nothing." -ForegroundColor Green
exit 0
