import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:local_auth/local_auth.dart';

enum NotificationAction { open, approve, reject, failover }

/// The payload identifies a target. Only an explicit Android button selects an action.
typedef NotificationTarget = ({
  String hostId,
  int paneId,
  String? promptId,
  String? limitFrom,
  int? limitReset,
  String? nextProfileId,
});

typedef NotificationActionHandler =
    Future<void> Function(NotificationTarget target, {NotificationAction action});

NotificationTarget? readNotificationTarget(String? payload) {
  if (payload == null || payload.isEmpty) return null;
  try {
    if (jsonDecode(payload) case {'hostId': String hostId, 'paneId': int paneId} && final data) {
      if (hostId.isEmpty || paneId <= 0) return null;
      return (
        hostId: hostId,
        paneId: paneId,
        promptId: data['promptId'] as String?,
        limitFrom: data['from'] as String?,
        limitReset: data['reset'] as int?,
        nextProfileId: data['profileId'] as String?,
      );
    }
  } on FormatException {
    return null;
  } on TypeError {
    return null;
  }
  return null;
}

/// Notification + biometric contract so Android OS channels and tests share one clean API.
abstract class NotificationBackend {
  Future<void> init(NotificationActionHandler onAction);
  Future<bool> requestPermission();
  Future<void> showTestAlert();
  Future<void> showApprovalAlert({
    required String hostId,
    String? promptId,
    bool quickActions = false,
    required int paneId,
    required String project,
    required String agent,
    required String command,
  });
  Future<void> showRateLimitAlert({
    required String hostId,
    required int limitReset,
    required int paneId,
    required String project,
    required String fromProfile,
    required String resetsIn,
    String? nextProfileId,
  });
  Future<void> showFailedAlert({
    required String hostId,
    required int paneId,
    required String project,
    required String title,
    required String message,
  });
  Future<bool> authenticateBiometric(String reason);
}

class AndroidNotificationService implements NotificationBackend {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  final LocalAuthentication _localAuth = LocalAuthentication();
  bool _initialized = false;
  final _posted = <int, String>{};

  static const _urgentChannelId = 'tc_agent_urgent';

