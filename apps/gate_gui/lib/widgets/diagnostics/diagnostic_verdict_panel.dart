import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/app_strings.dart';
import '../../core/diagnostic_facts.dart';
import '../../core/diagnostic_reasoner.dart';
import '../../core/diagnostics_presentation.dart';
import '../../core/diagnostics_strings.dart';
import '../../core/gate_theme.dart';
import '../../models/diagnostics_models.dart';
import '../../state/app_controller.dart';
import '../common.dart';

/// What the run most likely means, above the raw check list.
///
/// The rule table is compiled once per process ([DiagnosticRuleSet.ensureLoaded])
/// and evaluating it is a fixed number of lookups over a prebuilt fact map, so
/// this section costs no frame budget and schedules nothing: it renders only
/// when the table is already in memory, and stays absent otherwise.
class DiagnosticVerdictPanel extends StatelessWidget {
  const DiagnosticVerdictPanel({
    required this.controller,
    required this.onReveal,
    super.key,
  });

  final AppController controller;
  final ValueChanged<String> onReveal;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DiagnosticRuleSet?>(
      valueListenable: DiagnosticRuleSet.ready,
      builder: (context, rules, _) {
        if (rules == null) return const SizedBox.shrink();
        final session = controller.diagnostics.session;
        if (session == null || session.findings.isEmpty) {
          return const SizedBox.shrink();
        }
        final facts = DiagnosticFacts.fromSession(
          session,
          timeline: controller.diagnostics.timeline,
          platform: _platformName(),
        );
        final verdicts = rules.evaluate(facts);
        final strings = controller.strings;
        if (verdicts.isEmpty) {
          // A failed run with no matching rule must not read as a clean bill
          // of health: say the run was inconclusive instead.
          if (session.summary.failed == 0) return const SizedBox.shrink();
          return ContentSection(
            icon: LucideIcons.stethoscope,
            title: strings.get('diag_verdict_section'),
            children: <Widget>[
              Text(
                strings.get('diag_verdict_inconclusive'),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          );
        }
        return ContentSection(
          icon: LucideIcons.stethoscope,
          title: strings.get('diag_verdict_section'),
          gap: 6,
          children: <Widget>[
            for (final verdict in verdicts)
              _VerdictRow(
                key: ValueKey<String>('diag-verdict-${verdict.ruleId}'),
                verdict: verdict,
                strings: strings,
                onReveal: onReveal,
              ),
          ],
        );
      },
    );
  }

  static String? _platformName() => defaultTargetPlatform.name.toLowerCase();
}

class _VerdictRow extends StatelessWidget {
  const _VerdictRow({
    required this.verdict,
    required this.strings,
    required this.onReveal,
    super.key,
  });

  final DiagnosticVerdict verdict;
  final AppStrings strings;
  final ValueChanged<String> onReveal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = GateTokens.of(context);
    final status = switch (verdict.severity) {
      DiagnosticSeverity.critical || DiagnosticSeverity.error =>
        DiagnosticCheckStatus.failed,
      DiagnosticSeverity.warning => DiagnosticCheckStatus.warning,
      DiagnosticSeverity.info => DiagnosticCheckStatus.passed,
    };
    final title = verdict.titleCode != null
        ? diagnosticFailureTitle(strings, verdict.titleCode!)
        : strings.get(verdict.titleKey ?? 'diag_verdict_inconclusive');
    return ActionRow(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      onTap: verdict.checkIds.isEmpty
          ? null
          : () => onReveal(verdict.checkIds.first),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            diagnosticCheckStatusIcon(status),
            size: 19,
            color: diagnosticCheckStatusColor(tokens, status),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: theme.textTheme.titleSmall),
                if (verdict.checkIds.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    verdict.checkIds
                        .map((checkId) => diagnosticCheckLabel(strings, checkId))
                        .join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 3),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      LucideIcons.wrench,
                      size: 14,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        diagnosticRemediation(strings, verdict.actionKey),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (verdict.checkIds.isNotEmpty) ...<Widget>[
            const SizedBox(width: 8),
            const Icon(LucideIcons.arrowDown, size: 17),
          ],
        ],
      ),
    );
  }
}
