import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/screens/profiles_screen.dart';

import 'scenarios_test.dart' show SceneEngine;
import 'ui_workflow_test.dart' show pumpWorkflow;

void main() {
  testWidgets('only the account row that can be made active shows a chevron', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final engine = SceneEngine();
      engine.storedProfiles.add(
        GateProfile.defaultProfile().copyWith(id: 'work', name: 'Work'),
      );
      final app = await pumpWorkflow(
        tester,
        engine,
        section: AppSection.profiles,
      );
      app.profiles = engine.storedProfiles;
      app.engineCapabilities = await engine.getCapabilities();
      await app.networkSettings.refresh();
      await app.scenarios.refresh();
      await tester.pumpAndSettle();
      // Let the scene refresh timer that network settings schedule fire.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profiles-manage-accounts')));
      await tester.pumpAndSettle();
      expect(find.byType(AccountsPage), findsOneWidget);

      // The row that switches the active account on tap is an opener.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('profile-activate-work')),
          matching: find.byIcon(LucideIcons.chevronRightDir),
        ),
        findsOneWidget,
      );
      // The selected row is already active, so it carries no arrow.
      expect(
        find.descendant(
          of: find.byType(AccountsPage),
          matching: find.byIcon(LucideIcons.chevronRightDir),
        ),
        findsOneWidget,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
