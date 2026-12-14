# Building Readora for Windows

## Requirements
- Flutter stable (`>= 3.50.0`) with Windows desktop enabled
- Visual Studio 2022 with **Desktop development with C++** workload

## Build Command

From the package root (`D:\Projects\REDORA\Readora\`):

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Windows.ps1
```

Or directly inside `Readora-Source\`:

```powershell
flutter pub get
flutter build windows --release
```

## Distribution & PDF Association

Distribute the entire `build\windows\x64\runner\Release\` directory (executable, `flutter_windows.dll`, `pdfium.dll`, `pdfrx_pdfium_gate.dll`, `sqlite3.dll`, plugin DLLs, and `data\`).

To register `.pdf` file association for the current user:

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Register-Readora-PDF.ps1
```
