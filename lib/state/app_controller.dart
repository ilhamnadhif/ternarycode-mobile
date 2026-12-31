import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../models/agent_prompt.dart';
import '../models/companion_models.dart';
import '../models/demo_fixtures.dart';
import '../models/host_models.dart';
import '../models/project_navigation.dart';
import '../services/apk_updater.dart';
import '../services/companion_api.dart';
import '../services/interactive_prompt_parser.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';

enum ConnectionPhase { disconnected, connecting, connected, reconnecting, revoked }


/// The desktop takes text and Enter in two separate requests.
enum TerminalDelivery { sent, notSent, enterUnconfirmed }

/// Central application state controller coordinating paired hosts, real-time SSE
/// streaming, agent control actions, session navigation, quotas, and settings.
class AppController extends ChangeNotifier {
  AppController({
    required CompanionApi api,
    required StorageBackend storage,
    required NotificationBackend notifications,
    ApkUpdater? updater,
    this.autoCheckUpdates = false,
    this.loadPlatformInfo = false,
    this.enterDelay = const Duration(milliseconds: 220),
    this.menuKeyDelay = const Duration(milliseconds: 75),
  }) : _api = api,
       _storage = storage,
       _notifications = notifications,
       updater = updater ?? ApkUpdater();

  final CompanionApi _api;
  final StorageBackend _storage;
  final NotificationBackend _notifications;
  final ApkUpdater updater;
  final bool autoCheckUpdates;
  final bool loadPlatformInfo;

  /// Pause between writing prompt text and sending standalone `\r` so TUI
  /// paste-burst detectors (Codex CLI, Claude Code, OpenCode, Antigravity)
  /// submit the prompt instead of inserting a newline.
  final Duration enterDelay;

  /// Pause between consecutive arrow keypresses when selecting an item in an
  /// interactive TUI menu (Claude Code trust/permission, Codex, Gemini, etc.).
  final Duration menuKeyDelay;

  ApkReleaseInfo? _availableUpdate;
  ApkReleaseInfo? get availableUpdate => _availableUpdate;

  String _appVersion = '0.6.4';
  String get appVersion => _appVersion;

  bool _bootstrapped = false;
  bool get bootstrapped => _bootstrapped;

  List<PairedHost> _hosts = [];
  List<PairedHost> get hosts => List.unmodifiable(_hosts);

  String? _activeHostId;
  PairedHost? get activeHost {
    if (_hosts.isEmpty) return null;
    for (final h in _hosts) {
      if (h.id == _activeHostId) return h;
    }
    return _hosts.first;
  }

  bool get isPaired => _hosts.isNotEmpty;
  bool get isDemoMode => activeHost?.isDemo ?? false;

  ConnectionPhase _phase = ConnectionPhase.disconnected;
  ConnectionPhase get phase => _phase;

  String? _connectionError;
  String? get connectionError => _connectionError;

  int _retryCountdownSec = 0;
  int get retryCountdownSec => _retryCountdownSec;

  CompanionSnapshot _snapshot = const CompanionSnapshot();
  CompanionSnapshot get snapshot => _snapshot;

  int? _selectedPaneId;
  NotificationTarget? _notificationTarget;
  int _notificationNavigation = 0;
  int get notificationNavigation => _notificationNavigation;
  CompanionPane? get selectedPane {
    if (_snapshot.panes.isEmpty) return null;
    for (final p in _snapshot.panes) {
      if (p.id == _selectedPaneId) return p;
    }
    return _snapshot.panes.first;
  }

  int _tabIndex = 0;
  int get tabIndex => _tabIndex;
  int? _fullscreenPaneId;
  int? get fullscreenPaneId => _fullscreenPaneId;

  void setFullscreen(int? paneId) {
    _fullscreenPaneId = paneId;
    notifyListeners();
  }


  String _projectQuery = '';
  String get projectQuery => _projectQuery;

  AppSettings _settings = const AppSettings();
  AppSettings get settings => _settings;

  List<DiscoveredHost> _discoveredHosts = const [];
  List<DiscoveredHost> get discoveredHosts => _discoveredHosts;

  bool _discoveringLan = false;
  bool get discoveringLan => _discoveringLan;

  String? _toastMessage;
  String? get toastMessage => _toastMessage;
  Timer? _toastTimer;

  StreamSubscription<CompanionSnapshot>? _sseSub;
  Timer? _reconnectTimer;
  Timer? _countdownTimer;
  Timer? _demoActionTimer;
  int _backoffAttempt = 0;
  int _consecutiveFailures = 0;
  bool _hasSnapshotForHost = false;
  bool _appInBackground = false;
  DateTime? _pausedAt;
  DateTime? _lastStreamActivityAt;
  int _hostEpoch = 0;
  int? _connectingEpoch;
  int get hostEpoch => _hostEpoch;
  bool _current(int epoch) => !_disposed && epoch == _hostEpoch;
  bool _disposed = false;
  Future<void> _sendQueue = Future<void>.value();

  /// Active resolved transport URL for the current host (`lanUrl` when on home
  /// Wi-Fi for 0 Cloudflare quota, or `baseUrl` when on Cloudflare Relay).
  String? _activeEndpointHostId;
  String? _activeEndpointUrl;

  String _effectiveBaseUrl(PairedHost host) {
    if (_activeEndpointHostId == host.id &&
        _activeEndpointUrl != null &&
        _activeEndpointUrl!.isNotEmpty) {
      return _activeEndpointUrl!;
    }
    return host.baseUrl;
  }

  /// Only hijack `LiveScreen` with the full-screen `OfflineHostView` if the
  /// device was revoked or the host stayed unreachable for multiple retries
  /// (or has never loaded a snapshot yet). Brief Wi-Fi/background drops keep
  /// the terminal visible with a compact reconnecting banner instead.
  bool get showOfflineWall {
    if (_phase == ConnectionPhase.revoked) return true;
    if (_phase != ConnectionPhase.reconnecting) return false;
    return !_hasSnapshotForHost || _consecutiveFailures >= 3;
  }

  /// True while recovering a live connection in the background without hiding
  /// the terminal canvas.
  bool get isSoftReconnecting =>
      !showOfflineWall &&
      (_phase == ConnectionPhase.reconnecting ||
          (_phase == ConnectionPhase.connecting && _hasSnapshotForHost));

  // Deduplication map: paneId -> last notified status signature
  final Map<int, String> _notifiedSignatures = {};

  /// Answers sent for an agent's question, by pane: the question's id, until the desktop shows
  /// something else (the card shows the answer as being sent).
  final Map<int, String> _pendingAnswers = {};
  final Map<int, Timer> _pendingAnswerTimers = {};

  // Auto-focus newly spawned/resumed pane when SSE delivers it
  int? _pendingSpawnProjectId;
  String? _pendingAgent;
  DateTime? _spawnDeadline;
  bool get _pendingSpawnIsShell => _pendingAgent == 'shell';
  Set<int> _paneIdsBeforeSpawn = const {};

  // Pane IDs, queued writes, answers and notifications belong to one desktop.
  void _resetHostState() {
    _hostEpoch++;
    _cancelStream();
    _demoActionTimer?.cancel();
    _sendQueue = Future<void>.value();
    _snapshot = const CompanionSnapshot();
    _hasSnapshotForHost = false;
    _selectedPaneId = null;
    _notificationTarget = null;
    _fullscreenPaneId = null;
    _projectQuery = '';
    _activeEndpointUrl = null;
    _activeEndpointHostId = null;
    _pendingSpawnProjectId = null;
    _pendingAgent = null;
    _spawnDeadline = null;
    _paneIdsBeforeSpawn = const {};
    _locallyOpenedShellIds.clear();
    _notifiedSignatures.clear();
    _pendingAnswers.clear();
    for (final timer in _pendingAnswerTimers.values) {
      timer.cancel();
    }
    _pendingAnswerTimers.clear();
    _consecutiveFailures = _backoffAttempt = _retryCountdownSec = 0;
    _connectionError = null;
    _phase = ConnectionPhase.connecting;
    _toastTimer?.cancel();
    _toastMessage = null;
  }

  // Shells explicitly opened from mobile (fallback for older desktop <v0.3.16
  // that does not yet emit `remote_opened: true`)
  final Set<int> _locallyOpenedShellIds = {};

  Future<void> init() async {
    if (_bootstrapped) return;
    _settings = await _storage.loadSettings();
    _hosts = await _storage.loadHosts();
    _activeHostId = await _storage.loadActiveHostId();
    await _notifications.init(_openNotification);
    if (_disposed) return;
    _bootstrapped = true;
    notifyListeners();
    unawaited(_loadVersionAndCheckUpdates());

    if (_hosts.isNotEmpty) {
      await _connectActiveHost();
    }
  }

  Future<void> _loadVersionAndCheckUpdates() async {
    if (loadPlatformInfo) {
      try {
        final info = await PackageInfo.fromPlatform().timeout(const Duration(seconds: 2));
        if (_disposed) return;
        if (info.version.isNotEmpty) _appVersion = info.version;
        notifyListeners();
      } catch (_) {}
    }
    if (autoCheckUpdates && !_disposed) {
      await checkForApkUpdates(silent: true);
    }
  }

  Future<bool> _requestNotifications({bool preview = false}) async {
    if (_disposed ||
        (!preview && !_settings.notifInput && !_settings.notifLimit && !_settings.notifFailed)) {
      return false;
    }
    try {
      if (await _notifications.requestPermission()) return true;
    } on PlatformException {
      // Android may not have an activity attached when returning from pairing.
    }
    showToast('Enable TernaryCode notifications in Android settings.');
    return false;
  }

