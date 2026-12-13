#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <sddl.h>
#include <tlhelp32.h>
#include <windows.h>

#include <algorithm>
#include <optional>
#include <string>
#include <vector>

#include "flutter_window.h"
#include "shell_integration.h"
#include "utils.h"
#include "window_placement.h"
#include "zero_trust_callback.h"

namespace {

std::wstring CurrentUserSid() {
  HANDLE token = nullptr;
  if (!::OpenProcessToken(::GetCurrentProcess(), TOKEN_QUERY, &token)) {
    return {};
  }
  DWORD size = 0;
  ::GetTokenInformation(token, TokenUser, nullptr, 0, &size);
  std::vector<BYTE> buffer(size);
  if (size == 0 || !::GetTokenInformation(token, TokenUser, buffer.data(),
                                           size, &size)) {
    ::CloseHandle(token);
    return {};
  }
  ::CloseHandle(token);
  const auto* user = reinterpret_cast<const TOKEN_USER*>(buffer.data());
  wchar_t* sid = nullptr;
  if (!::ConvertSidToStringSidW(user->User.Sid, &sid) || sid == nullptr) {
    return {};
  }
  std::wstring value(sid);
  ::LocalFree(sid);
  return value;
}

bool HasArgument(const std::vector<std::string>& arguments,
                 const std::string& expected) {
  return std::find(arguments.begin(), arguments.end(), expected) !=
         arguments.end();
}

constexpr wchar_t kWindowClass[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

// A copy that is still booting needs a few seconds to reach its first frame; one
// that has not after this long never will.
constexpr DWORD kExistingWindowWaitMs = 8000;

struct WindowSearch {
  DWORD process_id;
  HWND window;
};

BOOL CALLBACK CollectOwnWindow(HWND window, LPARAM parameter) {
  auto* search = reinterpret_cast<WindowSearch*>(parameter);
  DWORD owner = 0;
  ::GetWindowThreadProcessId(window, &owner);
  if (owner != search->process_id) {
    return TRUE;
  }
  wchar_t name[64] = {};
  if (::GetClassNameW(window, name, 64) == 0 ||
      std::wstring(name) != kWindowClass) {
    return TRUE;
  }
  search->window = window;
  return FALSE;
}

// Every instance of this application in the current session: the one holding the
// single-instance mutex may be this process, a copy started from another folder
// (an update that has not replaced the old installation yet), an instance that is
// still booting, or a wedged process that never managed to create its window.
DWORD FindOtherInstance() {
  wchar_t self[MAX_PATH] = {};
  if (::GetModuleFileNameW(nullptr, self, MAX_PATH) == 0) {
    return 0;
  }
  const wchar_t* self_name = self;
  if (const wchar_t* slash = wcsrchr(self, L'\\')) {
    self_name = slash + 1;
  }
  const DWORD self_id = ::GetCurrentProcessId();
  DWORD self_session = 0;
  ::ProcessIdToSessionId(self_id, &self_session);
  HANDLE snapshot = ::CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snapshot == INVALID_HANDLE_VALUE) {
    return 0;
  }
  DWORD found = 0;
  PROCESSENTRY32W entry = {};
  entry.dwSize = sizeof(entry);
  if (::Process32FirstW(snapshot, &entry)) {
    do {
      if (entry.th32ProcessID == 0 || entry.th32ProcessID == self_id) {
        continue;
      }
      if (_wcsicmp(entry.szExeFile, self_name) != 0) {
        continue;
      }
      if (entry.th32ParentProcessID == self_id) {
        continue;
      }
      HANDLE process = ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION |
                                         PROCESS_TERMINATE | SYNCHRONIZE,
                                     FALSE, entry.th32ProcessID);
      if (process == nullptr) {
        continue;
      }
      // The mutex lives in the object namespace of one logon session, so a copy
      // started by another user cannot be the one holding it.
      DWORD session = 0;
      const bool same_session =
          ::ProcessIdToSessionId(entry.th32ProcessID, &session) != 0 &&
          session == self_session;
      ::CloseHandle(process);
      if (same_session) {
        found = entry.th32ProcessID;
        break;
      }
    } while (::Process32NextW(snapshot, &entry));
  }
  ::CloseHandle(snapshot);
  return found;
}

