import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/gate_theme.dart';
import 'package:gate/widgets/gate_logo.dart';

void main() {
  testWidgets('logo follows explicit and system themes without changing size', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    Future<void> host(ThemeMode mode) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: GateTheme.light(),
          darkTheme: GateTheme.dark(),
          themeMode: mode,
          home: const Scaffold(body: GateLogo(size: 17)),
        ),
      );
      await tester.pumpAndSettle();
    }

    void expectAsset(String asset) {
      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as AssetImage).assetName, asset);
      expect(tester.getSize(find.byType(Image)), const Size(17, 17));
      expect(image.excludeFromSemantics, isTrue);
    }

    await host(ThemeMode.light);
    expectAsset(GateLogo.lightAsset);
    await host(ThemeMode.dark);
    expectAsset(GateLogo.darkAsset);
    await host(ThemeMode.system);
    expectAsset(GateLogo.lightAsset);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expectAsset(GateLogo.darkAsset);
  });

  testWidgets('standalone logo supplies exactly one accessible label', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: GateTheme.light(),
          home: const GateLogo(size: 40, semanticLabel: 'GateRoute'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('GateRoute'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });
}
