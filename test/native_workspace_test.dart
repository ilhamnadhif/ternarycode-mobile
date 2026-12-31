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

  void previewData() {
    chat['provider_picker'] = true;
    chat['model_label'] = 'GPT-6.3-Astra';
    chat['effort'] = 'xhigh';
    chat['models'] = [
      {
        'id': 'astra',
        'label': 'GPT-6.3-Astra',
        'efforts': [
          'low',
          'medium',
          'high',
          'xhigh',
          'max',
          'ultra',
          'persistent',
        ],
      },
      {
        'id': 'sol',
        'label': 'GPT-6.2-Sol',
        'efforts': ['low', 'medium', 'high'],
      },
      {'id': 'terra', 'label': 'GPT-6.1-Terra', 'efforts': <String>[]},
      {
        'id': 'luna',
        'label': 'GPT-6-Luna',
        'efforts': ['low', 'medium'],
      },
    ];
    chat['agents'] = [
      for (int i = 0; i < 7; i++)
        {
          'key': 'worker-${100 + i}',
          'provider': i == 3 ? 'claude' : 'codex',
          'native': i == 3,
          'tone': 'done',
          'label': 'Completed',
          'title': [
            'Test sign-in',
            'Review deployment',
            'Compare branches',
            'Inspect caching',
            'Audit API responses',
            'Test mobile layout',
            'Verify pipeline filters',
          ][i],
          'seconds': 97 + i * 12,
          'tokens': 16720,
          'model': i == 3 ? 'Sonnet' : 'GPT-6.3-Astra',
          'workspace': i == 3 ? 'Subagent' : 'Shared',
          'brief':
              'Check how the pipeline list handles several runs on the same branch.',
          'activity': [
            {'label': 'Read lib/ci/pipeline.dart'},
            {'label': 'Run filter tests'},
          ],
          'report':
              'All **12 checks** passed. The branch filter now matches the commit title and short SHA.\n\n'
              '## Coverage\n- Multiple runs on one branch\n- Long commit titles\n- GitHub and GitLab responses',
        },
      {
        'key': 'workflow',
        'title': 'Review pipeline history',
        'provider': 'claude',
        'workflow': true,
        'kind': 'Workflow',
        'tone': 'live',
        'label': 'Running',
        'seconds': 86,
        'activity': [
          {'label': 'Reading workflow results', 'running': true},
        ],
      },
      {
        'key': 'nested',
        'parent_key': 'workflow',
        'title': 'Check GitLab jobs',
        'provider': 'claude',
        'kind': 'Subagent',
        'tone': 'waiting',
        'label': 'Waiting',
        'question': 'Should I include retried jobs?',
      },
      ...rows(chat['agents']),
    ];
    notifyListeners();
  }

  void notifyForTest() => notifyListeners();
  List<CompanionProfile>? testProfiles;
  bool rejectSave = false;
  bool locked = false;
  bool running = false;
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
    'mode': 'on-request',
    'context': {
      'used': 48000,
      'window': 200000,
      'total': 642313,
      'input': 610000,
      'output': 32313,
      'cached': 526000,
      'protocol': 'App Server',
    },
    'models': [
      {
        'label': 'GPT-6.3 Astra',
        'id': 'astra',
        'efforts': ['low', 'medium', 'high', 'xhigh'],
      },
    ],
    'modes': [
      {'id': 'on-request', 'label': 'Ask first'},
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
    'status': running ? 'running' : 'active',
    'branch': 'main',
    'read_only': locked,
    'chat': chat,
  });
  @override
  CompanionSnapshot get snapshot => super.snapshot.copyWith(
    panes: [selectedPane],
    profiles:
        testProfiles ??
        [
          CompanionProfile.fromJson({
            'id': 'account2',
            'provider': 'Codex',
            'signed_in': true,
            'models': [
              {'id': 'luna', 'label': 'GPT-6-Luna'},
            ],
          }),
          CompanionProfile.fromJson({
            'id': 'work',
            'provider': 'Claude Code',
            'signed_in': true,
            'models': [
              {'id': 'sonnet', 'label': 'Sonnet'},
              {'id': 'opus', 'label': 'Opus'},
            ],
          }),
        ],
  );
  @override
  Future<Json> workspaceRequest(
    int epoch,
    CompanionPane? pane,
    String endpoint,
    Json body,
  ) async {
    requests.add((endpoint, body));
    if (endpoint == 'download') {
      final photo = body['message'] == 31 || body['message'] == 32;
      final bytes = photo
          ? File('assets/brand/antigravity.png').readAsBytesSync()
          : utf8.encode('Output · 你好 · العربية');
      return {
        'name': photo
            ? 'photo.png'
            : body['message'] == 8
            ? 'a.txt'
            : 'notes.txt',
        'data': base64Encode(bytes),
        'size': bytes.length,
      };
    }
    if (endpoint == 'chat/queue' && rejectSave && body['operation'] == 'save') {
      throw const CompanionApiException(
        'Queue changed. Check the current messages and try again.',
      );
    }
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
    if (endpoint == 'chat/queue' && body['operation'] == 'list') {
      return {
        'total': chat['queued'],
        'rows': [
          for (int i = body['index']; i < chat['queued']; i++)
            {'index': i, 'key': 'row-$i', 'text': 'Pending $i', 'steer': true},
        ],
      };
    }
    if (endpoint == 'chat/queue' && body['operation'] == 'read') {
      return {'text': 'queued prompt'};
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
  testWidgets(
    'incoming files use a message handle and local links open the published output',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.transcript([
        {
          'id': 8,
          'role': 'user',
          'text': 'input',
          'files': ['a.txt', 'local.txt'],
          'uploads': {'0': 'file-handle'},
        },
        {
          'id': 9,
          'role': 'assistant',
          'text': '[Read the results](notes.txt)',
          'outputs': [
            {'url': 'notes.txt', 'name': 'notes.txt'},
          ],
        },
      ]);
      await settle(tester);
      expect(ctrl.requests, isEmpty);
      await tester.tap(find.text('local.txt'));
      await tester.pump();
      expect(ctrl.requests, isEmpty);
      await tester.tap(find.text('a.txt'));
      await settle(tester);
      expect(ctrl.requests.last.$2['id'], 'file-handle');
      expect(ctrl.requests.last.$2['message'], 8);
      expect(find.text('Output · 你好 · العربية'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await settle(tester);
      final link = find.text('Read the results', findRichText: true);
      await tester.tap(link.first);
      await settle(tester);
      expect(ctrl.requests.last.$2['message'], 9);
      expect(ctrl.requests.last.$2['index'], 0);
      expect(ctrl.requests.last.$2.containsKey('url'), isFalse);
      expect(find.byTooltip('Save file'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('image previews reuse thumbnails, originals load only on tap', (
    tester,
  ) async {
    final ctrl = await _launch(tester);
    for (final input in [true, false]) {
      ctrl.transcript([
        if (input)
          {
            'id': 31,
            'role': 'user',
            'files': ['photo.png'],
            'images': {'0': 'image-handle'},
          }
        else
          {
            'id': 32,
            'role': 'assistant',
            'text': 'Photo',
            'outputs': [
              {'url': 'photo.png', 'name': 'photo.png'},
            ],
          },
      ]);
      await settle(tester);
      ctrl.notifyForTest();
      await settle(tester);
      expect(ctrl.requests.single.$2['thumbnail'], isTrue);
      expect(ctrl.requests.single.$2['id'], input ? 'image-handle' : null);
      await tester.tap(find.text('photo.png'));
      await settle(tester);
      expect(ctrl.requests, hasLength(2));
      expect(ctrl.requests.last.$2['thumbnail'], isFalse);
      expect(ctrl.requests.last.$2['message'], input ? 31 : 32);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.byTooltip('Save file'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await settle(tester);
      ctrl.requests.clear();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'a rejected queue edit retains changes and cannot remove the next row',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.chat['queue_rows'] = [
        {
          'index': 0,
          'key': 'original',
          'text': 'queued',
          'edit': true,
          'remove': true,
          'files': [],
        },
      ];
      ctrl.transcript([]);
      await settle(tester);
      await tester.tap(find.byTooltip('1 queued'));
      await settle(tester);
      await tester.tap(find.byTooltip('Edit queued prompt'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'unsaved update');
      ctrl.rejectSave = true;
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.textContaining('Queue changed.'), findsOneWidget);
      expect(find.text('unsaved update'), findsOneWidget);
      expect(ctrl.requests.map((r) => r.$2['operation']), ['read', 'save']);
      await tester.tap(find.byTooltip('Cancel edit'));
      await settle(tester);
      expect(find.text('queued'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'steer in flight retains target through auto-save and an interrupted upload',
    () async {
      final first = Completer<Json>();
      final calls = <Json>[];
      final d = ChatDraft(22, (endpoint, body) async {
        calls.add(body);
        if (endpoint == 'upload') {
          throw const CompanionApiException('Disconnected');
        }
        if (body['operation'] == 'edit') return first.future;
        return {'draft': revision(3, '')};
      })..receive(revision(1, ''));
      addTearDown(d.dispose);
      d.editor.text = 'one';
      final save = d.write('edit');
      d.editor.value = const TextEditingValue(
        text: 'guide',
        composing: TextRange(start: 0, end: 5),
      );
      await d.write('steer', turn: 'turn-1');
      first.complete({'draft': revision(2, 'one')});
      await save;
      await Future<void>.delayed(Duration.zero);
      expect(calls.last['operation'], 'steer');
      expect(calls.last['turn'], 'turn-1');
      expect(calls.last['version'], 2);
      expect(calls.last['text'], 'guide');
      d.attach([(name: 'pic.png', bytes: Uint8List(16))]);
      await d.write('steer', turn: 'turn-2');
      expect(calls, hasLength(3));
      expect(d.error, contains('Disconnected'));
      expect(d.files, hasLength(1));
      expect(d.canSubmit, isTrue);
      expect(d.sending, isFalse);
    },
  );

  testWidgets(
    'queue row steer is bound to its turn and leaves the composer alone',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.running = true;
      ctrl.chat.addAll({
        'steer': true,
        'steer_turn': 'active-turn',
        'queue_rows': [
          {
            'index': 0,
            'key': 'original',
            'text': 'First queued prompt',
            'steer': true,
            'edit': true,
            'remove': true,
          },
        ],
      });
      ctrl.transcript([]);
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'independent');
      await settle(tester);
      await tester.tap(find.byTooltip('1 queued'));
      await settle(tester);
      await tester.tap(find.text('Steer').last);
      await settle(tester);
      expect(ctrl.requests.last.$1, 'chat/queue');
      expect(ctrl.requests.last.$2, {
        'pane': 81,
        'thread': 'thread-A',
        'operation': 'steer',
        'turn': 'active-turn',
        'index': 0,
        'key': 'original',
      });
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'independent',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'manual steer on page two points at the original queue position',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.running = true;
      ctrl.chat.addAll({
        'steer': true,
        'steer_turn': 'turn-2',
        'queued': 12,
        'queue_rows': [
          for (int i = 0; i < 10; i++)
            {'index': i, 'key': 'row-$i', 'text': 'Pending $i'},
        ],
      });
      ctrl.transcript([]);
      await settle(tester);
      await tester.tap(find.byTooltip('12 queued'));
      await settle(tester);
      await tester.tap(find.byTooltip('Next messages'));
      await settle(tester);
      expect(ctrl.requests.last.$2['index'], 10);
      expect(find.text('11–12 / 12'), findsOneWidget);
      final lastRow = find.ancestor(
        of: find.text('Pending 11'),
        matching: find.byKey(const ValueKey<dynamic>('row-11')),
      );
      await tester.tap(
        find.descendant(of: lastRow, matching: find.text('Steer')),
      );
      await settle(tester);
      expect(ctrl.requests.last.$2, {
        'pane': 81,
        'thread': 'thread-A',
        'operation': 'steer',
        'index': 11,
        'key': 'row-11',
        'turn': 'turn-2',
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'queue attachment edits keep the original position and exclude removed files',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.chat['queue_rows'] = [
        {
          'index': 0,
          'key': 'q1',
          'text': 'First queued prompt',
          'edit': true,
          'remove': true,
          'files': [
            {'name': 'a.md'},
            {'name': 'b.txt'},
          ],
        },
      ];
      ctrl.transcript([]);
      await settle(tester);
      await tester.tap(find.byTooltip('1 queued'));
      await settle(tester);
      await tester.tap(find.byTooltip('Edit queued prompt'));
      await settle(tester);
      expect(ctrl.requests.last.$2['operation'], 'read');
      await tester.tap(find.byTooltip('Remove attachment').first);
      await tester.enterText(find.byType(TextField).last, 'revised prompt');
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(ctrl.requests.last.$1, 'chat/queue');
      expect(ctrl.requests.last.$2, {
        'pane': 81,
        'thread': 'thread-A',
        'operation': 'save',
        'index': 0,
        'key': 'q1',
        'files': [],
        'keep': [1],
        'text': 'revised prompt',
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'paused queue can resume, pending items cannot be steered twice',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.chat.addAll({
        'queue_paused': true,
        'queue_rows': [
          {
            'index': 0,
            'key': 'q1',
            'text': 'first',
            'edit': false,
            'remove': false,
            'pending': true,
          },
        ],
      });
      ctrl.transcript([]);
      await settle(tester);
      await tester.tap(find.byTooltip('1 paused'));
      await settle(tester);
      expect(find.text('Waiting for confirmation…'), findsOneWidget);
      expect(find.byTooltip('Edit queued prompt'), findsNothing);
      expect(find.byTooltip('Remove from queue'), findsNothing);
      expect(find.text('Resume queue'), findsNothing);
      expect(find.text('Steer'), findsNothing);
      ctrl.chat['resume_queue'] = 'head1';
      ctrl.chat['queue_rows'][0]['pending'] = false;
      ctrl.transcript([]);
      await settle(tester);
      await tester.tap(find.text('Resume queue'));
      await settle(tester);
      expect(ctrl.requests.last.$2, {
        'pane': 81,
        'thread': 'thread-A',
        'operation': 'resume',
        'key': 'head1',
      });
    },
  );

  testWidgets(
    'composer handles empty, unsupported steer and large text on narrow devices',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.running = true;
      ctrl.chat['ready'] = false;
      ctrl.transcript([]);
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await settle(tester);
      expect(find.byTooltip('Steer current turn'), findsNothing);
      await tester.enterText(find.byType(TextField), '  \n');
      await tester.pump();
      final d = tester
          .widget<NativeWorkspace>(find.byType(NativeWorkspace))
          .draft!;
      expect(d.canSubmit, isFalse);
      ctrl.chat['steer'] = true;
      ctrl.transcript([]);
      await settle(tester);
      expect(
        find.byTooltip('Steer current turn').hitTestable(),
        findsOneWidget,
      );
      d.attach([
        (
          name: 'notes.txt',
          bytes: Uint8List.fromList(utf8.encode('Привет 世界')),
        ),
      ]);
      await tester.pump();
      expect(d.canSubmit, isTrue);
      expect(find.byTooltip('Steer current turn'), findsNothing);
      ctrl.chat.addAll({'steer_files': true, 'steer_images': false});
      ctrl.transcript([]);
      await settle(tester);
      expect(
        find.byTooltip('Steer current turn').hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.text('notes.txt'));
      await settle(tester);
      expect(find.text('Привет 世界'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'older pages prefetch once on approach and preserve the visible message',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.chat['items'] = [
        for (int i = 2; i <= 42; i++)
          {'id': i, 'role': 'user', 'text': 'Message $i'},
      ];
      ctrl.chat['older'] = true;
      ctrl.notifyForTest();
      await settle(tester);
      final list = find.descendant(
        of: find.byType(NativeWorkspace),
        matching: find.byType(ListView),
      );
      final scroll = tester.widget<ListView>(list).controller!;
      expect(ctrl.requests, isEmpty);
      scroll.jumpTo(scroll.position.maxScrollExtent - 200);
      await settle(tester);
      final before = scroll.offset;
      await tester.drag(list, const Offset(0, 55));
      await settle(tester);
      expect(ctrl.requests.where((r) => r.$1 == 'chat/history'), hasLength(1));
      expect(ctrl.requests.last.$2['message'], 2);
      expect(scroll.offset, greaterThan(before));
      expect(find.text('Older duplicate'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('11 accounts are searchable without pushing preferences down', (
    tester,
  ) async {
    final ctrl = await _launch(tester);
    ctrl.testProfiles = List.generate(
      11,
      (i) => CompanionProfile.fromJson({
        'id': 'profile-${i + 1}',
        'provider': i == 10 ? 'Claude Code' : 'Codex',
        'signed_in': true,
      }),
    );
    ctrl.notifyForTest();
    await tester.tap(find.text('Settings'));
    await settle(tester);
    final top = tester.getTopLeft(find.text('Light'));
    await tester.tap(find.text('Accounts'));
    await settle(tester);
    expect(find.text('11 / 11'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'claude');
    await tester.pump();
    expect(find.text('profile-11'), findsOneWidget);
    expect(find.text('#11'), findsOneWidget);
    expect(find.text('1 / 11'), findsOneWidget);
    await tester.tap(find.byTooltip('Close accounts'));
    await settle(tester);
    expect(tester.getTopLeft(find.text('Light')), top);
    expect(tester.takeException(), isNull);
  });

  for (final action in [
    'Send prompt',
    'Queue follow-up',
    'Steer current turn',
  ]) {
    testWidgets('$action commits the Android composing range exactly once', (
      tester,
    ) async {
      final ctrl = await _launch(tester);
      ctrl.running = action != 'Send prompt';
      ctrl.chat
        ..['steer'] = ctrl.running
        ..['ready'] = !ctrl.running
        ..['queue'] = []
        ..['queued'] = 0;
      ctrl.transcript([]);
      await settle(tester);
      final field = find.byType(TextField);
      await tester.showKeyboard(field);
      const text = 'cek ini 你好';
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: text,
          composing: TextRange(start: 8, end: text.length),
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(ctrl.requests, isEmpty, reason: 'No partial IME edits on desktop');
      final button = find.byTooltip(action).hitTestable();
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.tap(button);
      await settle(tester);
      expect(ctrl.requests, hasLength(1));
      expect(ctrl.requests.single.$2, {
        'pane': 81,
        'version': 1,
        'operation': action == 'Steer current turn' ? 'steer' : 'send',
        'text': text,
        'files': <String>[],
      });
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    });
  }

  test(
    'tapping send while composing cannot overwrite a desktop edit',
    () async {
      final d = ChatDraft(7, (_, _) async => fail('unexpected write'))
        ..receive(revision(1, ''));
      addTearDown(d.dispose);
      d.editor.value = const TextEditingValue(
        text: 'local',
        composing: TextRange(start: 0, end: 5),
      );
      d.changed();
      d.receive(revision(2, 'desktop'));
      await d.write('send');
      expect(d.conflict?['text'], 'desktop');
      expect(d.editor.text, 'local');
      expect(d.canSubmit, isFalse);
    },
  );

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
        expect(d.canSubmit, isTrue);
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
      expect(find.text('Agents').hitTestable(), findsOneWidget);
      await tester.tap(find.text('1 running').last);
      await settle(tester);
      expect(find.text('Review navigation'), findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await settle(tester);
      await tester.ensureVisible(find.byTooltip('1 queued'));
      await tester.pump();
      await tester.tap(find.byTooltip('1 queued'));
      await settle(tester);
      await tester.tap(find.byTooltip('Remove from queue'));
      await settle(tester);
      expect(ctrl.requests.last, ('pane/81/input', ctrl.requests.last.$2));
      expect(ctrl.requests.last.$2['text'], '[0,"q1"]');
      await tester.tap(find.byTooltip('Reasoning effort'));
      await settle(tester);
      await tester.tap(find.text('Medium'));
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
    await tester.ensureVisible(find.byTooltip('1 queued'));
    await tester.pump();
    await tester.tap(find.byTooltip('1 queued'));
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
  testWidgets(
    'desktop composer shows a separate context meter, work mode and provider picker',
    (tester) async {
      final ctrl = await _launch(tester);
      expect(
        tester.getCenter(find.byTooltip('Context usage')).dx,
        greaterThan(325),
      );
      await tester.tap(find.byTooltip('Context usage'));
      await settle(tester);
      expect(find.text('24% used'), findsOneWidget);
      expect(find.text('48,000 / 200,000'), findsOneWidget);
      expect(find.text('152,000'), findsOneWidget);
      expect(find.text('526,000'), findsOneWidget);
      expect(find.text('Session cost'), findsNothing);
      expect(find.text('642,313 tokens'), findsOneWidget);
      await tester.tapAt(const Offset(3, 3));
      await settle(tester);
      await tester.tap(find.byTooltip('Work mode'));
      await settle(tester);
      await tester.tap(find.text('Plan'));
      await settle(tester);
      expect(ctrl.requests.last.$2['text'], 'plan');
      await tester.tap(find.byTooltip('Add files or context'));
      await settle(tester);
      await tester.tap(find.text('Command'));
      await settle(tester);
      expect(find.text('/review'), findsOneWidget);
      await tester.tap(find.text('/review'));
      await settle(tester);
      expect(find.text('/review '), findsOneWidget);
    },
  );

  testWidgets(
    'model browsing is local and changing a login requires an explicit choice',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.previewData();
      await settle(tester);
      await tester.tap(find.byTooltip('Model & provider'));
      await settle(tester);
      expect(ctrl.requests, isEmpty);
      await tester.tap(find.text('OpenCode'));
      await settle(tester);
      expect(find.text('Use CLI login'), findsOneWidget);
      await tester.tap(find.text('Claude Code'));
      await settle(tester);
      expect(find.text('Sonnet'), findsOneWidget);
      expect(ctrl.requests, isEmpty);
      await tester.tap(find.text('Sonnet'));
      await settle(tester);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(ctrl.requests, isEmpty);
      await tester.tap(find.byTooltip('Model & provider'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'claude opus');
      await settle(tester);
      expect(find.text('Sonnet'), findsNothing);
      await tester.tap(find.text('Opus'));
      await settle(tester);
      await tester.tap(find.text('Switch'));
      await settle(tester);
      expect(ctrl.requests.last.$1, 'chat/providers');
      expect(ctrl.requests.last.$2['select'], {
        'provider': 'claude',
        'profile': 'work',
        'model': 'opus',
        'version': 1,
      });
    },
  );

  testWidgets('a narrow running chat keeps the effort name and agent status', (
    tester,
  ) async {
    final ctrl = await _launch(tester);
    ctrl.running = true;
    ctrl.chat['ready'] = false;
    ctrl.previewData();
    tester.view.physicalSize = const Size(360, 760);
    await settle(tester);
    expect(find.byTooltip('Stop turn'), findsOneWidget);
    expect(find.text('XHigh'), findsOneWidget);
    expect(find.text('24%'), findsOneWidget);
    await tester.tap(find.text('2 running'));
    await settle(tester);
    expect(find.text('Waiting'), findsOneWidget);
    expect(find.text('Running'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Close agents'));
    await settle(tester);
    await tester.tap(find.byTooltip('Model & provider'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'opencode');
    await settle(tester);
    await tester.tap(find.text('OpenCode').last);
    await settle(tester);
    await tester.tap(find.text('Use CLI login'));
    await settle(tester);
    expect(find.text('Switch'), findsNothing);
    expect(ctrl.requests, isEmpty);
  });

  testWidgets(
    'landscape keyboard leaves the editor and submit action accessible',
    (tester) async {
      await _launch(tester);
      tester.view.physicalSize = const Size(640, 360);
      tester.view.viewInsets = const FakeViewPadding(bottom: 188);
      await settle(tester);
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(find.byTooltip('Queue follow-up').hitTestable(), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding();
      await settle(tester);
      expect(find.byTooltip('Context usage').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'choosing a model on this login discards incompatible effort and keeps the draft',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.previewData();
      await settle(tester);
      await tester.tap(find.byTooltip('Model & provider'));
      await settle(tester);
      await tester.tap(find.text('account1'));
      await settle(tester);
      await tester.tap(find.text('account2'));
      await settle(tester);
      expect(find.text('GPT-6-Luna'), findsOneWidget);
      await tester.tap(find.text('account2'));
      await settle(tester);
      await tester.tap(find.text('account1'));
      await settle(tester);
      await tester.tap(find.text('GPT-6.2-Sol'));
      await settle(tester);
      expect(ctrl.requests.last.$2['text'], '[5,"account1","sol",null]');
    },
  );

  testWidgets(
    'agents stay on the same report during live reordering, search, swipe and back',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.previewData();
      await settle(tester);
      await tester.tap(find.text('2 running'));
      await settle(tester);
      expect(find.text('In progress · 3'), findsOneWidget);
      expect(find.text('History · 7'), findsOneWidget);
      await tester.tap(find.text('Review pipeline history'));
      await settle(tester);
      expect(find.text('Reading workflow results'), findsOneWidget);
      await tester.tap(find.byTooltip('Next agent'));
      await settle(tester);
      expect(find.text('Question for main agent'), findsOneWidget);
      final task = rows(
        ctrl.chat['agents'],
      ).firstWhere((t) => t['key'] == 'nested');
      task['tone'] = 'done';
      task['label'] = 'Completed';
      task['report'] = 'The new report';
      ctrl.transcript(rows(ctrl.chat['items']));
      await settle(tester);
      expect(find.text('Report'), findsOneWidget);
      await tester.drag(find.byType(PageView).last, const Offset(-320, 0));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.text('4 / 10'), findsOneWidget);
      expect(find.byTooltip('Copy report').hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('History · 8'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'caching');
      await settle(tester);
      expect(find.text('History · 1'), findsOneWidget);
      await tester.tap(find.text('Inspect caching'));
      await settle(tester);
      expect(find.text('1 / 1'), findsOneWidget);
      await tester.tap(find.byTooltip('All agents'));
      await settle(tester);
      expect(find.text('caching'), findsOneWidget);
      expect(ctrl.requests, isEmpty);
    },
  );

  testWidgets(
    'empty context, a legacy desktop and a stale picker skip unsafe updates',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.chat.remove('context');
      ctrl.transcript(rows(ctrl.chat['items']));
      await settle(tester);
      await tester.tap(find.byTooltip('Context usage'));
      await settle(tester);
      expect(
        find.text('Context size unavailable for this session.'),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(3, 3));
      await settle(tester);
      await tester.tap(find.byTooltip('Model & provider'));
      await settle(tester);
      expect(find.text('GPT-6.3 Astra').last, findsOneWidget);
      ctrl.chat['thread'] = 'other-thread';
      ctrl.transcript(rows(ctrl.chat['items']));
      await settle(tester);
      expect(find.text('Session closed'), findsOneWidget);
      expect(ctrl.requests, isEmpty);
    },
  );
  testWidgets(
    'model and agent panels fit narrow screens, large text and keyboards',
    (tester) async {
      final ctrl = await _launch(tester);
      ctrl.previewData();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(320, 568);
      await settle(tester);
      await tester.tap(find.byTooltip('Model & provider'));
      await settle(tester);
      for (final size in [
        const Size(320, 568),
        const Size(640, 360),
        const Size(800, 1024),
      ]) {
        tester.view.physicalSize = size;
        tester.view.viewInsets = const FakeViewPadding(bottom: 188);
        await settle(tester);
        expect(tester.takeException(), isNull);
      }
      tester.view.viewInsets = const FakeViewPadding();
      await tester.tapAt(const Offset(4, 4));
      await settle(tester);
      tester.view.physicalSize = const Size(320, 568);
      await settle(tester);
      await tester.tap(find.text('2 running'));
      await settle(tester);
      await tester.tap(find.text('Review navigation'));
      await settle(tester);
      expect(find.text('1 / 10'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'read-only agents, orphan rows and cycles remain searchable without duplicating entries',
    (tester) async {
      final ctrl = await _launch(tester, locked: true);
      ctrl.chat['agents'] = [
        for (final (id, parent) in [('a', 'b'), ('b', 'a'), ('c', 'missing')])
          {
            'key': id,
            'title': 'Test $id',
            'parent_key': parent,
            'provider': 'codex',
            'tone': 'quiet',
            'state': 'unconfirmed',
            'label': 'Unknown',
            'partial': true,
          },
      ];
      ctrl.transcript(rows(ctrl.chat['items']));
      await settle(tester);
      expect(find.byTooltip('Model & provider'), findsNothing);
      await tester.tap(find.text('Agents · 3'));
      await settle(tester);
      expect(find.text('History · 3'), findsOneWidget);
      for (final id in ['a', 'b', 'c']) {
        expect(find.text('Test $id'), findsOneWidget);
      }
      await tester.tap(find.text('Test a'));
      await settle(tester);
      expect(find.textContaining('Partial report'), findsOneWidget);
      expect(ctrl.requests, isEmpty);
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

      ctrl.previewData();
      await settle(tester);
      // Check the toolbar with the bundled font used on Android.
      expect(find.text('Agents').hitTestable(), findsOneWidget);
      expect(find.byTooltip('1 queued').hitTestable(), findsOneWidget);
      await picture('chat-dark');
      await tester.tap(find.byTooltip('Model & provider'));
      await picture('model-picker');
      await tester.tapAt(const Offset(4, 4));
      await settle(tester);
      await tester.tap(find.byTooltip('Context usage'));
      await picture('context');
      await tester.tapAt(const Offset(4, 4));
      await settle(tester);
      await tester.tap(find.text('2 running'));
      await picture('agents');
      await tester.tap(find.text('Verify pipeline filters'));
      await picture('agent-report');
      await tester.tap(find.byTooltip('Close agents'));
      await settle(tester);

      await tester.tap(find.byTooltip('Reasoning effort'));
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
