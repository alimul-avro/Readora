#ifndef RUNNER_UPDATER_H_
#define RUNNER_UPDATER_H_

// Replaces the files of the app with those of a new version. The new program does it
// from its own folder, after the old one ended, because Windows locks files in use.
// lib/core/services/app_updater.dart starts it.
namespace update {

// Runs in the new program when its command line asks for it. False when it doesn't:
//   --apply-update <folder of the app> <process that must end first> [--no-start]
bool RunIfAsked();

}  // namespace update

#endif  // RUNNER_UPDATER_H_