// Brings an existing instance forward, whether it is minimised, hidden in the
// tray, or simply behind another window. A window that stays invisible means the
// owning thread is not answering, so the caller has to take over instead.
bool SurfaceWindow(HWND window) {
  if (::IsIconic(window)) {
    ::ShowWindow(window, SW_RESTORE);
  }
  ::ShowWindow(window, SW_SHOW);
  ::BringWindowToTop(window);
  ::SetForegroundWindow(window);
  return ::IsWindowVisible(window) != FALSE;
}

// Waits for the existing instance to create its window. A process that has no
// window after this long never got past its first frame.
HWND WaitForOwnWindow(DWORD process_id, DWORD timeout_ms) {
  const DWORD deadline = ::GetTickCount() + timeout_ms;
  while (true) {
    WindowSearch search{process_id, nullptr};
    ::EnumWindows(CollectOwnWindow, reinterpret_cast<LPARAM>(&search));
    if (search.window != nullptr) {
      return search.window;
    }
    if (::GetTickCount() >= deadline) {
      return nullptr;
    }
    ::Sleep(100);
  }
}

// A second launch must never look like nothing happened. When the instance that
// owns the mutex never produced a window, it is wedged; terminating it is the
// only way back, because it holds the mutex the new instance needs.
bool TakeOverWedgedInstance(DWORD process_id) {
  HANDLE process =
      ::OpenProcess(PROCESS_TERMINATE | SYNCHRONIZE, FALSE, process_id);
  if (process == nullptr) {
    return false;
  }
  ::TerminateProcess(process, 1);
  ::WaitForSingleObject(process, 5000);
  ::CloseHandle(process);
  return true;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  std::vector<std::string> command_line_arguments = GetCommandLineArguments();
  if (const auto result =
          usque::shell::HandleCommandLine(command_line_arguments)) {
    return *result;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  const std::wstring sid = CurrentUserSid();
  if (sid.empty()) {
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  const std::wstring mutex_name =
      L"Local\\io.github.georgexie2333.usque.ui." + sid;
  HANDLE instance_mutex = ::CreateMutexW(nullptr, FALSE, mutex_name.c_str());
  if (instance_mutex == nullptr) {
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  const DWORD mutex_status = ::GetLastError();
  const auto forwarded_callback =
      ExtractZeroTrustCallbackArgument(command_line_arguments);
  // A second launch must always end at a window. When another copy owns the
  // mutex, surface its window; when that copy never produced one - it is wedged
  // before its first frame - take the mutex over instead of exiting silently.
  bool other_instance_running = false;
  if (mutex_status == ERROR_ALREADY_EXISTS) {
    const DWORD other = FindOtherInstance();
    if (other != 0) {
      HWND existing = WaitForOwnWindow(other, kExistingWindowWaitMs);
      if (existing != nullptr && SurfaceWindow(existing)) {
        if (forwarded_callback.has_value()) {
          ForwardZeroTrustCallback(existing, *forwarded_callback);
        }
        other_instance_running = true;
      } else {
        TakeOverWedgedInstance(other);
      }
    }
  }
  if (other_instance_running) {
    ::CloseHandle(instance_mutex);
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }

  const bool start_hidden =
      HasArgument(command_line_arguments, "--background");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  // Bring the tray preference and window size across from the pre-1.0.7 key.
  usque::AdoptLegacySettings(HKEY_CURRENT_USER);
  const std::optional<usque::WindowPlacement> placement =
      usque::ReadWindowPlacement(HKEY_CURRENT_USER, usque::kSettingsKey);
  FlutterWindow window(project, start_hidden,
                       placement.has_value() && placement->maximized);
  if (!window.Create(L"Gate", placement)) {
    ::CloseHandle(instance_mutex);
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);
  if (forwarded_callback.has_value()) {
    window.OfferZeroTrustCallback(*forwarded_callback);
  }

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  ::CloseHandle(instance_mutex);
  return EXIT_SUCCESS;
}
