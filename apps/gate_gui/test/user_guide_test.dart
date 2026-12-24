import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/gate_theme.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/screens/user_guide_screen.dart';
import 'package:gate/state/app_controller.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_test.dart' show FakeEngineClient;

Future<AppController> _open(WidgetTester tester, Size size) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final app = AppController(FakeEngineClient())
    ..localePreference = LocalePreference.english;
  addTearDown(app.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: GateTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: UserGuideScreen(controller: app),
    ),
  );
  await tester.pumpAndSettle();
  return app;
}

const String _termLabel = '连接环';
const String _termBody = '闭合表示已连接，断开时是开口的。环的颜色是主题色，不代表质量。';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the manual reads as titled sections, not settings rows', (
    tester,
  ) async {
    await _open(tester, const Size(900, 1600));
    final heading = tester.widget<Text>(find.text('一、GateRoute 是什么'));
    expect(heading.style?.fontSize, 19);
    expect(heading.style?.fontWeight, FontWeight.w600);
    expect(find.text('二、首页怎么看'), findsOneWidget);
    expect(find.text('十五、数据与隐私'), findsOneWidget);
    // Hairlines belong to settings lists; prose keeps its blocks apart with
    // spacing instead.
    expect(find.byType(Divider), findsNothing);
  });

  testWidgets('definition rows share one label column on a wide screen', (
    tester,
  ) async {
    await _open(tester, const Size(900, 1600));
    final label = tester.getRect(find.text(_termLabel));
    final body = tester.getRect(find.text(_termBody));
    expect(body.left, greaterThan(label.right));
    expect(body.top, label.top);
  });

  testWidgets('definition rows stack on a phone without overflowing', (
    tester,
  ) async {
    await _open(tester, const Size(390, 1600));
    final label = tester.getRect(find.text(_termLabel));
    final body = tester.getRect(find.text(_termBody));
    expect(body.top, greaterThanOrEqualTo(label.bottom));
    expect(body.left, moreOrLessEquals(label.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('notes carry an icon that matches their tone', (tester) async {
    await _open(tester, const Size(900, 1600));
    expect(find.byIcon(LucideIcons.info), findsWidgets);
    expect(find.byIcon(LucideIcons.triangleAlert), findsWidgets);
  });
}
