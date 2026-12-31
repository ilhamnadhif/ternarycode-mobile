import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/models/agent_prompt.dart';
import 'package:ternarycode_mobile/models/host_models.dart';
import 'package:ternarycode_mobile/services/companion_api.dart';
import 'package:ternarycode_mobile/services/notification_service.dart';
import 'package:ternarycode_mobile/services/interactive_prompt_parser.dart';
import 'package:ternarycode_mobile/services/storage_service.dart';
import 'package:ternarycode_mobile/state/app_controller.dart';

class _PhoneAlerts extends NoopNotificationService {
  _PhoneAlerts({this.launch});
  final NotificationTarget? launch;
  late NotificationActionHandler tap;
  int checks = 0;

  @override
  Future<void> init(NotificationActionHandler onAction) async {
    tap = onAction;
    if (launch != null) await tap(launch!, action: NotificationAction.approve);
  }

  @override
  Future<bool> authenticateBiometric(String reason) async {
    checks++;
    return false;
  }
}

/// End-to-end integration test against a real local HTTP/1.1 + SSE server
/// mirroring desktop `src/companion.rs`.
void main() {
  late HttpServer server;
  late String baseUrl;
  String expectedPairCode = 'K7M9-P2X4-Q8R2';
  String? issuedToken;
  bool tokenRevoked = false;
  bool serveHtml200 = false;
  final receivedActions = <Map<String, dynamic>>[];
  final sseSinks = <HttpResponse>[];
  int stateRequests = 0;
  Completer<void>? delayState;
  Completer<void>? delayInput;
  bool rejectEnter = false;

  late Map<String, dynamic> currentSnapshot;
  final initialSnapshot = <String, dynamic>{
    'host_os': 'Mac',
    'failover_mode': 'auto',
    'projects': [
      {
        'id': 1,
        'name': 'storefront',
        'branch': 'main',
        'worktrees': [
          {
            'id': 101,
            'name': 'feat-checkout',
            'branch': 'tc/feat-checkout',
            'merged': true,
            'status': 'idle',
            'sessions': [
              {
                'id': 'sess-wt-99',
                'title': 'Add promo code validation',
                'agent': 'codex',
                'profile': 'codex1',
                'status': 'done',
                'age': '20m ago',
                'live_pane': null,
              }
            ],
          }
        ],
        'sessions': [
          {
            'id': 'sess-99',
            'title': 'Fix checkout tax',
            'agent': 'claude',
            'profile': 'claude2',
            'status': 'done',
            'age': '1h ago',
            'live_pane': null,
          }
        ],
      }
    ],
    'panes': [
      {
        'id': 1,
        'project_id': 1,
        'project_name': 'storefront',
        'label': 'Claude Code',
        'branch': 'main',
        'provider': 'Claude Code',
        'profile': 'claude1',
        'supports_profiles': true,
        'status': 'running',
        'status_label': 'Running',
        'message': 'Building',
        'output': 'Compiling…',
        'rate_limit': null,
      }
    ],
    'profiles': [
      {
        'id': 'claude1',
        'name': 'claude1',
        'provider': 'Claude Code',
        'state': 'running',
        'signed_in': true,
        'enabled': true,
        'tokens_in': 1000,
        'tokens_out': 500,
      },
      {
        'id': 'claude2',
        'name': 'claude2',
        'provider': 'Claude Code',
        'state': 'idle',
        'signed_in': true,
        'enabled': true,
        'tokens_in': 200,
        'tokens_out': 100,
      },
    ],
    'alerts': [],
  };

  void pushSse(Map<String, dynamic> snap) {
    currentSnapshot = snap;
    final frame = utf8.encode('data: ${jsonEncode(snap)}\n\n');
    for (final res in List.of(sseSinks)) {
      try {
        res.add(frame);
        res.flush();
      } catch (_) {}
    }
  }

  setUp(() async {
    currentSnapshot = Map.of(initialSnapshot);
    stateRequests = 0;
    delayState = delayInput = null;
    rejectEnter = false;
    issuedToken = null;
    tokenRevoked = false;
    serveHtml200 = false;
    receivedActions.clear();
    sseSinks.clear();

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';

    server.listen((req) async {
      final path = req.uri.path;
      final bodyStr = await utf8.decoder.bind(req).join();

      if (req.method == 'POST' && path == '/api/pair') {
        if (serveHtml200) {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.html
            ..write('<html><body>Captive portal</body></html>');
          await req.response.close();
          return;
        }
        final data = jsonDecode(bodyStr) as Map<String, dynamic>;
        final code = (data['token'] as String? ?? '').toUpperCase().replaceAll('-', '');
        final exp = expectedPairCode.replaceAll('-', '');
        if (code != exp) {
          req.response
            ..statusCode = 403
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'error': 'Invalid or expired pairing code'}));
          await req.response.close();
          return;
        }
        issuedToken = 'tok-live-secret-123456';
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'device_id': 'dev-test01',
            'device_token': issuedToken,
          }));
        await req.response.close();
        return;
      }

      // Auth check
      final auth = req.headers.value('authorization') ?? '';
      if (tokenRevoked || issuedToken == null || auth != 'Bearer $issuedToken') {
        req.response
          ..statusCode = 401
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'error': 'unauthorized'}));
        await req.response.close();
        return;
      }

      if (req.method == 'GET' && path == '/api/state') {
        stateRequests++;
        await delayState?.future;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(currentSnapshot));
        await req.response.close();
        return;
      }

      if (req.method == 'GET' && path == '/api/events') {
        req.response
          ..statusCode = 200
          ..headers.set('content-type', 'text/event-stream; charset=utf-8')
          ..headers.set('cache-control', 'no-cache')
          ..bufferOutput = false;
        req.response.add(utf8.encode('data: ${jsonEncode(currentSnapshot)}\n\n'));
        await req.response.flush();
        sseSinks.add(req.response);
        return;
      }

      if (req.method == 'POST' && path.endsWith('/answer')) {
        final body = jsonDecode(bodyStr) as Map<String, dynamic>;
        receivedActions.add({'path': path, 'body': body, 'ts': DateTime.now().millisecondsSinceEpoch});
        final gone = body['prompt_id'] == 'gone';
        req.response
          ..statusCode = gone ? 409 : 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(gone ? {'error': 'the question changed'} : {'ok': true}));
        await req.response.close();
        return;
      }

      if (req.method == 'POST') {
        if (path.endsWith('/input') || path == '/api/chat/providers') {
          await delayInput?.future;
          if (rejectEnter && jsonDecode(bodyStr)['enter'] == true) {
            req.response
              ..statusCode = 400
              ..headers.contentType = ContentType.json
              ..write(jsonEncode({'error': 'Enter refused'}));
            await req.response.close();
            return;
          }
        }
        receivedActions.add({
          'path': path,
          'body': jsonDecode(bodyStr),
          'ts': DateTime.now().millisecondsSinceEpoch,
        });
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'ok': true}));
        await req.response.close();
        return;
      }

      req.response.statusCode = 404;
      await req.response.close();
    });
  });

  tearDown(() async {
    for (final s in sseSinks) {
      try {
        await s.close();
      } catch (_) {}
    }
    await server.close(force: true);
  });

  test('a relay socket that finishes connecting after timeout is closed', () async {
    final relay = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final allowUpgrade = Completer<void>();
    final disconnected = Completer<void>();
    final api = CompanionApi();
    addTearDown(api.dispose);
    addTearDown(() async {
      if (!allowUpgrade.isCompleted) allowUpgrade.complete();
      await relay.close(force: true);
    });
    relay.listen((request) async {
      await allowUpgrade.future;
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((_) {}, onDone: () => disconnected.complete());
    });
    final stream = api.subscribeRelayWebSocket(
      baseUrl: 'http://127.0.0.1:${relay.port}',
      token: 'test',
      connectTimeout: const Duration(milliseconds: 150),
    );
    await expectLater(stream.first, throwsA(isA<CompanionApiException>()));
    allowUpgrade.complete();
    await disconnected.future.timeout(const Duration(seconds: 3));
  });

  test('opening an unread result sends only seen, stale results cannot consume a new request', () async {
    final ctrl = AppController(api: CompanionApi(), storage: InMemoryStorageService(),
        notifications: NoopNotificationService());
    addTearDown(ctrl.dispose);
    await ctrl.init();
    currentSnapshot['panes'] = [
      {'id': 1, 'project_id': 1, 'status': 'done', 'attention': true, 'label': 'Codex',
       'chat': {'thread': 'A', 'agents': [{'key': 'worker-92', 'branch': 'tc/feat-checkout'}]}},
      {'id': 92, 'project_id': 101, 'parent_project_id': 1, 'parent_pane': 1,
       'read_only': true, 'status': 'running', 'label': 'Worker'},
    ];
    expect(await ctrl.pairHost(rawUrl: baseUrl, code: expectedPairCode, deviceName: 'Test phone'), isNull);
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
      expect(done(), isTrue);
    }
    await until(() => sseSinks.isNotEmpty);
    final original = ctrl.snapshot.panes.single;
    expect(original.attention, isTrue);
    expect(ctrl.snapshot.projects.single.worktrees.single.sessions.single.id, 'sess-wt-99');
    ctrl.setTab(1);
    expect(receivedActions, isEmpty);
    ctrl.focusPane(1);
    await until(() => ctrl.snapshot.panes.single.attention == false);
    expect(receivedActions.single['path'], '/api/pane/1/input');
    expect(receivedActions.single['body'], {'action': 'seen'});
    pushSse({...currentSnapshot, 'panes': [
      {'id': 1, 'project_id': 1, 'status': 'needs_input', 'attention': true, 'label': 'Codex'},
    ]});
    await until(() => ctrl.snapshot.panes.single.status == 'needs_input');
    await ctrl.markSeen(original);
    expect(receivedActions, hasLength(1));
    expect(ctrl.snapshot.panes.single.attention, isTrue);
  });

  test('pairing the same computer again retires the previous local credential', () async {
    final storage = InMemoryStorageService();
    final ctrl = AppController(api: CompanionApi(), storage: storage,
        notifications: NoopNotificationService());
    addTearDown(ctrl.dispose);
    await ctrl.init();
    Future<void> pair() async {
      expect(await ctrl.pairHost(rawUrl: baseUrl, code: expectedPairCode, deviceName: 'Phone'), isNull);
    }
    await pair();
    final original = ctrl.activeHost!.id;
    await pair();
    expect(ctrl.hosts, hasLength(1));
    expect(await storage.readToken(original), isNull);
    expect(await storage.readToken(ctrl.activeHost!.id), isNotNull);
  });

  test('pairs, streams SSE updates, dispatches notifications & commands, and detects 401 revocation', () async {
    final storage = InMemoryStorageService();
    final notifications = NoopNotificationService();
    final ctrl = AppController(
      api: CompanionApi(),
      storage: storage,
      notifications: notifications,
      enterDelay: const Duration(milliseconds: 60),
    );
    await ctrl.init();

    // 1. Invalid code fails cleanly with error message
    final badErr = await ctrl.pairHost(
      rawUrl: baseUrl,
      code: 'WRONG-CODE',
      deviceName: 'Pixel 9 Pro',
    );
    expect(badErr, contains('Invalid or expired pairing code'));
    expect(ctrl.isPaired, isFalse);

    // 2. Valid code pairs, stores Keystore token, connects SSE
    final okErr = await ctrl.pairHost(
      rawUrl: baseUrl,
      code: expectedPairCode,
      deviceName: 'Pixel 9 Pro',
    );
    expect(okErr, isNull);
    expect(stateRequests, 1, reason: 'reuse the pairing snapshot');
    expect(ctrl.isPaired, isTrue);
    expect(ctrl.phase, ConnectionPhase.connected);
    expect(ctrl.snapshot.panes.first.projectName, 'storefront');

    final storedTok = await storage.readToken(ctrl.activeHost!.id);
    expect(storedTok, issuedToken);

    // Wait briefly for SSE subscription registration
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(sseSinks, isNotEmpty);

    // 3. Push live SSE transition to `needs_input` -> triggers notification!
    final updated = Map<String, dynamic>.from(currentSnapshot);
    updated['panes'] = [
      {
        ...(currentSnapshot['panes'] as List).first as Map<String, dynamic>,
        'status': 'needs_input',
        'status_label': 'Needs input',
        'message': 'Bash · npm test',
      }
    ];
    pushSse(updated);
    await Future<void>.delayed(const Duration(milliseconds: 150));

    expect(ctrl.snapshot.panes.first.status, 'needs_input');
    expect(notifications.sentAlerts, contains('approve:1:storefront'));

    // 4. Send Approve, text prompt (must split text + delayed Enter to avoid TUI paste-burst newline!),
    //    standalone Enter key, switch-profile, resume-session, and spawn-agent.
    await ctrl.sendQuickAction(1, 'approve');
    await ctrl.sendTerminalInput(1, 'run tests\n', enter: true);
    await ctrl.sendTerminalInput(1, 'line 1\nline 2', enter: true);
    await ctrl.sendTerminalInput(1, '', enter: true);
    await ctrl.switchProfile(1, 'claude2');
    await ctrl.resumeSession(
      project: ctrl.snapshot.projects.first,
      session: ctrl.snapshot.projects.first.sessions.first,
    );
    await ctrl.spawnAgent(
      project: ctrl.snapshot.projects.first,
      agent: 'claude',
      profileId: 'claude2',
    );

    expect(receivedActions.length, 9);
    expect(receivedActions[0]['path'], '/api/pane/1/input');
    expect(receivedActions[0]['body'], {'action': 'approve'});
    // Single-line prompt sent first with enter: false, trailing newline trimmed
    expect(receivedActions[1]['path'], '/api/pane/1/input');
    expect(receivedActions[1]['body'], {'text': 'run tests', 'enter': false});
    // Standalone Enter sent after enterDelay so Codex/Claude TUIs submit cleanly
    expect(receivedActions[2]['path'], '/api/pane/1/input');
    expect(receivedActions[2]['body'], {'text': '', 'enter': true});
    final gapMs = (receivedActions[2]['ts'] as int) -
        (receivedActions[1]['ts'] as int);
    expect(gapMs, greaterThanOrEqualTo(45));
    // Multi-line prompt wrapped in ANSI bracketed paste + delayed Enter
    expect(receivedActions[3]['path'], '/api/pane/1/input');
    expect(receivedActions[3]['body'], {
      'text': '\x1B[200~line 1\nline 2\x1B[201~',
      'enter': false,
    });
    expect(receivedActions[4]['path'], '/api/pane/1/input');
    expect(receivedActions[4]['body'], {'text': '', 'enter': true});
    // Standalone Enter quick key sends one single request
    expect(receivedActions[5]['path'], '/api/pane/1/input');
    expect(receivedActions[5]['body'], {'text': '', 'enter': true});
    expect(receivedActions[6]['path'], '/api/pane/1/switch-profile');
    expect(receivedActions[6]['body'], {'profile_id': 'claude2'});
    expect(receivedActions[7]['path'], '/api/session/resume');
    expect(receivedActions[7]['body']['session_id'], 'sess-99');
    expect(receivedActions[8]['path'], '/api/pane/spawn');
    expect(receivedActions[8]['body'], {
      'project_id': 1,
      'agent': 'claude',
      'profile_id': 'claude2',
    });

    // 4b. Worktree spawn/resume, on-demand session refresh, and rate-limit dismiss
    receivedActions.clear();
    final proj = ctrl.snapshot.projects.first;
    final wt = proj.worktrees.first;
    expect(wt.id, 101);
    expect(wt.merged, isTrue);
    expect(wt.sessions.first.id, 'sess-wt-99');

    await ctrl.refreshProjectSessions(proj.id);
    await ctrl.spawnAgent(project: proj, worktree: wt, agent: 'codex');
    await ctrl.resumeSession(
      project: proj,
      worktree: wt,
      session: wt.sessions.first,
    );
    await ctrl.dismissRateLimit(1);

    expect(receivedActions.length, 4);
    expect(receivedActions[0]['path'], '/api/project/1/sessions/refresh');
    expect(receivedActions[1]['path'], '/api/pane/spawn');
    expect(receivedActions[1]['body']['project_id'], 101);
    expect(receivedActions[2]['path'], '/api/session/resume');
    expect(receivedActions[2]['body']['project_id'], 101);
    expect(receivedActions[2]['body']['session_id'], 'sess-wt-99');
    expect(receivedActions[3]['path'], '/api/pane/1/input');
    expect(receivedActions[3]['body'], {'action': 'dismiss_limit'});

    // 5. Interactive TUI prompt selection (Claude Trust / Permission menus & [Y/n])
    final trustPrompt = InteractivePromptParser.parse('''
Do you trust the files in this folder?
❯ 1. Yes, I trust this folder
  2. No, exit
Enter to confirm · Esc to cancel
''')!;
    receivedActions.clear();
    // Tapping already-selected option 0 sends ONLY standalone Enter
    await ctrl.selectInteractiveOption(1, trustPrompt, trustPrompt.options[0]);
    // Tapping option 1 (delta +1) sends Down arrow + Enter
    await ctrl.selectInteractiveOption(1, trustPrompt, trustPrompt.options[1]);
    // Unnumbered menu with option 1 selected -> tapping option 0 (delta -1) sends Up arrow + Enter
    final reverseTrust = InteractivePromptParser.parse('''
Do you trust the files in this folder?
  Yes, I trust this folder
❯ No, exit
Enter to confirm · Esc to cancel
''')!;
    await ctrl.selectInteractiveOption(1, reverseTrust, reverseTrust.options[0]);

    expect(receivedActions.length, 5);
    expect(receivedActions[0]['body'], {'text': '', 'enter': true});
    expect(receivedActions[1]['body'], {'text': '\x1B[B', 'enter': false});
    expect(receivedActions[2]['body'], {'text': '', 'enter': true});
    expect(receivedActions[3]['body'], {'text': '\x1B[A', 'enter': false});
    expect(receivedActions[4]['body'], {'text': '', 'enter': true});

    // 6. Revoke token on server and retry -> enters ConnectionPhase.revoked & shows offline wall
    tokenRevoked = true;
    await ctrl.retryConnection();
    expect(ctrl.phase, ConnectionPhase.revoked);
    expect(ctrl.showOfflineWall, isTrue);

    ctrl.dispose();
  });

  test('silently heals transient SSE drops without offline wall and reconnects on app resume', () async {
    final storage = InMemoryStorageService();
    final notifications = NoopNotificationService();
    final ctrl = AppController(
      api: CompanionApi(),
      storage: storage,
      notifications: notifications,
    );
    await ctrl.init();

    final err = await ctrl.pairHost(
      rawUrl: baseUrl,
      code: expectedPairCode,
      deviceName: 'Xiaomi Test',
    );
    expect(err, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(sseSinks.length, 1);

    // 1. Keepalive comment keeps stream healthy
    sseSinks.first.add(utf8.encode(': keepalive\n\n'));
    await sseSinks.first.flush();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(ctrl.phase, ConnectionPhase.connected);
    expect(ctrl.showOfflineWall, isFalse);

    // 2. Simulate transient SSE socket drop -> soft reconnect (no full-screen Retry now!)
    await sseSinks.first.close();
    sseSinks.clear();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(ctrl.showOfflineWall, isFalse);

    // First auto-retry fires at 350ms and restores live SSE seamlessly
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(ctrl.phase, ConnectionPhase.connected);
    expect(ctrl.showOfflineWall, isFalse);
    expect(sseSinks.length, 1);

    // 3. Simulate Android backgrounding + OS killing background TCP socket -> resume heals immediately
    ctrl.onAppLifecycleChanged(AppLifecycleState.paused);
    await sseSinks.first.close();
    sseSinks.clear();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(ctrl.phase, ConnectionPhase.reconnecting);
    // While paused, it does NOT spam reconnects
    expect(sseSinks, isEmpty);

    // Returning to foreground immediately reconnects with zero manual Retry click
    ctrl.onAppLifecycleChanged(AppLifecycleState.resumed);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(ctrl.phase, ConnectionPhase.connected);
    expect(ctrl.showOfflineWall, isFalse);
    expect(sseSinks.length, 1);

    // 4. Resuming a historical session auto-focuses the newly created pane via SSE
    await ctrl.resumeSession(
      project: ctrl.snapshot.projects.first,
      session: ctrl.snapshot.projects.first.sessions.first,
    );
    final withResumedPane = Map<String, dynamic>.from(currentSnapshot);
    withResumedPane['panes'] = [
      ...(currentSnapshot['panes'] as List),
      {
        'id': 2,
        'project_id': 1,
        'project_name': 'storefront',
        'label': 'Claude Code',
        'branch': 'main',
        'provider': 'Claude Code',
        'profile': 'claude2',
        'supports_profiles': true,
        'status': 'running',
        'status_label': 'Running',
        'message': 'Resumed session',
        'output': 'Resuming Fix checkout tax…',
        'rate_limit': null,
      },
      // Untouched idle default shell MUST be filtered out from ACTIVE/Live!
      {
        'id': 99,
        'project_id': 2,
        'project_name': 'unused-repo',
        'label': 'zsh',
        'branch': 'main',
        'provider': null,
        'profile': null,
        'supports_profiles': false,
        'status': 'idle',
        'status_label': 'Idle',
        'message': null,
        'output': '',
        'rate_limit': null,
      },
      // Running foreground shell process (e.g. npm run dev) MUST stay in ACTIVE!
      {
        'id': 100,
        'project_id': 3,
        'project_name': 'dev-server-app',
        'label': 'npm',
        'branch': 'main',
        'provider': null,
        'profile': null,
        'supports_profiles': false,
        'status': 'running',
        'status_label': 'Running',
        'message': 'Listening on :3000',
        'output': 'ready on http://localhost:3000',
        'rate_limit': null,
      },
      // Explicitly opened remote shell MUST stay in ACTIVE even while idle!
      {
        'id': 101,
        'project_id': 4,
        'project_name': 'remote-shell-app',
        'label': 'zsh',
        'branch': 'main',
        'provider': null,
        'profile': null,
        'supports_profiles': false,
        'status': 'idle',
        'status_label': 'Idle',
        'message': null,
        'output': '~/code ❯ ',
        'rate_limit': null,
        'remote_opened': true,
      },
    ];
    pushSse(withResumedPane);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(ctrl.selectedPane?.id, 2);
    expect(ctrl.snapshot.panes.map((p) => p.id).toList(), [1, 2, 100, 101]);
    expect(ctrl.snapshot.panes.any((p) => p.id == 99), isFalse);

    // 5. Closing a pane dispatches POST /api/pane/101/close and removes it cleanly
    final shellPane = ctrl.snapshot.panes.firstWhere((p) => p.id == 101);
    await ctrl.closePane(shellPane);
    expect(
      receivedActions.any((a) => a['path'] == '/api/pane/101/close'),
      isTrue,
    );
    expect(ctrl.snapshot.panes.any((p) => p.id == 101), isFalse);

    // 6. Malformed UTF-8 bytes in SSE stream must NOT crash or tear down SSE
    sseSinks.first.add([
      ...utf8.encode('data: {"host_os":"Mac","failover_mode":"auto","projects":[],"panes":[{"id":1,"project_id":1,"project_name":"storefront","label":"Claude Code","provider":"Claude Code","status":"running","status_label":"Running","output":"ok '),
      0xFF,
      0xFE,
      ...utf8.encode(' still-alive"}],"profiles":[],"alerts":[]}\n\n'),
    ]);
    await sseSinks.first.flush();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(ctrl.phase, ConnectionPhase.connected);
    expect(ctrl.snapshot.panes.first.output, contains('still-alive'));

    // 7. Disabling keepAlive disconnects SSE on pause and reconnects cleanly on resume
    await ctrl.updateSettings(ctrl.settings.copyWith(keepAlive: false));
    ctrl.onAppLifecycleChanged(AppLifecycleState.paused);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    ctrl.onAppLifecycleChanged(AppLifecycleState.resumed);
    await Future<void>.delayed(const Duration(milliseconds: 220));
    expect(ctrl.phase, ConnectionPhase.connected);

    // 8. Non-JSON HTTP 200 HTML response on /api/pair returns clean error instead of crashing
    serveHtml200 = true;
    final htmlErr = await ctrl.pairHost(
      rawUrl: baseUrl,
      code: expectedPairCode,
      deviceName: 'Captive Test',
    );
    expect(htmlErr, contains('Malformed pairing response'));

    ctrl.dispose();
  });

  test('Hybrid Cloudflare Relay + LAN parsing, WS stream, fallback & 4401 revoke', () async {
    // 1. Verify QR parser extracts both Cloudflare Relay URL and LAN hint.
    final parsed = ParsedPairingQr.tryParse(
      'https://ternarycode-relay.m-ilhamnadhif121.workers.dev/r/tcabcdef123456/?pair=K7M9-P2X4-Q8R2&lan=192.168.1.50:7890',
    );
    expect(parsed, isNotNull);
    expect(
      parsed!.baseUrl,
      'https://ternarycode-relay.m-ilhamnadhif121.workers.dev/r/tcabcdef123456',
    );
    expect(parsed.lanUrl, 'http://192.168.1.50:7890');
    expect(parsed.code, 'K7M9-P2X4-Q8R2');
    expect(PairedHost.isCloudflareRelayUrl(parsed.baseUrl), isTrue);
    expect(PairedHost.inferTransport(parsed.baseUrl), 'Cloudflare Relay');

    // 2. Stand up a real local mock Cloudflare Relay room (`/r/tctest123456/*`)
    // supporting HTTP + WebSocket (`/api/ws`) with Hibernation text pings & 4401 revoke.
    final relayServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => relayServer.close(force: true));
    WebSocket? activeClientWs;
    final relayBase =
        'http://127.0.0.1:${relayServer.port}/r/tctest123456';

    relayServer.listen((HttpRequest req) async {
      final path = req.uri.path;
      if (path == '/r/tctest123456/api/pair') {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'device_id': 'dev-relay-1',
            'device_token': 'tok-relay-secret-99',
          }));
        await req.response.close();
        return;
      }
      if (path == '/r/tctest123456/api/state') {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'host_os': 'Mac',
            'failover_mode': 'auto',
            'projects': [],
            'panes': [
              {
                'id': 7,
                'project_id': 1,
                'project_name': 'ternarycode',
                'label': 'Claude Code',
                'provider': 'claude',
                'status': 'idle',
                'status_label': 'Idle',
                'output': 'Relay connected!',
              }
            ],
            'profiles': [],
            'alerts': [],
          }));
        await req.response.close();
        return;
      }
      if (path == '/r/tctest123456/api/ws' &&
          WebSocketTransformer.isUpgradeRequest(req)) {
        final ws = await WebSocketTransformer.upgrade(req);
        activeClientWs = ws;
        ws.add(jsonEncode({
          't': 'state',
          'd': jsonEncode({
            'host_os': 'Mac',
            'failover_mode': 'auto',
            'projects': [],
            'panes': [
              {
                'id': 7,
                'project_id': 1,
                'project_name': 'ternarycode',
                'label': 'Claude Code',
                'provider': 'claude',
                'status': 'running',
                'status_label': 'Running',
                'output': 'Streamed over WS Hibernation!',
              }
            ],
            'profiles': [],
            'alerts': [],
          }),
        }));
        ws.listen((msg) {
          if (msg == 'ping') ws.add('pong');
        });
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });

    // Bind and immediately close a dummy port to simulate an unreachable home LAN IP.
    final deadLan = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final deadLanPort = deadLan.port;
    await deadLan.close(force: true);

    final ctrl = AppController(
      api: CompanionApi(),
      storage: InMemoryStorageService(),
      notifications: NoopNotificationService(),
      enterDelay: const Duration(milliseconds: 5),
      menuKeyDelay: const Duration(milliseconds: 5),
    );
    await ctrl.init();

    // Pair with unreachable LAN hint -> must fall back seamlessly to Cloudflare Relay + WS.
    final err = await ctrl.pairHost(
      rawUrl: relayBase,
      code: 'K7M9-P2X4-Q8R2',
      deviceName: 'Pixel Remote',
      lanUrl: 'http://127.0.0.1:$deadLanPort',
    );
    expect(err, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(ctrl.phase, ConnectionPhase.connected);
    expect(ctrl.activeHost?.via, 'Cloudflare Relay');
    expect(ctrl.activeHost?.lanUrl, 'http://127.0.0.1:$deadLanPort');
    expect(ctrl.snapshot.panes.first.output, contains('Streamed over WS Hibernation!'));

    // Revoking device via WS close code 4401 immediately flips Mobile to revoked phase.
    await activeClientWs?.close(4401, 'revoked');
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(ctrl.phase, ConnectionPhase.revoked);

    ctrl.dispose();
  });

  test('legacy desktop selects the requested model only on the replacement driver', () async {
    final ctrl = AppController(api: CompanionApi(), storage: InMemoryStorageService(),
        notifications: NoopNotificationService());
    addTearDown(ctrl.dispose);
    await ctrl.init();
    expect(await ctrl.pairHost(rawUrl: baseUrl, code: expectedPairCode, deviceName: 'Pixel'), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final base = (currentSnapshot['panes'] as List).first as Map<String, dynamic>;
    Future<void> emit(String profile, int driver, {bool ready = true}) async {
      pushSse({...currentSnapshot, 'panes': [
        {...base, 'profile': profile, 'status': 'active', 'chat': {
          'thread': 'thread-$driver', 'driver': driver, 'ready': ready, 'items': [],
          'models': [{'id': 'sonnet'}],
        }}
      ]});
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    await emit('claude1', 1);
    ctrl.focusPane(1);
    final pending = ctrl.switchProfile(1, 'claude2', model: 'sonnet');
    for (int i = 0; i < 30 && receivedActions.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(receivedActions.single['path'], '/api/pane/1/switch-profile');
    await emit('claude2', 2, ready: false);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(receivedActions, hasLength(1));
    await emit('claude2', 2);
    await pending;
    expect(receivedActions, hasLength(2));
    expect(receivedActions.last['path'], '/api/pane/1/input');
    expect(receivedActions.last['body'], {
      'action': 'configure', 'text': jsonEncode([2, 'claude2', 'sonnet', null]), 'enter': false,
    });
  });

  test('an early SSE login update must match the requested account and provider', () async {
    final ctrl = AppController(api: CompanionApi(), storage: InMemoryStorageService(),
        notifications: NoopNotificationService());
    addTearDown(ctrl.dispose);
    await ctrl.init();
    expect(await ctrl.pairHost(rawUrl: baseUrl, code: expectedPairCode, deviceName: 'Pixel'), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final base = (currentSnapshot['panes'] as List).first as Map<String, dynamic>;
    Future<void> emit(String thread, String profile) async {
      pushSse({...currentSnapshot, 'panes': [
        {...base, 'profile': profile, 'chat': {'thread': thread, 'ready': true, 'items': []}}
      ]});
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    for (final match in [true, false]) {
      await emit('source', 'claude1');
      final held = delayInput = Completer<void>();
      final action = ctrl.workspaceRequest(ctrl.hostEpoch, ctrl.selectedPane!, 'chat/providers', {
        'pane': 1, 'thread': 'source',
        'select': {'provider': 'claude', 'profile': 'claude2', 'version': 7},
      });
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await emit('replacement', match ? 'claude2' : 'other');
      held.complete();
      if (match) {
        expect((await action)['ok'], isTrue);
      } else {
        await expectLater(action, throwsA(isA<CompanionApiException>()));
      }
    }
    expect(receivedActions, hasLength(2));
  });

  test('native chats stay bound to the original thread, pane and paired host', () async {
    final ctrl = AppController(api: CompanionApi(), storage: InMemoryStorageService(),
        notifications: NoopNotificationService());
    addTearDown(ctrl.dispose);
    await ctrl.init();
    expect(await ctrl.pairHost(rawUrl: baseUrl, code: expectedPairCode, deviceName: 'Pixel'), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final base = (currentSnapshot['panes'] as List).first as Map<String, dynamic>;
    Future<void> emitChat(String thread, {bool locked = false}) async {
      pushSse({...currentSnapshot, 'panes': [
        {...base, 'read_only': locked, 'chat': {'thread': thread, 'items': [],
          'draft': locked ? null : {'text': '', 'version': 5}}}
      ]});
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    await emitChat('first');
    final epoch = ctrl.hostEpoch;
    final pane = ctrl.snapshot.panes.first;
    expect(pane.chat?['thread'], 'first');
    final body = {'pane': pane.id, 'operation': 'send', 'version': 5, 'text': 'مرحبا 世界 👋', 'files': []};
    await ctrl.workspaceRequest(epoch, pane, 'draft', body);
    expect(receivedActions.single['path'], '/api/draft');
    expect(receivedActions.single['body'], body);
    final pick = {'pane': pane.id, 'thread': 'first', 'select': {'provider': 'copilot', 'version': 5}};
    await ctrl.workspaceRequest(epoch, pane, 'chat/providers', pick);
    expect(receivedActions.last['path'], '/api/chat/providers');
    expect(receivedActions.last['body'], pick);
    final rejected = throwsA(isA<CompanionApiException>());
    await expectLater(ctrl.workspaceRequest(epoch, pane, 'chat/providers', {...pick, 'thread': 'stale'}), rejected);
    await expectLater(ctrl.workspaceRequest(epoch, pane, 'draft', {...body, 'pane': 99}), rejected);
    await expectLater(ctrl.workspaceRequest(epoch+1, pane, 'draft', body), rejected);
    await emitChat('first', locked: true);
    await expectLater(ctrl.workspaceRequest(epoch, pane, 'draft', body), rejected);
    await expectLater(ctrl.workspaceRequest(epoch, pane, 'chat/providers', pick), rejected);
    await emitChat('next');
    await expectLater(ctrl.workspaceRequest(epoch, pane, 'draft', body), rejected);
    await expectLater(ctrl.workspaceRequest(epoch, pane, 'chat/providers', pick), rejected);
    expect(receivedActions, hasLength(2));
  });

  test('agent questions from the desktop: one notification each, answer payloads, stale answers', () async {
    final notifications = _PhoneAlerts();
    final ctrl = AppController(
      api: CompanionApi(),
      storage: InMemoryStorageService(),
      notifications: notifications,
    );
    await ctrl.init();
    expect(await ctrl.pairHost(rawUrl: baseUrl, code: expectedPairCode, deviceName: 'Pixel'), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final basePane = (currentSnapshot['panes'] as List).first as Map<String, dynamic>;

    Map<String, dynamic> withPrompt(Map<String, dynamic>? prompt) {
      final snap = Map<String, dynamic>.from(currentSnapshot);
      snap['panes'] = [
        {...basePane, 'status': 'running', 'message': null, 'agent': 'claude', 'prompt': prompt}
      ];
      return snap;
    }

    Map<String, dynamic> question(String id, int step, {String kind = 'question'}) => {
          'id': id,
          'form_id': '$id-form',
          'kind': kind,
          'agent': 'claude',
          'title': 'Which color?',
          'step': {'index': step, 'total': 2, 'labels': ['Color', 'Toppings'], 'answered': [step > 0, false]},
          'multi': false,
          'options': [
            {'index': 0, 'label': 'Red', 'role': 'neutral'},
            {'index': 1, 'label': 'Green', 'role': 'neutral'},
          ],
          'selected': 0,
          'can_cancel': true,
        };
    int asked() => notifications.sentAlerts.where((a) => a.startsWith('approve:1:')).length;
    final before = asked();

    // The agent starts asking: one notification. The next step of the same question: none.
    pushSse(withPrompt(question('q1', 0)));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(ctrl.snapshot.panes.first.prompt?.id, 'q1');
    expect(asked(), before + 1);
    pushSse(withPrompt(question('q2', 1)));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(asked(), before + 1);
    // Done, then a new question later: notified again.
    pushSse(withPrompt(null));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    pushSse(withPrompt(question('q3', 0, kind: 'permission')));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(asked(), before + 2);

    // Answers go as the desktop takes them (no empty keys).
    receivedActions.clear();
    final q3 = ctrl.snapshot.panes.first.prompt!;
    expect(await ctrl.answerPrompt(1, q3, option: 1), isTrue);
    expect(receivedActions.last['path'], '/api/pane/1/answer');
    expect(receivedActions.last['body'], {'prompt_id': 'q3', 'option': 1});
    expect(ctrl.isAnswering(1, 'q3'), isTrue);
    expect(await ctrl.answerPrompt(1, q3, option: 0), isFalse);
    expect(receivedActions, hasLength(1), reason: 'ignore repeat tap until the desktop advances');
    Future<AgentPrompt> advance(String id) async {
      pushSse(withPrompt(question(id, 0)));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(ctrl.snapshot.panes.first.prompt?.id, id);
      return ctrl.snapshot.panes.first.prompt!;
    }
    await ctrl.answerPrompt(1, await advance('q4'), option: 0, text: 'use pnpm');
    expect(receivedActions.last['body'], {'prompt_id': 'q4', 'option': 0, 'text': 'use pnpm'});
    await ctrl.answerPrompt(1, await advance('q5'), checked: [0, 1]);
    expect(receivedActions.last['body'], {'prompt_id': 'q5', 'checked': [0, 1]});
    await ctrl.answerPrompt(1, await advance('q6'), cancel: true);
    expect(receivedActions.last['body'], {'prompt_id': 'q6', 'cancel': true});
    // The desktop shows something else: the answer is through.
    pushSse(withPrompt(null));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(ctrl.isAnswering(1, 'q6'), isFalse);

    // A question the phone held from before is refused by the desktop.
    final stale = AgentPrompt.fromJson(question('gone', 0));
    expect(await ctrl.answerPrompt(1, stale, option: 0), isFalse);
    expect(ctrl.toastMessage, contains('changed'));
    expect(ctrl.isAnswering(1, 'gone'), isFalse);
    final permission = question('review', 0, kind: 'permission');
    permission['detail'] = 'npm test';
    permission['detail_kind'] = 'command';
    permission['options'] = [
      {'index': 0, 'role': 'allow_always', 'label': 'Always'},
      {'index': 3, 'role': 'allow', 'label': 'Yes'},
      {'index': 5, 'role': 'deny', 'label': 'No'},
    ];
    pushSse(withPrompt(permission));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await ctrl.updateSettings(ctrl.settings.copyWith(biometric: true));
    receivedActions.clear();
    final host = ctrl.activeHost!.id;
    ctrl.setTab(2);
    Future<void> tap(String hostId, String id, [NotificationAction action = NotificationAction.open]) {
      return notifications.tap(readNotificationTarget(jsonEncode({
        'hostId': hostId, 'paneId': 1, 'promptId': id, 'action': 'approve',
      }))!, action: action);
    }
    await tap('not-current', 'review', NotificationAction.approve);
    expect(ctrl.tabIndex, 2);
    await tap(host, 'stale', NotificationAction.approve);
    expect(ctrl.toastMessage, contains('changed'));
    await tap(host, 'review');
    expect(ctrl.tabIndex, 0);
    expect(ctrl.selectedPane!.prompt!.id, 'review');
    expect(notifications.checks, 0);
    expect(receivedActions, isEmpty, reason: 'only an explicit OS button can submit an action');
    await tap(host, 'review', NotificationAction.approve);
    expect(notifications.checks, 1);
    expect(receivedActions, isEmpty, reason: 'cancelled or stale approvals are not submitted');
    await tap(host, 'review', NotificationAction.reject);
    expect(receivedActions.single['body'], {'prompt_id': 'review', 'option': 5});
    await ctrl.updateSettings(ctrl.settings.copyWith(biometric: false));
    pushSse(withPrompt({...permission, 'id': 'once'}));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await tap(host, 'once', NotificationAction.approve);
    expect(receivedActions.last['body'], {'prompt_id': 'once', 'option': 3});
    receivedActions.clear();
    pushSse(withPrompt({...permission, 'id': 'long', 'detail': 'first\nsecond'}));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await tap(host, 'long', NotificationAction.approve);
    expect(receivedActions, isEmpty, reason: 'multi-line commands need review in the app');
    final alertsBeforeIdle = asked();
    pushSse({
      ...initialSnapshot,
      'panes': [
        {
          ...basePane,
          'agent': 'codex',
          'status': 'needs_input',
          'message': null,
          'activity': {'working': false, 'model': 'GPT-6-Luna low'},
        },
      ],
    });
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(ctrl.selectedPane!.effectiveStatusLabel, 'Ready');
    expect(ctrl.snapshot.waitingCount, 0);
    expect(ctrl.snapshot.urgentSessionCount, 0);
    expect(asked(), alertsBeforeIdle, reason: 'no second approval after the composer returned');
    await ctrl.sendQuickAction(1, 'approve');
    await ctrl.sendQuickAction(1, 'reject');
    expect(receivedActions, isEmpty, reason: 'no raw Yes or Esc after the prompt disappeared');
    final reset = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600;
    pushSse({
      ...initialSnapshot,
      'panes': [
        {...basePane, 'rate_limit': {'from_profile': 'claude1', 'resets_at_unix': reset}},
      ],
    });
    await Future<void>.delayed(const Duration(milliseconds: 150));
    Future<void> resume(int until, String profile) {
      return notifications.tap((
        hostId: host, paneId: 1, promptId: null,
        limitFrom: 'claude1', limitReset: until, nextProfileId: profile,
      ), action: NotificationAction.failover);
    }
    await resume(reset - 60, 'claude2');
    await resume(reset, 'gone');
    expect(receivedActions, isEmpty);
    await resume(reset, 'claude2');
    expect(receivedActions.single['body'], {'profile_id': 'claude2'});
    ctrl.dispose();
  });

  test('a cold notification waits for the host snapshot and never submits an action', () async {
    final storage = InMemoryStorageService();
    issuedToken = 'test-device';
    await storage.saveHosts([PairedHost(id: 'h', name: 'Test', baseUrl: baseUrl, deviceId: 'd')]);
    await storage.writeToken('h', issuedToken!);
    currentSnapshot = {
      ...currentSnapshot,
      'panes': [
        ...(currentSnapshot['panes'] as List),
        {'id': 78, 'project_id': 1, 'label': 'Devin CLI', 'status': 'needs_input'},
      ],
    };
    final alerts = _PhoneAlerts(launch: readNotificationTarget(
        '{"hostId":"h","paneId":78,"action":"approve"}'));
    final ctrl = AppController(api: CompanionApi(), storage: storage, notifications: alerts);
    addTearDown(ctrl.dispose);
    await ctrl.init();
    expect(ctrl.selectedPane?.id, 78);
    expect(ctrl.notificationNavigation, 1);
    await ctrl.sendTestApprovalNotification();
    expect(alerts.sentAlerts, ['test']);
    expect(receivedActions, isEmpty);
    for (final payload in ['invalid', '{"paneId":1}', '{"hostId":"h","paneId":1,"promptId":42}']) {
      expect(readNotificationTarget(payload), isNull);
    }
  });

  test('switching during a connection or queued input cannot retarget a write', () async {
    final storage = InMemoryStorageService();
    issuedToken = 'test-device';
    await storage.saveHosts([
      for (final id in ['a', 'b'])
        PairedHost(id: id, name: id, baseUrl: baseUrl, deviceId: id),
    ]);
    for (final id in ['a', 'b']) {
      await storage.writeToken(id, issuedToken!);
    }
    final ctrl = AppController(api: CompanionApi(), storage: storage, notifications: NoopNotificationService());
    addTearDown(ctrl.dispose);
    final slow = delayState = Completer<void>();
    final opening = ctrl.init();
    while (stateRequests == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    delayState = null;
    await ctrl.switchHost('b').timeout(const Duration(seconds: 3));
    expect(ctrl.phase, ConnectionPhase.connected);
    slow.complete();
    await opening;
    expect(ctrl.activeHost?.id, 'b');
    final pane = ctrl.selectedPane!.id;
    final held = delayInput = Completer<void>();
    final first = ctrl.sendTerminalInput(pane, 'first');
    final queued = ctrl.sendTerminalInput(pane, 'next');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final switching = ctrl.switchHost('a');
    expect(ctrl.snapshot.panes, isEmpty);
    await switching;
    held.complete();
    expect(await first, TerminalDelivery.enterUnconfirmed);
    expect(await queued, TerminalDelivery.notSent);
    expect(receivedActions.single['body'], {'text': 'first', 'enter': false});
    rejectEnter = true;
    expect(await ctrl.sendTerminalInput(pane, 'one copy'), TerminalDelivery.enterUnconfirmed);
    expect(receivedActions, hasLength(2));
  });
}
