#ifndef RUNNER_UPDATER_H_
#define RUNNER_UPDATER_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

// Replaces the files of the app with those of a new version. The new program does it
// from its own folder, after the old one ended, because Windows locks files in use.
// lib/core/services/app_updater.dart starts it.
namespace update {

// Runs in the new program when its command line asks for it. False when it doesn't:
//   --apply-update <folder of the app> <process that must end first> [--no-start]
bool RunIfAsked();

// Goes back to the version before when the new one was started a few times and never told that
// it works. True when it did, and then this program has to end. lib/core/services/app_updater.dart
// tells that it works by deleting the file update-pending.
bool WentBack();

// Call this for a WM_CLOSE that the engine didn't handle. The engine tells the app that it
// closes only when no other window exists, and counts the hidden windows that Windows itself
// makes, for example after a file dialog. True when the app was told here instead: the
// WM_CLOSE then comes again once the app answered.
bool AskBeforeClose(HWND window, flutter::BinaryMessenger* messenger);

}  // namespace update

#endif  // RUNNER_UPDATER_H_
