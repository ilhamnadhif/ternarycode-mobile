import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/app.dart';
import 'package:ternarycode_mobile/models/host_models.dart';
import 'package:ternarycode_mobile/services/companion_api.dart';
import 'package:ternarycode_mobile/services/notification_service.dart';
import 'package:ternarycode_mobile/services/storage_service.dart';
import 'package:ternarycode_mobile/state/app_controller.dart';
import 'package:ternarycode_mobile/widgets/terminal_view.dart';

class _InterruptedSend extends AppController {
  _InterruptedSend()
    : super(
        api: CompanionApi(),
        storage: InMemoryStorageService(),
        notifications: NoopNotificationService(),
      );

  final writes = <String>[];

  @override
  Future<TerminalDelivery> sendTerminalInput(
    int paneId,
    String text, {
    bool enter = true,
    String? toastLabel,
    bool silent = false,
  }) async {
    writes.add(text);
    return switch (writes.length) {
      1 => TerminalDelivery.notSent,
      2 => TerminalDelivery.enterUnconfirmed,
      _ => TerminalDelivery.sent,
    };
  }
}

Future<AppController> workspace(
  WidgetTester tester, {
  bool demo = true,
  AppController? controller,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final ctrl =
      controller ??
      AppController(
        api: CompanionApi(),
        storage: InMemoryStorageService(),
        notifications: NoopNotificationService(),
      );
  addTearDown(ctrl.dispose);
  await ctrl.init();
  if (demo) await ctrl.enterDemoMode();
  await tester.pumpWidget(TernaryCodeApp(controller: ctrl, disableCameraForTests: true));
  await tester.pump();
  return ctrl;
}

Future<void> transition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pump();
}

