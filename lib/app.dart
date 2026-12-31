import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'models/companion_models.dart';
import 'screens/live_screen.dart';
import 'screens/manual_pair_screen.dart';
import 'screens/notification_preview_screen.dart';
import 'screens/projects_screen.dart';
import 'screens/qr_scanner_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/welcome_screen.dart';
import 'state/app_controller.dart';
import 'theme/slate_theme.dart';
import 'theme/slate_tokens.dart';
import 'widgets/host_switcher_sheet.dart';

/// Root TernaryCode Mobile Flutter app wired to the Slate design system.
/// Only rebuilds [MaterialApp] and updates Android system bars when `themeMode`
/// actually changes (never on every incoming SSE terminal frame).
class TernaryCodeApp extends StatefulWidget {
  const TernaryCodeApp({super.key, required this.controller, this.disableCameraForTests = false});

  final AppController controller;
  final bool disableCameraForTests;

  @override
  State<TernaryCodeApp> createState() => _TernaryCodeAppState();
}

class _TernaryCodeAppState extends State<TernaryCodeApp> {
  late ThemeMode _themeMode;
  final _navigator = GlobalKey<NavigatorState>();
  int _lastNotification = 0;

  @override
  void initState() {
    super.initState();
    _themeMode = widget.controller.settings.themeMode;
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant TernaryCodeApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _onControllerChanged();
    }
  }

  void _onControllerChanged() {
    if (_lastNotification != widget.controller.notificationNavigation) {
      _lastNotification = widget.controller.notificationNavigation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _navigator.currentState?.popUntil((route) => route.isFirst);
      });
    }
    final nextMode = widget.controller.settings.themeMode;
    if (nextMode != _themeMode) {
      _themeMode = nextMode;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigator,
      title: 'TernaryCode',
      debugShowCheckedModeBanner: false,
      theme: SlateTheme.build(Brightness.light),
      darkTheme: SlateTheme.build(Brightness.dark),
      themeMode: _themeMode,
      builder: (context, child) {
        final c = context.slate;
        final icons = c.isDark ? Brightness.light : Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: icons,
            systemNavigationBarColor: c.chrome,
            systemNavigationBarIconBrightness: icons,
          ),
          child: Stack(
            children: [
              child!,
              Positioned(
                left: 16,
                right: 16,
                top: MediaQuery.paddingOf(context).top + 6,
                child: IgnorePointer(
                  child: ListenableBuilder(
                    listenable: widget.controller,
                    builder: (context, _) {
                      final message = widget.controller.toastMessage;
                      if (message == null) return const SizedBox.shrink();
                      return Center(
                        child: Semantics(
                          liveRegion: true,
                          child: Material(
                            elevation: 8,
                            color: c.menu,
                            borderRadius: BorderRadius.circular(14),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              child: Text(
                                message,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: SlateTypography.body(c, weight: FontWeight.w500),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
      home: _RootShell(
        controller: widget.controller,
        disableCameraForTests: widget.disableCameraForTests,
      ),
    );
  }
}

class _RootShell extends StatefulWidget {
  const _RootShell({required this.controller, required this.disableCameraForTests});

  final AppController controller;
  final bool disableCameraForTests;

  @override
  State<_RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<_RootShell> with WidgetsBindingObserver {
  AppController get controller => widget.controller;
  bool get disableCameraForTests => widget.disableCameraForTests;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    controller.onAppLifecycleChanged(state);
  }

  void _openQrScanner(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeCtx) => QrScannerScreen(
          controller: controller,
          cameraDisabled: disableCameraForTests,
          onManualFallback: () {
            Navigator.of(routeCtx).pushReplacement(
              MaterialPageRoute<void>(
                builder: (mCtx) => ManualPairScreen(
                  controller: controller,
                  onPaired: () => Navigator.of(mCtx).popUntil((r) => r.isFirst),
                ),
              ),
            );
          },
          onPaired: () => Navigator.of(routeCtx).popUntil((r) => r.isFirst),
        ),
      ),
    );
  }

  void _openManualPair(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeCtx) => ManualPairScreen(
          controller: controller,
          onPaired: () => Navigator.of(routeCtx).popUntil((r) => r.isFirst),
        ),
      ),
    );
  }

  void _openHostSwitcher(BuildContext context) {
    showHostSwitcherSheet(
      context: context,
      controller: controller,
      onPairAnother: () => _openQrScanner(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.bootstrapped) {
          return Scaffold(
            backgroundColor: c.window,
            body: Center(child: CircularProgressIndicator(strokeWidth: 2, color: c.accent)),
          );
        }

        if (!controller.isPaired) {
          return WelcomeScreen(
            onScanQr: () => _openQrScanner(context),
            onManualPair: () => _openManualPair(context),
            onTryDemo: controller.enterDemoMode,
          );
        }

        final snap = controller.snapshot;
        final urgent = snap.urgentSessionCount;
        final updateAvailable = controller.availableUpdate?.hasUpdate ?? false;
        final hasErr = snap.panes.any((p) => p.signal == ProjectSignal.failed);

        final fullscreen = controller.fullscreenPaneId != null;
        final ime = MediaQuery.viewInsetsOf(context).bottom > 0;
        final rail = !fullscreen && MediaQuery.sizeOf(context).width >= 760 &&
            MediaQuery.sizeOf(context).height >= 500;
        void navigate(int index) {
          FocusManager.instance.primaryFocus?.unfocus();
          controller.setTab(index);
        }
        return PopScope(
          canPop: !fullscreen,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && fullscreen) controller.setFullscreen(null);
          },
          child: Scaffold(
            backgroundColor: c.window,
            body: SafeArea(
              bottom: fullscreen || rail,
              child: Row(children: [
                if (rail) ...[
                  NavigationRail(
                    selectedIndex: controller.tabIndex,
                    onDestinationSelected: navigate,
                    backgroundColor: c.chrome,
                    indicatorColor: c.accentTint,
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      NavigationRailDestination(
                        icon: Badge.count(count: urgent, isLabelVisible: urgent > 0,
                          backgroundColor: hasErr ? c.failed : c.input, child: const Icon(PhosphorIconsRegular.chats)),
                        label: const Text('Live'),
                      ),
                      const NavigationRailDestination(icon: Icon(PhosphorIconsRegular.folderSimple), label: Text('Projects')),
                      NavigationRailDestination(
                        icon: Badge(
                          isLabelVisible: updateAvailable,
                          backgroundColor: c.accent,
                          child: const Icon(PhosphorIconsRegular.gearSix),
                        ),
                        label: const Text('Settings'),
                      ),
                    ],
                  ),
                  VerticalDivider(width: 1, color: c.lineSubtle),
                ],
                Expanded(child: IndexedStack(
                index: controller.tabIndex,
                children:
                    [
                          LiveScreen(
                            controller: controller,
                            onOpenHosts: () => _openHostSwitcher(context),
                            onOpenFullscreen: (pane) => controller.setFullscreen(pane.id),
                            onOpenProjects: () => controller.setTab(1),
                            onPairAgain: () => _openQrScanner(context),
                          ),
                          ProjectsScreen(
                            key: ValueKey(controller.hostEpoch),
                            controller: controller,
                            onOpenHosts: () => _openHostSwitcher(context),
                          ),
                          SettingsScreen(
                            key: ValueKey(('settings', controller.hostEpoch)),
                            controller: controller,
                            onOpenHosts: () => _openHostSwitcher(context),
                            onOpenShadePreview: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => NotificationPreviewScreen(controller: controller),
                              ),
                            ),
                          ),
                        ].indexed
                        .map(
                          (entry) => TickerMode(
                            enabled: entry.$1 == controller.tabIndex,
                            child: ExcludeFocus(
                              excluding: entry.$1 != controller.tabIndex,
                              child: entry.$2,
                            ),
                          ),
                        )
                        .toList(),
              )),
              ]),
            ),
            bottomNavigationBar: fullscreen || ime || rail
                ? null
                : _SlateBottomNav(
                    currentIndex: controller.tabIndex,
                    liveBadge: urgent,
                    liveHasError: hasErr,
                    updateAvailable: updateAvailable,
                    onSelect: navigate,
                  ),
          ),
        );
      },
    );
  }
}

