import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/gate_theme.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/widgets/connection_ring.dart';

double _contrast(Color a, Color b) {
  final double la = a.computeLuminance();
  final double lb = b.computeLuminance();
  final double hi = la > lb ? la : lb;
  final double lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

Material _powerButtonMaterial(WidgetTester tester) {
  return tester.widget<Material>(
    find.byWidgetPredicate(
      (Widget widget) => widget is Material && widget.shape is CircleBorder,
    ),
  );
}

void main() {
  test('the light connect dial uses the switched-on switch green', () {
    final GateTokens tokens = GateTheme.light().extension<GateTokens>()!;
    final ColorScheme scheme = GateTheme.light().colorScheme;

    expect(tokens.actionFill, GateColors.toggleOn);
    expect(tokens.actionOn, GateColors.onAction);
    expect(
      tokens.actionFill.computeLuminance(),
      greaterThan(scheme.primary.computeLuminance()),
      reason: 'the dial should lift off the deeper text and focus green',
    );
    expect(_contrast(tokens.actionFill, tokens.actionOn), greaterThan(4.5));
  });

  test('the dark connect dial uses the switched-on switch green', () {
    final GateTokens tokens = GateTheme.dark().extension<GateTokens>()!;

    expect(tokens.actionFill, GateColors.toggleOn);
    expect(tokens.actionOn, GateColors.onAction);
    expect(_contrast(tokens.actionFill, tokens.actionOn), greaterThan(4.5));
  });

  test('a switched-on toggle and the connect dial share one green', () {
    for (final ThemeData theme in [GateTheme.light(), GateTheme.dark()]) {
      final GateTokens tokens = theme.extension<GateTokens>()!;
      final Color? track = theme.switchTheme.trackColor?.resolve({
        WidgetState.selected,
      });
      final Color? thumb = theme.switchTheme.thumbColor?.resolve({
        WidgetState.selected,
      });
      expect(track, tokens.actionFill);
      expect(tokens.actionFill, GateColors.toggleOn);
      expect(thumb, tokens.actionOn);
      expect(_contrast(thumb!, track!), greaterThan(3));
    }
  });

  testWidgets('the idle power button is painted with the action fill', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: GateTheme.light(),
        home: Scaffold(
          body: ConnectionRing(
            phase: ConnectionPhase.disconnected,
            busy: false,
            actionLabel: 'Connect',
            onPressed: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    final GateTokens tokens = GateTokens.of(
      tester.element(find.byType(ConnectionRing)),
    );
    expect(_powerButtonMaterial(tester).color, tokens.actionFill);
  });

  testWidgets('a live tunnel quiets the power button to the neutral surface', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: GateTheme.light(),
        home: Scaffold(
          body: ConnectionRing(
            phase: ConnectionPhase.connected,
            busy: false,
            actionLabel: 'Disconnect',
            onPressed: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    final ThemeData theme = Theme.of(
      tester.element(find.byType(ConnectionRing)),
    );
    expect(
      _powerButtonMaterial(tester).color,
      theme.colorScheme.surfaceContainerHigh,
    );
  });
}
