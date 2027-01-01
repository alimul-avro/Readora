# See .github/workflows/update-test.yml. Meant for a build server, not for your own PC.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$app = $env:APP; $exe = $env:EXE; $new = '99.0.0'
$work = New-Item -ItemType Directory -Force build/update_test
$site = New-Item -ItemType Directory -Force "$work/site"
$base = 'http://127.0.0.1:8765'

flutter pub get
$key = "$work/test.key"
$public = (dart run tool/sign_release.dart new $key | Select-Object -Last 1).Trim()
$defines = "--dart-define=UPDATE_SOURCE=$base/latest", "--dart-define=UPDATE_KEY=$public", '--dart-define=UPDATE_FIRST_CHECK=3', '--dart-define=UPDATE_ONLINE=true'

function Build($to) {
  flutter build windows --release @defines
  Copy-Item build/windows/x64/runner/Release $to -Recurse
}
$old = [regex]::Match((Get-Content pubspec.yaml -Raw), '(?m)^version:\s*([0-9.]+)').Groups[1].Value
Build "$work/old"
(Get-Content pubspec.yaml -Raw) -replace '(?m)^version: .*$', "version: $new+9999" | Set-Content pubspec.yaml -NoNewline
Get-ChildItem lib -Recurse -Filter *.dart | Where-Object { Select-String -LiteralPath $_ -SimpleMatch "'$old'" -Quiet } |
  ForEach-Object { (Get-Content $_ -Raw).Replace("'$old'", "'$new'") | Set-Content $_ -NoNewline }
Build "$work/new"

$zip = "$app-v$new-win64-portable.zip"
Compress-Archive "$work/new/*" "$site/$zip"
"$((Get-FileHash "$site/$zip").Hash.ToLower())  $zip" | Set-Content "$site/SHA256SUMS.txt"
dart run tool/sign_release.dart sign $key "$site/SHA256SUMS.txt" $public
@{ tag_name = "v$new"; assets = @($zip, 'SHA256SUMS.txt' | ForEach-Object { @{ name = $_; browser_download_url = "$base/$_" } }) } |
  ConvertTo-Json -Depth 4 | Set-Content "$site/latest"
$server = Start-Process python -ArgumentList '-m', 'http.server', '8765', '--bind', '127.0.0.1', '--directory', "`"$site`"" -PassThru -NoNewWindow

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Win {
  public struct RECT { public int Left, Top, Right, Bottom; }
  public struct POINT { public int X, Y; }
  [DllImport("user32")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int t, bool r);
  [DllImport("user32")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32")] public static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
}
'@
function Shot($name) {
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $i = [System.Drawing.Bitmap]::new($b.Width, $b.Height)
  [System.Drawing.Graphics]::FromImage($i).CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
  $i.Save("$work/$name.png")
  if ($name -eq 'failed') {
    $m = [IO.MemoryStream]::new(); [System.Drawing.Bitmap]::new($i, 800, 800 * $b.Height / $b.Width).Save($m, [System.Drawing.Imaging.ImageFormat]::Jpeg)
    "picture: $([Convert]::ToBase64String($m.ToArray()))"
  }
}
function Wait($what, [scriptblock]$test, $seconds = 90) {
  for ($i = 0; $i -lt $seconds * 2; $i++) { $r = & $test; if ($r) { "ok: $what"; return }; Start-Sleep -Milliseconds 500 }
  Shot 'failed'; State | ForEach-Object { Get-Content $_; Get-ChildItem $_.Directory -Recurse -Depth 2 | Select-Object -Expand FullName }; throw "Timed out: $what"
}
function Running { Get-Process ([IO.Path]::GetFileNameWithoutExtension($exe)) -ErrorAction SilentlyContinue }
function Version($d) { (Get-Item "$d/$exe").VersionInfo.ProductVersion -replace '\+.*' }
function State { Get-ChildItem $env:APPDATA -Recurse -Filter state.json -ErrorAction SilentlyContinue | Where-Object { $_.Directory.Name -eq 'updates' } }
function Found { $s = State; $s -and (Get-Content $s[0] -Raw | ConvertFrom-Json).found -eq $new }
function Reset($d) {
  Running | Stop-Process -Force; Start-Sleep 1
  State | ForEach-Object { Remove-Item $_.Directory -Recurse -Force }
  if (Test-Path $d) { Remove-Item $d -Recurse -Force }
  Copy-Item "$work/old" $d -Recurse
}

try {
  "--- It installs when the app is closed"
  $d = "$work/it's closed"; Reset $d
  if ((Version $d) -ne $old) { throw "The old app says $(Version $d)" }
  $p = Start-Process "$d/$exe" -PassThru
  Wait 'the update is downloaded' { Found }
  Start-Sleep 2; Shot 'ready'
  if ((Version $d) -ne $old) { throw 'It changed the app while it was in use' }
  [void]$p.CloseMainWindow()
  Wait 'the new version is in place' { (Version $d) -eq $new -and -not (Running) }
  if (Get-ChildItem $d -Recurse -Include *.old, *.new, update-probe.tmp) { throw 'It left files behind' }
  if ((Get-FileHash "$d/data/app.so").Hash -ne (Get-FileHash "$work/new/data/app.so").Hash) { throw 'app.so is old' }
  $p = Start-Process "$d/$exe" -PassThru; Start-Sleep 15
  if ($p.HasExited) { throw 'The new version does not stay open' }
  Shot 'updated'

  "--- Restart to update"
  $d = "$work/restart"; Reset $d
  $p = Start-Process "$d/$exe" -PassThru
  Wait 'the update is downloaded' { Found }
  Start-Sleep 3; $p.Refresh(); $h = $p.MainWindowHandle
  [void][Win]::MoveWindow($h, 0, 0, 1000, 700, $true); [void][Win]::SetForegroundWindow($h); Start-Sleep 2; Shot 'restart'
  # "Restart to update" sits in the bottom right corner.
  $r = [Win+RECT]::new(); [void][Win]::GetClientRect($h, [ref]$r)
  $c = [Win+POINT]@{ X = $r.Right - 78; Y = $r.Bottom - 38 }; [void][Win]::ClientToScreen($h, [ref]$c)
  [void][Win]::SetCursorPos($c.X, $c.Y); Start-Sleep 1
  [Win]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 100; [Win]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
  "clicked at $($c.X), $($c.Y)"
  Wait 'the new version runs' { (Version $d) -eq $new -and ($n = Running) -and $n.Id -ne $p.Id }

  "--- The switch turned off, and a release that isn't ours"
  foreach ($case in 'off', 'offline', 'unsigned') {
    $d = "$work/$case"; Reset $d
    if ($case -ne 'unsigned') {
      $p = Start-Process "$d/$exe" -PassThru; Wait 'there are settings' { State }; $p | Stop-Process; Start-Sleep 1
      $s = (State)[0]; Remove-Item "$($s.Directory)/download" -Recurse -ErrorAction SilentlyContinue
      ($case -eq 'off' ? '{"auto":false}' : '{"internet":false}') | Set-Content $s
    } else { Add-Content "$site/SHA256SUMS.txt" 'x' }
    $p = Start-Process "$d/$exe" -PassThru; Start-Sleep 20
    [void]$p.CloseMainWindow(); Start-Sleep 10
    if ((Version $d) -ne $old) { throw "It updated although: $case" }
    "ok: no update when $case"
  }
} finally { Running | Stop-Process -Force; $server | Stop-Process -Force }
