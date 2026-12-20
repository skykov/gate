import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gate/core/gate_theme.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/screens/home_screen.dart';
import 'package:gate/screens/shell_screen.dart';
import 'package:gate/state/app_controller.dart';
import 'package:gate/widgets/connection_ring.dart';
import 'package:gate/widgets/save_changes_bar.dart';

import 'app_test.dart' show FakeEngineClient;
import 'ui_workflow_test.dart' show workflowHost;

Future<(AppController, FakeEngineClient)> _start(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'onboarding_complete': true,
    'update_checks_enabled': false,
  });
  final engine = FakeEngineClient();
  final app = AppController(engine)
    ..localePreference = LocalePreference.english;
  await app.initialize();
  addTearDown(app.dispose);
  return (app, engine);
}

Future<void> _pressToggle(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Ctrl+Enter on Home drives the same connect and disconnect as the dial',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final (app, engine) = await _start(tester);
        await tester.pumpWidget(
          workflowHost(app, home: HomeScreen(controller: app)),
        );
        await tester.pumpAndSettle();
        final ring = tester.widget<ConnectionRing>(
          find.byType(ConnectionRing),
        );
        expect(ring.onPressed, isNotNull);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Tooltip && widget.message == 'Connect · Ctrl+Enter',
          ),
          findsOneWidget,
        );

        await _pressToggle(tester);
        expect(engine.calls.where((call) => call == 'connect'), hasLength(1));

        await _pressToggle(tester);
        expect(engine.calls, contains('disconnect'));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('the navigation tooltips show the shortcut the rail listens for', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    try {
      final (app, _) = await _start(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: GateTheme.light(),
          home: ShellScreen(controller: app),
        ),
      );
      await tester.pumpAndSettle();
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(
        rail.destinations.map(
          (destination) => (destination.label as Tooltip).message,
        ),
        <String>[
          'Home · Ctrl+1',
          'Profiles · Ctrl+2',
          'Local proxy · Ctrl+3',
          'Settings · Ctrl+4',
        ],
      );
    } finally {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Android and TV keep plain navigation tooltips', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final (app, _) = await _start(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: GateTheme.light(),
          home: ShellScreen(controller: app),
        ),
      );
      await tester.pumpAndSettle();
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(
        rail.destinations.map(
          (destination) => (destination.label as Tooltip).message,
        ),
        <String>['Home', 'Profiles', 'Local proxy', 'Settings'],
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip &&
              (widget.message ?? '').contains('Ctrl+'),
        ),
        findsNothing,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('the save bar tooltip names the apply shortcut on desktop', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final (app, _) = await _start(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: GateTheme.light(),
          home: Scaffold(
            body: SaveChangesBar(
              strings: app.strings,
              dirty: true,
              saving: false,
              onSave: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final label = app.strings.get('save_changes');
      expect(find.byTooltip('$label · Ctrl+S'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Android keeps a plain save button', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final (app, _) = await _start(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: GateTheme.light(),
          home: Scaffold(
            body: SaveChangesBar(
              strings: app.strings,
              dirty: true,
              saving: false,
              onSave: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip &&
              (widget.message ?? '').contains('Ctrl+'),
        ),
        findsNothing,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
