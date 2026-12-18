import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/gate_theme.dart';
import '../core/user_facing_errors.dart';
import '../services/engine_client.dart';
import '../state/app_controller.dart';
import '../widgets/common.dart';
import '../widgets/controller_selector.dart';
import '../widgets/gate_dialog.dart';

/// Saves every profile, policy file and protected identity into one file and
/// restores that file over this device. A restore restarts Gate so the engine
/// boots from the restored configuration and nothing stays half replaced.
class BackupScreen extends StatefulWidget {
  const BackupScreen({required this.controller, super.key});

  final AppController controller;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;
  String? _failure;
  String? _status;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumeRestoreResult();
    });
  }

  Future<void> _consumeRestoreResult() async {
    if (!controller.backupSupported) return;
    try {
      final result = await controller.takeBackupRestoreResult();
      if (!mounted || result == null) return;
      setState(() {
        if (result == 'ok') {
          _status = controller.strings.get('backup_restored');
        } else {
          _failure = controller.strings.get('backup_restore_failed');
        }
      });
    } on Object {
      // A missing platform channel only means there is nothing to report.
    }
  }

  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failure = null;
      _status = null;
    });
    try {
      final path = await controller.exportAppBackup();
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (path != null) {
          _status = controller.strings.get('backup_export_done');
        }
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = userFacingError(controller.strings, error);
      });
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failure = null;
      _status = null;
    });
    final BackupPreview? preview;
    try {
      preview = await controller.pickAppBackup();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = userFacingError(controller.strings, error);
      });
      return;
    }
    if (!mounted) return;
    if (preview == null) {
      setState(() => _busy = false);
      return;
    }
    setState(() => _busy = false);
    final strings = controller.strings;
    final summary = strings
        .get('backup_preview')
        .replaceAll('{config}', '${preview.configFiles}')
        .replaceAll('{policy}', '${preview.policyFiles}')
        .replaceAll('{identities}', '${preview.identities}');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => GateDialog(
        icon: LucideIcons.archiveRestore,
        title: strings.get('backup_confirm_title'),
        danger: true,
        width: 460,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(summary),
            const SizedBox(height: 12),
            Text(strings.get('backup_confirm_body')),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(strings.get('cancel')),
          ),
          FilledButton.icon(
            key: const ValueKey('backup-confirm-restore'),
            style: FilledButton.styleFrom(
              backgroundColor: GateTokens.of(context).danger,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(LucideIcons.archiveRestore),
            label: Text(strings.get('backup_confirm_action')),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      // The picked file was only staged; drop it so it can never be applied
      // later without the user confirming again.
      await controller.discardAppBackup();
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await controller.restoreAppBackup();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = controller.strings.get('backup_restoring');
      });
    } on Object catch (error) {
      await controller.discardAppBackup();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = userFacingError(controller.strings, error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => ControllerSelector(
    controller: controller,
    selector: (app) => app.strings.catalogId,
    builder: (context, _) {
      final strings = controller.strings;
      return SubPage(
        contentWidth: 880,
        title: strings.get('backup_title'),
        backLabel: strings.get('back'),
        child: PanelStack(
          spacing: 24,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: HintText(strings.get('backup_help')),
            ),
            ContentList(
              children: <Widget>[
                LinkRow(
                  key: const ValueKey('backup-export'),
                  icon: LucideIcons.hardDriveDownload,
                  title: strings.get('backup_export'),
                  subtitle: strings.get('backup_export_help'),
                  onTap: _busy ? null : _export,
                ),
                LinkRow(
                  key: const ValueKey('backup-restore'),
                  icon: LucideIcons.archiveRestore,
                  title: strings.get('backup_restore'),
                  subtitle: strings.get('backup_restore_help'),
                  onTap: _busy ? null : _restore,
                ),
              ],
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: LinearProgressIndicator(),
              ),
            if (_failure != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: WarningBanner(
                  title: null,
                  message: _failure!,
                  danger: true,
                  onDismiss: () => setState(() => _failure = null),
                ),
              ),
            if (_status != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: InlineStatus(
                  label: _status!,
                  tone: StatusTone.success,
                ),
              ),
          ],
        ),
      );
    },
  );
}
