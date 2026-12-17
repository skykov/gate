import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/app_strings.dart';
import '../../core/chain_home_status.dart';
import '../../core/connection_presentation.dart';
import '../../models/app_models.dart';
import '../../models/diagnostics_models.dart';
import '../../state/app_controller.dart';
import '../common.dart';
import '../gate_dialog.dart';
import '../listenable_selector.dart';

/// Asks before a Deep run, which may send probes or reconnect.
Future<bool> confirmDeepDiagnostics(
  BuildContext context,
  AppStrings strings,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => GateDialog(
      icon: LucideIcons.microscope,
      title: strings.get('nq_doctor_deep_title'),
      content: Text(strings.get('nq_doctor_deep_body')),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(strings.get('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(strings.get('nq_doctor_deep_run')),
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// Status pill for the run header. The Home ring, tray and caption lamp all
/// follow the chain status once a chain drives Home, so the pill does too.
({String label, StatusTone tone, IconData icon}) diagnosticRunStatus(
  AppStrings strings, {
  required ConnectionPhase phase,
  required bool chainEnabled,
  required String chainStage,
  required String gateStage,
  required bool hasCurrentProfile,
  required bool hasGateServer,
}) {
  final connection = ConnectionPresentation.of(phase);
  final chain = ChainHomeStatus.of(
    phase: phase,
    chainEnabled: chainEnabled,
    chainStage: chainStage,
    gateStage: gateStage,
    hasCurrentProfile: hasCurrentProfile,
    hasGateServer: hasGateServer,
  );
  final presentation = chain.drivesHome
      ? chain.presentation(connection)
      : connection;
  return (
    label: chain.drivesHome
        ? chain.label(strings)
        : strings.get(connection.labelKey),
    tone: presentation.tone,
    icon: presentation.tone == StatusTone.danger
        ? LucideIcons.circleX
        : presentation.mode == RingMode.steady
        ? LucideIcons.circleCheck
        : LucideIcons.circle,
  );
}

/// Mode choice, Start and Cancel. An active or requested run's mode wins
/// over the local choice, so the control always shows what is running.
class DiagnosticRunPanel extends StatefulWidget {
  const DiagnosticRunPanel({required this.controller, super.key});
  final AppController controller;

  @override
  State<DiagnosticRunPanel> createState() => _DiagnosticRunPanelState();
}

class _DiagnosticRunPanelState extends State<DiagnosticRunPanel> {
  DiagnosticMode _selectedMode = DiagnosticMode.standard;

  AppController get controller => widget.controller;

  Future<void> _start(DiagnosticMode mode) async {
    if (mode == DiagnosticMode.deep &&
        !await confirmDeepDiagnostics(context, controller.strings)) {
      return;
    }
    await controller.diagnostics.start(mode);
  }

  @override
  Widget build(BuildContext context) => ListenableSelector(
    listenables: <Listenable>[controller, controller.diagnostics],
    selector: () {
      final diagnostics = controller.diagnostics;
      final session = diagnostics.session;
      return (
        catalog: controller.strings.catalogId,
        phase: controller.snapshot.phase,
        busy: diagnostics.busy,
        canCancel: diagnostics.canCancel,
        state: diagnostics.state,
        runningMode: session?.isActive == true
            ? session!.mode
            : diagnostics.requestedMode,
        chainEnabled: controller.activeProfile.chainEnabled,
        chainStage: controller.snapshot.chainExit.stage,
        gateStage: controller.snapshot.vpnGate.stage,
        chainProfile: controller.snapshot.chainExit.currentProfile != null,
        gateServer: controller.snapshot.vpnGate.server != null,
      );
    },
    builder: (context, view) {
      final strings = controller.strings;
      final status = diagnosticRunStatus(
        strings,
        phase: view.phase,
        chainEnabled: view.chainEnabled,
        chainStage: view.chainStage,
        gateStage: view.gateStage,
        hasCurrentProfile: view.chainProfile,
        hasGateServer: view.gateServer,
      );
      final selectedMode = view.runningMode ?? _selectedMode;
      final cancelling = view.state == DiagnosticsControllerState.cancelling;
      return ContentSection(
        icon: LucideIcons.stethoscope,
        title: strings.get('diag_run_title'),
        subtitle: strings.get('diag_run_subtitle'),
        trailing: InlineStatus(
          label: status.label,
          tone: status.tone,
          icon: status.icon,
        ),
        children: <Widget>[
          SegmentedButton<DiagnosticMode>(
            segments: <ButtonSegment<DiagnosticMode>>[
              ButtonSegment<DiagnosticMode>(
                value: DiagnosticMode.standard,
                icon: const Icon(LucideIcons.gauge),
                label: Text(strings.get('diag_mode_standard')),
              ),
              ButtonSegment<DiagnosticMode>(
                value: DiagnosticMode.deep,
                icon: const Icon(LucideIcons.microscope),
                label: Text(strings.get('diag_mode_deep')),
              ),
            ],
            selected: <DiagnosticMode>{selectedMode},
            onSelectionChanged: view.busy
                ? null
                : (values) => setState(() => _selectedMode = values.first),
            showSelectedIcon: false,
          ),
          if (selectedMode == DiagnosticMode.deep) ...<Widget>[
            const SizedBox(height: 12),
            WarningBanner(
              title: strings.get('diag_deep_title'),
              message: strings.get(
                controller.snapshot.isConnected
                    ? 'diag_deep_connected'
                    : 'diag_deep_disconnected',
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: view.busy ? null : () => _start(selectedMode),
                  icon: view.state == DiagnosticsControllerState.starting
                      ? const SizedBox.square(
                          dimension: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.play),
                  label: Text(strings.get('diag_start')),
                ),
              ),
              if (view.canCancel || cancelling) ...<Widget>[
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: cancelling ? null : controller.diagnostics.cancel,
                  icon: const Icon(LucideIcons.square),
                  label: Text(strings.get('cancel')),
                ),
              ],
            ],
          ),
        ],
      );
    },
  );
}
