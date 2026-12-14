#ifndef GATE_LINUX_DESKTOP_SHELL_H_
#define GATE_LINUX_DESKTOP_SHELL_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// First-launch size; a window still at this size has not been resized.
inline constexpr int kGateDefaultWindowWidth = 1280;
inline constexpr int kGateDefaultWindowHeight = 800;

void gate_register_desktop_shell(GtkApplication* application, GtkWindow* window,
                                   FlBinaryMessenger* messenger);
void gate_desktop_open_uri(const char* uri);

#endif
