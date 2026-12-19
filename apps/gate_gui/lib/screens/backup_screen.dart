import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/app_strings.dart';
import '../core/gate_theme.dart';
import '../core/user_facing_errors.dart';
import '../services/engine_client.dart';
import '../state/app_controller.dart';
import '../widgets/common.dart';
import '../widgets/controller_selector.dart';
import '../widgets/gate_dialog.dart';
import '../widgets/tv_text_input.dart';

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
    final password = await showDialog<String>(
      context: context,
      builder: (context) => _BackupPasswordDialog(strings: controller.strings),
    );
    if (!mounted || password == null) return;
    setState(() {
      _busy = true;
      _failure = null;
      _status = null;
    });
    try {
      final path = await controller.exportAppBackup(
        password: password.isEmpty ? null : password,
      );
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

  /// Picks a backup file and, when that file is password protected, asks for
  /// the password without making the user pick the same file again.
  Future<BackupPreview?> _pickBackup() async {
    try {
      return await controller.pickAppBackup();
    } on EngineException catch (error) {
      if (error.code != 'BACKUP_PASSWORD_REQUIRED') rethrow;
    }
    if (!mounted) return null;
    setState(() => _busy = false);
    final outcome = await showDialog<_BackupUnlockOutcome>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _BackupUnlockDialog(controller: controller),
    );
    if (!mounted) return null;
    if (outcome == null) {
      // Dropping the picked encrypted file keeps it from staying in memory
      // after the user gives up on unlocking it.
      await controller.discardAppBackup();
      return null;
    }
    if (outcome.error != null) {
      await controller.discardAppBackup();
      if (!mounted) return null;
      setState(() {
        _failure = userFacingError(controller.strings, outcome.error!);
      });
      return null;
    }
    return outcome.preview;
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
      preview = await _pickBackup();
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

/// Asks whether the backup should be sealed with a password. Returns the
/// password, an empty string for an unprotected backup, or null to cancel.
class _BackupPasswordDialog extends StatefulWidget {
  const _BackupPasswordDialog({required this.strings});

  final AppStrings strings;

  @override
  State<_BackupPasswordDialog> createState() => _BackupPasswordDialogState();
}

class _BackupPasswordDialogState extends State<_BackupPasswordDialog> {
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    final strings = widget.strings;
    final password = _password.text;
    if (password.isNotEmpty) {
      if (password.length < 8) {
        setState(() => _error = strings.get('backup_password_too_short'));
        return;
      }
      if (password != _confirm.text) {
        setState(() => _error = strings.get('backup_password_mismatch'));
        return;
      }
    }
    Navigator.of(context).pop(password);
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final theme = Theme.of(context);
    return GateDialog(
      icon: LucideIcons.lockKeyhole,
      title: strings.get('backup_export_password_title'),
      width: 460,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(strings.get('backup_export_password_body')),
          const SizedBox(height: 12),
          tvTextField(
            key: const ValueKey('backup-password'),
            controller: _password,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 128,
            decoration: InputDecoration(
              labelText: strings.get('backup_password_label'),
              counterText: '',
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 8),
          tvTextField(
            key: const ValueKey('backup-password-confirm'),
            controller: _confirm,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 128,
            decoration: InputDecoration(
              labelText: strings.get('backup_password_confirm_label'),
              counterText: '',
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey('backup-export-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.get('cancel')),
        ),
        FilledButton.icon(
          key: const ValueKey('backup-export-confirm'),
          onPressed: _submit,
          icon: const Icon(LucideIcons.hardDriveDownload),
          label: Text(strings.get('continue')),
        ),
      ],
    );
  }
}

class _BackupUnlockOutcome {
  const _BackupUnlockOutcome({this.preview, this.error});

  final BackupPreview? preview;
  final Object? error;
}

/// Asks for the password of an encrypted backup. A wrong password keeps the
/// dialog open with the error under the field so the next attempt is one tap.
class _BackupUnlockDialog extends StatefulWidget {
  const _BackupUnlockDialog({required this.controller});

  final AppController controller;

  @override
  State<_BackupUnlockDialog> createState() => _BackupUnlockDialogState();
}

class _BackupUnlockDialogState extends State<_BackupUnlockDialog> {
  final TextEditingController _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final strings = widget.controller.strings;
    final password = _password.text;
    if (password.isEmpty) {
      setState(() => _error = strings.get('backup_password_required'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preview = await widget.controller.pickAppBackup(password: password);
      if (!mounted) return;
      Navigator.of(context).pop(_BackupUnlockOutcome(preview: preview));
    } on EngineException catch (error) {
      if (!mounted) return;
      if (error.code == 'BACKUP_PASSWORD_WRONG') {
        setState(() {
          _busy = false;
          _error = strings.get('backup_password_wrong');
        });
        return;
      }
      Navigator.of(context).pop(_BackupUnlockOutcome(error: error));
    } on Object catch (error) {
      if (!mounted) return;
      Navigator.of(context).pop(_BackupUnlockOutcome(error: error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.controller.strings;
    final theme = Theme.of(context);
    return GateDialog(
      icon: LucideIcons.lockKeyhole,
      title: strings.get('backup_unlock_title'),
      width: 460,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(strings.get('backup_unlock_body')),
          const SizedBox(height: 12),
          tvTextField(
            key: const ValueKey('backup-unlock-password'),
            controller: _password,
            autofocus: true,
            enabled: !_busy,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 128,
            decoration: InputDecoration(
              labelText: strings.get('backup_password_label'),
              counterText: '',
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey('backup-unlock-cancel'),
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(strings.get('cancel')),
        ),
        FilledButton.icon(
          key: const ValueKey('backup-unlock-submit'),
          onPressed: _busy ? null : _submit,
          icon: const Icon(LucideIcons.lockOpen),
          label: Text(strings.get('backup_unlock_action')),
        ),
      ],
    );
  }
}