  @override
  Future<void> init(NotificationActionHandler onAction) async {
    if (_initialized || kIsWeb) return;
    try {
      void dispatch(NotificationResponse response) {
        final target = readNotificationTarget(response.payload);
        if (target == null) return;
        // Old notifications, including cold launches, only open the current pane.
        final live = _posted[response.id] == response.payload;
        if (live) _posted.remove(response.id);
        final action =
            live &&
                response.notificationResponseType ==
                    NotificationResponseType.selectedNotificationAction
            ? NotificationAction.values.where((a) => a.name == response.actionId).firstOrNull
            : null;
        onAction(target, action: action ?? NotificationAction.open);
      }

      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _plugin.initialize(
        const InitializationSettings(android: androidInit),
        onDidReceiveNotificationResponse: dispatch,
      );

      final android = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _urgentChannelId,
          'Agent Approvals & Limits',
          description:
              'Alerts when an AI coding agent requests approval, hits a rate limit, or fails.',
          importance: Importance.high,
        ),
      );
      _initialized = true;
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true && launch?.notificationResponse != null) {
        dispatch(launch!.notificationResponse!);
      }
    } catch (_) {
      // Safe no-op on platforms/tests without native plugin binding.
    }
  }

  @override
  Future<bool> requestPermission() async {
    if (!_initialized) return false;
    final android = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> showTestAlert() => _plugin.show(
    0,
    'Test notification',
    'TernaryCode alerts are working. No action needed.',
    const NotificationDetails(
      android: AndroidNotificationDetails(_urgentChannelId, 'Agent Approvals & Limits'),
    ),
  );

  static const _review = AndroidNotificationAction(
    'open',
    'Review in app',
    showsUserInterface: true,
    cancelNotification: true,
  );

  // Android may reuse an intent if the notification id matches another host's.
  int _alertId(String hostId, int paneId, String kind) {
    return Object.hash(hostId, paneId, kind) & 0x7fffffff;
  }

  @override
  Future<void> showApprovalAlert({
    required String hostId,
    String? promptId,
    bool quickActions = false,
    required int paneId,
    required String project,
    required String agent,
    required String command,
  }) async {
    if (!_initialized) return;
    final id = _alertId(hostId, paneId, 'input');
    final payload = jsonEncode({'hostId': hostId, 'paneId': paneId, 'promptId': promptId});
    _posted.remove(id);
    if (quickActions) _posted[id] = payload;
    final details = AndroidNotificationDetails(
      _urgentChannelId,
      'Agent Approvals & Limits',
      importance: Importance.high,
      priority: Priority.high,
      subText: project,
      styleInformation: BigTextStyleInformation(command),
      actions: [
        if (quickActions) ...const [
          AndroidNotificationAction('approve', 'Allow once', showsUserInterface: true),
          AndroidNotificationAction('reject', 'Reject', showsUserInterface: true),
        ],
        _review,
      ],
    );
    await _plugin.show(
      id,
      '$agent needs your input',
      command,
      NotificationDetails(android: details),
      payload: payload,
    );
  }

  @override
  Future<void> showRateLimitAlert({
    required String hostId,
    required int limitReset,
    required int paneId,
    required String project,
    required String fromProfile,
    required String resetsIn,
    String? nextProfileId,
  }) async {
    if (!_initialized) return;
    final id = _alertId(hostId, paneId, 'limit');
    final payload = jsonEncode({
      'hostId': hostId,
      'paneId': paneId,
      'from': fromProfile,
      'reset': limitReset,
      'profileId': nextProfileId,
    });
    _posted.remove(id);
    if (nextProfileId != null) _posted[id] = payload;
    final details = AndroidNotificationDetails(
      _urgentChannelId,
      'Agent Approvals & Limits',
      importance: Importance.high,
      priority: Priority.high,
      subText: project,
      actions: [
        if (nextProfileId != null)
          AndroidNotificationAction(
            'failover',
            'Resume on $nextProfileId',
            showsUserInterface: true,
          ),
        _review,
      ],
    );
    await _plugin.show(
      id,
      '$fromProfile hit its usage limit',
      'Resets in $resetsIn${nextProfileId != null ? ' · $nextProfileId ready' : ''}',
      NotificationDetails(android: details),
      payload: payload,
    );
  }

  @override
  Future<void> showFailedAlert({
    required String hostId,
    required int paneId,
    required String project,
    required String title,
    required String message,
  }) async {
    if (!_initialized) return;
    const details = AndroidNotificationDetails(
      _urgentChannelId,
      'Agent Approvals & Limits',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    );
    await _plugin.show(
      _alertId(hostId, paneId, 'failed'),
      '$project · $title',
      message,
      const NotificationDetails(android: details),
      payload: jsonEncode({'hostId': hostId, 'paneId': paneId}),
    );
  }

  @override
  Future<bool> authenticateBiometric(String reason) async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      if (!supported && !canCheck) return false;
      return await _localAuth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(stickyAuth: true, biometricOnly: false),
      );
    } catch (_) {
      // Fail closed when user enabled biometric approval lock.
      return false;
    }
  }
}

/// No-op notification backend for widget and unit tests.
class NoopNotificationService implements NotificationBackend {
  final List<String> sentAlerts = [];

  @override
  Future<void> init(NotificationActionHandler onAction) async {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> showTestAlert() async => sentAlerts.add('test');

  @override
  Future<void> showApprovalAlert({
    required String hostId,
    String? promptId,
    bool quickActions = false,
    required int paneId,
    required String project,
    required String agent,
    required String command,
  }) async {
    sentAlerts.add('approve:$paneId:$project');
  }

  @override
  Future<void> showRateLimitAlert({
    required String hostId,
    required int limitReset,
    required int paneId,
    required String project,
    required String fromProfile,
    required String resetsIn,
    String? nextProfileId,
  }) async {
    sentAlerts.add('limit:$paneId:$fromProfile->$nextProfileId');
  }

  @override
  Future<void> showFailedAlert({
    required String hostId,
    required int paneId,
    required String project,
    required String title,
    required String message,
  }) async {
    sentAlerts.add('failed:$paneId:$project');
  }

  @override
  Future<bool> authenticateBiometric(String reason) async => true;
}
