import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/diagnostics_models.dart';
import 'diagnostic_facts.dart';

/// One diagnosis, as the rule table states it.
///
/// A rule never invents text: it names the failure code whose title the user
/// already sees, or one of the few shared verdict keys, plus the repair the
/// catalogue already ships. That keeps 70 rules honest in 21 languages without
/// 1,470 hand-written sentences.
@immutable
class DiagnosticVerdict {
  const DiagnosticVerdict({
    required this.ruleId,
    required this.titleCode,
    required this.titleKey,
    required this.severity,
    required this.confidence,
    required this.actionKey,
    required this.checkIds,
    required this.priority,
  });

  final String ruleId;

  /// A failure code: the banner and this verdict then agree word for word.
  final String? titleCode;

  /// Used when the rule describes a situation no single code owns.
  final String? titleKey;

  final DiagnosticSeverity severity;
  final double confidence;

  /// A `diag_fix_*` key: the same advice the diagnostics page gives.
  final String actionKey;

  /// The checks whose summaries explain why the rule matched.
  final List<String> checkIds;

  final int priority;
}

/// A compiled predicate: one lookup over [DiagnosticFacts].
@immutable
/// One compiled predicate over [DiagnosticFacts].
///
/// Public because a rule exposes its tests: `flutter analyze` treats a private
/// type in a public field as a leak.
class DiagnosticTest {
  const DiagnosticTest(this.fact, this.op, this.value, this.negate, {this.token});

  final String fact;
  final String op;
  final num value;
  final bool negate;

  /// Set for `tok:key=value`: the fact is a presence check, not a number.
  final String? token;

  bool call(DiagnosticFacts facts) {
    final bool result;
    if (token != null) {
      result = facts.hasToken('$fact=$token');
    } else {
      final actual = facts[fact];
      result = switch (op) {
        '>=' => (actual ?? 0) >= value,
        '<=' => (actual ?? 0) <= value,
        '>' => (actual ?? 0) > value,
        '<' => (actual ?? 0) < value,
        '=' => _equal(actual, value),
        '!=' => !_equal(actual, value),
        _ => throw ArgumentError('unsupported operator "$op"'),
      };
    }
    return negate ? !result : result;
  }

  static bool _equal(num? actual, num expected) {
    if (actual == null) return false;
    if (actual == expected) return true;
    return actual.toDouble() == expected.toDouble();
  }
}

/// One row of the rule table.
@immutable
class DiagnosticRule {
  const DiagnosticRule({
    required this.verdict,
    required this.all,
    required this.any,
    required this.none,
  });

  final DiagnosticVerdict verdict;
  final List<DiagnosticTest> all;
  final List<DiagnosticTest> any;
  final List<DiagnosticTest> none;

  bool matches(DiagnosticFacts facts) {
    for (final test in all) {
      if (!test(facts)) return false;
    }
    if (any.isNotEmpty && !any.any((test) => test(facts))) return false;
    for (final test in none) {
      if (test(facts)) return false;
    }
    return true;
  }
}

/// The compiled rule table.
///
/// Parsing happens once, in a background isolate: the JSON is ~100 KB and the
/// diagnostics page must open instantly. Evaluating a table this size is a few
/// hundred comparisons, so it runs on the frame that renders the results and
/// never schedules its own work.
class DiagnosticRuleSet {
  const DiagnosticRuleSet._(this.rules);

  final List<DiagnosticRule> rules;

  static const empty = DiagnosticRuleSet._(<DiagnosticRule>[]);

  /// Compile the table that ships in [DiagnosticRuleSet.assetPath].
  static Future<DiagnosticRuleSet> load(AssetBundle bundle) async {
    final text = await bundle.loadString(assetPath);
    return compute(_parseInIsolate, text);
  }

  static const assetPath = 'assets/diagnostics/rules.json';

