// Pictures of the prompt cards with the app's real fonts, for a person to look at:
//   TC_SHOTS=/some/dir flutter test test/shots_test.dart
// Without TC_SHOTS nothing is drawn (CI).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/app.dart';
import 'package:ternarycode_mobile/models/agent_prompt.dart';
import 'package:ternarycode_mobile/services/companion_api.dart';
import 'package:ternarycode_mobile/services/notification_service.dart';
import 'package:ternarycode_mobile/services/storage_service.dart';
import 'package:ternarycode_mobile/state/app_controller.dart';
import 'package:ternarycode_mobile/theme/slate_theme.dart';
import 'package:ternarycode_mobile/widgets/agent_prompt_card.dart';

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer)));
  }
  await loader.load();
}

void main() {
  final out = Platform.environment['TC_SHOTS'];

  testWidgets('prompt card pictures', (tester) async {
    if (out == null) return;
    final pub = '${Platform.environment['HOME']}/.pub-cache/hosted/pub.dev/phosphor_flutter-2.1.0/lib/fonts';
    await tester.runAsync(() async {
      await loadFont('Inter', ['assets/fonts/Inter-Regular.ttf', 'assets/fonts/Inter-Medium.ttf', 'assets/fonts/Inter-SemiBold.ttf']);
      await loadFont('JetBrainsMono', ['assets/fonts/JetBrainsMono-Regular.ttf', 'assets/fonts/JetBrainsMono-Medium.ttf', 'assets/fonts/JetBrainsMono-SemiBold.ttf']);
      await loadFont('packages/phosphor_flutter/PhosphorRegular', ['$pub/Phosphor.ttf']);
      await loadFont('packages/phosphor_flutter/PhosphorFill', ['$pub/Phosphor-Fill.ttf']);
      await loadFont('packages/phosphor_flutter/PhosphorBold', ['$pub/Phosphor-Bold.ttf']);
    });
    final shots = <String, (String, String)>{
      'claude-perm-bash': ('Claude Code', 'claude-perm-bash'),
      'claude-perm-edit': ('Claude Code', 'claude-perm-edit'),
      'claude-ask-q1': ('Claude Code', 'claude-ask-q1'),
      'claude-ask-q2': ('Claude Code', 'claude-ask-q2'),
      'claude-ask-review': ('Claude Code', 'claude-ask-review'),
      'claude-plan': ('Claude Code', 'claude-plan'),
      'claude-trust': ('Claude Code', 'claude-trust'),
      'claude-model-menu': ('Claude Code', 'claude-model-menu'),
      'codex-perm-exec': ('Codex', 'codex-perm-exec'),
      'codex-perm-patch': ('Codex', 'codex-perm-patch'),
      'codex-perm-long': ('Codex', 'codex-perm-long'),
      'codex-update': ('Codex', 'codex-update'),
      'agy-perm-exec': ('Antigravity CLI', 'agy-perm-exec'),
      'agy-ask2-q1': ('Antigravity CLI', 'agy-ask2-q1'),
      'agy-ask2-q2-two': ('Antigravity CLI', 'agy-ask2-q2-two'),
      'agy-ask2-writein-typed': ('Antigravity CLI', 'agy-ask2-writein-typed'),
    };
    for (final dark in [true, false]) {
      for (final e in shots.entries) {
        final j = jsonDecode(File('test/fixtures/agent_panes/${e.value.$2}.json').readAsStringSync()) as Map<String, dynamic>;
        final p = AgentPrompt.fromJson(j['prompt'] as Map<String, dynamic>);
        tester.view.physicalSize = const Size(390 * 2, 1600 * 2);
        tester.view.devicePixelRatio = 2.0;
        final key = GlobalKey();
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: SlateTheme.build(dark ? Brightness.dark : Brightness.light),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: RepaintBoundary(
                key: key,
                child: Builder(
                  builder: (ctx) => Container(
                    color: Theme.of(ctx).scaffoldBackgroundColor,
                    width: 390,
                    padding: const EdgeInsets.all(14),
                    child: AgentPromptCard(prompt: p, agentLabel: e.value.$1, onAnswer: (_) {}),
                  ),
                ),
              ),
            ),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();
        await tester.runAsync(() async {
          final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$out/${dark ? 'dark' : 'light'}-${e.key}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        });
      }
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('live screen pictures (demo)', (tester) async {
    if (out == null) return;
    final pub = '${Platform.environment['HOME']}/.pub-cache/hosted/pub.dev/phosphor_flutter-2.1.0/lib/fonts';
    await tester.runAsync(() async {
      await loadFont('Inter', ['assets/fonts/Inter-Regular.ttf', 'assets/fonts/Inter-Medium.ttf', 'assets/fonts/Inter-SemiBold.ttf']);
      await loadFont('JetBrainsMono', ['assets/fonts/JetBrainsMono-Regular.ttf', 'assets/fonts/JetBrainsMono-Medium.ttf', 'assets/fonts/JetBrainsMono-SemiBold.ttf']);
      await loadFont('packages/phosphor_flutter/PhosphorRegular', ['$pub/Phosphor.ttf']);
      await loadFont('packages/phosphor_flutter/PhosphorFill', ['$pub/Phosphor-Fill.ttf']);
      await loadFont('packages/phosphor_flutter/PhosphorBold', ['$pub/Phosphor-Bold.ttf']);
    });
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2.0;
    final ctrl = AppController(api: CompanionApi(), storage: InMemoryStorageService(), notifications: NoopNotificationService());
    await ctrl.init();
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: TernaryCodeApp(controller: ctrl, disableCameraForTests: true)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$out/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
    await tester.pumpAndSettle();
    await shot('welcome');
    await ctrl.enterDemoMode();
    await tester.pump();
    await shot('live-claude-permission');
    await tester.tap(find.byTooltip('Switch session'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await shot('sessions');
    await tester.tap(find.byTooltip('Close session list'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    ctrl.selectPane(3);
    await tester.pump();
    await shot('live-codex-working');
    // Scrolled past the top: the earlier output, read in place.
    await tester.tap(find.text('Earlier output'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    final term = find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.vertical).first;
    await tester.drag(term, const Offset(0, 300));
    await tester.pump(const Duration(milliseconds: 300));
    await shot('live-codex-history');
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      await ctrl.updateSettings(ctrl.settings.copyWith(themeMode: mode));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      for (final entry in ['Live', 'Inbox', 'Projects', 'Accounts'].indexed) {
        ctrl.setTab(entry.$1);
        await tester.pump();
        await shot('${mode.name}-${entry.$2}');
      }
    }
    ctrl.dispose();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