  Future<void> _openNotification(
    NotificationTarget target, {
    NotificationAction action = NotificationAction.open,
  }) async {
    if (_disposed || isDemoMode) return;
    if (activeHost?.id != target.hostId) {
      showToast('This alert belongs to another computer.');
      return;
    }
    if (!_hasSnapshotForHost || _phase != ConnectionPhase.connected) {
      _notificationTarget = target;
      return;
    }
    final pane = _reviewNotification(target);
    notifyListeners();
    if (pane == null || pane.readOnly || action == NotificationAction.open) return;
    if (action == NotificationAction.failover) {
      final profile = target.nextProfileId;
      if (profile != null &&
          target.limitFrom != null &&
          target.limitReset != null &&
          pane.rateLimit != null &&
          _settings.notifLimit) {
        await switchProfile(pane.id, profile, expectedLimit: pane.rateLimit);
      }
      return;
    }
    final prompt = pane.prompt;
    if (prompt == null ||
        prompt.id != target.promptId ||
        !prompt.canAnswerFromNotification ||
        pane.rateLimit != null ||
        !_settings.notifInput) {
      return;
    }
    final option = action == NotificationAction.approve
        ? prompt.firstWhereRole(OptionRole.allow)
        : prompt.denyOption;
    if (option != null) await answerPrompt(pane.id, prompt, option: option.index);
  }

  CompanionPane? _reviewNotification(NotificationTarget target) {
    final pane = _snapshot.panes.where((p) => p.id == target.paneId).firstOrNull;
    if (pane == null) {
      showToast('This session has ended.');
      return null;
    }
    _notificationNavigation++;
    _fullscreenPaneId = null;
    _tabIndex = 0;
    _selectedPaneId = target.paneId;
    if ((target.promptId != null && pane.prompt?.id != target.promptId) ||
        (target.limitFrom != null &&
            (pane.rateLimit?.fromProfile != target.limitFrom ||
                pane.rateLimit?.resetsAtUnix != target.limitReset))) {
      showToast('The request changed. Review the current session.');
      return null;
    }
    if (actionableResult(pane)) unawaited(markSeen(pane));
    return pane;
  }

  void setTab(int index) {
    if (index < 0 || index > 2 || _tabIndex == index) return;
    _fullscreenPaneId = null;
    _tabIndex = index;
    final pane = selectedPane;
    if (index == 0 && pane != null && actionableResult(pane)) unawaited(markSeen(pane));
    notifyListeners();
  }

  void selectPane(int paneId) {
    _selectedPaneId = paneId;
    notifyListeners();
  }

  void focusPane(int paneId) {
    final pane = _snapshot.panes.where((p) => p.id == paneId).firstOrNull;
    if (pane == null) return;
    if (actionableResult(pane)) unawaited(markSeen(pane));
    _fullscreenPaneId = null;
    _selectedPaneId = paneId;
    _tabIndex = 0;
    notifyListeners();
  }

  bool actionableResult(CompanionPane pane) =>
      !pane.readOnly && pane.attention == true &&
      (pane.signal == ProjectSignal.unread || pane.signal == ProjectSignal.failed);

  /// Only acknowledge explicit opens (or "Mark all as read"). The hidden
  /// Live tab is still mounted, so a rebuild alone must never consume results.
  Future<void> markSeen(CompanionPane result) async {
    final epoch = hostEpoch;
    final host = activeHost;
    bool sameResult(CompanionPane p) => p.id == result.id &&
        p.projectId == result.projectId && p.chat?['thread'] == result.chat?['thread'] &&
        p.status == result.status && p.message == result.message &&
        p.output == result.output && actionableResult(p);
    bool current() => _current(epoch) && _phase == ConnectionPhase.connected &&
        !_appInBackground && _snapshot.panes.any(sameResult);
    if (host == null || !actionableResult(result) || !current()) return;
    try {
      if (!isDemoMode) {
        final token = await _storage.readToken(host.id);
        if (token == null || !current()) return;
        await _api.sendQuickAction(
          baseUrl: _effectiveBaseUrl(host), token: token,
          paneId: result.id, action: 'seen',
        );
      }
      if (!current()) return;
      _snapshot = _snapshot.copyWith(panes: [
        for (final p in _snapshot.panes) sameResult(p) ? p.copyWith(attention: false) : p,
      ]);
      notifyListeners();
    } on CompanionApiException catch (e) {
      if (_current(epoch)) _handleActionError(host.id, e);
    } on Exception {
      if (_current(epoch)) showToast('Could not mark this result as read.');
    }
  }

  void setProjectQuery(String query) {
    _projectQuery = query;
    notifyListeners();
  }

