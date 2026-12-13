import 'dart:io';

/// Resolves `%LOCALAPPDATA%` without trusting the environment alone.
///
/// A process that was launched by the Task Scheduler, a service, an installer
/// or a sandboxed parent often receives no `LOCALAPPDATA`, while `USERPROFILE`
/// is still there. The engine resolves the same directory through the shell
/// API instead of the environment, so a GUI that gave up here would disagree
/// with the engine about where its data lives.
String? windowsLocalAppData() => resolveWindowsLocalAppData(
      local: Platform.environment['LOCALAPPDATA'],
      profile: Platform.environment['USERPROFILE'],
    );

/// Testable half of [windowsLocalAppData].
String? resolveWindowsLocalAppData({String? local, String? profile}) {
  if (local != null && local.isNotEmpty) return local;
  if (profile != null && profile.isNotEmpty) {
    // The separator is Windows' own; this path only ever leaves the helper on
    // a Windows build, and the test asserts it on every host.
    return '$profile\\AppData\\Local';
  }
  return null;
}
