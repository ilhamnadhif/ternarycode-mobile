import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'models/companion_models.dart';
import 'screens/accounts_screen.dart';
import 'screens/inbox_detail_screen.dart';
import 'screens/inbox_screen.dart';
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
            systemNavigationBarColor: c.sheet,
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

  void _openSettings(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeCtx) => SettingsScreen(
          controller: controller,
          onOpenHosts: () => _openHostSwitcher(routeCtx),
          onOpenShadePreview: () {
            Navigator.of(routeCtx).push(
              MaterialPageRoute<void>(
                builder: (_) => NotificationPreviewScreen(controller: controller),
              ),
            );
          },
          onUnpaired: () => Navigator.of(routeCtx).popUntil((r) => r.isFirst),
        ),
      ),
    );
  }

  void _openInboxDetail(BuildContext context, CompanionPane pane) {
    final hostEpoch = controller.hostEpoch;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            InboxDetailScreen(controller: controller, paneId: pane.id, hostEpoch: hostEpoch),
      ),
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
        final waiting = snap.waitingCount;
        final urgent = snap.urgentInboxCount;
        final hasErr = snap.panes.any((p) => p.status == 'failed');

        final fullscreen = controller.fullscreenPaneId != null;
        final ime = MediaQuery.viewInsetsOf(context).bottom > 0;
        return PopScope(
          canPop: !fullscreen,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && fullscreen) controller.setFullscreen(null);
          },
          child: Scaffold(
            backgroundColor: c.window,
            body: SafeArea(
              bottom: fullscreen,
              child: IndexedStack(
                index: controller.tabIndex,
                children:
                    [
                          LiveScreen(
                            controller: controller,
                            onOpenHosts: () => _openHostSwitcher(context),
                            onOpenSettings: () => _openSettings(context),
                            onOpenFullscreen: (pane) => controller.setFullscreen(pane.id),
                            onOpenProjects: () => controller.setTab(2),
                            onPairAgain: () => _openQrScanner(context),
                          ),
                          InboxScreen(
                            controller: controller,
                            onOpenHosts: () => _openHostSwitcher(context),
                            onOpenSettings: () => _openSettings(context),
                            onOpenDetail: (pane) => _openInboxDetail(context, pane),
                          ),
                          ProjectsScreen(
                            key: ValueKey(controller.hostEpoch),
                            controller: controller,
                            onOpenHosts: () => _openHostSwitcher(context),
                            onOpenSettings: () => _openSettings(context),
                          ),
                          AccountsScreen(
                            controller: controller,
                            onOpenHosts: () => _openHostSwitcher(context),
                            onOpenSettings: () => _openSettings(context),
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
              ),
            ),
            bottomNavigationBar: fullscreen || ime
                ? null
                : _SlateBottomNav(
                    currentIndex: controller.tabIndex,
                    liveBadge: waiting,
                    inboxBadge: urgent,
                    inboxHasError: hasErr,
                    onSelect: (index) {
                      FocusManager.instance.primaryFocus?.unfocus();
                      controller.setTab(index);
                    },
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
    required this.inboxBadge,
    required this.inboxHasError,
    required this.onSelect,
  });

  final int currentIndex;
  final int liveBadge;
  final int inboxBadge;
  final bool inboxHasError;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: BoxDecoration(
        color: c.sheet,
        border: Border(top: BorderSide(color: c.lineSubtle)),
      ),
      padding: EdgeInsets.fromLTRB(8, 6, 8, 6 + bottomPad),
      child: Row(
        children: [
          _NavItem(
            icon: PhosphorIconsRegular.terminalWindow,
            label: 'Live',
            active: currentIndex == 0,
            badgeCount: liveBadge,
            badgeFg: c.input,
            badgeTint: c.inputTint,
            onTap: () => onSelect(0),
          ),
          _NavItem(
            icon: PhosphorIconsRegular.tray,
            label: 'Inbox',
            active: currentIndex == 1,
            badgeCount: inboxBadge,
            badgeFg: inboxHasError ? c.failed : c.input,
            badgeTint: inboxHasError ? c.failedTint : c.inputTint,
            onTap: () => onSelect(1),
          ),
          _NavItem(
            icon: PhosphorIconsRegular.squaresFour,
            label: 'Projects',
            active: currentIndex == 2,
            onTap: () => onSelect(2),
          ),
          _NavItem(
            icon: PhosphorIconsRegular.userCircle,
            label: 'Accounts',
            active: currentIndex == 3,
            onTap: () => onSelect(3),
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
    this.badgeFg,
    this.badgeTint,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final int badgeCount;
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
        label: badgeCount > 0 ? '$label, $badgeCount waiting' : label,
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
                    width: active ? 58 : 38,
                    height: 30,
                    decoration: BoxDecoration(
                      color: active ? c.accentTint : Colors.transparent,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Center(
                      child: Badge(
                        isLabelVisible: badgeCount > 0,
                        backgroundColor: Color.alphaBlend(badgeTint ?? c.inputTint, c.sheet),
                        textColor: badgeFg ?? c.input,
                        label: Text(badgeCount > 9 ? '9+' : '$badgeCount'),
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
