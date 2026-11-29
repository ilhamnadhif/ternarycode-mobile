// The phone app's own code against a real TernaryCode desktop and a real agent: pairing,
// the live snapshot with what the agent asks, and `AppController.answerPrompt` for each kind
// of answer (trust, permission, one choice, several ticked, typed in, Esc, a stale answer).
// Skipped unless TC_REAL_DESKTOP (the JSON the desktop's dev step `expect-companion-url`
// writes), TC_REAL_AGENT (claude | codex | antigravity) and TC_REAL_PROJECT are set; the
// desktop's scripts start the agent in the project's pane first. Uses the agents' sign-ins.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/models/agent_prompt.dart';
import 'package:ternarycode_mobile/models/companion_models.dart';
import 'package:ternarycode_mobile/services/companion_api.dart';
import 'package:ternarycode_mobile/services/notification_service.dart';
import 'package:ternarycode_mobile/services/storage_service.dart';
import 'package:ternarycode_mobile/state/app_controller.dart';

void main() {
  final infoPath = Platform.environment['TC_REAL_DESKTOP'];
  final agent = Platform.environment['TC_REAL_AGENT'] ?? '';
  final project = Platform.environment['TC_REAL_PROJECT'] ?? '';
  final skip = infoPath == null ? 'TC_REAL_DESKTOP not set' : null;

  test('real desktop · $agent', () async {
    final info = jsonDecode(File(infoPath!).readAsStringSync()) as Map<String, dynamic>;
    final ctrl = AppController(
      api: CompanionApi(),
      storage: InMemoryStorageService(),
      notifications: NoopNotificationService(),
      enterDelay: const Duration(milliseconds: 220),
    );
    await ctrl.init();
    final err = await ctrl.pairHost(
      rawUrl: 'http://127.0.0.1:${info['port']}',
      code: info['token'] as String,
      deviceName: 'dart-e2e',
    );
    expect(err, isNull);
    final name = project.split('/').last;

    CompanionPane? pane() => ctrl.snapshot.panes.where((p) => p.projectName == name).firstOrNull;

    Future<CompanionPane> wait(bool Function(CompanionPane p) ok, String what, {int seconds = 150}) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (DateTime.now().isBefore(end)) {
        final p = pane();
        if (p != null && ok(p)) return p;
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      final tail = pane()?.output ?? '';
      fail('$what (timed out). Screen:\n${tail.length > 1200 ? tail.substring(tail.length - 1200) : tail}');
    }

    bool idle(CompanionPane p) => p.agent == agent && p.prompt == null && !(p.activity?.working ?? false);

    Future<void> settle() async {
      String? last;
      DateTime? since;
      final end = DateTime.now().add(const Duration(seconds: 180));
      while (DateTime.now().isBefore(end)) {
        final p = pane();
        if (p != null && idle(p) && p.output == last) {
          since ??= DateTime.now();
          if (DateTime.now().difference(since) > const Duration(seconds: 2)) return;
        } else {
          since = null;
        }
        last = p?.output;
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      fail('agent did not settle');
    }

    Future<void> say(String text) async {
      await settle();
      await ctrl.sendTerminalInput(pane()!.id, text, enter: true, silent: true);
    }

    bool asks(CompanionPane p, PromptKind kind, [String has = '']) {
      final q = p.prompt;
      if (q == null || q.kind != kind) return false;
      final blob = '${q.title} ${q.question ?? ''} ${q.detail ?? ''} ${q.options.map((o) => o.label).join(' ')}'.toLowerCase();
      return blob.contains(has.toLowerCase());
    }

    int optionStarting(AgentPrompt q, String s) =>
        q.options.firstWhere((o) => o.label.toLowerCase().startsWith(s.toLowerCase())).index;

    // Trust: Approve means Yes whatever line the cursor is on.
    var p = await wait((p) => p.prompt?.kind == PromptKind.trust || idle(p), 'trust or ready');
    if (p.prompt != null) {
      final q = p.prompt!;
      expect(await ctrl.answerPrompt(p.id, q, option: q.approveOption!.index), isTrue);
      await wait((p) => idle(p), 'ready after trust');
    }

    if (agent == 'claude' || agent == 'codex' || agent == 'antigravity') {
      final cmd = agent == 'codex'
          ? 'Run this exact command, it needs network so request escalated permissions for it: curl -sI https://example.com'
          : agent == 'claude'
              ? 'Run this exact bash command and nothing else: touch dart_ok.txt'
              : 'Run this exact shell command using your command tool: curl -sI https://example.com';
      await say(cmd);
      p = await wait((p) => asks(p, PromptKind.permission), 'permission');
      final q = p.prompt!;
      // A stale answer (a question the phone held from before) is refused, not typed.
      final stale = AgentPrompt(id: 'stale-0000', kind: q.kind, title: q.title, options: q.options);
      expect(await ctrl.answerPrompt(p.id, stale, option: q.approveOption!.index), isFalse);
      expect(ctrl.toastMessage, contains('changed'));
      expect(await ctrl.answerPrompt(p.id, q, option: q.approveOption!.index), isTrue);
      if (agent == 'claude') {
        await wait((_) => File('$project/dart_ok.txt').existsSync(), 'dart_ok.txt made');
      } else {
        await wait((p) => idle(p) && p.output.contains('HTTP'), 'curl ran');
      }
      expect(ctrl.isAnswering(p.id, q.id), isFalse, reason: 'through once the question is gone');

      // Earlier output: Claude Code and Codex draw on the alternate screen (their conversation
      // file is read), Antigravity CLI has the terminal's scrollback. Codex writes its file a
      // moment after its screen.
      final what = agent == 'claude' ? 'dart_ok' : 'example.com';
      PaneHistory? h;
      for (var i = 0; i < 20; i++) {
        h = await ctrl.loadPaneHistory(p.id);
        if (h != null && h.text.contains(what)) break;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      expect(h, isNotNull);
      expect(h!.source, agent == 'antigravity' ? 'terminal' : 'transcript');
      expect(h.text, contains(what));
    }

    if (agent == 'claude') {
      await say('Use the AskUserQuestion tool now (no other tools) to ask me two questions at once. Question 1, header Color: '
          'Which color do you like? single choice with options Red, Green, Blue. Question 2, header Toppings: Which toppings? '
          'multiSelect true with options Cheese, Ham, Olives.');
      p = await wait((p) => asks(p, PromptKind.question, 'color'), 'question 1');
      expect(p.prompt!.step?.total, 2);
      await ctrl.answerPrompt(p.id, p.prompt!, option: optionStarting(p.prompt!, 'Blue'));
      p = await wait((p) => asks(p, PromptKind.question, 'topping') && p.prompt!.multi, 'question 2');
      await ctrl.answerPrompt(p.id, p.prompt!, checked: [optionStarting(p.prompt!, 'Ham')]);
      p = await wait((p) => asks(p, PromptKind.question, 'review your answers'), 'review');
      await ctrl.answerPrompt(p.id, p.prompt!, option: optionStarting(p.prompt!, 'Submit'));
      p = await wait((p) => p.output.contains('→ Blue') && p.output.contains('→ Ham'), 'answers reach Claude');
    }

    if (agent == 'antigravity') {
      await say('Use your ask_question tool once with two questions: first Which size? options Small, Large. '
          'second Which extras? allowing multiple selections, options Cheese, Ham, Olives.');
      p = await wait((p) => asks(p, PromptKind.question, 'size'), 'question 1');
      final text = p.prompt!.firstWhereRole(OptionRole.text)!;
      await ctrl.answerPrompt(p.id, p.prompt!, option: text.index, text: 'Tiny');
      p = await wait((p) => asks(p, PromptKind.question, 'extras') && p.prompt!.multi, 'question 2');
      await ctrl.answerPrompt(p.id, p.prompt!, checked: [optionStarting(p.prompt!, 'Ham'), optionStarting(p.prompt!, 'Olives')]);
      await wait((p) => p.output.contains('Tiny') && p.output.contains('Ham, Olives'), 'answers reach agy');
    }

    if (agent == 'codex') {
      await say('Run this exact command, it needs network so request escalated permissions for it: curl -sI https://example.org');
      p = await wait((p) => asks(p, PromptKind.permission, 'example.org'), 'second approval');
      await ctrl.answerPrompt(p.id, p.prompt!, cancel: true);
      await wait((p) => p.prompt == null, 'Esc closed it');
    }

    // Leave the agent.
    await ctrl.sendTerminalInput(pane()!.id, '\x03', enter: false, silent: true);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await ctrl.sendTerminalInput(pane()!.id, '\x03', enter: false, silent: true);
    ctrl.dispose();
  }, skip: skip, timeout: const Timeout(Duration(minutes: 15)));
}
