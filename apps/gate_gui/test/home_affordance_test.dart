import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:gate/models/app_models.dart';

import 'scenarios_test.dart' show SceneEngine;
import 'ui_workflow_test.dart' show pumpWorkflow;

void main() {
  testWidgets('desktop Home marks the account and scene readouts as openers', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final engine = SceneEngine();
      final app = await pumpWorkflow(tester, engine, section: AppSection.home);
      app.engineCapabilities = await engine.getCapabilities();
      await app.scenarios.refresh();
      await tester.pumpAndSettle();
      // Let the scene refresh timer that network settings schedule fire.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-active-account')),
          matching: find.byIcon(LucideIcons.chevronDown),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-scene-link')),
          matching: find.byIcon(LucideIcons.chevronRightDir),
        ),
        findsOneWidget,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('phone Home keeps its plain readout rows without arrows', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final engine = SceneEngine();
      final app = await pumpWorkflow(
        tester,
        engine,
        section: AppSection.home,
        size: const Size(400, 860),
      );
      app.engineCapabilities = await engine.getCapabilities();
      await app.scenarios.refresh();
      await tester.pumpAndSettle();
      // Let the scene refresh timer that network settings schedule fire.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('home-active-account')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-scene-link')),
          matching: find.byIcon(LucideIcons.chevronRightDir),
        ),
        findsNothing,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
