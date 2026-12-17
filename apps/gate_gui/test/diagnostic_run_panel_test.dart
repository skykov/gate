import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/app_strings.dart';
import 'package:gate/core/chain_strings.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/widgets/common.dart';
import 'package:gate/widgets/diagnostics/diagnostic_run_panel.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  final strings = AppStrings(LocalePreference.english);

  test('the run header pill follows the chain status when it drives Home', () {
    final status = diagnosticRunStatus(
      strings,
      phase: ConnectionPhase.reconnecting,
      chainEnabled: true,
      chainStage: 'disabled',
      gateStage: 'disabled',
      hasCurrentProfile: false,
      hasGateServer: false,
    );
    expect(status.label, strings.chain('connecting'));
    expect(status.label, isNot(strings.get('reconnecting')));
    expect(status.tone, StatusTone.brand);
    expect(status.icon, LucideIcons.circle);
  });

  test('a chain failure paints the pill as danger', () {
    final status = diagnosticRunStatus(
      strings,
      phase: ConnectionPhase.connected,
      chainEnabled: true,
      chainStage: 'error',
      gateStage: 'disabled',
      hasCurrentProfile: true,
      hasGateServer: false,
    );
    expect(status.label, strings.chain('error'));
    expect(status.tone, StatusTone.danger);
    expect(status.icon, LucideIcons.circleX);
  });

  test('a connected chain keeps the success pill over a degraded phase', () {
    final status = diagnosticRunStatus(
      strings,
      phase: ConnectionPhase.degraded,
      chainEnabled: true,
      chainStage: 'connected',
      gateStage: 'disabled',
      hasCurrentProfile: true,
      hasGateServer: false,
    );
    expect(status.label, strings.get('degraded'));
    expect(status.tone, StatusTone.warning);
    expect(status.icon, LucideIcons.circleCheck);
  });

  test('chain-off keeps the connection phase wording and icons', () {
    final connected = diagnosticRunStatus(
      strings,
      phase: ConnectionPhase.connected,
      chainEnabled: false,
      chainStage: 'disabled',
      gateStage: 'disabled',
      hasCurrentProfile: false,
      hasGateServer: false,
    );
    expect(connected.label, strings.get('connected'));
    expect(connected.tone, StatusTone.success);
    expect(connected.icon, LucideIcons.circleCheck);

    final failed = diagnosticRunStatus(
      strings,
      phase: ConnectionPhase.error,
      chainEnabled: false,
      chainStage: 'disabled',
      gateStage: 'disabled',
      hasCurrentProfile: false,
      hasGateServer: false,
    );
    expect(failed.label, strings.get('error'));
    expect(failed.tone, StatusTone.danger);
    expect(failed.icon, LucideIcons.circleX);

    final idle = diagnosticRunStatus(
      strings,
      phase: ConnectionPhase.disconnected,
      chainEnabled: false,
      chainStage: 'disabled',
      gateStage: 'disabled',
      hasCurrentProfile: false,
      hasGateServer: false,
    );
    expect(idle.label, strings.get('disconnected'));
    expect(idle.tone, StatusTone.neutral);
    expect(idle.icon, LucideIcons.circle);
  });
}
