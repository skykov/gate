import 'dart:convert';
import 'dart:io';

import 'windows_paths.dart';

/// Records the failures that the UI turns into a banner.
///
/// The banner text stays short and human, which leaves support with nothing to
/// work from when a user reports "setting it up did not work". This sink writes
/// the same event next to the engine's `logs/engine.jsonl`, so a diagnostic
/// bundle carries both sides of a failed exchange: the message the user saw,
/// the scope that raised it, and the stack that produced it.
///
/// The sink never throws and never blocks a caller: a logging failure must not
/// turn into a second failure the user has to read about.
class GuiLog {
  GuiLog._();

  static final GuiLog instance = GuiLog._();

  /// Rotate before the file becomes something a support bundle cannot carry.
  static const int _rotateBytes = 512 * 1024;

  bool _prepared = false;
  Future<void> _queue = Future<void>.value();

  /// Redirects the sink in tests; null keeps the platform location.
  static String? directoryOverride;

  /// Absolute path of the log, or null when the platform has no local data
  /// directory (the app only ships on Windows, Linux, macOS and Android).
  String? get path => _path();
  String? _resolved;

  String? _path() {
    final override = directoryOverride;
    if (override != null) return override.isEmpty ? null : override;
    if (_resolved != null) return _resolved!.isEmpty ? null : _resolved;
    final String base;
    if (Platform.isWindows) {
      final local = windowsLocalAppData();
      if (local == null) {
        base = '';
      } else {
        // 1.0.7 renamed the data folder; log beside whatever the engine uses so
        // a single diagnostic bundle carries both sides of a failure.
        final gate = Directory('$local${Platform.pathSeparator}Gate');
        final legacy = Directory('$local${Platform.pathSeparator}Usque');
        final owner = gate.existsSync() || !legacy.existsSync() ? 'Gate' : 'Usque';
        base = '$local${Platform.pathSeparator}$owner'
            '${Platform.pathSeparator}logs';
      }
    } else if (Platform.isMacOS) {
      final home = Platform.environment['HOME'] ?? '';
      base = home.isEmpty
          ? ''
          : '$home/Library/Logs/Gate';
    } else if (Platform.isAndroid || Platform.isIOS) {
      // The mobile app has no HOME worth writing to; the app cache directory is
      // the only writable place, and it travels with a diagnostics export.
      base = '${Directory.systemTemp.path}${Platform.pathSeparator}gate-logs';
    } else {
      final home = Platform.environment['HOME'] ?? '';
      base = home.isEmpty ? '' : '$home/.local/state/gate/logs';
    }
    _resolved = base;
    return base.isEmpty ? null : base;
  }

  /// Appends one event. [scope] names the feature, [message] is what the user
  /// saw, and [detail] carries the exception text when there is one.
  void record(String scope, String message, {Object? detail, StackTrace? stack}) {
    final directory = _path();
    if (directory == null) return;
    final entry = <String, Object?>{
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'scope': scope,
      'message': message,
      if (detail != null) 'detail': detail.toString(),
      if (stack != null) 'stack': _trimStack(stack),
    };
    _queue = _queue.then((_) => _write(directory, entry));
  }

  /// Keeps the frames that point at application code, which is where the
  /// failure actually happened; SDK frames only add noise to a support bundle.
  String _trimStack(StackTrace stack) {
    final lines = stack
        .toString()
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .where((line) => !line.contains('dart:async') && !line.contains('dart:isolate'))
        .take(12)
        .toList();
    return lines.join('\n');
  }

  Future<void> _write(String directory, Map<String, Object?> entry) async {
    try {
      final file = File('$directory${Platform.pathSeparator}gui.jsonl');
      if (!_prepared) {
        _prepared = true;
        await Directory(directory).create(recursive: true);
        if (await file.exists() && await file.length() > _rotateBytes) {
          final rotated = File('${file.path}.1');
          if (await rotated.exists()) await rotated.delete();
          await file.rename(rotated.path);
        }
      }
      await file.writeAsString(
        '${jsonEncode(entry)}\n',
        mode: FileMode.append,
        flush: false,
      );
    } on Object {
      // Logging is best effort: the caller already has a failure to report.
      // A redirected or locked profile directory is the common cause, so the
      // record still lands in the temp directory where support can find it.
      try {
        File(
          '${Directory.systemTemp.path}${Platform.pathSeparator}gate-gui-fallback.jsonl',
        ).writeAsStringSync('${jsonEncode(entry)}\n', mode: FileMode.append);
      } on Object {
        // Nothing left to try; the failure is already reported elsewhere.
      }
    }
  }
}
