import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/diagnostic_facts.dart';
import 'package:gate/core/diagnostic_reasoner.dart';
import 'package:gate/core/diagnostics_contract_generated.dart';
import 'package:gate/core/l10n/catalogs.dart';
import 'package:gate/models/diagnostics_models.dart';

/// The shipped table, read the way the app reads it (same file, same parser).
DiagnosticRuleSet loadShippedTable() => DiagnosticRuleSet.parse(
  File('assets/diagnostics/rules.json').readAsStringSync(),
);

/// Serves the shipped table without the asset pipeline, so the loader can be
/// exercised in a unit test.
class _TableBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      throw UnsupportedError('binary loads are not used here');

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      File(key).readAsStringSync();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the table is detailed enough to be worth calling a diagnosis', () {
    final table = loadShippedTable();
    expect(table.rules.length, greaterThanOrEqualTo(50));
    final ids = table.rules.map((rule) => rule.verdict.ruleId).toSet();
    expect(ids.length, table.rules.length, reason: 'rule ids must be unique');
  });

  test('every verdict names text all twenty-one catalogues already ship', () {
    final table = loadShippedTable();
    for (final rule in table.rules) {
      final verdict = rule.verdict;
      final code = verdict.titleCode;
      if (code != null) {
        // A code is nameable either because the engine contract lists it or
        // because the catalogue ships a title for it; the two sets overlap but
        // neither contains the other (client-raised codes are catalogue-only).
        expect(
          DiagnosticsContract.failureCodes.contains(code) ||
              kCatalogs['en']!.containsKey('diag_fail_$code'),
          isTrue,
          reason: '${verdict.ruleId} names an unknown failure code $code',
        );
        continue;
      }
      final key = verdict.titleKey;
      expect(key, isNotNull, reason: '${verdict.ruleId} has no title');
      for (final entry in kCatalogs.entries) {
        expect(
          entry.value.containsKey(key),
          isTrue,
          reason: '${entry.key} is missing $key for ${verdict.ruleId}',
        );
      }
    }
  });

  test('a run that could not read its own data blames the data directory', () {
    final verdicts = loadShippedTable().evaluate(
      DiagnosticFacts.fromMaps(<String, num>{
        'check:engine.configuration': 3,
        'code:APP_DATA_UNAVAILABLE': 1,
        'summary:failed': 1,
      }),
    );
    expect(verdicts, isNotEmpty);
    expect(verdicts.first.ruleId, 'app_data_not_writable');
    expect(verdicts.first.actionKey, 'restore_platform_state');
    expect(verdicts.first.checkIds, contains('engine.configuration'));
  });

  test('a clean run says so instead of staying silent', () {
    final verdicts = loadShippedTable().evaluate(
      DiagnosticFacts.fromMaps(<String, num>{
        'check:engine.control_channel': 1,
        'check:transport.h3_datagram': 1,
        'summary:passed': 39,
      }),
    );
    expect(verdicts, isNotEmpty);
    expect(verdicts.first.titleKey, 'diag_verdict_no_problem');
  });

  test('a broken tunnel outranks a healthy check list', () {
    final verdicts = loadShippedTable().evaluate(
      DiagnosticFacts.fromMaps(<String, num>{
        'check:transport.h3_datagram': 3,
        'check:quality.pmtu': 2,
        'code:H3_UDP_UNREACHABLE': 3,
        'evidence:pmtu_bytes': 1180,
        'summary:failed': 1,
        'summary:warnings': 1,
      }),
    );
    expect(verdicts, isNotEmpty);
    expect(verdicts.first.severity, isNot(DiagnosticSeverity.info));
    // Strongest first: severities never increase down the list.
    for (var i = 1; i < verdicts.length; i++) {
      expect(
        verdicts[i].confidence,
        lessThanOrEqualTo(verdicts[i - 1].confidence + 1e-9),
        reason: 'verdicts must be ordered strongest first',
      );
    }
  });

  test('evaluating the table costs a fraction of a frame', () {
    final table = loadShippedTable();
    final facts = DiagnosticFacts.fromMaps(<String, num>{
      'check:transport.h3_datagram': 3,
      'check:engine.control_channel': 1,
      'code:H3_UDP_UNREACHABLE': 2,
      'evidence:pmtu_bytes': 1180,
      'metric:rtt_ms': 640,
      'metric:reconnects': 6,
      'summary:failed': 3,
    });
    for (var i = 0; i < 200; i++) {
      table.evaluate(facts);
    }
    final watch = Stopwatch()..start();
    for (var i = 0; i < 1000; i++) {
      table.evaluate(facts);
    }
    watch.stop();
    final microsPerEvaluation = watch.elapsedMicroseconds / 1000;
    expect(
      microsPerEvaluation,
      lessThan(1000),
      reason:
          'one evaluation took ${microsPerEvaluation.toStringAsFixed(1)} µs; '
          'the verdict section must not compete with the frame budget',
    );
  });

  test('the rule set is compiled once and reused', () async {
    final first = await DiagnosticRuleSet.ensureLoaded(_TableBundle());
    final second = await DiagnosticRuleSet.ensureLoaded(_TableBundle());
    expect(identical(first, second), isTrue);
    expect(DiagnosticRuleSet.ready.value, same(first));
    expect(first.rules.length, loadShippedTable().rules.length);
  });
}
