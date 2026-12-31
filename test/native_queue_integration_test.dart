// Opt-in. Point TC_NATIVE_QUEUE_FIXTURE at expect-companion-url's temporary
// file for a disposable desktop running scripts/e2e-native-chat.py as Codex.
// Uses no live provider. Never print pairing data in test output.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/services/companion_api.dart';
import 'package:ternarycode_mobile/services/native_chat.dart';
import 'package:ternarycode_mobile/services/notification_service.dart';
import 'package:ternarycode_mobile/services/storage_service.dart';
import 'package:ternarycode_mobile/state/app_controller.dart';

void main() {
  final fixture = Platform.environment['TC_NATIVE_QUEUE_FIXTURE'];
  test(
    'paired desktop handles queue pages, retained uploads and manual steer',
    () async {
      final info = jsonDecode(File(fixture!).readAsStringSync()) as Json;
      final ctrl = AppController(
        api: CompanionApi(),
        storage: InMemoryStorageService(),
        notifications: NoopNotificationService(),
      );
      addTearDown(ctrl.dispose);
      await ctrl.init();
      expect(
        await ctrl.pairHost(
          rawUrl: 'http://127.0.0.1:${info['port']}',
          code: info['token'],
          deviceName: 'Android queue fixture',
        ),
        isNull,
      );
      final epoch = ctrl.hostEpoch;
      final pane = ctrl.snapshot.panes.singleWhere((p) => p.chat != null);
      final thread = pane.chat!['thread'] as String;
      Future<Json> api(String endpoint, Json body) => ctrl.workspaceRequest(
        epoch,
        pane,
        endpoint,
        {'pane': pane.id, ...body},
      );
      Future<Json> queue(String operation, Json body) => api('chat/queue', {
        'thread': thread,
        'operation': operation,
        ...body,
      });
      Future<Json> until(bool Function(Json) ready) async {
        for (var i = 0; i < 80; i++) {
          final chat = ctrl.snapshot.panes
              .singleWhere((p) => p.id == pane.id)
              .chat!;
          if (ready(chat)) return chat;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        fail('Timed out waiting for the fixture to update the live chat');
      }

      final d = ChatDraft(pane.id, api)..receive(pane.chat!['draft']);
      addTearDown(d.dispose);
      Future<void> send(String text) async {
        d.editor.text = text;
        await d.write('send');
        expect(d.error, isNull, reason: 'while sending $text');
        final current = ctrl.snapshot.panes.singleWhere((p) => p.id == pane.id);
        expect(current.chat!['thread'], thread);
        expect(d.editor.text, isEmpty);
      }

      await send('wait-for-branch-stop');
      final running = await until((c) => c['steer'] == true);
      final turn = running['steer_turn'];
      final bytes = Uint8List.fromList(utf8.encode('input · 中文 · العربية'));
      d.attach([(name: 'a.txt', bytes: bytes)]);
      await send('with upload');
      await send('queued update');
      await send('reject update');
      for (int i = 3; i < 12; i++) {
        await send('row $i');
      }
      d.editor.text = 'keep this draft';
      await d.write('edit');
      final c = await until(
        (v) => v['queued'] == 12 && v['draft']['text'] == 'keep this draft',
      );
      final first = rows(c['queue_rows']);
      expect(first.length, 10);
      final last = rows((await queue('list', {'index': 10}))['rows']);
      expect(last.map((r) => r['text']), ['row 10', 'row 11']);
      Json ref(Json row) => {'index': row['index'], 'key': row['key']};
      final file = rows(first[0]['files']).single;
      expect(file['upload'], isA<String>());
      final got = await downloadFile(
        api,
        pane.id,
        thread,
        0,
        0,
        handle: file['upload'],
        queueKey: first[0]['key'],
      );
      expect(got.bytes, bytes);
      expect(
        (await queue('save', {
          ...ref(first[0]),
          'text': 'revised',
          'keep': [0],
        }))['ok'],
        true,
      );
      await expectLater(
        queue('remove', ref(first[0])),
        throwsA(isA<CompanionApiException>()),
      );
      await expectLater(
        queue('steer', {...ref(first[2]), 'turn': 'stale'}),
        throwsA(isA<CompanionApiException>()),
      );
      expect(
        (await queue('steer', {...ref(first[2]), 'turn': turn}))['ok'],
        true,
      );
      final refused = await until(
        (v) => v['queue_paused'] == true && v['steer'] == true,
      );
      expect(refused['queued'], 12);
      expect(
        (await queue('steer', {...ref(first[1]), 'turn': turn}))['ok'],
        true,
      );
      final after = await until((v) => v['queued'] == 11);
      expect(after['draft']['text'], 'keep this draft');
      expect(rows(after['queue_rows'])[0]['text'], 'revised');
      expect(
        rows(rows(after['queue_rows'])[0]['files']).single['name'],
        'a.txt',
      );
      expect(rows(after['queue_rows'])[1]['text'], 'reject update');
      await ctrl.sendQuickAction(pane.id, 'interrupt');
      final paused = await until((v) => v['resume_queue'] != null);
      final head = rows(paused['queue_rows']).first;
      expect(
        (await queue('save', {
          ...ref(head),
          'text': 'wait-for-branch-stop revised',
          'keep': [0],
        }))['ok'],
        true,
      );
      await expectLater(
        queue('resume', {'key': paused['resume_queue']}),
        throwsA(isA<CompanionApiException>()),
      );
      final updated = await until(
        (v) =>
            v['resume_queue'] != null &&
            v['resume_queue'] != paused['resume_queue'],
      );
      expect(
        (await queue('resume', {'key': updated['resume_queue']}))['ok'],
        true,
      );
      final resumed = await until(
        (v) => v['steer'] == true && v['queued'] == 10,
      );
      expect(resumed['draft']['text'], 'keep this draft');
      expect(rows(resumed['queue_rows']).first['text'], 'reject update');
      final message = rows(
        resumed['items'],
      ).lastWhere((m) => m['role'] == 'user');
      expect(message['text'], contains('wait-for-branch-stop revised'));
      expect(message['files'], contains('a.txt'));
      expect(
        (await queue('remove', ref(rows(resumed['queue_rows']).last)))['ok'],
        true,
      );
      final removed = await until((v) => v['queued'] == 9);
      expect(rows(removed['queue_rows']).last['text'], 'row 10');
      await ctrl.sendQuickAction(pane.id, 'interrupt');
    },
    skip: fixture == null
        ? 'Requires a disposable native desktop fixture'
        : false,
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
