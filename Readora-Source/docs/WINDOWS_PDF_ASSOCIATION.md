# Windows PDF Association & External Activation

## Registration (Per-User, Reversible, No Admin Required)

Register the portable Windows release (`export\Release\Windows\Readora.exe`):

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Register-Readora-PDF.ps1
```

Unregister cleanly:

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Unregister-Readora-PDF.ps1
```

### Registry Entries Managed (`HKCU`)
- `HKCU:\Software\Classes\Readora.PDF` (ProgID, `DefaultIcon`, `shell\open\command`)
- `HKCU:\Software\Classes\.pdf\OpenWithProgids\Readora.PDF`
- `HKCU:\Software\Classes\Applications\Readora.exe` (`FriendlyAppName`, `SupportedTypes\.pdf`, `shell\open\command`)
- `HKCU:\Software\Readora\Capabilities\FileAssociations\.pdf`
- `HKCU:\Software\RegisteredApplications\Readora`
- Broadcasts `SHChangeNotify(SHCNE_ASSOCCHANGED)` immediately. Never forcibly overrides Windows `UserChoice` defaults. Administrator rights are only needed if deploying machine-wide under `HKLM`.

## Cold-Start & Warm-Start Activation

- **Cold start**: `windows/runner/main.cpp` passes UTF-8 arguments from `CommandLineToArgvW` into `main(List<String> args)` → `DocumentActivationParser.parseWindowsArgs` (`lib/platform/document_activation.dart`), handling spaces, Unicode, UNC paths, `file:///` URIs, and multiple PDFs.
- **Warm start**: When a primary Readora window (`ReadoraPrimaryInstance` window property) is already running and `--new-window` is not passed, `main.cpp` forwards incoming UTF-8 file paths via `WM_COPYDATA` (`0x52454144`), restores/focuses the window, and invokes `onDocumentsOpened` on `MethodChannel('app.readora/activation')`.
- **Native Windows File Drag-and-Drop (`WM_DROPFILES`)**: `FlutterWindow::OnCreate` enables `::DragAcceptFiles(GetHandle(), TRUE)`, and `FlutterWindow::MessageHandler` handles `WM_DROPFILES` via `::DragQueryFileW`, converting wide paths to UTF-8 and routing them through `DeliverActivatedPaths` (`onDocumentsOpened`) so dragging one or multiple PDFs from Windows File Explorer onto the Readora window opens them immediately.
- In **Tab Mode**, incoming PDFs open as tabs (or focus an existing tab). In **Window Mode**, incoming PDFs spawn a separate native window (`--new-window --open <path>`).
