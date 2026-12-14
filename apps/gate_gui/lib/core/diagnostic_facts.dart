import 'dart:collection';

import 'package:meta/meta.dart';

import '../models/diagnostics_models.dart';

/// The facts a rule may test.
///
/// One flat namespace, four kinds of entry, so a rule never has to know how the
/// report is shaped:
///
/// * `check:<id>` — the status of one check as a number: 0 skipped, 1 passed,
///   2 warning, 3 failed.
/// * `code:<CODE>` — how many findings carry that failure code.
/// * `event:<type>` — how many timeline events of that type were retained.
/// * `evidence:<key>` — the number a check measured (RTT, queue percent, …).
/// * `tok:<key>=<token>` — whether a check reported that token.
/// * `metric:<name>` — one number from [ConnectionMetrics].
/// * `summary:<name>` — passed/warnings/failed/skipped/cancelled counts.
/// * `plat:<name>` and `mode:<name>` — the environment the report came from.
///
/// Everything is `num`, so a rule is a comparison and the evaluator never
/// allocates while it runs.
class DiagnosticFacts {
  DiagnosticFacts._(this._numbers, this._tokens);

  final HashMap<String, num> _numbers;
  final HashSet<String> _tokens;

  num? operator [](String key) => _numbers[key];

  bool hasToken(String key) => _tokens.contains(key);

  int get size => _numbers.length + _tokens.length;

  /// Build from everything the diagnostics page already holds.
  ///
  /// Runs once per completed session, in the same pass that the page renders,
  /// so it stays linear in findings + retained events and allocates nothing
  /// beyond the two maps.
  factory DiagnosticFacts.fromSession(
    DiagnosticSession? session, {
    ConnectionTimeline? timeline,
    String? platform,
  }) {
    final numbers = HashMap<String, num>();
    final tokens = HashSet<String>();

    void bump(String key) => numbers[key] = (numbers[key] ?? 0) + 1;

    if (session != null) {
      for (final finding in session.findings) {
        numbers['check:${finding.checkId}'] = switch (finding.status) {
          DiagnosticCheckStatus.pending || DiagnosticCheckStatus.running => 1,
          DiagnosticCheckStatus.passed => 1,
          DiagnosticCheckStatus.warning => 2,
          DiagnosticCheckStatus.failed => 3,
          DiagnosticCheckStatus.skipped ||
          DiagnosticCheckStatus.cancelled => 0,
        };
        tokens.add('check:${finding.checkId}=${finding.status.name}');
        if (finding.status == DiagnosticCheckStatus.warning) {
          bump('summary:warnings');
        }
        if (finding.status == DiagnosticCheckStatus.failed) {
          bump('summary:failed');
        }
        final failure = finding.failure;
        if (failure != null) {
          bump('code:${failure.code}');
          bump('stage:${failure.stage}');
          if (failure.transport != null) {
            bump('transport:${failure.transport}');
          }
          if (failure.addressFamily != null) {
            bump('family:${failure.addressFamily}');
          }
          numbers['retryable:${failure.retryable}'] =
              (numbers['retryable:${failure.retryable}'] ?? 0) + 1;
          if (failure.causeCode != null) {
            bump('code:${failure.causeCode}');
          }
        }
        for (final evidence in finding.evidence) {
          final number = evidence.number;
          if (number != null) {
            numbers['evidence:${evidence.key}'] = number;
          }
          final token = evidence.token;
          if (token != null) {
            tokens.add('tok:${evidence.key}=$token');
            tokens.add('tok:=$token');
          }
        }
        if (finding.observation != null &&
            finding.observation!.availability ==
                DiagnosticObservationAvailability.stale) {
          bump('observation:stale');
        }
        if (finding.durationMilliseconds != null) {
          final key = 'duration:${finding.checkId}';
          numbers[key] = finding.durationMilliseconds!;
        }
      }
      numbers['summary:passed'] = session.summary.passed;
      numbers['summary:warnings'] = session.summary.warnings;
      numbers['summary:failed'] = session.summary.failed;
      numbers['summary:skipped'] = session.summary.skipped;
      numbers['summary:cancelled'] = session.summary.cancelled;
      tokens.add('mode:${session.mode.name}');
      if (session.mode == DiagnosticMode.deep) {
        numbers['mode:deep'] = 1;
      }
    }

    if (timeline != null) {
      for (final event in timeline.events) {
        bump('event:${event.eventType.name}');
      }
      final metrics = timeline.metrics;
      void metric(String name, int? value) {
        if (value != null) numbers['metric:$name'] = value;
      }

      metric('last_connect_ms', metrics.lastConnectDurationMilliseconds);
      metric('last_h3_ms', metrics.lastH3HandshakeDurationMilliseconds);
      metric('last_h2_ms', metrics.lastH2HandshakeDurationMilliseconds);
      metric('rtt_ms', metrics.currentSmoothedRttMilliseconds);
      metric('reconnects', metrics.reconnectCount);
      metric('fallbacks', metrics.fallbackCount);
      metric('network_changes', metrics.networkChangeCount);
      metric('queue_high_watermark', metrics.sendQueueHighWatermark);
      metric('queue_drops', metrics.sendQueueDropCount);
      metric('waiting_requests', metrics.waitingRequests);
      metric('peak_waiting_requests', metrics.peakWaitingRequests);
      if (metrics.lastFailureCode != null) {
        bump('code:${metrics.lastFailureCode}');
      }
      if (metrics.lastReconnectCode != null) {
        bump('code:${metrics.lastReconnectCode}');
      }
      if (timeline.droppedEventCount > 0) {
        numbers['timeline:dropped'] = timeline.droppedEventCount;
      }
    }

    if (platform != null) {
      tokens.add('plat:$platform');
      numbers['plat:$platform'] = 1;
    }
    return DiagnosticFacts._(numbers, tokens);
  }

  @visibleForTesting
  factory DiagnosticFacts.fromMaps(
    Map<String, num> numbers, [
    Set<String> tokens = const {},
  ]) => DiagnosticFacts._(
    HashMap<String, num>.from(numbers),
    HashSet<String>.from(tokens),
  );
}