  /// The compiled table once it is available, so a page opened later renders
  /// its verdicts on the first frame instead of waiting for a loader.
  static final ValueNotifier<DiagnosticRuleSet?> ready =
      ValueNotifier<DiagnosticRuleSet?>(null);

  static Future<DiagnosticRuleSet>? _loading;

  /// Compile the table at most once per process.
  ///
  /// The first caller pays for the isolate hop; everyone else, including every
  /// rebuild of the diagnostics page, gets the same compiled object. A failed
  /// load leaves [ready] empty and is retried on the next call, so a missing
  /// asset degrades to "no verdicts" rather than to an exception in `build`.
  static Future<DiagnosticRuleSet> ensureLoaded([AssetBundle? bundle]) {
    final loaded = ready.value;
    if (loaded != null) return SynchronousFuture<DiagnosticRuleSet>(loaded);
    return _loading ??= _compile(bundle ?? rootBundle);
  }

  static Future<DiagnosticRuleSet> _compile(AssetBundle bundle) async {
    try {
      final compiled = await load(bundle);
      ready.value = compiled;
      return compiled;
    } catch (error, stack) {
      _loading = null;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'gate diagnostics',
          context: ErrorDescription('compiling ${DiagnosticRuleSet.assetPath}'),
        ),
      );
      return empty;
    }
  }

  static DiagnosticRuleSet parse(String source) => _parseInIsolate(source);

  /// At most [limit] verdicts, strongest first.
  ///
  /// Ties break on priority, then on the order of the table, so the page is
  /// stable between runs with identical facts.
  List<DiagnosticVerdict> evaluate(DiagnosticFacts facts, {int limit = 3}) {
    final matched = <DiagnosticRule>[];
    for (final rule in rules) {
      if (rule.matches(facts)) matched.add(rule);
    }
    if (matched.isEmpty) return const [];
    matched.sort((a, b) {
      final bySeverity = _severityRank(
        b.verdict.severity,
      ).compareTo(_severityRank(a.verdict.severity));
      if (bySeverity != 0) return bySeverity;
      final byConfidence = b.verdict.confidence.compareTo(a.verdict.confidence);
      if (byConfidence != 0) return byConfidence;
      return b.verdict.priority.compareTo(a.verdict.priority);
    });
    return matched
        .take(limit)
        .map((rule) => rule.verdict)
        .toList(growable: false);
  }

  static int _severityRank(DiagnosticSeverity severity) => switch (severity) {
    DiagnosticSeverity.critical => 3,
    DiagnosticSeverity.error => 2,
    DiagnosticSeverity.warning => 1,
    DiagnosticSeverity.info => 0,
  };
}

const _knownPrefixes = {
  'check',
  'code',
  'event',
  'evidence',
  'tok',
  'metric',
  'summary',
  'stage',
  'transport',
  'family',
  'retryable',
  'observation',
  'timeline',
  'duration',
  'plat',
  'mode',
};

final _testPattern = RegExp(
  r'^([a-z]+):([A-Za-z0-9_.\-]+?)(>=|<=|!=|=|>|<)?(-?[0-9]+(?:\.[0-9]+)?)?$',
);

// The key is optional: the fact builder records both `tok:<key>=<token>` and,
// so a rule can ask for a token without naming the evidence it came from,
// `tok:=<token>`.
final _tokenPattern = RegExp(r'^tok:([A-Za-z0-9_.\-]*)=([A-Za-z0-9_.\-]+)$');

