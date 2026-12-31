import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ternarycode_mobile/app.dart';
import 'package:ternarycode_mobile/models/companion_models.dart';
import 'package:ternarycode_mobile/services/companion_api.dart';
import 'package:ternarycode_mobile/services/native_chat.dart';
import 'package:ternarycode_mobile/services/notification_service.dart';
import 'package:ternarycode_mobile/services/storage_service.dart';
import 'package:ternarycode_mobile/state/app_controller.dart';
import 'package:ternarycode_mobile/widgets/native_workspace.dart';
import 'shots_test.dart' show loadFont;

Json revision(int version, String text) => {
  'version': version,
  'text': text,
  'local_files': 0,
};

class _Desktop extends AppController {
  _Desktop()
    : super(
        api: CompanionApi(),
        storage: InMemoryStorageService(),
        notifications: NoopNotificationService(),
      );
  void transcript(List<Json> items) {
    chat['items'] = items;
    chat['older'] = false;
    notifyListeners();
  }

  bool locked = false;
  final requests = <(String, Json)>[];
  final chat = <String, dynamic>{
    'repository': true,
    'driver': 5,
    'thread': 'thread-A',
    'draft': revision(1, ''),
    'ready': true,
    'model': 'astra',
    'model_label': 'GPT-6.3 Astra',
    'effort': 'high',
    'mode_label': 'Ask first',
    'models': [
      {
        'label': 'GPT-6.3 Astra',
        'id': 'astra',
        'efforts': ['low', 'medium', 'high', 'xhigh'],
      },
    ],
    'modes': [
      {'id': 'plan', 'label': 'Plan'},
      {'id': 'full', 'label': 'Bypass', 'bypass': true},
    ],
    'commands': [
      {'name': 'review', 'trigger_prefix': '/'},
    ],
    'agents': [
      {
        'key': 'analysis',
        'tone': 'live',
        'provider': 'codex',
        'model': 'Astra',
        'title': 'Review navigation',
        'label': 'Running',
        'activity': [
          {'label': 'Read app.dart', 'running': true},
        ],
      },
    ],
    'plan': [
      {'status': 'done', 'label': 'Map existing screens'},
      {'status': 'running', 'label': 'Review the new layout'},
    ],
    'queue': ['Check the light theme'],
    'queued': 1,
    'queue_keys': ['q1'],
    'editable_queue': [true],
    'older': true,
    'items': [
      {
        'id': 2,
        'role': 'user',
        'text':
            'Make it easier to compare successful pipelines on the same branch.',
      },
      {'id': 3, 'role': 'tool', 'text': 'Read ci.rs', 'state': 'done'},
      {
        'id': 4,
        'role': 'tool',
        'text': 'Edit ci.rs',
        'state': 'done',
        'diff': '+ commit.subject\n- branch',
      },
      {
        'id': 5,
        'role': 'assistant',
        'text':
            '## Pipeline history\nEach run now shows the **commit title**, author and short SHA.\n\n- Tap a run to inspect its jobs.\n- Search by branch, author or commit.\n\nThe new layout also works with GitLab.',
        'ms': 12300,
        'tokens': 1280,
      },
    ],
  };
  @override
  CompanionPane get selectedPane => CompanionPane.fromJson({
    'id': 81,
    'project_id': 1,
    'project_name': 'ternarycode',
    'label': 'Codex',
    'provider': 'Codex',
    'profile': 'account1',
    'status': 'active',
    'branch': 'main',
    'read_only': locked,
    'chat': chat,
  });
  @override
  CompanionSnapshot get snapshot =>
      super.snapshot.copyWith(panes: [selectedPane]);
  @override
  Future<Json> workspaceRequest(
    int epoch,
    CompanionPane? pane,
    String endpoint,
    Json body,
  ) async {
    requests.add((endpoint, body));
    if (endpoint == 'project/history') {
      return {
        'forge': 'GitLab',
        'rows': [
          if (body['view'] == 'runs') ...[
            {
              'id': 9001,
              'number': 18,
              'title': 'Fix sidebar',
              'status': 'success',
              'branch': 'main',
              'sha': 'aabbccdd',
              'author': 'Dana',
              'created': '2026-12-30T10:00:00',
            },
            for (final (n, title) in [
              'Mobile notifications',
              'Fix session switching',
              'Render Markdown tables',
              'Update dependencies',
              'Add approval tests',
              'Keep drafts in sync',
            ].indexed)
              {
                'id': 9000 - n,
                'number': 17 - n,
                'title': title,
                'status': n == 1 ? 'failed' : 'success',
                'branch': 'main',
                'sha': 'd2bc590$n',
                'author': n.isOdd ? 'Maya' : 'Dana',
                'created': '2026-12-29T1$n:33:00',
              },
          ] else if (body['view'] is Map)
            {
              'title': 'Deploy',
              'stage': 'deploy',
              'status': 'passed',
              'steps': [
                ['Bundle', 'success'],
              ],
            }
          else
            {'title': 'src/ui.rs', 'status': 'M'},
        ],
      };
    }
    if (endpoint == 'draft') {
      return {
        'draft': revision(
          body['version'] + 1,
          body['operation'] == 'edit' ? body['text'] : '',
        ),
      };
    }
    if (endpoint == 'chat/history') {
      return {
        'older': false,
        'items': [
          {'id': 1, 'role': 'note', 'text': 'Earlier note'},
          {'id': 2, 'role': 'user', 'text': 'Older duplicate'},
        ],
      };
    }
    return {'ok': true};
  }
}

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}

