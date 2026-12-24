import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/app_strings.dart';
import 'core/chain_home_status.dart';
import 'core/connection_presentation.dart';
import 'core/gate_theme.dart';
import 'models/app_models.dart';
import 'screens/onboarding_screen.dart';
import 'screens/shell_screen.dart';
import 'services/engine_client.dart';
import 'services/engine_client_factory.dart';
import 'services/gui_startup_observation.dart';
import 'services/platform_shell_bridge.dart';
import 'services/update_downloader.dart';
import 'state/app_controller.dart';
import 'state/window_frame.dart';
import 'widgets/controller_selector.dart';
import 'widgets/setup_handoff.dart';
import 'widgets/tv_input_scope.dart';
import 'widgets/window_titlebar.dart';

typedef _BootstrapView = ({
  bool initialized,
  bool onboardingComplete,
  ThemePreference theme,
  LocalePreference locale,
  String catalogId,
  bool onboardingBusy,
  String? onboardingError,
  String? startupError,
  bool uiVisible,
});

class GateBootstrap extends StatefulWidget {
  const GateBootstrap({
    super.key,
    this.engine,
    this.updateDownloader,
    this.builder,
  });

  final EngineClient? engine;
  final UpdateDownloader? updateDownloader;
  final TransitionBuilder? builder;

  @override
  State<GateBootstrap> createState() => _GateBootstrapState();
}

class _GateBootstrapState extends State<GateBootstrap>
    with WidgetsBindingObserver {
  late final AppController controller;
  late final PlatformShellBridge shellBridge;

  @override
  void initState() {
    super.initState();
    controller = AppController(
      widget.engine ?? createDefaultEngineClient(),
      updateDownloader: widget.updateDownloader,
    );
    controller.noteSystemLocale(
      WidgetsBinding.instance.platformDispatcher.locale,
    );
    if (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      // The native visibility query also covers an initially hidden --background
      // launch, before Flutter has received any window lifecycle transition.
      controller.setUiVisible(false);
    }
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null) didChangeAppLifecycleState(lifecycle);
    shellBridge = PlatformShellBridge(controller);
    if (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        GuiStartupObservation.instance.mark(2);
        controller.initialize();
      });
    } else {
      controller.initialize();
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    controller.noteSystemLocale(
      locales?.firstOrNull ?? WidgetsBinding.instance.platformDispatcher.locale,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Desktop tray sessions keep observing while their window is hidden.
    if (defaultTargetPlatform != TargetPlatform.android) return;
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        controller.setObservationVisible(false);
      case AppLifecycleState.resumed:
        controller.setObservationVisible(true);
      case AppLifecycleState.inactive:
        // Focus loss (including permission dialogs) can leave the UI visible.
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    shellBridge.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TvInputHost(
      child: ControllerSelector<_BootstrapView>(
        controller: controller,
        observeWhenHidden: true,
        selector: (controller) => (
          initialized: controller.initialized,
          startupError: controller.startupError,
          onboardingComplete: controller.onboardingComplete,
          theme: controller.themePreference,
          locale: controller.localePreference,
          catalogId: controller.strings.catalogId,
          onboardingBusy: controller.onboardingComplete
              ? false
              : controller.busy,
          onboardingError: controller.onboardingComplete
              ? null
              : controller.lastError,
          uiVisible: controller.uiVisible,
        ),
        builder: (context, view) {
          final themeMode = switch (view.theme) {
            ThemePreference.system => ThemeMode.system,
            ThemePreference.light => ThemeMode.light,
            ThemePreference.dark => ThemeMode.dark,
          };
          final locale = view.locale == LocalePreference.system
              ? null
              : AppStrings(view.locale).locale;
          return MaterialApp(
            title: 'GateRoute',
            debugShowCheckedModeBanner: false,
            theme: GateTheme.light(),
            darkTheme: GateTheme.dark(),
            themeMode: themeMode,
            locale: locale,
            localeListResolutionCallback: (locales, _) => AppStrings(
              view.locale,
              systemLocale: locales?.firstOrNull,
            ).locale,
            supportedLocales: const <Locale>[
              Locale('en'),
              Locale('zh', 'CN'),
              Locale('zh', 'HK'),
              Locale('zh', 'TW'),
              Locale('ja'),
              Locale('ko'),
              Locale('es'),
              Locale('pt', 'BR'),
              Locale('fr'),
              Locale('nl'),
              Locale('tr'),
              Locale('ru'),
              Locale('fa'),
              Locale('ar'),
              Locale('de'),
              Locale('id'),
              Locale('it'),
              Locale('pl'),
              Locale('th'),
              Locale('uk'),
              Locale('vi'),
            ],
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) {
              final content = WindowFrame.instance.enabled
                  ? _WindowChrome(
                      controller: controller,
                      child: child ?? const SizedBox.shrink(),
                    )
                  : child ?? const SizedBox.shrink();
              return TickerMode(
                enabled: view.uiVisible,
                child: widget.builder?.call(context, content) ?? content,
              );
            },
            home: !view.initialized
                ? _LoadingScreen(
                    controller: controller,
                    error: view.startupError,
                  )
                : SetupHandoff(
                    complete: view.onboardingComplete,
                    setup: (exit) =>
                        OnboardingScreen(controller: controller, exit: exit),
                    shell: ShellScreen(controller: controller),
                  ),
          );
        },
      ),
    );
  }
}