DiagnosticRuleSet _parseInIsolate(String source) {
  final decoded = jsonDecode(source);
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('the rule table must be a JSON object');
  }
  final version = decoded['schema_version'];
  if (version != 1) {
    throw FormatException('unsupported rule table schema "$version"');
  }
  final raw = decoded['rules'];
  if (raw is! List) {
    throw const FormatException('the rule table has no rules array');
  }
  final rules = <DiagnosticRule>[];
  final seen = <String>{};
  for (final entry in raw) {
    if (entry is! Map<String, Object?>) {
      throw const FormatException('a rule must be a JSON object');
    }
    final id = entry['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('a rule has no id');
    }
    if (!seen.add(id)) {
      throw FormatException('duplicate rule id "$id"');
    }
    final titleCode = entry['title_code'];
    final titleKey = entry['title_key'];
    if (titleCode == null && titleKey == null) {
      throw FormatException('rule "$id" names neither a code nor a key');
    }
    final action = entry['action'];
    if (action is! String) {
      throw FormatException('rule "$id" names no action');
    }
    final confidence = (entry['confidence'] as num?)?.toDouble();
    if (confidence == null || confidence <= 0 || confidence > 1) {
      throw FormatException('rule "$id" has a confidence outside 0–1');
    }
    final severity = switch (entry['severity']) {
      'info' => DiagnosticSeverity.info,
      'warning' => DiagnosticSeverity.warning,
      'error' => DiagnosticSeverity.error,
      'critical' => DiagnosticSeverity.critical,
      final other => throw FormatException(
        'rule "$id" has an unknown severity "$other"',
      ),
    };
    final checks = <String>[];
    final rawChecks = entry['checks'];
    if (rawChecks is List) {
      for (final check in rawChecks) {
        if (check is! String) {
          throw FormatException('rule "$id" lists a non-string check');
        }
        checks.add(check);
      }
    }
    final verdict = DiagnosticVerdict(
      ruleId: id,
      titleCode: titleCode is String && titleCode.isNotEmpty
          ? titleCode
          : null,
      titleKey: titleKey is String && titleKey.isNotEmpty ? titleKey : null,
      severity: severity,
      confidence: confidence,
      actionKey: action,
      checkIds: List<String>.unmodifiable(checks),
      priority: (entry['priority'] as num?)?.toInt() ?? 0,
    );
    rules.add(
      DiagnosticRule(
        verdict: verdict,
        all: _compile(entry['when'], id, 'when'),
        any: _compile(entry['any'], id, 'any'),
        none: _compile(entry['none'], id, 'none'),
      ),
    );
  }
  return DiagnosticRuleSet._(List<DiagnosticRule>.unmodifiable(rules));
}

List<DiagnosticTest> _compile(Object? raw, String id, String field) {
  if (raw == null) return const [];
  if (raw is! List) {
    throw FormatException('rule "$id" has a non-list "$field"');
  }
  final tests = <DiagnosticTest>[];
  for (final rawEntry in raw) {
    if (rawEntry is! String) {
      throw FormatException('rule "$id" has a non-string "$field" entry');
    }
    var entry = rawEntry.trim();
    var negate = false;
    if (entry.startsWith('!')) {
      negate = true;
      entry = entry.substring(1);
    }
    final token = _tokenPattern.firstMatch(entry);
    if (token != null) {
      tests.add(
        DiagnosticTest(
          'tok:${token.group(1)}',
          '=',
          1,
          negate,
          token: token.group(2),
        ),
      );
      continue;
    }
    final match = _testPattern.firstMatch(entry);
    if (match == null) {
      throw FormatException('rule "$id" has an unreadable test "$rawEntry"');
    }
    final prefix = match.group(1)!;
    final fact = '$prefix:${match.group(2)}';
    if (!_knownPrefixes.contains(prefix)) {
      throw FormatException('rule "$id" tests an unknown fact "$fact"');
    }
    final operator = match.group(3);
    final literal = match.group(4);
    if (operator == null && literal != null) {
      throw FormatException('rule "$id" has a value without an operator');
    }
    if (operator != null && literal == null) {
      throw FormatException('rule "$id" has an operator without a value');
    }
    tests.add(
      DiagnosticTest(
        fact,
        operator ?? '>',
        literal == null ? 0 : num.parse(literal),
        negate,
      ),
    );
  }
  return List<DiagnosticTest>.unmodifiable(tests);
}