  void showToast(String msg) {
    if (_disposed) return;
    _toastMessage = msg;
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 2600), () {
      _toastMessage = null;
      if (!_disposed) notifyListeners();
    });
    notifyListeners();
  }

  void _triggerHaptic({bool strong = false}) {
    if (!_settings.haptics) return;
    try {
      final fut = strong ? HapticFeedback.mediumImpact() : HapticFeedback.lightImpact();
      fut.catchError((_) {});
    } catch (_) {
      // Safe no-op in headless/background contexts without a ServicesBinding.
    }
  }

  /// Reacts to Android/iOS foreground/background transitions so returning from
  /// WhatsApp or a locked screen immediately heals the SSE stream without
  /// leaving the user staring at a stale "Retry now" countdown.
  void onAppLifecycleChanged(AppLifecycleState state) {
    if (_disposed || !isPaired || isDemoMode) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _appInBackground = true;
      _pausedAt = DateTime.now();
      if (!_settings.keepAlive) {
        // User disabled background keep-alive: release SSE socket immediately
        // to save battery/radio, and reconnect seamlessly on resume.
        _cancelStream();
        return;
      }
      // Pause retry timers while backgrounded so OS background network blocks
      // do not inflate backoff to 10-25s before the user returns.
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _countdownTimer?.cancel();
      _countdownTimer = null;
      return;
    }

    if (state == AppLifecycleState.resumed) {
      final wasPaused = _pausedAt;
      _appInBackground = false;
      _pausedAt = null;
      if (_phase == ConnectionPhase.revoked) return;

      final pausedLong =
          wasPaused != null && DateTime.now().difference(wasPaused) >= const Duration(seconds: 4);
      final staleStream =
          _lastStreamActivityAt == null ||
          DateTime.now().difference(_lastStreamActivityAt!) >= const Duration(seconds: 12);

      if (_phase != ConnectionPhase.connected || _sseSub == null || pausedLong || staleStream) {
        _backoffAttempt = 0;
        _consecutiveFailures = 0;
        unawaited(_connectActiveHost(silent: _hasSnapshotForHost));
      }
    }
  }

  void openAlertProject(String projectName) {
    final lower = projectName.trim().toLowerCase();
    for (final p in _snapshot.panes) {
      if (p.projectName.toLowerCase() == lower) {
        focusPane(p.id);
        return;
      }
    }
    _projectQuery = projectName;
    _tabIndex = 1;
    notifyListeners();
  }

  /// Launches the interactive Slate demo workspace so users can preview every screen immediately.
  Future<void> enterDemoMode() async {
    _resetHostState();
    _hosts = DemoFixtures.hosts();
    _activeHostId = _hosts.first.id;
    _snapshot = DemoFixtures.snapshot();
    _selectedPaneId = _snapshot.panes.first.id;
    _hasSnapshotForHost = true;
    _consecutiveFailures = 0;
    _phase = ConnectionPhase.connected;
    _connectionError = null;
    _tabIndex = 0;
    notifyListeners();
  }

  void exitDemoMode() {
    if (!isDemoMode) return;
    _resetHostState();
    _hosts = [];
    _activeHostId = null;
    _phase = ConnectionPhase.disconnected;
    _tabIndex = 0;
    notifyListeners();
  }

  /// Pairs with a real TernaryCode desktop host via `POST /api/pair` and stores
  /// the revocable Bearer token securely in Android Keystore.
  Future<String?> pairHost({
    required String rawUrl,
    required String code,
    required String deviceName,
    String? lanUrl,
  }) async {
    // Allow pasting a full pairing URL (`https://.../r/tc.../?pair=CODE&lan=...`)
    // directly into Manual Pairing too.
    final parsedFull = ParsedPairingQr.tryParse(rawUrl);
    final normalized = parsedFull?.baseUrl ?? ParsedPairingQr.normalizeBaseUrl(rawUrl);
    final effectiveCode = code.trim().isNotEmpty ? code.trim() : (parsedFull?.code ?? '');
    final normalizedLan = lanUrl != null && lanUrl.trim().isNotEmpty
        ? ParsedPairingQr.normalizeBaseUrl(lanUrl)
        : parsedFull?.lanUrl;

    if (normalized == null) {
      return 'Enter a valid host address (e.g. http://192.168.1.5:7890).';
    }
    if (effectiveCode.length < 4) {
      return 'Enter the pairing code shown in Settings → Phone.';
    }

    try {
      // If a LAN hint was bundled with a Cloudflare Relay URL, try LAN first so
      // initial pairing on home Wi-Fi uses zero relay requests, falling back to
      // the primary relay URL transparently.
      String pairEndpoint = normalized;
      PairResult result;
      if (normalizedLan != null && normalizedLan != normalized) {
        try {
          result = await _api.pair(
            baseUrl: normalizedLan,
            code: effectiveCode,
            deviceName: deviceName,
          );
          pairEndpoint = normalizedLan;
        } on CompanionApiException catch (e) {
          if (!e.isNetwork) rethrow;
          result = await _api.pair(
            baseUrl: normalized,
            code: effectiveCode,
            deviceName: deviceName,
          );
        }
      } else {
        result = await _api.pair(baseUrl: normalized, code: effectiveCode, deviceName: deviceName);
      }

      // Fetch initial state right away to populate host OS & panes.
      String hostOs = 'Mac';
      CompanionSnapshot initialSnap = const CompanionSnapshot();
      int? latencyMs;
      StateFetchResult? fetched;
      try {
        fetched = await _api.fetchState(baseUrl: pairEndpoint, token: result.deviceToken);
        initialSnap = fetched.snapshot;
        hostOs = fetched.snapshot.hostOs;
        latencyMs = fetched.latencyMs;
      } catch (_) {}

      final uri = Uri.parse(normalized);
      final isRelay = PairedHost.isCloudflareRelayUrl(normalized);
      final hostName = isRelay
          ? '$hostOs · Cloudflare'
          : (hostOs == 'Mac'
                ? 'Mac · ${uri.host}'
                : (uri.host.isNotEmpty ? uri.host : 'TernaryCode'));

      final hostId = 'host-${DateTime.now().microsecondsSinceEpoch}';
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final newHost = PairedHost(
        id: hostId,
        name: hostName,
        baseUrl: normalized,
        lanUrl: normalizedLan != normalized ? normalizedLan : null,
        deviceId: result.deviceId,
        hostOs: hostOs,
        via: PairedHost.inferTransport(pairEndpoint),
        online: true,
        latencyMs: latencyMs,
        paneCount: initialSnap.panes.length,
        lastSeenUnix: now,
      );

      final replaced = _hosts.where((h) => !h.isDemo && h.baseUrl == normalized).toList();
      final paired = [newHost, ..._hosts.where((h) => !h.isDemo && h.baseUrl != normalized)];
      await _storage.writeToken(hostId, result.deviceToken);
      await _storage.saveHosts(paired);
      await _storage.saveActiveHostId(hostId);
      // Retire only the obsolete local entry after its replacement is durable.
      for (final old in replaced) {
        if (old.id == hostId) continue;
        try {
          await _storage.deleteToken(old.id);
        } on PlatformException {
          // The new pairing has already succeeded.
        }
      }
      if (_disposed) return null;
      _resetHostState();
      _hosts = paired;
      _activeHostId = hostId;
      _activeEndpointHostId = hostId;
      _activeEndpointUrl = pairEndpoint;
      _triggerHaptic(strong: true);
      _tabIndex = 0;
      showToast('Paired with $hostName · Keystore saved');
      await _connectActiveHost(pairedSnapshot: fetched);
      unawaited(_requestNotifications());
      return null;
    } on CompanionApiException catch (e) {
      return e.message;
    } catch (e) {
      return 'Pairing failed: $e';
    }
  }

  Future<void> switchHost(String hostId) async {
    if (activeHost?.id == hostId && _phase == ConnectionPhase.connected) {
      return;
    }
    final idx = _hosts.indexWhere((h) => h.id == hostId);
    if (idx == -1) return;

    _resetHostState();
    final epoch = _hostEpoch;
    _activeHostId = hostId;
    _tabIndex = 0;
    final target = _hosts[idx];
    if (!target.isDemo) {
      notifyListeners();
      await _storage.saveActiveHostId(hostId);
      if (!_current(epoch)) return;
    }

    if (target.isDemo) {
      _cancelStream();
      if (!target.online) {
        _phase = ConnectionPhase.reconnecting;
        _connectionError = '${target.name} is unreachable';
        _retryCountdownSec = 4;
      } else {
        _phase = ConnectionPhase.connected;
        _hasSnapshotForHost = true;
        _connectionError = null;
        _snapshot = DemoFixtures.snapshot();
        _selectedPaneId = _snapshot.panes.first.id;
      }
      showToast('Switched to ${target.name}');
      notifyListeners();
      return;
    }

    showToast('Connecting to ${target.name}…');
    await _connectActiveHost();
  }

  Future<void> retryConnection() async {
    final host = activeHost;
    if (host == null) return;
    if (host.isDemo) {
      _hosts = _hosts
          .map((h) => h.id == host.id ? h.copyWith(online: true, latencyMs: 18, paneCount: 4) : h)
          .toList();
      _phase = ConnectionPhase.connected;
      _hasSnapshotForHost = true;
      _consecutiveFailures = 0;
      _connectionError = null;
      _snapshot = DemoFixtures.snapshot();
      _selectedPaneId = _snapshot.panes.first.id;
      showToast('Reconnected to ${host.name}');
      notifyListeners();
      return;
    }
    _backoffAttempt = 0;
    _consecutiveFailures = 0;
    await _connectActiveHost(silent: _hasSnapshotForHost);
  }

  Future<void> unpairActiveHost() async {
    final host = activeHost;
    if (host == null) return;
    _resetHostState();
    final epoch = _hostEpoch;
    notifyListeners();
    if (!host.isDemo) {
      await _storage.deleteToken(host.id);
      if (!_current(epoch)) return;
    }
    _hosts = _hosts.where((h) => h.id != host.id).toList();
    _activeHostId = _hosts.isEmpty ? null : _hosts.first.id;
    _tabIndex = 0;
    _phase = ConnectionPhase.disconnected;
    _connectionError = null;

    if (!host.isDemo) {
      await _storage.saveHosts(_hosts);
      await _storage.saveActiveHostId(_activeHostId);
      if (!_current(epoch)) return;
    }
    showToast('Unpaired ${host.name}');
    notifyListeners();

    if (_hosts.isNotEmpty) {
      await _connectActiveHost();
    }
  }

  Future<void> scanLanHosts() async {
    if (_discoveringLan) return;
    _discoveringLan = true;
    notifyListeners();
    try {
      _discoveredHosts = await _api.discoverLanHosts();
    } finally {
      _discoveringLan = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _connectActiveHost({bool silent = false, StateFetchResult? pairedSnapshot}) async {
    final epoch = _hostEpoch;
    if (_connectingEpoch == epoch) return;
    _connectingEpoch = epoch;
    try {
      _cancelStream();
      final host = activeHost;
      if (host == null) return;
      if (host.isDemo) {
        _phase = host.online ? ConnectionPhase.connected : ConnectionPhase.reconnecting;
        _hasSnapshotForHost = host.online;
        if (host.online) _applySnapshot(host.id, DemoFixtures.snapshot());
        notifyListeners();
        return;
      }

      final String? token;
      try {
        token = await _storage.readToken(host.id);
      } on PlatformException {
        if (_current(epoch)) _scheduleReconnect(host.id, 'Could not access Android Keystore.');
        return;
      }
      if (!_current(epoch)) return;
      if (token == null || token.isEmpty) {
        _phase = ConnectionPhase.revoked;
        _connectionError = 'Missing Keystore token. Please pair again.';
        notifyListeners();
        return;
      }

      if (!silent) {
        _phase = ConnectionPhase.connecting;
        _connectionError = null;
        notifyListeners();
      }

      // Hybrid LAN + Cloudflare Relay probe:
      // Prefer direct Wi-Fi LAN (fast 1.5s probe, 0 Cloudflare quota) whenever
      // a `lanUrl` is stored, seamlessly falling back to `host.baseUrl` (Relay)
      // when away on 4G/5G or another network.
      String chosenUrl = pairedSnapshot == null ? host.baseUrl : _effectiveBaseUrl(host);
      StateFetchResult? initial = pairedSnapshot;
      if (initial == null &&
          host.lanUrl != null &&
          host.lanUrl!.isNotEmpty &&
          host.lanUrl != host.baseUrl) {
        try {
          initial = await _api.fetchState(
            baseUrl: host.lanUrl!,
            token: token,
            timeout: const Duration(milliseconds: 1500),
          );
          chosenUrl = host.lanUrl!;
        } on CompanionApiException catch (e) {
          if (!_current(epoch)) return;
          if (e.isUnauthorized) {
            _markRevoked(host.id, e.message);
            return;
          }
          // LAN unreachable (likely on cellular/remote Wi-Fi) — fall back to Relay.
        }
      }

      if (initial == null) {
        try {
          initial = await _api.fetchState(baseUrl: host.baseUrl, token: token);
          chosenUrl = host.baseUrl;
        } on CompanionApiException catch (e) {
          if (!_current(epoch)) return;
          if (e.isUnauthorized) {
            _markRevoked(host.id, e.message);
            return;
          }
          _scheduleReconnect(host.id, e.message);
          return;
        }
      }

      if (!_current(epoch)) return;
      _activeEndpointHostId = host.id;
      _activeEndpointUrl = chosenUrl;
      final activeVia = PairedHost.inferTransport(chosenUrl);
      _hosts = _hosts.map((h) => h.id == host.id ? h.copyWith(via: activeVia) : h).toList();

      _applySnapshot(host.id, initial.snapshot, latencyMs: initial.latencyMs);
      _phase = ConnectionPhase.connected;
      _hasSnapshotForHost = true;
      _backoffAttempt = 0;
      _consecutiveFailures = 0;
      _lastStreamActivityAt = DateTime.now();
      _connectionError = null;
      notifyListeners();

      _sseSub = _api
          .subscribeEvents(
            baseUrl: chosenUrl,
            token: token,
            onKeepAlive: () {
              if (!_current(epoch)) return;
              _lastStreamActivityAt = DateTime.now();
              _backoffAttempt = 0;
              _consecutiveFailures = 0;
              if (_phase != ConnectionPhase.connected) {
                _phase = ConnectionPhase.connected;
                _connectionError = null;
                notifyListeners();
              }
            },
          )
          .listen(
            (snap) {
              if (!_current(epoch)) return;
              _lastStreamActivityAt = DateTime.now();
              _backoffAttempt = 0;
              _consecutiveFailures = 0;
              _hasSnapshotForHost = true;
              _phase = ConnectionPhase.connected;
              _connectionError = null;
              _applySnapshot(host.id, snap);
              notifyListeners();
            },
            onError: (Object err) {
              if (!_current(epoch)) return;
              if (err is CompanionApiException && err.isUnauthorized) {
                _markRevoked(host.id, err.message);
                return;
              }
              _scheduleReconnect(host.id, err.toString());
            },
            onDone: () {
              if (!_current(epoch)) return;
              if (_phase != ConnectionPhase.revoked) {
                _scheduleReconnect(host.id, 'Event stream closed');
              }
            },
          );
    } finally {
      if (_connectingEpoch == epoch) _connectingEpoch = null;
    }
  }

  void _applySnapshot(String hostId, CompanionSnapshot rawSnap, {int? latencyMs}) {
    final prev = _snapshot;
    rawSnap = rawSnap.forNavigation();

    // Prune locally tracked shells that desktop has since closed.
    final rawIds = rawSnap.panes.map((p) => p.id).toSet();
    _locallyOpenedShellIds.removeWhere((id) => !rawIds.contains(id));

    // If user just spawned/resumed on a project, catch the newly created (or
    // woken) pane before filtering so explicitly spawned shells stay visible
    // even on older desktops (<v0.3.16) that omit `remote_opened`.
    int? autoFocusId;
    if (_spawnDeadline?.isBefore(DateTime.now()) == true) {
      _pendingSpawnProjectId = null;
      _pendingAgent = null;
      _spawnDeadline = null;
      _paneIdsBeforeSpawn = const {};
    }
    if (_pendingSpawnProjectId != null) {
      final targetProj = _pendingSpawnProjectId!;
      final spawned = rawSnap.panes.where(
        (p) =>
            p.projectId == targetProj && p.agentKey == _pendingAgent && !p.readOnly &&
            !_paneIdsBeforeSpawn.contains(p.id) &&
            (_pendingSpawnIsShell || !p.isBareIdleShell),
      );
      if (spawned.isNotEmpty) {
        autoFocusId = spawned.last.id;
        if (_pendingSpawnIsShell) {
          _locallyOpenedShellIds.add(autoFocusId);
        }
        _pendingSpawnProjectId = null;
        _pendingAgent = null;
        _paneIdsBeforeSpawn = const {};
      }
    }

    // Never let untouched idle default shells (`zsh · Idle`) pollute ACTIVE/Live.
    final visiblePanes = rawSnap.panes
        .where((p) => !p.isBareIdleShell || _locallyOpenedShellIds.contains(p.id))
        .toList();
    final snap = rawSnap.copyWith(panes: visiblePanes);
    _snapshot = snap;

    // An answer is through once the pane asks something else (or nothing).
    _pendingAnswers.removeWhere((paneId, promptId) {
      final pane = snap.panes.where((p) => p.id == paneId).firstOrNull;
      final through = pane == null || pane.prompt?.id != promptId;
      if (through) _pendingAnswerTimers.remove(paneId)?.cancel();
      return through;
    });

    if (autoFocusId != null && snap.panes.any((p) => p.id == autoFocusId)) {
      _selectedPaneId = autoFocusId;
    }

    if (_selectedPaneId == null || !snap.panes.any((p) => p.id == _selectedPaneId)) {
      _selectedPaneId = snap.panes.isNotEmpty ? snap.panes.first.id : null;
    }
    final target = _notificationTarget;
    if (target != null) {
      _notificationTarget = null;
      _reviewNotification(target);
    }

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    _hosts = _hosts.map((h) {
      if (h.id != hostId) return h;
      return h.copyWith(
        online: true,
        hostOs: snap.hostOs,
        paneCount: snap.panes.length,
        latencyMs: latencyMs ?? h.latencyMs,
        lastSeenUnix: now,
      );
    }).toList();

    _dispatchTransitionNotifications(prev, snap);
  }

  void _dispatchTransitionNotifications(CompanionSnapshot prev, CompanionSnapshot next) {
    final hostId = activeHost?.id;
    if (hostId == null || isDemoMode) return;
    final previous = {for (final p in prev.panes) p.id: p};
    final activeIds = next.panes.map((p) => p.id).toSet();
    _notifiedSignatures.removeWhere((id, _) => !activeIds.contains(id));

    for (final pane in next.panes) {
      if (pane.readOnly) continue;
      final sig =
          '${pane.effectiveStatus}|${pane.rateLimit?.fromProfile ?? ''}|${pane.message ?? ''}|${pane.prompt?.id ?? ''}';
      if (_notifiedSignatures[pane.id] == sig) continue;

      final old = previous[pane.id];
      _notifiedSignatures[pane.id] = sig;
      if (old == null) continue;

      final asked = pane.prompt;
      // Once when the agent starts asking (not again for each step of a question being
      // answered, nor while an answer is being sent).
      final askedBefore = old.prompt != null;
      if (asked != null) {
        if (asked.kind != PromptKind.select &&
            !askedBefore &&
            !_pendingAnswers.containsKey(pane.id) &&
            _settings.notifInput) {
          // What is asked, read from the agent's screen ("Bash command · npm test").
          _notifications.showApprovalAlert(
            hostId: hostId,
            promptId: asked.id,
            quickActions: asked.canAnswerFromNotification && pane.rateLimit == null,
            paneId: pane.id,
            project: pane.projectName,
            agent: pane.label,
            command: asked.summary,
          );
        }
      } else if (pane.effectiveStatus == 'needs_input' && _settings.notifInput) {
        _notifications.showApprovalAlert(
          hostId: hostId,
          paneId: pane.id,
          project: pane.projectName,
          agent: pane.label,
          command: pane.message ?? 'Waiting for your input',
        );
      } else if (pane.rateLimit != null && _settings.notifLimit) {
        final healthy = next.healthyProfilesFor(pane);
        _notifications.showRateLimitAlert(
          hostId: hostId,
          limitReset: pane.rateLimit!.resetsAtUnix,
          paneId: pane.id,
          project: pane.projectName,
          fromProfile: pane.rateLimit!.fromProfile,
          resetsIn: pane.rateLimit!.resetsInLabel,
          nextProfileId: healthy.isNotEmpty ? healthy.first.id : null,
        );
      } else if (pane.signal == ProjectSignal.failed && _settings.notifFailed) {
        _notifications.showFailedAlert(
          hostId: hostId,
          paneId: pane.id,
          project: pane.projectName,
          title: pane.statusLabel,
          message: pane.message ?? '${pane.label} failed',
        );
      }
    }
  }

  void _markRevoked(String hostId, String message) {
    _cancelStream();
    _phase = ConnectionPhase.revoked;
    _connectionError = message;
    _hosts = _hosts.map((h) => h.id == hostId ? h.copyWith(online: false) : h).toList();
    notifyListeners();
  }

  void _scheduleReconnect(String hostId, String reason) {
    _cancelStream();
    _connectionError = reason;

    // While app is backgrounded on Android, pause retries instead of climbing
    // backoff to 10s+; `onAppLifecycleChanged(resumed)` will heal instantly.
    if (_appInBackground) {
      _phase = ConnectionPhase.reconnecting;
      notifyListeners();
      return;
    }

    _consecutiveFailures++;
    _hosts = _hosts.map((h) => h.id == hostId ? h.copyWith(online: false) : h).toList();
    _phase = ConnectionPhase.reconnecting;

    // First retry fires almost immediately (350ms) so momentary Wi-Fi roams or
    // desktop ticks recover invisibly without ever flashing "Retry now".
    const delaysMs = [350, 1000, 2000, 4000, 8000, 10000];
    final delayMs = delaysMs[_backoffAttempt.clamp(0, delaysMs.length - 1)];
    _backoffAttempt++;
    final sec = (delayMs / 1000).ceil();
    _retryCountdownSec = delayMs >= 1000 ? sec : 0;
    notifyListeners();

    if (delayMs >= 1000) {
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (_disposed) {
          t.cancel();
          return;
        }
        if (_retryCountdownSec > 1) {
          _retryCountdownSec--;
          notifyListeners();
        } else {
          t.cancel();
        }
      });
    }

    _reconnectTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!_disposed && !_appInBackground && activeHost?.id == hostId) {
        _connectActiveHost(silent: _hasSnapshotForHost);
      }
    });
  }

  void _handleActionError(String hostId, CompanionApiException e) {
    if (_disposed || activeHost?.id != hostId) return;
    if (e.isUnauthorized) {
      _markRevoked(hostId, e.message);
    } else if (e.isNetwork && _phase == ConnectionPhase.connected) {
      _scheduleReconnect(hostId, e.message);
    }
    showToast(e.message);
  }

  void _cancelStream() {
    _sseSub?.cancel();
    _sseSub = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
  }

  // ---------------------------------------------------------------- Actions

  bool _readyForAction([int? paneId]) {
    if (!_hasSnapshotForHost || _phase != ConnectionPhase.connected) {
      showToast('Not connected. Check the computer and try again.');
      return false;
    }
    if (paneId != null && _snapshot.panes.any((p) => p.id == paneId && p.readOnly)) {
      showToast('Only the parent can control this agent.');
      return false;
    }
    if (paneId != null && !_snapshot.panes.any((p) => p.id == paneId)) {
      showToast('This session has ended.');
      return false;
    }
    return true;
  }

  /// Revalidate the original host and thread after every await. Never replay a
  /// write automatically if the connection drops during an upload or send.
  Future<Map<String,dynamic>> workspaceRequest(
    int epoch, CompanionPane? pane, String endpoint, Map<String,dynamic> body,
  ) async {
    final host = activeHost;
    void validate({bool switched = false}) {
      if (!_current(epoch) || host == null || host.id != activeHost?.id || !_hasSnapshotForHost || _phase != ConnectionPhase.connected) {
        throw const CompanionApiException('Connection changed. Reopen the session.');
      }
      if (pane == null && endpoint != 'project/worktree' ||
          pane != null && (endpoint == 'project/worktree' ||
          (endpoint.startsWith('pane/') ? endpoint != 'pane/${pane.id}/input' : body['pane'] != pane.id))) {
        throw const CompanionApiException('Session mismatch.');
      }
      if (pane != null) {
        final now = snapshot.panes.where((p)=>p.id==pane.id).firstOrNull;
        if (now == null || now.projectId != pane.projectId || now.chat == null) {
          throw const CompanionApiException('This conversation changed.');
        }
        // A successful login can publish its replacement thread over SSE
        // before the HTTP acknowledgement arrives. Accept only that target.
        final choice = body['select'];
        final selected = switched && choice is Map && choice['provider'] == now.agentKey &&
            choice['profile'] == now.profile;
        if ((!selected && now.chat?['thread'] != pane.chat?['thread']) ||
            (endpoint == 'chat/providers' && body['thread'] != pane.chat?['thread'])) {
          throw const CompanionApiException('This conversation changed.');
        }
        if ((now.readOnly || pane.readOnly) && endpoint != 'chat/history' && endpoint != 'download') {
          throw const CompanionApiException('Only the parent can control this agent.');
        }
      }
    }
    validate();
    if (isDemoMode) throw const CompanionApiException('Pair a computer to run this action.');
    final token = await _storage.readToken(host!.id);
    validate();
    if (token == null) throw const CompanionApiException('Pair this computer again.');
    try {
      final data = await _api.workspaceRequest(baseUrl:_effectiveBaseUrl(host),token:token,endpoint:endpoint,body:body);
      validate(switched: endpoint == 'chat/providers' && data['ok'] == true);
      return data;
    } on CompanionApiException catch(e) {
      if (_current(epoch) && e.isUnauthorized) _handleActionError(host.id,e);
      rethrow;
    }
  }

  Future<void> sendQuickAction(int paneId, String action) async {
    final epoch = _hostEpoch;
    if (!_readyForAction(paneId)) return;
    final original = _snapshot.panes.firstWhere((p) => p.id == paneId);
    final answering = action == 'approve' || action == 'reject';
    if (answering && !original.canAnswerLegacyApproval) {
      showToast('Review the current question before answering.');
      return;
    }
    if (action == 'approve' && _settings.biometric) {
      final ok = await _notifications.authenticateBiometric('Confirm approval for agent command');
      if (!_current(epoch)) return;
      if (!ok) {
        showToast('Approval cancelled');
        return;
      }
    }

    _triggerHaptic(strong: action == 'approve' || action == 'interrupt');

    if (isDemoMode) {
      _handleDemoQuickAction(paneId, action);
      return;
    }

    final host = activeHost;
    if (host == null) return;
    final token = await _storage.readToken(host.id);
    if (token == null || !_current(epoch) || !_readyForAction(paneId)) return;
    final current = _snapshot.panes.firstWhere((p) => p.id == paneId);
    if (answering && (!current.canAnswerLegacyApproval || current.message != original.message)) {
      showToast('Review the current question before answering.');
      return;
    }

    try {
      await _api.sendQuickAction(
        baseUrl: _effectiveBaseUrl(host),
        token: token,
        paneId: paneId,
        action: action,
      );
      if (!_current(epoch)) return;
      if (action == 'dismiss_limit') {
        _optimisticallyDismissRateLimit(paneId);
      }
      final verb = action == 'approve'
          ? 'Approved'
          : action == 'reject'
          ? 'Rejected'
          : action == 'dismiss_limit'
          ? 'Dismissed rate-limit notice'
          : 'Interrupted (^C)';
      showToast(verb);
    } on CompanionApiException catch (e) {
      if (_current(epoch)) _handleActionError(host.id, e);
    }
  }

  /// Whether an answer to `promptId` was sent and the desktop still shows that question.
  bool isAnswering(int paneId, String promptId) => _pendingAnswers[paneId] == promptId;

  /// Answers the question the agent in `paneId` asks (desktop 0.3.35+): option `option` (with
  /// `text` for a typed answer or a note after a No), the ticks of a list of several (`checked`),
  /// or Esc (`cancel`). The desktop moves the cursor and types the keys; a question that
  /// changed in the meantime is refused, and the card shows the current one. Returns whether
  /// the answer was sent.
  Future<bool> answerPrompt(
    int paneId,
    AgentPrompt prompt, {
    int? option,
    String? text,
    List<int>? checked,
    bool cancel = false,
  }) async {
    final epoch = _hostEpoch;
    if (isAnswering(paneId, prompt.id)) return false;
    bool sameQuestion() {
      if (!_current(epoch) || !_readyForAction(paneId)) return false;
      if (_snapshot.panes.firstWhere((p) => p.id == paneId).prompt?.id == prompt.id) return true;
      showToast('That question changed — showing the current one');
      return false;
    }

    if (!sameQuestion()) return false;
    final chosen = prompt.options.where((o) => o.index == option).firstOrNull;
    final approving =
        !cancel &&
        chosen != null &&
        chosen.isAllow &&
        (prompt.kind == PromptKind.permission ||
            prompt.kind == PromptKind.plan ||
            prompt.kind == PromptKind.trust);
    if (approving && _settings.biometric) {
      final ok = await _notifications.authenticateBiometric('Confirm approval for agent command');
      if (!sameQuestion()) return false;
      if (!ok) {
        showToast('Approval cancelled');
        return false;
      }
    }
    _triggerHaptic(strong: approving);

    if (isDemoMode) {
      _handleDemoAnswer(paneId, prompt, chosen, text: text, checked: checked, cancel: cancel);
      return true;
    }

    final host = activeHost;
    if (host == null) return false;
    final token = await _storage.readToken(host.id);
    if (token == null || !sameQuestion() || isAnswering(paneId, prompt.id)) return false;

    _pendingAnswers[paneId] = prompt.id;
    notifyListeners();
    try {
      await _api.answerPrompt(
        baseUrl: _effectiveBaseUrl(host),
        token: token,
        paneId: paneId,
        promptId: prompt.id,
        option: option,
        text: text,
        checked: checked,
        cancel: cancel,
      );
      if (!_current(epoch) || !isAnswering(paneId, prompt.id)) return true;
      // Still the same question long after: say so, and let it be answered again.
      _pendingAnswerTimers.remove(paneId)?.cancel();
      _pendingAnswerTimers[paneId] = Timer(answerTimeout, () {
        _pendingAnswerTimers.remove(paneId);
        if (_disposed || _pendingAnswers[paneId] != prompt.id) return;
        _pendingAnswers.remove(paneId);
        showToast('The agent has not taken the answer yet — try again');
        notifyListeners();
      });
      return true;
    } on CompanionApiException catch (e) {
      if (!_current(epoch) || !isAnswering(paneId, prompt.id)) return false;
      _pendingAnswers.remove(paneId);
      if (e.statusCode == 409) {
        showToast('That question changed — showing the current one');
        notifyListeners();
      } else if (e.statusCode == 404) {
        showToast('Update TernaryCode on the computer to answer from the phone');
        notifyListeners();
      } else {
        _handleActionError(host.id, e);
      }
      return false;
    }
  }

  /// How long an answer may take to show on the desktop before the card frees its buttons.
  Duration answerTimeout = const Duration(seconds: 12);

  /// Hosts whose TernaryCode has no `/history` yet (said once).
  final Set<String> _historyUnsupported = {};

  /// The pane's earlier output (its last [lines] rows): what the live output, the end of the
  /// screen only, leaves out. `null` when it cannot be read now.
  Future<PaneHistory?> loadPaneHistory(int paneId, {int lines = 3000}) async {
    final epoch = _hostEpoch;
    if (!_readyForAction(paneId)) return null;
    if (isDemoMode) {
      final pane = snapshot.panes.where((p) => p.id == paneId).firstOrNull;
      if (pane == null) return null;
      final earlier = [for (var i = 1; i <= 60; i++) '  earlier output line $i'].join('\n');
      final text = '$earlier\n${pane.output}';
      return PaneHistory(
        text: text,
        lines: '\n'.allMatches(text).length + 1,
        more: false,
        source: 'terminal',
      );
    }
    final host = activeHost;
    if (host == null || _historyUnsupported.contains(host.id)) return null;
    final token = await _storage.readToken(host.id);
    if (token == null || !_current(epoch)) return null;
    try {
      final history = await _api.fetchPaneHistory(
        baseUrl: _effectiveBaseUrl(host),
        token: token,
        paneId: paneId,
        lines: lines,
      );
      return _current(epoch) && _snapshot.panes.any((p) => p.id == paneId) ? history : null;
    } on CompanionApiException catch (e) {
      if (!_current(epoch)) return null;
      if (e.statusCode == 404 && e.message != 'no such pane') {
        _historyUnsupported.add(host.id);
        showToast('Update TernaryCode on the computer to scroll back further');
      } else if (e.isUnauthorized) {
        _handleActionError(host.id, e);
      } else if (e.statusCode != 404) {
        showToast('Could not load earlier output');
      }
      return null;
    }
  }

  /// Dismisses a stale rate-limit banner on `paneId` and clears profile cooldown
  /// on desktop when no other pane is still blocked on that profile.
  Future<void> dismissRateLimit(int paneId) {
    return sendQuickAction(paneId, 'dismiss_limit');
  }

  /// Asks desktop (`v0.3.20+`) to refresh recent session history for `projectId`
  /// and its worktrees so the Run / Resume Agent popup shows up-to-date items.
  Future<void> refreshProjectSessions(int projectId) async {
    if (isDemoMode || !_readyForAction()) return;
    final epoch = _hostEpoch;
    final host = activeHost;
    if (host == null) return;
    final token = await _storage.readToken(host.id);
    if (token == null || !_current(epoch)) return;
    try {
      await _api.refreshProjectSessions(
        baseUrl: _effectiveBaseUrl(host),
        token: token,
        projectId: projectId,
      );
    } catch (_) {
      // Best-effort background refresh; older desktops safely ignore it.
    }
  }

  void _optimisticallyDismissRateLimit(int paneId) {
    final panes = List<CompanionPane>.of(_snapshot.panes);
    final idx = panes.indexWhere((p) => p.id == paneId);
    if (idx == -1) return;
    final pane = panes[idx];
    final profId = pane.rateLimit?.fromProfile ?? pane.profile;
    panes[idx] = pane.copyWith(
      clearRateLimit: true,
      status: pane.status == 'rate_limited' ? 'idle' : pane.status,
      statusLabel: pane.status == 'rate_limited' ? 'Idle' : pane.statusLabel,
    );
    var profiles = _snapshot.profiles;
    if (profId != null && profId.isNotEmpty) {
      final stillLimited = panes.any((p) => p.id != paneId && p.rateLimit?.fromProfile == profId);
      if (!stillLimited) {
        profiles = profiles
            .map(
              (pr) => pr.id == profId && (pr.state == 'rate_limited' || pr.state == 'cooldown')
                  ? pr.copyWith(state: 'idle', clearResetsAt: true)
                  : pr,
            )
            .toList();
      }
    }
    _snapshot = _snapshot.copyWith(panes: panes, profiles: profiles);
    notifyListeners();
  }

  Future<TerminalDelivery> sendTerminalInput(
    int paneId,
    String text, {
    bool enter = true,
    String? toastLabel,
    bool silent = false,
  }) {
    final epoch = _hostEpoch;
    if (!_readyForAction(paneId)) {
      return Future.value(TerminalDelivery.notSent);
    }
    if (!silent) {
      _triggerHaptic();
    }
    if (isDemoMode) {
      _handleDemoInput(paneId, text, enter: enter, toastLabel: silent ? null : toastLabel);
      return Future.value(TerminalDelivery.sent);
    }

    // Serialize writes in FIFO order so rapid sends never interleave text & Enter.
    final next = _sendQueue.then(
      (_) => _performSendTerminalInput(
        epoch,
        paneId,
        text,
        enter: enter,
        toastLabel: toastLabel,
        silent: silent,
      ),
    );
    _sendQueue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// Answers a detected interactive TUI prompt (e.g. Claude Code workspace trust
  /// dialog, permission menu, Codex/Gemini confirmation, or `[Y/n]` prompt) by
  /// sending the exact arrow delta + Enter or confirmation key sequence.
  Future<void> selectInteractiveOption(
    int paneId,
    InteractivePrompt prompt,
    InteractivePromptOption option,
  ) async {
    final epoch = _hostEpoch;
    if (!_readyForAction(paneId)) return;
    // Older desktops only provide terminal text, not typed permission roles.
    // Confirm before sending a choice unless it is an explicit refusal.
    if (_settings.biometric && !option.isDanger) {
      final before = _snapshot.panes.firstWhere((p) => p.id == paneId).output;
      final confirmed = await _notifications.authenticateBiometric('Confirm terminal choice');
      if (!_current(epoch) || !_readyForAction(paneId)) return;
      if (!confirmed) {
        showToast('Confirmation cancelled');
        return;
      }
      if (_snapshot.panes.firstWhere((p) => p.id == paneId).output != before) {
        showToast('The terminal changed. Review the current options.');
        return;
      }
    }
    switch (prompt.kind) {
      case PromptInputKind.tuiMenu:
        final delta = option.index - prompt.selectedIndex;
        if (delta != 0) {
          final seq = delta > 0 ? '\x1B[B' : '\x1B[A';
          final steps = delta.abs();
          for (var s = 0; s < steps; s++) {
            if (!_current(epoch)) return;
            final result = await sendTerminalInput(paneId, seq, enter: false, silent: true);
            if (result != TerminalDelivery.sent) return;
            if (menuKeyDelay > Duration.zero) {
              await Future<void>.delayed(menuKeyDelay);
            }
          }
        }
        if (!_current(epoch)) return;
        await sendTerminalInput(paneId, '', enter: true, toastLabel: 'Selected: ${option.label}');
      case PromptInputKind.yesNo:
        final key = option.shortcutKey ?? (option.index == 0 ? 'y' : 'n');
        await sendTerminalInput(paneId, key, enter: true, toastLabel: 'Sent ${option.label}');
      case PromptInputKind.confirmCancel:
        if (option.shortcutKey == 'esc') {
          await sendTerminalInput(paneId, '\x1B', enter: false, toastLabel: 'Sent Esc');
        } else {
          await sendTerminalInput(paneId, '', enter: true, toastLabel: 'Confirmed');
        }
    }
  }

  Future<TerminalDelivery> _performSendTerminalInput(
    int epoch,
    int paneId,
    String text, {
    required bool enter,
    String? toastLabel,
    bool silent = false,
  }) async {
    final host = activeHost;
    bool canSend() =>
        _current(epoch) &&
        _phase == ConnectionPhase.connected &&
        _snapshot.panes.any((p) => p.id == paneId);
    if (host == null || !canSend()) return TerminalDelivery.notSent;
    var result = TerminalDelivery.notSent;
    try {
      final token = await _storage.readToken(host.id);
      if (!canSend()) return result;
      if (token == null) {
        showToast('Pair this computer again to send input.');
        return result;
      }
      final normalized = text.replaceAll('\r\n', '\n');
      final clean = enter && normalized.isNotEmpty
          ? normalized.replaceFirst(RegExp(r'[\r\n]+$'), '')
          : normalized;

      if (enter && clean.isNotEmpty) {
        // Wrap multi-line prompts in ANSI bracketed paste so inner newlines do
        // not submit early, then send standalone Enter after `enterDelay` so TUI
        // paste-burst detectors submit instead of inserting a trailing newline.
        final payload = clean.contains('\n') ? '\x1B[200~$clean\x1B[201~' : clean;
        await _api.sendInput(
          baseUrl: _effectiveBaseUrl(host),
          token: token,
          paneId: paneId,
          text: payload,
          enter: false,
        );
        result = TerminalDelivery.enterUnconfirmed;
        if (enterDelay > Duration.zero) {
          await Future<void>.delayed(enterDelay);
        }
        if (!canSend()) return result;
        await _api.sendInput(
          baseUrl: _effectiveBaseUrl(host),
          token: token,
          paneId: paneId,
          text: '',
          enter: true,
        );
      } else {
        await _api.sendInput(
          baseUrl: _effectiveBaseUrl(host),
          token: token,
          paneId: paneId,
          text: clean,
          enter: enter,
        );
      }
      if (!silent && _current(epoch)) {
        showToast(toastLabel ?? 'Sent to pane');
      }
      return TerminalDelivery.sent;
    } on CompanionApiException catch (e) {
      if (_current(epoch)) _handleActionError(host.id, e);
    } on PlatformException {
      if (_current(epoch)) showToast('Could not access Android Keystore.');
    }
    return result;
  }

  Future<void> switchProfile(
    int paneId,
    String profileId, {
    CompanionRateLimit? expectedLimit,
    String? model,
  }) async {
    final epoch = _hostEpoch;
    final original = selectedPane;
    bool available() {
      if (!_current(epoch) || !_readyForAction(paneId)) return false;
      final pane = _snapshot.panes.firstWhere((p) => p.id == paneId);
      if (original?.id == paneId && original?.chat != null &&
          (selectedPane?.id != paneId || pane.projectId != original?.projectId ||
           pane.chat?['thread'] != original?.chat?['thread'])) {
        showToast('This conversation changed.');
        return false;
      }
      if (expectedLimit != null &&
          (pane.rateLimit?.fromProfile != expectedLimit.fromProfile ||
              pane.rateLimit?.resetsAtUnix != expectedLimit.resetsAtUnix ||
              expectedLimit.resetsAtUnix <= DateTime.now().millisecondsSinceEpoch ~/ 1000)) {
        showToast('The usage limit changed. Review the current session.');
        return false;
      }
      if (_snapshot.healthyProfilesFor(pane).any((p) => p.id == profileId)) return true;
      showToast('That account is no longer available.');
      return false;
    }

    if (!available()) return;
    _triggerHaptic(strong: true);
    if (isDemoMode) {
      _handleDemoFailover(paneId, profileId);
      return;
    }

    final host = activeHost;
    if (host == null) return;
    final token = await _storage.readToken(host.id);
    if (token == null || !available()) return;

    try {
      await _api.switchProfile(
        baseUrl: _effectiveBaseUrl(host),
        token: token,
        paneId: paneId,
        profileId: profileId,
      );
      if (model != null && original != null && original.id == paneId) {
        // Older desktops accept a model only after the new driver is ready.
        // Never retry a write or apply the choice to another active tab.
        for (int attempt = 0; attempt < 40 && _current(epoch); attempt++) {
          final target = selectedPane;
          if (target == null || target.id != paneId || target.readOnly ||
              target.projectId != original.projectId || _phase != ConnectionPhase.connected) {
            return;
          }
          final chat = target.chat;
          if (target.profile == profileId && chat != null && chat['ready'] == true &&
              chat['thread'] != original.chat?['thread']) {
            final catalog = chat['models'] as List? ?? const [];
            if (!catalog.any((m) => m is Map && m['id'] == model)) {
              showToast('Model unavailable on this account.');
              return;
            }
            await workspaceRequest(epoch, target, 'pane/$paneId/input', {
              'action': 'configure', 'enter': false,
              'text': jsonEncode([chat['driver'], profileId, model, null]),
            });
            return;
          }
          if (target.profile != original.profile && target.profile != profileId) return;
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        if (_current(epoch)) showToast('Check the active account and model before sending.');
      } else if (_current(epoch)) {
        showToast('Requested switch to $profileId');
      }
    } on CompanionApiException catch (e) {
      if (_current(epoch)) _handleActionError(host.id, e);
    }
  }

  bool _launchAvailable(int targetId, String agent, String? profileId) {
    if (!_readyForAction()) return false;
    if (!_snapshot.projects.any(
      (p) => p.id == targetId || p.worktrees.any((w) => w.id == targetId),
    )) {
      showToast('That workspace is no longer available.');
      return false;
    }
    if (profileId != null &&
        !_snapshot.profiles.any((p) => p.id == profileId && p.ready && p.agentKey == agent)) {
      showToast('That account is no longer available.');
      return false;
    }
    return true;
  }

  Future<void> resumeSession({
    required CompanionProject project,
    required CompanionSession session,
    CompanionWorktree? worktree,
    String? profileId,
  }) async {
    final epoch = _hostEpoch;
    _triggerHaptic();
    if (worktree != null && worktree.id <= 0) {
      showToast('Update desktop to target this worktree.');
      return;
    }
    final targetId = worktree?.id ?? project.id;
    final targetName = worktree != null ? '${project.name} › ${worktree.name}' : project.name;
    final targetBranch = worktree?.branch ?? project.branch;
    final chosenProfile = (profileId != null && profileId.isNotEmpty)
        ? profileId
        : _snapshot.profiles.any(
            (p) => p.id == session.profile && p.ready && p.agentKey == session.agentKey,
          )
        ? session.profile
        : null;
    if (!_launchAvailable(targetId, session.agentKey, chosenProfile)) return;
    if (!session.canResume) {
      if (_snapshot.panes.any((p) => p.id == session.livePane && p.projectId == targetId)) {
        focusPane(session.livePane!);
      } else {
        showToast('That session is no longer available.');
      }
      return;
    }

    if (isDemoMode) {
      final nextId = _snapshot.panes.fold<int>(0, (m, p) => p.id > m ? p.id : m) + 1;
      final label = _agentDisplayLabel(session.agent);
      final newPane = CompanionPane(
        id: nextId,
        projectId: targetId,
        parentProjectId: worktree != null ? project.id : null,
        projectName: targetName,
        label: label,
        task: session.title,
        branch: targetBranch,
        provider: label,
        profile: chosenProfile ?? _defaultProfileFor(session.agent),
        supportsProfiles:
            session.agent == 'claude' || session.agent == 'codex' || session.agent == 'antigravity',
        status: 'running',
        statusLabel: 'Running',
        message: 'Resumed ${session.title}',
        age: 'now',
        output: '● Resumed $label session “${session.title}” in $targetName…',
      );
      _snapshot = _snapshot.copyWith(panes: [newPane, ..._snapshot.panes]);
      _selectedPaneId = nextId;
      _tabIndex = 0;
      showToast('Resuming “${session.title}” in $targetName');
      notifyListeners();
      return;
    }

    final host = activeHost;
    if (host == null) return;
    final token = await _storage.readToken(host.id);
    if (token == null ||
        !_current(epoch) ||
        !_launchAvailable(targetId, session.agentKey, chosenProfile)) {
      return;
    }

    _pendingSpawnProjectId = targetId;
    _pendingAgent = session.agentKey;
    _spawnDeadline = DateTime.now().add(const Duration(seconds: 15));
    _paneIdsBeforeSpawn = _snapshot.panes
        .where((p) => p.projectId == targetId)
        .map((p) => p.id)
        .toSet();

    try {
      await _api.resumeSession(
        baseUrl: _effectiveBaseUrl(host),
        token: token,
        projectId: targetId,
        agent: session.agent,
        sessionId: session.id,
        profileId: chosenProfile,
      );
      if (!_current(epoch)) return;
      _tabIndex = 0;
      showToast('Resuming “${session.title}”');
      notifyListeners();
    } on CompanionApiException catch (e) {
      if (!_current(epoch)) return;
      _pendingSpawnProjectId = null;
      _paneIdsBeforeSpawn = const {};
      _handleActionError(host.id, e);
    }
  }

  /// Create a new branch from HEAD and follow only the requested session.
  Future<void> startWorktree(CompanionProject project, String agent, String? profile, String name) async {
    final epoch = _hostEpoch;
    if (!_launchAvailable(project.id, agent, profile)) return;
    if (!const ['claude', 'codex', 'antigravity'].contains(agent) ||
        !RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,199}$').hasMatch(name) ||
        name.contains('..') || name.endsWith('.lock') || name.endsWith('.')) {
      showToast('Choose a valid worktree name.');
      return;
    }
    final existing = project.worktrees.map((w) => w.id).toSet();
    final before = snapshot.panes.map((p) => p.id).toSet();
    try {
      await workspaceRequest(epoch, null, 'project/worktree', {
        'project_id': project.id, 'agent': agent, 'profile_id': ?profile, 'worktree': name,
      });
      if (!_current(epoch)) return;
      showToast('Creating $name from HEAD…');
      for (var i = 0; i < 30 && _current(epoch); i++) {
        final root = snapshot.projects.where((p) => p.id == project.id).firstOrNull;
        final targets = root?.worktrees.where((w) => !existing.contains(w.id) &&
          (w.branch == name || w.name == name)).map((w) => w.id).toSet() ?? <int>{};
        final target = snapshot.panes.where((p) => !before.contains(p.id) &&
          !p.readOnly && p.agentKey == agent && targets.contains(p.projectId)).firstOrNull;
        if (target != null) {
          focusPane(target.id);
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (_current(epoch)) showToast('Check Projects for the new worktree.');
    } on CompanionApiException catch (e) {
      if (_current(epoch)) showToast(e.message);
    }
  }

  Future<void> spawnAgent({
    required CompanionProject project,
    required String agent,
    String? profileId,
    CompanionWorktree? worktree,
  }) async {
    final epoch = _hostEpoch;
    _triggerHaptic(strong: true);
    final label = _agentDisplayLabel(agent);
    if (worktree != null && worktree.id <= 0) {
      showToast('Update desktop to target this worktree.');
      return;
    }
    final targetId = worktree?.id ?? project.id;
    if (!_launchAvailable(targetId, agent, profileId)) return;
    final targetName = worktree != null ? '${project.name} › ${worktree.name}' : project.name;
    final targetBranch = worktree?.branch ?? project.branch;

    if (isDemoMode) {
      final nextId = _snapshot.panes.fold<int>(0, (m, p) => p.id > m ? p.id : m) + 1;
      final isShell = agent == 'shell';
      final chosenProfile = isShell ? null : (profileId ?? _defaultProfileFor(agent));
      final newPane = CompanionPane(
        id: nextId,
        projectId: targetId,
        parentProjectId: worktree != null ? project.id : null,
        projectName: targetName,
        label: label,
        branch: targetBranch,
        provider: isShell ? null : label,
        profile: chosenProfile,
        supportsProfiles:
            !isShell &&
            (agent == 'claude' || agent == 'codex' || agent == 'antigravity' || agent == 'devin'),
        status: 'running',
        statusLabel: 'Running',
        message: 'Started $label',
        age: 'now',
        output: isShell
            ? '~/code/$targetName ${targetBranch ?? 'main'} ❯ '
            : '● Starting $label in $targetName…\n◦ Ready for your instruction',
      );
      _snapshot = _snapshot.copyWith(panes: [newPane, ..._snapshot.panes]);
      _selectedPaneId = nextId;
      _tabIndex = 0;
      showToast('Started $label in $targetName');
      notifyListeners();
      return;
    }

    final host = activeHost;
    if (host == null) return;
    final token = await _storage.readToken(host.id);
    if (token == null || !_current(epoch) || !_launchAvailable(targetId, agent, profileId)) return;

    _pendingSpawnProjectId = targetId;
    _pendingAgent = agent;
    _spawnDeadline = DateTime.now().add(const Duration(seconds: 15));
    _paneIdsBeforeSpawn = _snapshot.panes
        .where((p) => p.projectId == targetId)
        .map((p) => p.id)
        .toSet();

    try {
      await _api.spawnAgent(
        baseUrl: _effectiveBaseUrl(host),
        token: token,
        projectId: targetId,
        agent: agent,
        profileId: profileId,
      );
      if (!_current(epoch)) return;
      _tabIndex = 0;
      showToast('Starting $label in $targetName…');
      notifyListeners();
    } on CompanionApiException catch (e) {
      if (!_current(epoch)) return;
      _pendingSpawnProjectId = null;
      _pendingAgent = null;
      _paneIdsBeforeSpawn = const {};
      _handleActionError(host.id, e);
    }
  }

  /// Closes an active agent or terminal pane on desktop (removing it from Active).
  Future<void> closePane(CompanionPane pane) async {
    final epoch = _hostEpoch;
    if (!_readyForAction(pane.id)) return;
    _triggerHaptic(strong: true);
    if (isDemoMode) {
      final remaining = _snapshot.panes.where((p) => p.id != pane.id).toList();
      _snapshot = _snapshot.copyWith(panes: remaining);
      if (_selectedPaneId == pane.id) {
        _selectedPaneId = remaining.isNotEmpty ? remaining.first.id : null;
      }
      showToast('Closed ${pane.label} in ${pane.projectName}');
      notifyListeners();
      return;
    }

    final host = activeHost;
    if (host == null) return;
    final token = await _storage.readToken(host.id);
    if (token == null || !_current(epoch) || !_readyForAction(pane.id)) return;
    final latest = _snapshot.panes.firstWhere((p) => p.id == pane.id);
    if (latest.projectId != pane.projectId || latest.chat?['thread'] != pane.chat?['thread'] ||
        (!pane.busy && latest.busy)) {
      showToast('This session changed. Review it before closing.');
      return;
    }

    try {
      await _api.closePane(baseUrl: _effectiveBaseUrl(host), token: token, paneId: pane.id);
      if (!_current(epoch)) return;
      _locallyOpenedShellIds.remove(pane.id);
      final remaining = _snapshot.panes.where((p) => p.id != pane.id).toList();
      _snapshot = _snapshot.copyWith(panes: remaining);
      if (_selectedPaneId == pane.id) {
        _selectedPaneId = remaining.isNotEmpty ? remaining.first.id : null;
      }
      showToast('Closed ${pane.label} in ${pane.projectName}');
      notifyListeners();
    } on CompanionApiException catch (e) {
      if (_current(epoch)) _handleActionError(host.id, e);
    }
  }

  String? _defaultProfileFor(String agentSlug) {
    for (final p in _snapshot.profiles) {
      if (p.ready && p.agentKey == agentSlug) {
        return p.id;
      }
    }
    return null;
  }

  static String _agentDisplayLabel(String slug) {
    switch (slug) {
      case 'claude':
        return 'Claude Code';
      case 'codex':
        return 'Codex';
      case 'devin':
        return 'Devin CLI';
      case 'antigravity':
        return 'Antigravity';
      case 'opencode':
        return 'OpenCode';
      case 'gemini':
        return 'Gemini CLI';
      default:
        return 'Terminal';
    }
  }

  void toggleDemoFailoverMode() {
    if (!isDemoMode) {
      showToast('Configure failover mode in Desktop Settings → Accounts');
      return;
    }
    final next = _snapshot.failoverMode == 'auto' ? 'manual' : 'auto';
    _snapshot = _snapshot.copyWith(failoverMode: next);
    showToast('Failover: ${next == 'auto' ? 'Automatic' : 'Ask me'}');
    notifyListeners();
  }

  Future<void> updateSettings(AppSettings next) async {
    final enableNotifications =
        (next.notifInput && !_settings.notifInput) ||
        (next.notifLimit && !_settings.notifLimit) ||
        (next.notifFailed && !_settings.notifFailed);
    _settings = next;
    await _storage.saveSettings(next);
    if (_disposed) return;
    notifyListeners();
    if (enableNotifications && !isDemoMode) unawaited(_requestNotifications());
  }

  Future<ApkReleaseInfo> checkForApkUpdates({bool silent = false}) async {
    final info = await updater.checkForUpdate(_appVersion);
    if (!_disposed) {
      _availableUpdate = info;
      if (!silent && info.statusMessage != null) {
        showToast(info.statusMessage!);
      } else {
        notifyListeners();
      }
    }
    return info;
  }

  Future<void> sendTestApprovalNotification() async {
    if (!await _requestNotifications(preview: true)) return;
    try {
      await _notifications.showTestAlert();
      showToast('Sent Android test notification');
    } on PlatformException {
      showToast('Could not post a test notification.');
    }
  }

  // ---------------------------------------------------------------- Demo simulation helpers

  void _handleDemoQuickAction(int paneId, String action) {
    final panes = List<CompanionPane>.of(_snapshot.panes);
    final idx = panes.indexWhere((p) => p.id == paneId);
    if (idx == -1) return;
    final pane = panes[idx];

    if (action == 'approve') {
      panes[idx] = pane.copyWith(
        status: 'running',
        statusLabel: 'Running',
        output: '${pane.output}\n  ⎿  Approved from Android · running…',
      );
      _snapshot = _snapshot.copyWith(panes: panes);
      _selectedPaneId = pane.id;
      showToast('Approved ${pane.projectName} · ${pane.label}');
      notifyListeners();

      _demoActionTimer?.cancel();
      _demoActionTimer = Timer(const Duration(milliseconds: 1200), () {
        if (_disposed || !isDemoMode) return;
        final curPanes = List<CompanionPane>.of(_snapshot.panes);
        final i = curPanes.indexWhere((p) => p.id == paneId);
        if (i == -1 || curPanes[i].status != 'running') return;
        curPanes[i] = curPanes[i].copyWith(
          status: 'done',
          statusLabel: 'Done',
          output:
              '${curPanes[i].output}\n  ⎿  Tests: 9 passed, 9 total\n⏺ Fixed. All 9 auth tests pass.',
        );
        _snapshot = _snapshot.copyWith(panes: curPanes);
        showToast('${pane.projectName} finished · 9 tests passed');
        notifyListeners();
      });
    } else if (action == 'reject') {
      panes[idx] = pane.copyWith(
        status: 'idle',
        statusLabel: 'Idle',
        output: '${pane.output}\n  ⎿  Rejected (Esc sent from phone)',
      );
      _snapshot = _snapshot.copyWith(panes: panes);
      showToast('Rejected command in ${pane.projectName}');
      notifyListeners();
    } else if (action == 'dismiss_limit') {
      _optimisticallyDismissRateLimit(paneId);
      showToast('Dismissed rate-limit notice');
    } else if (action == 'interrupt') {
      panes[idx] = pane.copyWith(
        status: 'idle',
        statusLabel: 'Idle',
        output: '${pane.output}\n^C Interrupted',
      );
      _snapshot = _snapshot.copyWith(panes: panes);
      showToast('Sent Ctrl+C to ${pane.projectName}');
      notifyListeners();
    }
  }

  void _handleDemoAnswer(
    int paneId,
    AgentPrompt prompt,
    PromptOption? chosen, {
    String? text,
    List<int>? checked,
    bool cancel = false,
  }) {
    final panes = List<CompanionPane>.of(_snapshot.panes);
    final idx = panes.indexWhere((p) => p.id == paneId);
    if (idx == -1) return;
    final pane = panes[idx];
    final String said;
    if (cancel) {
      said = 'Cancelled (Esc)';
    } else if (checked != null) {
      final names = [
        for (final o in prompt.options)
          if (checked.contains(o.index)) o.label,
      ];
      said = 'Chose ${names.isEmpty ? 'nothing' : names.join(', ')}';
    } else if (chosen?.role == OptionRole.text ||
        (chosen?.role == OptionRole.deny && text != null)) {
      said = chosen?.role == OptionRole.deny ? 'No · "$text"' : 'Answered "$text"';
    } else {
      said = chosen?.label ?? 'Answered';
    }
    final goesOn = !cancel && chosen?.role != OptionRole.deny;
    panes[idx] = pane.copyWith(
      clearPrompt: true,
      status: goesOn ? 'running' : 'idle',
      statusLabel: goesOn ? 'Running' : 'Idle',
      output: '${pane.output}\n  ⎿  $said (from Android)',
    );
    _snapshot = _snapshot.copyWith(panes: panes);
    showToast(said);
    notifyListeners();
  }

  void _handleDemoFailover(int paneId, String profileId) {
    final panes = List<CompanionPane>.of(_snapshot.panes);
    final idx = panes.indexWhere((p) => p.id == paneId);
    if (idx == -1) return;
    final pane = panes[idx];
    panes[idx] = pane.copyWith(
      profile: profileId,
      status: 'running',
      statusLabel: 'Running',
      clearRateLimit: true,
      output: '${pane.output}\n⇄ Switched to $profileId · resuming session…',
    );
    _snapshot = _snapshot.copyWith(panes: panes);
    _selectedPaneId = pane.id;
    _tabIndex = 0;
    showToast('Resuming ${pane.projectName} on $profileId');
    notifyListeners();
  }

  void _handleDemoInput(int paneId, String text, {required bool enter, String? toastLabel}) {
    final panes = List<CompanionPane>.of(_snapshot.panes);
    final idx = panes.indexWhere((p) => p.id == paneId);
    if (idx == -1) return;
    final pane = panes[idx];
    if (text.trim().isNotEmpty && !text.startsWith('\x1B') && text != '\t') {
      panes[idx] = pane.copyWith(
        status: 'running',
        statusLabel: 'Running',
        output: '${pane.output}\n❯ $text\n◦ Processing…',
      );
      _snapshot = _snapshot.copyWith(panes: panes);
    }
    showToast(toastLabel ?? 'Instruction sent');
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelStream();
    _toastTimer?.cancel();
    _demoActionTimer?.cancel();
    for (final t in _pendingAnswerTimers.values) {
      t.cancel();
    }
    _api.dispose();
    updater.dispose();
    super.dispose();
  }
}
