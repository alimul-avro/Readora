#include "updater.h"

#include <windows.h>
#include <shellapi.h>
#include <tlhelp32.h>

#include <cwchar>
#include <filesystem>
#include <fstream>
#include <functional>
#include <string>
#include <system_error>
#include <vector>

namespace fs = std::filesystem;

namespace update {
namespace {
constexpr wchar_t kFlag[] = L"--apply-update";
// In the folder of the app, until the new version has shown something.
constexpr wchar_t kPending[] = L"update-pending";
constexpr wchar_t kPrevious[] = L"previous-version";
constexpr wchar_t kWentBack[] = L"update-went-back";
constexpr uintmax_t kStarts = 3;

fs::path With(const fs::path& p, const wchar_t* ending) {
  return p.wstring() + ending;
}

bool Move(const fs::path& from, const fs::path& to) {
  // A virus scanner may hold a new file for a moment.
  for (int i = 0; i < 20; ++i) {
    if (::MoveFileExW(from.c_str(), to.c_str(), MOVEFILE_REPLACE_EXISTING)) return true;
    ::Sleep(100);
  }
  return false;
}

fs::path OwnPath() {
  std::wstring path(32768, L'\0');
  path.resize(::GetModuleFileNameW(nullptr, path.data(), static_cast<DWORD>(path.size())));
  return path;
}

// Copies everything in `from` over `to`. When anything fails, `to` stays as it was.
bool Replace(const fs::path& from, const fs::path& to) {
  std::error_code e;
  std::vector<fs::path> files;
  for (fs::recursive_directory_iterator i(from, e), end; !e && i != end; i.increment(e)) {
    if (i->is_regular_file(e)) files.push_back(i->path().lexically_relative(from));
  }
  if (e || files.empty()) return false;
  bool ok = true;
  // First everything that can fail for lack of space or permission.
  for (const auto& f : files) {
    fs::create_directories((to / f).parent_path(), e);
    if (!::CopyFileW((from / f).c_str(), With(to / f, L".new").c_str(), FALSE)) {
      ok = false;
      break;
    }
  }
  size_t done = 0;
  for (; ok && done < files.size(); ++done) {
    const fs::path f = to / files[done];
    const bool had = fs::exists(f, e);
    if (had && !Move(f, With(f, L".old"))) {
      ok = false;
    } else if (!Move(With(f, L".new"), f)) {
      if (had) Move(With(f, L".old"), f);
      ok = false;
    }
    if (!ok) break;
  }
  if (!ok) {
    while (done > 0) {
      const fs::path f = to / files[--done];
      if (fs::exists(With(f, L".old"), e)) {
        Move(With(f, L".old"), f);
      } else {
        fs::remove(f, e);  // It is new in this version.
      }
    }
  }
  const fs::path before = to / kPrevious;
  fs::remove_all(before, e);
  for (const auto& f : files) {
    fs::remove(With(to / f, L".new"), e);
    const fs::path old = With(to / f, L".old");
    if (ok && fs::exists(old, e)) {
      fs::create_directories((before / f).parent_path(), e);
      if (Move(old, before / f)) continue;
    }
    fs::remove(old, e);
  }
  // The number of bytes in it is the number of starts.
  if (ok) std::ofstream(to / kPending, std::ios::trunc);
  return ok;
}

void Start(const fs::path& exe) {
  std::wstring line = L"\"" + exe.wstring() + L"\"";
  STARTUPINFOW s = {};
  s.cb = sizeof(s);
  PROCESS_INFORMATION p = {};
  if (::CreateProcessW(exe.c_str(), line.data(), nullptr, nullptr, FALSE, 0, nullptr,
                       exe.parent_path().c_str(), &s, &p)) {
    ::CloseHandle(p.hThread);
    ::CloseHandle(p.hProcess);
  }
}

// Waits until no other window of the app in `exe` is open. An app can run more than once.
bool AllEnded(const fs::path& exe, DWORD wait) {
  for (;;) {
    HANDLE list = ::CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (list == INVALID_HANDLE_VALUE) return false;
    HANDLE found = nullptr;
    PROCESSENTRY32W entry = {};
    entry.dwSize = sizeof(entry);
    for (BOOL more = ::Process32FirstW(list, &entry); more && !found;
         more = ::Process32NextW(list, &entry)) {
      if (entry.th32ProcessID == ::GetCurrentProcessId() ||
          ::_wcsicmp(entry.szExeFile, exe.filename().c_str()) != 0) {
        continue;
      }
      HANDLE p = ::OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE,
                               entry.th32ProcessID);
      if (!p) continue;
      std::wstring path(32768, L'\0');
      DWORD size = static_cast<DWORD>(path.size());
      std::error_code e;
      if (::QueryFullProcessImageNameW(p, 0, path.data(), &size) &&
          fs::equivalent(path.substr(0, size), exe, e)) {
        found = p;
      } else {
        ::CloseHandle(p);
      }
    }
    ::CloseHandle(list);
    if (!found) return true;
    const DWORD r = ::WaitForSingleObject(found, wait);
    ::CloseHandle(found);
    if (r != WAIT_OBJECT_0) return false;
  }
}

bool Run(int argc, const wchar_t* const* argv) {
  if (argc < 4 || std::wcscmp(argv[1], kFlag) != 0) return false;
  const fs::path to = argv[2], own = OwnPath(), from = own.parent_path();
  const fs::path exe = to / own.filename();
  if (HANDLE old = ::OpenProcess(SYNCHRONIZE, FALSE, std::wcstoul(argv[3], nullptr, 10))) {
    const DWORD r = ::WaitForSingleObject(old, 60000);
    ::CloseHandle(old);
    if (r != WAIT_OBJECT_0) return true;  // Still running, so nothing changes.
  }
  const bool restart = argc < 5 || std::wcscmp(argv[4], L"--no-start") != 0;
  // Only one update of a folder at a time.
  const size_t place = std::hash<std::wstring>()(to.wstring());
  HANDLE mutex = ::CreateMutexW(nullptr, TRUE, (L"Local\\AppUpdate" + std::to_wstring(place)).c_str());
  if (mutex && ::GetLastError() == ERROR_ALREADY_EXISTS) return true;
  std::error_code e;
  if (fs::exists(exe, e) && !fs::equivalent(to, from, e) &&
      AllEnded(exe, 12 * 60 * 60 * 1000)) {
    Replace(from, to);
  }
  // The new version, or the old one when the update failed.
  if (restart) Start(exe);
  return true;
}
}  // namespace

