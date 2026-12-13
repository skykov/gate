#ifndef RUNNER_WINDOW_PLACEMENT_H_
#define RUNNER_WINDOW_PLACEMENT_H_

#include <windows.h>

#include <optional>

namespace usque {

// 1.0.7 moved the product key off the old name. Settings live under the new
// key; the legacy key is read once so an upgrade keeps the tray preference and
// the remembered window size.
// The company segment matches the one the rest of the app writes
// (%APPDATA%\xyz.gate), so the uninstaller can find and remove it.
inline constexpr wchar_t kSettingsKey[] = L"Software\\xyz.gate\\Gate";
// Newest first: 1.0.7 through 1.0.14 wrote under the pre-rename vendor
// segment, 1.0.6 and older under Usque. A user can skip either one.
inline constexpr const wchar_t* kLegacySettingsKeys[] = {
    L"Software\\io.github.georgexie2333\\Gate",
    L"Software\\io.github.georgexie2333\\Usque",
};

/// Copies every value of the legacy key into the new one, once. A key that
/// already holds values is left untouched, so a later edit never resurrects an
/// old preference.
void AdoptLegacySettings(HKEY root);

// Last restored (not maximized) window rectangle, in physical pixels at |dpi|.
struct WindowPlacement {
  RECT bounds{};
  UINT dpi = 96;
  bool maximized = false;
  bool default_size = false;
};

// Returns std::nullopt for a missing, foreign-format, or degenerate value, so
// the caller falls back to a centred default window.
std::optional<WindowPlacement> ReadWindowPlacement(HKEY root,
                                                   const wchar_t* key);

bool WriteWindowPlacement(HKEY root, const wchar_t* key,
                          const WindowPlacement& placement);

}  // namespace usque

#endif  // RUNNER_WINDOW_PLACEMENT_H_
