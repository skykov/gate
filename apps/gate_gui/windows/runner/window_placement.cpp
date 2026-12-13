#include "window_placement.h"

#include <cstdint>
#include <vector>

#include "window_geometry.h"

namespace usque {
namespace {

constexpr wchar_t kWindowPlacementValue[] = L"WindowPlacement";
constexpr uint32_t kWindowPlacementVersion = 1;
constexpr uint32_t kMaximizedFlag = 1;
// Older readers ignore these bits. Older writers left both clear.
constexpr uint32_t kDefaultSizeFlag = 2;
constexpr uint32_t kCustomSizeFlag = 4;
constexpr LONG kMinimumStoredExtent = 64;
constexpr LONG kMaximumStoredExtent = 32768;

struct StoredWindowPlacement {
  uint32_t version;
  int32_t left;
  int32_t top;
  int32_t right;
  int32_t bottom;
  uint32_t dpi;
  uint32_t flags;
};

bool ValidExtent(LONG extent) {
  return extent >= kMinimumStoredExtent && extent <= kMaximumStoredExtent;
}

}  // namespace

namespace {

bool SettingsHoldValues(HKEY key) {
  wchar_t name[256];
  DWORD name_length = 256;
  return ::RegEnumValueW(key, 0, name, &name_length, nullptr, nullptr, nullptr,
                         nullptr) == ERROR_SUCCESS;
}

void CopySettingsValues(HKEY source, HKEY destination) {
  for (DWORD index = 0;; ++index) {
    wchar_t name[256];
    DWORD name_length = 256;
    DWORD type = 0;
    DWORD bytes = 0;
    LSTATUS status = ::RegEnumValueW(source, index, name, &name_length, nullptr,
                                     &type, nullptr, &bytes);
    if (status == ERROR_NO_MORE_ITEMS) break;
    if (status != ERROR_SUCCESS || bytes == 0) continue;
    std::vector<BYTE> buffer(bytes);
    name_length = 256;
    status = ::RegEnumValueW(source, index, name, &name_length, nullptr, &type,
                             buffer.data(), &bytes);
    if (status != ERROR_SUCCESS) continue;
    ::RegSetValueExW(destination, name, 0, type, buffer.data(), bytes);
  }
}

}  // namespace

void AdoptLegacySettings(HKEY root) {
  HKEY current = nullptr;
  if (::RegCreateKeyExW(root, kSettingsKey, 0, nullptr, REG_OPTION_NON_VOLATILE,
                        KEY_READ | KEY_WRITE, nullptr, &current,
                        nullptr) != ERROR_SUCCESS) {
    return;
  }

  // A key that already holds values belongs to the current naming; copying over
  // it would resurrect a preference the user already changed.
  if (!SettingsHoldValues(current)) {
    for (const wchar_t* legacy_key : kLegacySettingsKeys) {
      HKEY legacy = nullptr;
      if (::RegOpenKeyExW(root, legacy_key, 0, KEY_READ, &legacy) !=
          ERROR_SUCCESS) {
        continue;
      }
      CopySettingsValues(legacy, current);
      ::RegCloseKey(legacy);
      if (SettingsHoldValues(current)) break;
    }
  }

  ::RegCloseKey(current);
}

std::optional<WindowPlacement> ReadWindowPlacement(HKEY root,
                                                   const wchar_t* key) {
  StoredWindowPlacement stored{};
  DWORD size = sizeof(stored);
  if (::RegGetValueW(root, key, kWindowPlacementValue, RRF_RT_REG_BINARY,
                     nullptr, &stored, &size) != ERROR_SUCCESS ||
      size != sizeof(stored) || stored.version != kWindowPlacementVersion ||
      stored.dpi < 48 || stored.dpi > 960 ||
      !ValidExtent(stored.right - stored.left) ||
      !ValidExtent(stored.bottom - stored.top)) {
    return std::nullopt;
  }
  WindowPlacement placement;
  placement.bounds = {stored.left, stored.top, stored.right, stored.bottom};
  placement.dpi = stored.dpi;
  placement.maximized = (stored.flags & kMaximizedFlag) != 0;
  placement.default_size = (stored.flags & kDefaultSizeFlag) != 0 ||
      ((stored.flags & kCustomSizeFlag) == 0 &&
       HasWindowSize(placement.bounds, DefaultWindowSize(placement.dpi, {})));
  return placement;
}

bool WriteWindowPlacement(HKEY root, const wchar_t* key,
                          const WindowPlacement& placement) {
  const RECT& bounds = placement.bounds;
  if (!ValidExtent(bounds.right - bounds.left) ||
      !ValidExtent(bounds.bottom - bounds.top)) {
    return false;
  }
  const StoredWindowPlacement stored{
      kWindowPlacementVersion,
      bounds.left,
      bounds.top,
      bounds.right,
      bounds.bottom,
      placement.dpi,
      (placement.maximized ? kMaximizedFlag : 0) |
          (placement.default_size ? kDefaultSizeFlag : kCustomSizeFlag),
  };
  HKEY handle = nullptr;
  if (::RegCreateKeyExW(root, key, 0, nullptr, 0, KEY_SET_VALUE, nullptr,
                        &handle, nullptr) != ERROR_SUCCESS) {
    return false;
  }
  const LSTATUS status = ::RegSetValueExW(
      handle, kWindowPlacementValue, 0, REG_BINARY,
      reinterpret_cast<const BYTE*>(&stored), sizeof(stored));
  ::RegCloseKey(handle);
  return status == ERROR_SUCCESS;
}

}  // namespace usque