void main() {
  final composer = find.descendant(
    of: find.byType(PromptComposer),
    matching: find.byType(TextField),
  );

  testWidgets('failed send preserves text and recovery never sends the text twice', (tester) async {
    final ctrl = _InterruptedSend();
    await workspace(tester, controller: ctrl);
    ctrl.selectPane(3);
    await tester.pump();
    await tester.enterText(composer, 'keep me');
    await tester.pump();
    for (var attempt = 0; attempt < 2; attempt++) {
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(tester.widget<TextField>(composer).controller!.text, 'keep me');
    }
    await tester.tap(find.byTooltip('Send'));
    expect(ctrl.writes, ['keep me', 'keep me']);
    await tester.tap(find.text('Send Enter only'));
    await tester.pump();
    expect(ctrl.writes, ['keep me', 'keep me', '']);
    expect(tester.widget<TextField>(composer).controller!.text, isEmpty);
  });

  testWidgets('permission choices fit above the composer with Android system bars', (tester) async {
    await workspace(tester);
    tester.view.padding = const FakeViewPadding(top: 49, bottom: 48);
    await tester.pump();
    final no = find.ancestor(of: find.text('No'), matching: find.byType(InkWell)).first;
    final bounds = tester.getRect(no);
    expect(bounds.height, greaterThanOrEqualTo(48));
    expect(bounds.bottom, lessThan(tester.getTopLeft(composer).dy));
    expect(no.hitTestable(at: const Alignment(0, 0.9)), findsOneWidget);
  });

  testWidgets('task and model search switch panes without moving drafts', (tester) async {
    final ctrl = await workspace(tester);
    await tester.enterText(composer, 'draft for storefront');
    await tester.tap(find.byTooltip('Switch session'));
    await transition(tester);
    expect(find.text('Draft'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'luna');
    await tester.pump();
    await tester.tap(find.text('Add companion worktree tree'));
    await transition(tester);
    expect(ctrl.selectedPane?.id, 3);
    expect(tester.widget<TextField>(composer).controller!.text, isEmpty);
    await tester.enterText(composer, 'draft for codex');
    await tester.tap(find.byTooltip('Fullscreen terminal'));
    await tester.pump();
    expect(find.text('Earlier output'), findsOneWidget);
    expect(find.text('draft for codex'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    ctrl.selectPane(1);
    await tester.pump();
    expect(find.text('draft for storefront'), findsOneWidget);
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    expect(ctrl.selectedPane!.output, contains('draft for storefront'));
    ctrl.selectPane(3);
    await tester.pump();
    expect(find.text('draft for codex'), findsOneWidget);
    final firstHost = ctrl.activeHost!.id;
    await ctrl.switchHost(ctrl.hosts[1].id);
    ctrl.selectPane(3);
    await tester.pump();
    expect(find.text('draft for codex'), findsNothing);
    await tester.enterText(composer, 'separate draft');
    await ctrl.switchHost(firstHost);
    ctrl.selectPane(3);
    await tester.pump();
    expect(find.text('draft for codex'), findsOneWidget);
    expect(find.text('separate draft'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('fullscreen keeps native questions and never substitutes another pane', (
    tester,
  ) async {
    final ctrl = await workspace(tester);
    final original = ctrl.selectedPane!;
    await tester.tap(find.byTooltip('Fullscreen terminal'));
    await tester.pump();
    expect(find.text('Allow'), findsOneWidget);
    await ctrl.closePane(original);
    await tester.pump();
    expect(find.text('Session ended'), findsOneWidget);
    expect(composer, findsNothing);
    await tester.tap(find.text('Back to Live'));
    await tester.pump();
    expect(ctrl.selectedPane?.id, isNot(original.id));
    expect(composer, findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('search is literal, loads earlier output, and keeps the terminal draft', (
    tester,
  ) async {
    await workspace(tester);
    await tester.enterText(composer, 'not sent');
    await tester.tap(find.byTooltip('Fullscreen terminal'));
    await tester.pump();
    await tester.tap(find.byTooltip('Search output'));
    await transition(tester);
    final query = find.byType(TextField).last;
    await tester.enterText(query, r'.*');
    await tester.pump();
    expect(find.text('No matching lines'), findsOneWidget);
    await tester.enterText(query, 'EARLIER OUTPUT LINE 48');
    await tester.pump();
    await tester.tap(find.text('Search history'));
    await transition(tester);
    expect(find.byTooltip('Copy line 48'), findsOneWidget);
    await tester.tap(find.byTooltip('Close search'));
    await transition(tester);
    expect(find.text('not sent'), findsOneWidget);
  });

  testWidgets('focus a failed command without submitting its label', (tester) async {
    final ctrl = await workspace(tester);
    final failed = ctrl.snapshot.panes.firstWhere((p) => p.status == 'failed');
    ctrl.selectPane(failed.id);
    await tester.pump();
    await tester.tap(find.text('Edit command'));
    await tester.pump();
    expect(tester.widget<TextField>(composer).focusNode!.hasFocus, isTrue);
    expect(ctrl.selectedPane!.output, failed.output);
  });

  testWidgets('Live clears a stale approval when its session ends', (tester) async {
    final ctrl = await workspace(tester);
    final original = ctrl.selectedPane!;
    expect(find.text('Allow'), findsOneWidget);
    await ctrl.closePane(original);
    await transition(tester);
    expect(ctrl.selectedPane?.id, isNot(original.id));
    expect(find.text('Allow'), findsNothing);
    expect(ctrl.tabIndex, 0);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('pairing link fills editable fields; demo exits in one step', (tester) async {
    final ctrl = await workspace(tester, demo: false);
    await tester.tap(find.text('Enter address & code'));
    await transition(tester);
    await tester.enterText(
      find.byType(TextField).first,
      'https://desktop.test/r/demo/?pair=demo-1234',
    );
    await tester.pump();
    expect(find.text('https://desktop.test/r/demo'), findsOneWidget);
    expect(find.text('DEMO-1234'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview interactive demo'));
    await tester.pump();
    await tester.tap(find.text('Settings'));
    await transition(tester);
    await tester.tap(find.text('System'));
    await transition(tester);
    expect(AppSettings.decode(ctrl.settings.encode()).themeMode, ThemeMode.system);
    await tester.scrollUntilVisible(find.text('Exit demo').hitTestable(), 140);
    await tester.tap(find.text('Exit demo'));
    await transition(tester);
    expect(find.text('Pair with TernaryCode'), findsOneWidget);
    expect(ctrl.hosts, isEmpty);
  });

  testWidgets('Supported native provider in agent picker opens the requested project', (tester) async {
    final ctrl = await workspace(tester);
    await tester.tap(find.byTooltip('New or resume agent'));
    await transition(tester);
    expect(find.text('Devin CLI'), findsNothing);
    await tester.tap(find.text('Antigravity'));
    await tester.pump();
    await tester.ensureVisible(find.text('New Antigravity session'));
    await tester.tap(find.text('New Antigravity session'));
    await transition(tester);
    expect(ctrl.selectedPane?.agentKey, 'antigravity');
    expect(ctrl.selectedPane?.projectName, 'storefront');
    await tester.pump(const Duration(seconds: 3));
  });

  for (final size in [const Size(320, 568), const Size(800, 1024)]) {
    testWidgets('Settings keeps quotas and preferences in one tab at $size', (tester) async {
      final ctrl = await workspace(tester);
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await transition(tester);
      expect(find.text('Accounts'), findsNothing);
      expect(find.byTooltip('Settings'), findsNothing);
      await tester.tap(find.text('Settings'));
      await transition(tester);
      expect(ctrl.tabIndex, 2);
      expect(find.text('FAILOVER ORDER'), findsNothing);
      await tester.tap(find.text('Accounts'));
      await transition(tester);
      expect(find.text('FAILOVER ORDER'), findsOneWidget);
      expect(find.text('claude1'), findsOneWidget);
      expect(Navigator.of(tester.element(find.byTooltip('Close accounts'))).canPop(), isTrue);
      await tester.tap(find.byTooltip('Close accounts'));
      await transition(tester);
      final requests = find.text('Agent requests');
      await tester.scrollUntilVisible(requests.hitTestable(), 120);
      final initial = ctrl.settings.notifInput;
      await tester.tap(requests);
      await transition(tester);
      expect(ctrl.settings.notifInput, !initial);
      await tester.tap(find.text('Live'));
      await transition(tester);
      expect(ctrl.tabIndex, 0);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(320, 568), const Size(640, 360), const Size(800, 1024)]) {
    testWidgets('responsive tabs, multiline keyboard and questions at $size', (tester) async {
      final ctrl = await workspace(tester);
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pump();
      for (final index in [1, 2, 0]) {
        ctrl.setTab(index);
        await tester.pump();
      }
      final keyboard = size.height < 400 ? 188.0 : 260.0;
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      for (final p in ctrl.snapshot.panes) {
        ctrl.selectPane(p.id);
        await tester.pump();
        await tester.enterText(composer, 'One\nTwo\nThree\nFour\nFive');
        await tester.pump();
        expect(tester.getBottomRight(composer).dy, lessThanOrEqualTo(size.height - keyboard));
        expect(find.byTooltip('Send').hitTestable(), findsOneWidget);
      }
    });
  }
}
