// The phone app's own code against a real TernaryCode desktop and a real agent: pairing,
// the live snapshot with what the agent asks, and `AppController.answerPrompt` for each kind
// of answer (trust, permission, one choice, several ticked, typed in, Esc, a stale answer).
// Skipped unless TC_REAL_DESKTOP (the JSON the desktop's dev step `expect-companion-url`
// writes), TC_REAL_AGENT (claude | codex | antigravity) and TC_REAL_PROJECT are set; the
// desktop's scripts start the agent in the project's pane first. Uses the agents' sign-ins.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/models/agent_prompt.dart';
import 'package:ternarycode_mobile/models/companion_models.dart';
import 'package:ternarycode_mobile/services/companion_api.dart';
import 'package:ternarycode_mobile/services/notification_service.dart';
import 'package:ternarycode_mobile/services/storage_service.dart';
import 'package:ternarycode_mobile/state/app_controller.dart';

void main() {
  // A throwaway desktop with scripts/e2e-native-chat.py and its local git fixture.
  // This opt-in test does not require a signed-in provider.
  final nativeFixture = Platform.environment['TC_NATIVE_FIXTURE'];
  if (nativeFixture != null) {
    test('paired native fixture reads Git and sends a versioned draft', () async {
      final info = jsonDecode(File(nativeFixture).readAsStringSync()) as Map<String, dynamic>;
      final ctrl = AppController(api: CompanionApi(), storage: InMemoryStorageService(),
          notifications: NoopNotificationService());
      addTearDown(ctrl.dispose);
      await ctrl.init();
      expect(await ctrl.pairHost(rawUrl: 'http://127.0.0.1:${info['port']}',
          code: info['token'] as String, deviceName: 'Flutter fixture'), isNull);
      final epoch = ctrl.hostEpoch;
      final pane = ctrl.snapshot.panes.singleWhere((p) => p.chat != null);
      expect(pane.chat?['repository'], isTrue);
      expect(pane.readOnly, isFalse);
      final data = await ctrl.workspaceRequest(epoch, pane, 'project/history',
          {'pane': pane.id, 'view': 'commits'});
      expect((data['rows'] as List).first['title'], 'init');
      final version = pane.chat!['draft']['version'];
      final draft = await ctrl.workspaceRequest(epoch, pane, 'draft', {
        'pane':pane.id,'version':version,'operation':'edit','text':'hello','files':[],
      });
      expect(draft['draft']['text'], 'hello');
      final sent = await ctrl.workspaceRequest(epoch, pane, 'draft', {
        'pane':pane.id,'version':draft['draft']['version'],'operation':'send',
        'text':'hello','files':[],
      });
      expect(sent['draft']['text'], isEmpty);
      for(var i=0;i<60;i++){
        final snapshot=ctrl.snapshot.panes.singleWhere((p)=>p.id==pane.id);
        if ((snapshot.chat!['items'] as List).any((m)=>m['text']=='Native chat reply')) return;
        await Future<void>.delayed(const Duration(milliseconds:100));
      }
      fail('No fixture response in the live snapshot');
    });
  }
  final shellInfo = Platform.environment['TC_REAL_SHELL'];
  if (shellInfo != null) {
    test('real desktop shell: pair, start a PTY, send, stream and read history', () async {
      final data = jsonDecode(File(shellInfo).readAsStringSync()) as Map<String, dynamic>;
      final ctrl = AppController(
        api: CompanionApi(),
        storage: InMemoryStorageService(),
        notifications: NoopNotificationService(),
      );
      addTearDown(ctrl.dispose);
      await ctrl.init();
      expect(
        await ctrl.pairHost(
          rawUrl: 'http://127.0.0.1:${data['port']}',
          code: data['token'] as String,
          deviceName: 'Mobile PTY test',
        ),
        isNull,
      );
      final project = ctrl.snapshot.projects.singleWhere((p) => p.name == 'mobile-scratch');
      final before = ctrl.snapshot.panes.map((p) => p.id).toSet();
      await ctrl.spawnAgent(project: project, agent: 'shell');
      Future<CompanionPane> until(bool Function(CompanionPane) ready) async {
        for (var i = 0; i < 100; i++) {
          final p = ctrl.selectedPane;
          if (p != null && p.projectId == project.id && !before.contains(p.id) && ready(p)) {
            return p;
          }
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
        fail('The isolated desktop did not stream the expected shell state.');
      }

      final pane = await until((p) => p.remoteOpened && p.agentKey == 'shell');
      expect(
        await ctrl.sendTerminalInput(
          pane.id,
          r'''printf 'START-%s\n' mobile; for i in {1..96}; do printf 'row-%s\n' "$i"; done; printf 'END-%s\n' mobile''',
        ),
        TerminalDelivery.sent,
      );
      final updated = await until((p) => p.id == pane.id && p.output.contains('END-mobile'));
      expect(updated.output.contains('START-mobile'), isFalse);
      final earlier = await ctrl.loadPaneHistory(pane.id);
      expect(earlier?.text.contains('START-mobile'), isTrue);
      expect(
        await ctrl.sendTerminalInput(pane.id, "printf 'NEXT-%s\\n' mobile"),
        TerminalDelivery.sent,
      );
      await until((p) => p.id == pane.id && p.output.contains('NEXT-mobile'));
    });
    return;
  }
  final infoPath = Platform.environment['TC_REAL_DESKTOP'];
  final agent = Platform.environment['TC_REAL_AGENT'] ?? '';
  final project = Platform.environment['TC_REAL_PROJECT'] ?? '';
  final skip = infoPath == null ? 'TC_REAL_DESKTOP not set' : null;

  test(
    'real desktop · $agent',
    () async {
      expect(agent, isIn(['claude', 'codex', 'antigravity']));
      expect(project, isNotEmpty);
      final info = jsonDecode(File(infoPath!).readAsStringSync()) as Map<String, dynamic>;
      final ctrl = AppController(
        api: CompanionApi(),
        storage: InMemoryStorageService(),
        notifications: NoopNotificationService(),
        enterDelay: const Duration(milliseconds: 220),
      );
      addTearDown(ctrl.dispose);
      await ctrl.init();
      final err = await ctrl.pairHost(
        rawUrl: 'http://127.0.0.1:${info['port']}',
        code: info['token'] as String,
        deviceName: 'dart-e2e',
      );
      expect(err, isNull);
      final name = project.split('/').last;

      CompanionPane? pane() => ctrl.snapshot.panes.where((p) => p.projectName == name).firstOrNull;

      String status() {
        final p = pane();
        return '${ctrl.phase.name}: agent=${p?.agent}, status=${p?.status}, '
            'prompt=${p?.prompt?.kind.name}, working=${p?.activity?.working}';
      }

      void checkProvider(CompanionPane? p) {
        if (p == null || p.prompt != null) return;
        final screen = p.output.toLowerCase();
        if (screen.contains('oauth token revoked') ||
            screen.contains('please run /login') ||
            screen.contains('invalid authentication credentials')) {
          fail('$agent needs a fresh login (${status()})');
        }
      }

      Future<CompanionPane> wait(
        bool Function(CompanionPane p) ok,
        String what, {
        int seconds = 150,
      }) async {
        final end = DateTime.now().add(Duration(seconds: seconds));
        while (DateTime.now().isBefore(end)) {
          final p = pane();
          checkProvider(p);
          if (p != null && ok(p)) return p;
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        fail('$what timed out (${status()})');
      }

      bool idle(CompanionPane p) =>
          p.agent == agent && p.prompt == null && !(p.activity?.working ?? false);

      Future<void> settle({bool starting = false}) async {
        DateTime? since;
        final handled = <String>{};
        String? previous;
        final end = DateTime.now().add(const Duration(seconds: 180));
        while (DateTime.now().isBefore(end)) {
          final p = pane();
          checkProvider(p);
          final prompt = p?.prompt;
          final current = status();
          if (current != previous) {
            debugPrint('Waiting for ${starting ? "startup" : "input"}: $current');
            previous = current;
          }
          if (starting &&
              p != null &&
              p.agent == agent &&
              prompt != null &&
              handled.add(prompt.id)) {
            // A fresh CLI may show an update before or after directory trust.
            // Pick the one-time Skip, never the default Update or persistent preference.
            final index = switch (prompt.kind) {
              PromptKind.update =>
                prompt.options.singleWhere((o) => o.label.trim() == 'Skip').index,
              PromptKind.trust => prompt.approveOption!.index,
              _ => fail('Unexpected startup prompt: ${prompt.kind}'),
            };
            expect(await ctrl.answerPrompt(p.id, prompt, option: index), isTrue);
          }
          // A footer clock or status animation can change even when the CLI is ready.
          if (p != null && idle(p) && p.output.trim().isNotEmpty) {
            since ??= DateTime.now();
            if (DateTime.now().difference(since) > const Duration(seconds: 2)) return;
          } else {
            since = null;
          }
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        fail('agent did not settle (${status()})');
      }

      Future<void> say(String text) async {
        await settle();
        expect(
          await ctrl.sendTerminalInput(pane()!.id, text, enter: true, silent: true),
          TerminalDelivery.sent,
        );
      }

      bool asks(CompanionPane p, PromptKind kind, [String has = '']) {
        final q = p.prompt;
        if (q == null || q.kind != kind) return false;
        final blob =
            '${q.title} ${q.question ?? ''} ${q.detail ?? ''} ${q.options.map((o) => o.label).join(' ')}'
                .toLowerCase();
        return blob.contains(has.toLowerCase());
      }

      int optionStarting(AgentPrompt q, String s) =>
          q.options.firstWhere((o) => o.label.toLowerCase().startsWith(s.toLowerCase())).index;

      await settle(starting: true);
      CompanionPane p;

      if (agent == 'claude' || agent == 'codex' || agent == 'antigravity') {
        final cmd = agent == 'codex'
            ? 'Run this exact command, it needs network so request escalated permissions for it: curl -sI https://example.com'
            : agent == 'claude'
            ? 'Run this exact bash command and nothing else: touch dart_ok.txt'
            : 'Run this exact shell command using your command tool: curl -sI https://example.com';
        await say(cmd);
        final command = agent == 'claude' ? 'touch dart_ok.txt' : 'curl -sI https://example.com';
        p = await wait((p) => asks(p, PromptKind.permission), 'permission');
        final q = p.prompt!;
        expect(q.detail?.trim(), command);
        final once = q.firstWhereRole(OptionRole.allow)!;
        // A stale answer (a question the phone held from before) is refused, not typed.
        final stale = AgentPrompt(
          id: 'stale-0000',
          kind: q.kind,
          title: q.title,
          options: q.options,
        );
        expect(await ctrl.answerPrompt(p.id, stale, option: once.index), isFalse);
        expect(ctrl.toastMessage, contains('changed'));
        expect(await ctrl.answerPrompt(p.id, q, option: once.index), isTrue);
        final okHeader = RegExp(r'HTTP/\S+ 200\b');
        if (agent == 'claude') {
          await wait((_) => File('$project/dart_ok.txt').existsSync(), 'dart_ok.txt made');
        } else if (agent == 'codex') {
          // The alternate screen can clear the command output before the next SSE frame.
          await wait(idle, 'Codex finished the permission prompt');
        } else {
          await wait((p) => idle(p) && p.output.contains(okHeader), 'curl ran');
        }
        expect(ctrl.isAnswering(p.id, q.id), isFalse, reason: 'through once the question is gone');

        // Earlier output: Claude Code and Codex draw on the alternate screen (their conversation
        // file is read), Antigravity CLI has the terminal's scrollback. Codex writes its file a
        // moment after its screen.
        final what = agent == 'claude' ? 'dart_ok' : 'example.com';
        PaneHistory? h;
        final codexResult = RegExp(r'^\s*└\s+HTTP/\S+ 200\b', multiLine: true);
        for (var i = 0; i < 40; i++) {
          h = await ctrl.loadPaneHistory(p.id);
          if (h != null &&
              h.text.contains(what) &&
              (agent != 'codex' || codexResult.hasMatch(h.text))) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        expect(h, isNotNull);
        expect(h!.source, agent == 'antigravity' ? 'terminal' : 'transcript');
        expect(
          h.text.contains(what),
          isTrue,
          reason: 'history should include the requested command',
        );
        if (agent == 'codex') {
          expect(codexResult.hasMatch(h.text), isTrue, reason: 'missing HTTP 200 in tool output');
        }
      }

      if (agent == 'claude') {
        await say(
          'Use the AskUserQuestion tool now (no other tools) to ask me two questions at once. Question 1, header Color: '
          'Which color do you like? single choice with options Red, Green, Blue. Question 2, header Toppings: Which toppings? '
          'multiSelect true with options Cheese, Ham, Olives.',
        );
        p = await wait((p) => asks(p, PromptKind.question, 'color'), 'question 1');
        expect(p.prompt!.step?.total, 2);
        await ctrl.answerPrompt(p.id, p.prompt!, option: optionStarting(p.prompt!, 'Blue'));
        p = await wait(
          (p) => asks(p, PromptKind.question, 'topping') && p.prompt!.multi,
          'question 2',
        );
        await ctrl.answerPrompt(p.id, p.prompt!, checked: [optionStarting(p.prompt!, 'Ham')]);
        p = await wait((p) => asks(p, PromptKind.question, 'review your answers'), 'review');
        await ctrl.answerPrompt(p.id, p.prompt!, option: optionStarting(p.prompt!, 'Submit'));
        p = await wait(
          (p) => p.output.contains('→ Blue') && p.output.contains('→ Ham'),
          'answers reach Claude',
        );
      }

      if (agent == 'antigravity') {
        await say(
          'Use your ask_question tool once with two questions: first Which size? options Small, Large. '
          'second Which extras? allowing multiple selections, options Cheese, Ham, Olives.',
        );
        p = await wait((p) => asks(p, PromptKind.question, 'size'), 'question 1');
        final text = p.prompt!.firstWhereRole(OptionRole.text)!;
        await ctrl.answerPrompt(p.id, p.prompt!, option: text.index, text: 'Tiny');
        p = await wait(
          (p) => asks(p, PromptKind.question, 'extras') && p.prompt!.multi,
          'question 2',
        );
        await ctrl.answerPrompt(
          p.id,
          p.prompt!,
          checked: [optionStarting(p.prompt!, 'Ham'), optionStarting(p.prompt!, 'Olives')],
        );
        await wait(
          (p) => p.output.contains('Tiny') && p.output.contains('Ham, Olives'),
          'answers reach agy',
        );
      }

      if (agent == 'codex') {
        await say(
          'Run this exact command, it needs network so request escalated permissions for it: curl -sI https://example.org',
        );
        p = await wait((p) => asks(p, PromptKind.permission, 'example.org'), 'second approval');
        expect(await ctrl.answerPrompt(p.id, p.prompt!, cancel: true), isTrue);
        await wait((p) => p.prompt == null, 'Esc closed it');
      }

      // Leave the agent.
      await ctrl.sendTerminalInput(pane()!.id, '\x03', enter: false, silent: true);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await ctrl.sendTerminalInput(pane()!.id, '\x03', enter: false, silent: true);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
