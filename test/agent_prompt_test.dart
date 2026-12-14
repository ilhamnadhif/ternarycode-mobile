import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/models/agent_prompt.dart';
import 'package:ternarycode_mobile/models/companion_models.dart';
import 'package:ternarycode_mobile/theme/slate_theme.dart';
import 'package:ternarycode_mobile/widgets/agent_prompt_card.dart';

/// The panes the desktop sends for real screens of Claude Code, Codex and Antigravity CLI
/// (`test/fixtures/agent_panes`, made by the desktop's `agent_prompt::debug_dump::export_json`
/// from `tests/agent_screens`).
Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/agent_panes/$name.json').readAsStringSync())
        as Map<String, dynamic>;

AgentPrompt promptOf(String name) =>
    AgentPrompt.fromJson(fixture(name)['prompt'] as Map<String, dynamic>);

void main() {
  group('desktop prompt JSON', () {
    test('every fixture parses into a pane, with or without a question', () {
      final dir = Directory('test/fixtures/agent_panes');
      final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList();
      expect(files.length, greaterThanOrEqualTo(55));
      var asked = 0;
      for (final f in files) {
        final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        final pane = CompanionPane.fromJson({
          'id': 1,
          'project_id': 1,
          'project_name': 'demo',
          'label': 'Agent',
          'agent': j['agent'],
          'output': j['output'],
          'prompt': j['prompt'],
          'activity': j['activity'],
        });
        expect(pane.agent, j['agent'], reason: f.path);
        if (pane.prompt != null) {
          asked++;
          final p = pane.prompt!;
          expect(p.id, isNotEmpty, reason: f.path);
          expect(p.formId, isNotEmpty, reason: f.path);
          expect(p.options.length, greaterThanOrEqualTo(2), reason: f.path);
          expect(p.selected, inInclusiveRange(0, p.options.length - 1), reason: f.path);
          expect(pane.isUrgent, isTrue, reason: f.path);
        }
      }
      expect(asked, greaterThanOrEqualTo(30));
    });

    test('a running Codex process can be ready, working or waiting for input', () {
      CompanionPane codex(String screen, String status) => CompanionPane.fromJson({
        ...fixture('codex-$screen'),
        'status': status,
        'status_label': status,
      });
      final ready = codex('idle', 'running');
      final working = codex('working', 'active');
      final waiting = codex('perm-exec', 'running');
      final panes = [ready, working, waiting];
      expect(panes.map((p) => p.effectiveStatusLabel), ['Ready', 'Running', 'Needs input']);
      expect(CompanionSnapshot(panes: panes).runningCount, 1);
      expect(CompanionSnapshot(panes: panes).waitingCount, 1);
      expect(codex('idle', 'failed').effectiveStatus, 'failed');
      expect(CompanionPane.fromJson({'status': 'running'}).effectiveStatus, 'running');
    });

    test('kinds, roles and details from each agent', () {
      final bash = promptOf('claude-perm-bash');
      expect(bash.kind, PromptKind.permission);
      expect(bash.title, 'Bash command');
      expect(bash.detail, 'touch made_by_bash.txt');
      expect(bash.detailKind, DetailKind.command);
      expect(bash.approveOption?.index, 0);
      expect(bash.denyOption?.index, 3);
      expect(bash.summary, 'Bash command · touch made_by_bash.txt');

      final trust = promptOf('claude-trust');
      expect(trust.kind, PromptKind.trust);
      expect(trust.selected, 0);
      expect(trust.approveOption?.label, 'Yes, I trust this folder');

      final q2 = promptOf('claude-ask-q2');
      expect(q2.multi, isTrue);
      expect(q2.tickOptions.map((o) => o.label), ['Cheese', 'Ham', 'Olives']);
      expect(q2.step?.labels, ['Color', 'Toppings']);

      final codex = promptOf('codex-perm-exec');
      expect(codex.options.map((o) => o.key), ['y', 'p', 'esc']);
      expect(codex.options.last.role, OptionRole.deny);

      final agyTwo = promptOf('agy-ask2-q2-two');
      expect(agyTwo.checkedIndexes, {0, 2});
      expect(promptOf('agy-ask2-writein-typed').input, 'Medium');

      final plan = promptOf('claude-plan');
      expect(plan.kind, PromptKind.plan);
      expect(plan.detailKind, DetailKind.plan);
      expect(plan.options.map((o) => o.role), [OptionRole.allow, OptionRole.allow, OptionRole.text]);

      final working = AgentActivity.fromJson(fixture('claude-working')['activity'] as Map<String, dynamic>);
      expect(working.working, isTrue);
      expect(working.label, 'Orbiting…');
      expect(working.mode, 'auto mode');
    });

    test('slash commands per agent', () {
      expect(slashSuggestions('claude', '/mo').map((e) => e.$1), ['/model']);
      expect(slashSuggestions('codex', '/').length, agentSlashCommands['codex']!.length);
      expect(slashSuggestions('antigravity', '/c').map((e) => e.$1), ['/clear', '/compact', '/config']);
      expect(slashSuggestions('claude', 'hello'), isEmpty);
      expect(slashSuggestions('claude', '/model'), isEmpty, reason: 'typed in full');
      expect(slashSuggestions(null, '/'), isEmpty);
    });
  });

  group('AgentPromptCard', () {
    late List<PromptAnswer> sent;

    Future<void> pump(WidgetTester tester, AgentPrompt p, {String agent = 'Claude Code', bool answering = false}) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      sent = [];
      await tester.pumpWidget(MaterialApp(
        theme: SlateTheme.build(Brightness.dark),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: AgentPromptCard(
              prompt: p,
              agentLabel: agent,
              answering: answering,
              onAnswer: sent.add,
            ),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('permission: Allow, Always, No, and No with a note', (tester) async {
      final p = promptOf('claude-perm-bash');
      await pump(tester, p);
      expect(find.text('\$ touch made_by_bash.txt'), findsOneWidget, reason: 'the command, as a shell line');
      expect(find.text('Do you want to proceed?'), findsOneWidget);
      await tester.tap(find.text('Allow'));
      expect(sent.single.option, 0);

      await tester.tap(find.textContaining('Yes, and switch to auto mode'));
      expect(sent.last.option, 2);

      await tester.tap(find.text('No'));
      expect(sent.last.option, 3);
      expect(sent.last.text, isNull);

      await tester.tap(find.byTooltip('No, and say what to do instead'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'use npm instead');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.send);
      expect(sent.last.option, 3);
      expect(sent.last.text, 'use npm instead');
    });

    testWidgets('Esc cancels; an answer being sent locks the card', (tester) async {
      final p = promptOf('codex-perm-exec');
      await pump(tester, p, agent: 'Codex');
      await tester.tap(find.text('Esc'));
      expect(sent.single.cancel, isTrue);
      expect(find.text('y'), findsOneWidget, reason: "Codex's own key shows");

      await pump(tester, p, agent: 'Codex', answering: true);
      expect(find.text('Sending…'), findsOneWidget);
      await tester.tap(find.text('Allow'), warnIfMissed: false);
      expect(sent, isEmpty);
    });

    testWidgets('question: one choice, a typed answer, and chat', (tester) async {
      final p = promptOf('claude-ask-q1');
      await pump(tester, p);
      expect(find.text('Which color do you like?'), findsOneWidget);
      expect(find.text('Warm and bold, like fire or ripe tomatoes.'), findsOneWidget);
      expect(find.text('Color'), findsOneWidget, reason: 'the steps show');
      await tester.tap(find.text('Green'));
      expect(sent.single.option, 1);

      await tester.tap(find.text('Type your own answer'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Purple');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.send);
      expect(sent.last.option, 3);
      expect(sent.last.text, 'Purple');

      await tester.tap(find.text('Chat about this'));
      expect(sent.last.option, 4);
    });

    testWidgets('several choices: ticks kept here and sent together', (tester) async {
      final p = promptOf('claude-ask-q2');
      await pump(tester, p);
      await tester.tap(find.text('Cheese'));
      await tester.pump();
      await tester.tap(find.text('Olives'));
      await tester.pump();
      expect(find.text('Send 2 chosen'), findsOneWidget);
      await tester.tap(find.text('Send 2 chosen'));
      expect(sent.single.checked, [0, 2]);

      // Antigravity CLI with two ticked already: one taken off.
      final agy = promptOf('agy-ask2-q2-two');
      await pump(tester, agy, agent: 'Antigravity CLI');
      expect(find.text('Send 2 chosen'), findsOneWidget);
      await tester.tap(find.text('Olives'));
      await tester.pump();
      await tester.tap(find.text('Send 1 chosen'));
      expect(sent.single.checked, [0]);
    });

    testWidgets('plan: approve, or say what to change', (tester) async {
      final p = promptOf('claude-plan');
      await pump(tester, p);
      expect(find.text('Yes, and use auto mode'), findsOneWidget);
      await tester.tap(find.text('Yes, manually approve edits'));
      expect(sent.single.option, 1);
      await tester.tap(find.text('Tell Claude what to change'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Use Dewi');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.send);
      expect(sent.last.option, 2);
      expect(sent.last.text, 'Use Dewi');
    });

    testWidgets('trust: Yes is the main button even when the cursor is on No', (tester) async {
      final p = promptOf('claude-trust');
      await pump(tester, p);
      await tester.tap(find.text('Yes, I trust this folder'));
      expect(sent.single.option, 1);
      await tester.tap(find.text('No, exit'));
      expect(sent.last.option, 0);
    });

    testWidgets('an answer field open on the desktop is finished here', (tester) async {
      final p = promptOf('agy-ask2-writein-typed');
      await pump(tester, p, agent: 'Antigravity CLI');
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, 'Medium');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      expect(sent.single.option, 2);
      expect(sent.single.text, 'Medium');
    });

    testWidgets('menus and updates list their choices', (tester) async {
      await pump(tester, promptOf('claude-model-menu'));
      await tester.tap(find.text('Sonnet 5.5'));
      expect(sent.single.option, 3);
      await pump(tester, promptOf('codex-update'), agent: 'Codex');
      await tester.tap(find.text('Skip until next version'));
      expect(sent.single.option, 2);
    });
  });
}