class _SlateBottomNav extends StatelessWidget {
  const _SlateBottomNav({
    required this.currentIndex,
    required this.liveBadge,
    required this.liveHasError,
    required this.updateAvailable,
    required this.onSelect,
  });

  final int currentIndex;
  final int liveBadge;
  final bool liveHasError;
  final bool updateAvailable;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: BoxDecoration(
        color: c.chrome,
        border: Border(top: BorderSide(color: c.lineSubtle)),
      ),
      padding: EdgeInsets.fromLTRB(8, 0, 8, 5 + bottomPad),
      child: Row(
        children: [
          _NavItem(
            icon: PhosphorIconsRegular.chats,
            label: 'Live',
            active: currentIndex == 0,
            badgeCount: liveBadge,
            badgeFg: liveHasError ? c.failed : c.input,
            badgeTint: liveHasError ? c.failedTint : c.inputTint,
            onTap: () => onSelect(0),
          ),
          _NavItem(
            icon: PhosphorIconsRegular.folderSimple,
            label: 'Projects',
            active: currentIndex == 1,
            onTap: () => onSelect(1),
          ),
          _NavItem(
            icon: PhosphorIconsRegular.gearSix,
            label: 'Settings',
            updateAvailable: updateAvailable,
            active: currentIndex == 2,
            onTap: () => onSelect(2),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.badgeCount = 0,
    this.updateAvailable = false,
    this.badgeFg,
    this.badgeTint,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final int badgeCount;
  final bool updateAvailable;
  final Color? badgeFg;
  final Color? badgeTint;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final fg = active ? c.accentText : c.text3;
    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        label: updateAvailable ? '$label, update available' : badgeCount > 0 ? '$label, $badgeCount waiting' : label,
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    width: 42,
                    height: 28,
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: active ? c.accent : Colors.transparent, width: 2)),
                    ),
                    child: Center(
                      child: Badge(
                        isLabelVisible: badgeCount > 0 || updateAvailable,
                        backgroundColor: updateAvailable ? c.accent : Color.alphaBlend(badgeTint ?? c.inputTint, c.chrome),
                        textColor: badgeFg ?? c.input,
                        label: updateAvailable ? null : Text(badgeCount > 9 ? '9+' : '$badgeCount'),
                        child: Icon(icon, size: 21, color: fg),
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SlateTypography.body2(c).copyWith(
                      color: fg,
                      fontSize: 11.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
