import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:usque/core/gui_log.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('gate-gui-log');
    GuiLog.directoryOverride = directory.path;
  });

  tearDown(() {
    GuiLog.directoryOverride = null;
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  test('records the scope, message, detail and stack as JSON lines', () async {
    GuiLog.instance.record(
      'profile-load',
      '未能完成操作。',
      detail: StateError('catalog rejected the profile'),
      stack: StackTrace.current,
    );

    final file = File('${directory.path}${Platform.pathSeparator}gui.jsonl');
    for (var attempt = 0; attempt < 50 && !file.existsSync(); attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    for (var attempt = 0; attempt < 50; attempt++) {
      if (file.existsSync() && file.readAsStringSync().contains('\n')) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    final lines = file
        .readAsLinesSync()
        .where((line) => line.trim().isNotEmpty)
        .toList();
    expect(lines, hasLength(1));
    final entry = jsonDecode(lines.single) as Map<String, dynamic>;
    expect(entry['scope'], 'profile-load');
    expect(entry['message'], '未能完成操作。');
    expect(entry['detail'], contains('catalog rejected the profile'));
    expect(entry['stack'], isNotNull);
    expect(entry['timestamp'], isNotNull);
  });

  test('keeps the log usable when the directory cannot be created', () async {
    GuiLog.directoryOverride = '${directory.path}${Platform.pathSeparator}missing'
        '${Platform.pathSeparator}..${Platform.pathSeparator}blocked';
    // A record must never throw, even when the path is unusable.
    expect(
      () => GuiLog.instance.record('startup', 'failed'),
      returnsNormally,
    );
  });
}