bool RunIfAsked() {
  int argc = 0;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  const bool ran = argv && Run(argc, argv);
  ::LocalFree(argv);
  return ran;
}

bool WentBack() {
  const fs::path exe = OwnPath(), to = exe.parent_path();
  const fs::path pending = to / kPending, before = to / kPrevious;
  std::error_code e;
  // Left by the last time, when these files were in use.
  for (fs::directory_iterator i(to, e), end; !e && i != end; i.increment(e)) {
    std::error_code ignored;
    if (i->path().extension() == L".bad") fs::remove(i->path(), ignored);
  }
  e.clear();
  const uintmax_t starts = fs::file_size(pending, e);
  if (e || !fs::exists(before / exe.filename(), e)) return false;
  // One that is just starting doesn't count.
  if (!AllEnded(exe, 0)) return false;
  if (starts < kStarts) {
    std::ofstream(pending, std::ios::app) << '.';
    return false;
  }
  std::vector<fs::path> files;
  for (fs::recursive_directory_iterator i(before, e), end; !e && i != end; i.increment(e)) {
    if (i->is_regular_file(e)) files.push_back(i->path().lexically_relative(before));
  }
  if (e) return false;
  // Windows lets a program rename files that it uses, also itself.
  size_t done = 0;
  bool ok = true;
  for (; ok && done < files.size(); ++done) {
    const fs::path f = to / files[done];
    if (fs::exists(f, e) && !Move(f, With(f, L".bad"))) {
      ok = false;
    } else if (!Move(before / files[done], f)) {
      Move(With(f, L".bad"), f);
      ok = false;
    }
    if (!ok) break;
  }
  if (!ok) {
    while (done > 0) {
      const fs::path f = to / files[--done];
      Move(f, before / files[done]);
      Move(With(f, L".bad"), f);
    }
    return false;
  }
  for (const auto& f : files) fs::remove(With(to / f, L".bad"), e);
  fs::remove_all(before, e);
  fs::remove(pending, e);
  std::ofstream(to / kWentBack, std::ios::trunc);
  Start(exe);
  return true;
}

bool AskBeforeClose(HWND window, flutter::BinaryMessenger* messenger) {
  // A second WM_CLOSE always closes, also when the app doesn't answer.
  static bool asked = false;
  if (asked) return false;
  asked = true;
  static const std::string message = R"({"method":"System.requestAppExit","args":[{"type":"cancelable"}]})";
  messenger->Send("flutter/platform", reinterpret_cast<const uint8_t*>(message.data()), message.size(),
                  [window](const uint8_t* reply, size_t size) {
                    if (reply && std::string(reply, reply + size).find("cancel") != std::string::npos) {
                      asked = false;
                    } else {
                      ::PostMessageW(window, WM_CLOSE, 0, 0);
                    }
                  });
  return true;
}

}  // namespace update