Future<_Desktop> _launch(
  WidgetTester tester, {
  bool locked = false,
  GlobalKey? capture,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final ctrl = _Desktop()..locked = locked;
  addTearDown(ctrl.dispose);
  await ctrl.init();
  await ctrl.enterDemoMode();
  await tester.pumpWidget(
    RepaintBoundary(
      key: capture,
      child: TernaryCodeApp(controller: ctrl, disableCameraForTests: true),
    ),
  );
  await settle(tester);
  return ctrl;
}

void main() {
  for (final remoteEdit in [false, true]) {
    test(
      'IME confirmation without a text change, remote edit $remoteEdit',
      () async {
        final d = ChatDraft(7, (_, _) async => fail('unexpected write'))
          ..receive(revision(1, ''));
        addTearDown(d.dispose);
        d.editor.value = const TextEditingValue(
          text: '中文',
          composing: TextRange(start: 0, end: 2),
          selection: TextSelection.collapsed(offset: 2),
        );
        d.changed();
        if (remoteEdit) d.receive(revision(2, '来自桌面'));
        expect(d.canSubmit, isFalse);
        expect(d.conflict, isNull);
        var notified = false;
        d.addListener(() => notified = true);
        d.editor.clearComposing();
        await Future<void>.delayed(Duration.zero);
        expect(notified, isTrue);
        expect(d.canSubmit, !remoteEdit);
        if (remoteEdit) {
          expect(d.conflict?['text'], '来自桌面');
          d.resolve(true);
          expect(d.canSubmit, isTrue);
        }
        expect(d.editor.text, '中文');
      },
    );
  }

  test(
    'revision changes are serialized and an edit cannot overtake a send',
    () async {
      final first = Completer<Json>();
      final calls = <Json>[];
      final d = ChatDraft(7, (path, body) async {
        calls.add(body);
        if (calls.length == 1) return first.future;
        return {'draft': revision(3, '')};
      })..receive(revision(1, 'start'));
      addTearDown(d.dispose);
      d.editor.text = 'local';
      final pending = d.write('edit');
      d.editor.text = 'final';
      await d.write('send');
      await d.write('send');
      first.complete({'draft': revision(2, 'local')});
      await pending;
      await Future<void>.delayed(Duration.zero);
      expect(calls.map((v) => v['operation']), ['edit', 'send']);
      expect(calls.last['version'], 2);
      expect(calls.last['text'], 'final');
      expect(d.editor.text, isEmpty);
      d.receive(revision(2, 'late'));
      expect(d.editor.text, isEmpty);
    },
  );
  test('desktop conflict needs a choice, lost send never retries', () async {
    int count = 0;
    final d = ChatDraft(1, (path, body) async {
      count++;
      throw TimeoutException('offline');
    })..receive(revision(1, 'a'));
    addTearDown(d.dispose);
    d.editor.text = 'mine';
    d.receive(revision(2, 'desktop'));
    expect(d.conflict?['text'], 'desktop');
    await d.write('send');
    expect(count, 0);
    d.resolve(true);
    await d.write('send');
    expect(d.error, isNotNull);
    expect(d.editor.text, 'mine');
    expect(count, 1);
  });
  test('attachment chunk order, limits and digest verification', () async {
    final calls = <Json>[];
    final d = ChatDraft(7, (path, body) async {
      calls.add(body);
      if (path == 'upload') return {'id': 'upload1'};
      return {'draft': revision(4, '')};
    })..receive(revision(3, ''));
    addTearDown(d.dispose);
    expect(
      () => d.attach([(name: '../foo.md', bytes: Uint8List(2))]),
      throwsA(isA<CompanionApiException>()),
    );
    d.attach([(name: 'foo.png', bytes: Uint8List(40961))]);
    await d.write('send');
    expect(calls[1]['offset'], 40960);
    expect(calls[1]['id'], 'upload1');
    expect(calls.last['files'], ['upload1']);
    expect(d.files, isEmpty);
    bool corrupt = false;
    final digest = base64Encode(sha256.convert([2]).bytes);
    Future<Json> fetch(String path, Json body) async {
      if (body['offset'] == 1) expect(body['checksum'], digest);
      return {
        'name': 'a.md',
        'size': 2,
        'data': base64Encode([
          body['offset'] == 0
              ? 1
              : corrupt
              ? 9
              : 2,
        ]),
        'checksums': [digest],
      };
    }

    expect((await downloadFile(fetch, 7, 't', 9, 0)).bytes, [1, 2]);
    corrupt = true;
    await expectLater(
      downloadFile(fetch, 7, 't', 9, 0),
      throwsA(isA<CompanionApiException>()),
    );
  });
  test(
    'workspace requests keep relay path, token and UTF-8 and bound payloads',
    () async {
      final api = CompanionApi(
        httpClient: MockClient((request) async {
          expect(request.headers['authorization'], 'Bearer test');
          expect(request.url.path, '/relay/api/draft');
          return http.Response.bytes(utf8.encode('{"text":"你好 مرحبا"}'), 200);
        }),
      );
      Future<Json> send(String value) => api.workspaceRequest(
        baseUrl: 'https://example.invalid/relay/',
        token: 'test',
        endpoint: 'draft',
        body: {'text': value},
      );
      expect((await send('ok'))['text'], '你好 مرحبا');
      await expectLater(
        send('你' * 30000),
        throwsA(isA<CompanionApiException>()),
      );
    },
  );
  testWidgets(
    'native actions, read-only agent details, queue identity and history',
    (tester) async {
      final ctrl = await _launch(tester);
      expect(find.byType(NativeWorkspace), findsOneWidget);
      await tester.tap(find.text('1 running').last);
      await settle(tester);
      expect(find.text('Review navigation'), findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await settle(tester);
      await tester.ensureVisible(find.text('1 queued'));
      await tester.pump();
      await tester.tap(find.text('1 queued'));
      await settle(tester);
      await tester.tap(find.byTooltip('Remove from queue'));
      await settle(tester);
      expect(ctrl.requests.last, ('pane/81/input', ctrl.requests.last.$2));
      expect(ctrl.requests.last.$2['text'], '[0,"q1"]');
      await tester.tap(find.text('GPT-6.3 Astra · high'));
      await settle(tester);
      await tester.tap(find.text('Medium'));
      await tester.pump();
      await tester.ensureVisible(find.text('Apply'));
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await settle(tester);
      expect(ctrl.requests.last.$2['text'], '[5,"account1","astra","medium"]');
      await tester.tap(find.byTooltip('Ask first'));
      await settle(tester);
      await tester.tap(find.text('Bypass'));
      await settle(tester);
      expect(find.text('Enable bypass?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(ctrl.requests.length, 2);
      await tester.drag(find.byType(NativeWorkspace), const Offset(0, 600));
      await settle(tester);
      await tester.tap(find.text('Earlier messages'));
      await settle(tester);
      expect(ctrl.requests.last.$2['message'], 2);
      expect(find.text('Older duplicate'), findsNothing);
      await tester.enterText(find.byType(TextField).first, '/rev');
      await tester.pump();
      await tester.tap(find.text('/review'));
      await tester.pump();
      await tester.tap(find.byTooltip('Queue follow-up'));
      await settle(tester);
      expect(ctrl.requests.last.$1, 'draft');
      expect(ctrl.requests.last.$2['operation'], 'send');
      expect(ctrl.requests.last.$2['text'], '/review ');
    },
  );
  testWidgets(
    'expanded steps keep selectable targets and scrollable diffs across updates',
    (tester) async {
      final ctrl = await _launch(tester);
      const path = 'lib/screens/projects_screen.dart';
      final patch = '+ ${'0123456789' * 12}\n- old value';
      final tools = [
        {'id': 1, 'role': 'user', 'text': 'Look at the app'},
        {
          'id': 2,
          'role': 'tool',
          'text': 'Read files',
          'state': 'done',
          'target': path,
        },
        {
          'id': 3,
          'role': 'tool',
          'text': 'Review changes',
          'state': 'running',
          'diff': patch,
        },
      ];
      ctrl.transcript(tools);
      await settle(tester);
      final tile = find.byType(ExpansionTile);
      await tester.tap(tile);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.text(path), findsOneWidget);
      final diff = find.descendant(
        of: tile,
        matching: find.byType(SingleChildScrollView),
      );
      expect(diff, findsOneWidget);
      await tester.drag(diff, const Offset(-180, 0));
      await settle(tester);
      final horizontal = find.descendant(
        of: diff,
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
        ),
      );
      expect(
        tester.state<ScrollableState>(horizontal).position.pixels,
        greaterThan(0),
      );

      // A new message changes every index in the reversed list.
      tools.last['state'] = 'done';
      ctrl.transcript([
        ...tools,
        {'id': 4, 'role': 'assistant', 'text': 'Updated'},
      ]);
      await settle(tester);
      expect(find.text(path), findsOneWidget);
      expect(find.text('2 steps'), findsOneWidget);
      await tester.tap(find.text('2 steps'));
      await settle(tester);
      expect(find.text(path), findsNothing);
      await tester.tap(find.text('2 steps'));
      await settle(tester);
      expect(find.text(path), findsOneWidget);
      await tester.longPressAt(tester.getTopLeft(diff) + const Offset(80, 7));
      await settle(tester);
      expect(find.text('Copy'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(ctrl.requests, isEmpty);
    },
  );

  testWidgets(
    'short conversations start below the toolbar and keep compact insets',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.transcript([
        {'id': 1, 'role': 'user', 'text': 'Hello'},
        {'id': 2, 'role': 'assistant', 'text': 'Hello there'},
      ]);
      await settle(tester);
      final top = tester.getBottomLeft(find.byTooltip('Session details')).dy;
      final user = tester.getRect(find.text('Hello', findRichText: true).first);
      final response = tester.getRect(
        find.text('Hello there', findRichText: true).first,
      );
      expect(user.top - top, inInclusiveRange(6, 24));
      expect(user.left, greaterThan(195));
      expect(response.left, 12);
      expect(response.top - user.bottom, inInclusiveRange(8, 18));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'long transcripts stay lazy and retain expanded steps after scrolling',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.transcript([
        for (var i = 1; i <= 180; i++)
          {'id': i, 'role': 'assistant', 'text': 'Earlier message $i'},
        {
          'id': 181,
          'role': 'tool',
          'state': 'done',
          'target': 'latest.dart',
          'text': 'Read file',
        },
      ]);
      await settle(tester);
      expect(
        find.byType(SelectableText, skipOffstage: false).evaluate().length,
        lessThan(32),
      );
      await tester.tap(find.text('1 step'));
      await settle(tester);
      expect(find.text('latest.dart'), findsOneWidget);
      final list = tester.widget<ListView>(
        find.descendant(
          of: find.byType(NativeWorkspace),
          matching: find.byType(ListView),
        ),
      );
      list.controller!.jumpTo(2100);
      await settle(tester);
      expect(find.text('latest.dart'), findsNothing);
      await tester.tap(find.byTooltip('Latest'));
      await settle(tester);
      expect(find.text('latest.dart'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('read-only sessions cannot compose or mutate the queue', (
    tester,
  ) async {
    final ctrl = await _launch(tester, locked: true);
    expect(find.text('Read-only agent'), findsOneWidget);
    expect(find.byTooltip('Attach files'), findsNothing);
    await tester.ensureVisible(find.text('1 queued'));
    await tester.pump();
    await tester.tap(find.text('1 queued'));
    await settle(tester);
    expect(find.byTooltip('Remove from queue'), findsNothing);
    expect(ctrl.requests, isEmpty);
  });
  testWidgets('compact, landscape keyboard and tablet at large type', (
    tester,
  ) async {
    await _launch(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final size in [
      const Size(320, 568),
      const Size(640, 360),
      const Size(800, 1024),
    ]) {
      tester.view.physicalSize = size;
      tester.view.viewInsets = FakeViewPadding(
        bottom: size.height < 400 ? 188 : 0,
      );
      await settle(tester);
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets(
    'Git is scoped to the current session and jobs use the pipeline id',
    (tester) async {
      final ctrl = await _launch(tester);
      await tester.tap(find.byTooltip('Git history and CI/CD'));
      await settle(tester);
      expect(ctrl.requests.last.$2, {'pane': 81, 'view': 'changes'});
      expect(find.text('src/ui.rs'), findsOneWidget);
      await tester.ensureVisible(find.text('CI/CD'));
      await tester.tap(find.text('CI/CD'));
      await settle(tester);
      expect(find.text('6 passed'), findsOneWidget);
      await tester.tap(find.text('Fix sidebar'));
      await settle(tester);
      expect(ctrl.requests.last.$2, {
        'pane': 81,
        'view': {'jobs': 9001},
      });
      await tester.tap(find.text('Deploy'));
      await settle(tester);
      expect(find.text('Bundle'), findsOneWidget);
    },
  );
  final out = Platform.environment['TC_NATIVE_SHOTS'];
  if (out != null) {
    testWidgets('native preview', (tester) async {
      final key = GlobalKey();
      await tester.runAsync(() async {
        for (final font in ['Inter', 'JetBrainsMono']) {
          await loadFont(font, [
            for (final weight in ['Regular', 'Medium', 'SemiBold'])
              'assets/fonts/$font-$weight.ttf',
          ]);
        }
        final pub =
            '${Platform.environment['HOME']}/.pub-cache/hosted/pub.dev/phosphor_flutter-2.1.0/lib/fonts';
        await loadFont('packages/phosphor_flutter/PhosphorRegular', [
          '$pub/Phosphor.ttf',
        ]);
        await loadFont('MaterialIcons', [
          '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        ]);
      });
      final ctrl = await _launch(tester, capture: key);
      Future<void> picture(String file) async {
        await settle(tester);
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$out/$file.png').writeAsBytesSync(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await picture('chat-dark');
      await tester.tap(find.text('GPT-6.3 Astra · high'));
      await picture('effort');
      await tester.tapAt(const Offset(4, 4));
      await settle(tester);
      await ctrl.updateSettings(
        ctrl.settings.copyWith(themeMode: ThemeMode.light),
      );
      await settle(tester);
      await picture('chat-light');
      await tester.tap(find.byTooltip('Git history and CI/CD'));
      await settle(tester);
      await tester.tap(find.text('CI/CD'));
      await picture('pipelines');
    });
  }
}