typedef ChromeView = ({
  ConnectionPhase phase,
  LocalePreference locale,
  bool chainEnabled,
  String chainStage,
  String gateStage,
  bool chainProfile,
  bool gateServer,
});

/// The connection ring's presentation, with the chain status replacing it when
/// the Home card follows a chain. The caption lamp mirrors that ring.
@visibleForTesting
ConnectionPresentation windowChromePresentation(ChromeView view) {
  final ConnectionPresentation connection =
      ConnectionPresentation.of(view.phase);
  final ChainHomeStatus chain = ChainHomeStatus.of(
    phase: view.phase,
    chainEnabled: view.chainEnabled,
    chainStage: view.chainStage,
    gateStage: view.gateStage,
    hasCurrentProfile: view.chainProfile,
    hasGateServer: view.gateServer,
  );
  return chain.drivesHome ? chain.presentation(connection) : connection;
}

/// Wraps every route in the Flutter-drawn desktop caption.
class _WindowChrome extends StatelessWidget {
  const _WindowChrome({required this.controller, required this.child});

  final AppController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ControllerSelector<ChromeView>(
      controller: controller,
      selector: (controller) => (
        phase: controller.snapshot.phase,
        locale: controller.localePreference,
        chainEnabled: controller.activeProfile.chainEnabled,
        chainStage: controller.snapshot.chainExit.stage,
        gateStage: controller.snapshot.vpnGate.stage,
        chainProfile: controller.snapshot.chainExit.currentProfile != null,
        gateServer: controller.snapshot.vpnGate.server != null,
      ),
      builder: (context, view) => WindowFrameScaffold(
        strings: controller.strings,
        phase: view.phase,
        presentation: windowChromePresentation(view),
        child: child,
      ),
    );
  }
}

class _LoadingScreen extends StatefulWidget {
  const _LoadingScreen({required this.controller, this.error});
  final AppController controller;
  final String? error;

  @override
  State<_LoadingScreen> createState() => _LoadingScreenState();
}

class _LoadingScreenState extends State<_LoadingScreen> {
  static const _hintAfter = Duration(seconds: 20);
  Timer? _hint;
  bool _showHint = false;

  @override
  void initState() {
    super.initState();
    if (widget.error != null) return;
    _hint = Timer(_hintAfter, () {
      if (!mounted) return;
      setState(() => _showHint = true);
    });
  }

  @override
  void didUpdateWidget(_LoadingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.error != null) {
      _hint?.cancel();
      _hint = null;
      _showHint = false;
    }
  }

  @override
  void dispose() {
    _hint?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final error = widget.error;
    return Scaffold(
      body: Center(
        child: error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: controller.initialize,
                      child: Text(controller.strings.get('retry')),
                    ),
                  ],
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    label: controller.strings.get('app_loading'),
                    child: const SizedBox(
                      width: 34,
                      height: 34,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                  ),
                  if (_showHint) ...[
                    const SizedBox(height: 18),
                    Text(
                      '${controller.strings.get('app_loading')} '
                      '${controller.startupStage}/7',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: controller.initialize,
                      child: Text(controller.strings.get('retry')),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
