import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:onesignal_flutter/onesignal_flutter.dart';

abstract final class PushNotificationConfig {
  static const String appId = String.fromEnvironment('ONESIGNAL_APP_ID');
  static const String webhookUrl = String.fromEnvironment('NOTIFY_WEBHOOK_URL');

  static bool get isConfigured => appId.trim().isNotEmpty;
  static bool get hasWebhook => webhookUrl.trim().isNotEmpty;
}

enum PushNotificationType { dm, serverMessage, call }

enum PushCallAction { open, accept, decline }

class PushNotificationIntent {
  const PushNotificationIntent._({
    required this.type,
    this.peerUid = '',
    this.peerName = '',
    this.serverId = '',
    this.channelId = '',
    this.serverName = '',
    this.channelName = '',
    this.callId = '',
    this.callerUid = '',
    this.callerName = '',
    this.isVideo = false,
    this.callAction = PushCallAction.open,
  });

  const PushNotificationIntent.dm({
    required String peerUid,
    String peerName = '',
  }) : this._(
         type: PushNotificationType.dm,
         peerUid: peerUid,
         peerName: peerName,
       );

  const PushNotificationIntent.serverMessage({
    required String serverId,
    required String channelId,
    String serverName = '',
    String channelName = '',
  }) : this._(
         type: PushNotificationType.serverMessage,
         serverId: serverId,
         channelId: channelId,
         serverName: serverName,
         channelName: channelName,
       );

  const PushNotificationIntent.call({
    required String callId,
    String callerUid = '',
    String callerName = '',
    bool isVideo = false,
    PushCallAction action = PushCallAction.open,
  }) : this._(
         type: PushNotificationType.call,
         callId: callId,
         callerUid: callerUid,
         callerName: callerName,
         isVideo: isVideo,
         callAction: action,
       );

  final PushNotificationType type;
  final String peerUid;
  final String peerName;
  final String serverId;
  final String channelId;
  final String serverName;
  final String channelName;
  final String callId;
  final String callerUid;
  final String callerName;
  final bool isVideo;
  final PushCallAction callAction;

  static PushNotificationIntent? fromPayload(Map<dynamic, dynamic>? raw) {
    if (raw == null) return null;
    final rawType = _str(raw['type']);
    switch (rawType) {
      case 'dm':
        final peerUid = _str(raw['peerUid']);
        if (peerUid.isEmpty) return null;
        return PushNotificationIntent.dm(
          peerUid: peerUid,
          peerName: _str(raw['peerName']),
        );
      case 'server_message':
        final serverId = _str(raw['serverId']);
        final channelId = _str(raw['channelId']);
        if (serverId.isEmpty || channelId.isEmpty) return null;
        return PushNotificationIntent.serverMessage(
          serverId: serverId,
          channelId: channelId,
          serverName: _str(raw['serverName']),
          channelName: _str(raw['channelName']),
        );
      case 'call':
        final callId = _str(raw['callId']);
        if (callId.isEmpty) return null;
        final rawAction = _str(raw['action']);
        final action = switch (rawAction) {
          'accept' => PushCallAction.accept,
          'decline' => PushCallAction.decline,
          _ => PushCallAction.open,
        };
        final rawIsVideo = raw['isVideo'];
        final isVideo = rawIsVideo == true ||
            (rawIsVideo is String && rawIsVideo.toLowerCase() == 'true');
        return PushNotificationIntent.call(
          callId: callId,
          callerUid: _str(raw['callerUid']),
          callerName: _str(raw['callerName']),
          isVideo: isVideo,
          action: action,
        );
      default:
        return null;
    }
  }

  static String _str(Object? value) =>
      value is String ? value.trim() : (value?.toString().trim() ?? '');
}

class PushInlineReply {
  const PushInlineReply({
    required this.type,
    required this.text,
    this.peerUid = '',
    this.peerName = '',
    this.serverId = '',
    this.channelId = '',
  });

  final PushNotificationType type;
  final String text;
  final String peerUid;
  final String peerName;
  final String serverId;
  final String channelId;

  static PushInlineReply? fromMap(Map<dynamic, dynamic>? raw) {
    if (raw == null) return null;
    final text = PushNotificationIntent._str(raw['text']);
    if (text.isEmpty) return null;
    final rawType = PushNotificationIntent._str(raw['type']);
    if (rawType == 'dm') {
      final peerUid = PushNotificationIntent._str(raw['peerUid']);
      if (peerUid.isEmpty) return null;
      return PushInlineReply(
        type: PushNotificationType.dm,
        text: text,
        peerUid: peerUid,
        peerName: PushNotificationIntent._str(raw['peerName']),
      );
    }
    if (rawType == 'server_message') {
      final serverId = PushNotificationIntent._str(raw['serverId']);
      final channelId = PushNotificationIntent._str(raw['channelId']);
      if (serverId.isEmpty || channelId.isEmpty) return null;
      return PushInlineReply(
        type: PushNotificationType.serverMessage,
        text: text,
        serverId: serverId,
        channelId: channelId,
      );
    }
    return null;
  }
}

void _logPush(String message, {Object? error, StackTrace? stackTrace}) {
  developer.log(
    message,
    name: 'enano.push',
    error: error,
    stackTrace: stackTrace,
  );
  debugPrint('[enano.push] $message${error != null ? ' | error=$error' : ''}');
}

class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService shared = PushNotificationService._();
  static const MethodChannel _nativeChannel = MethodChannel(
    'com.nerooo58.mobileapp/notifications',
  );

  final ValueNotifier<PushNotificationIntent?> pendingNavigationIntent =
      ValueNotifier<PushNotificationIntent?>(null);

  bool _sdkReady = false;
  bool _listenersAttached = false;
  bool _nativeBridgeAttached = false;
  Future<void>? _initFuture;
  String? _lastLoggedInUid;

  Future<void> Function(PushNotificationIntent intent)? _onCallAction;
  Future<void> Function(PushInlineReply reply)? _onInlineReply;
  PushNotificationIntent? _pendingCallAction;

  PushNotificationIntent? consumePendingNavigationIntent() {
    final current = pendingNavigationIntent.value;
    pendingNavigationIntent.value = null;
    return current;
  }

  void registerHandlers({
    Future<void> Function(PushNotificationIntent intent)? onCallAction,
    Future<void> Function(PushInlineReply reply)? onInlineReply,
  }) {
    _onCallAction = onCallAction;
    _onInlineReply = onInlineReply;
    final pendingCall = _pendingCallAction;
    if (pendingCall != null && onCallAction != null) {
      _pendingCallAction = null;
      unawaited(onCallAction(pendingCall));
    }
  }

  Future<void> attachNativeBridge() async {
    if (_nativeBridgeAttached) {
      return;
    }
    _nativeBridgeAttached = true;

    _nativeChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onNotificationAction':
          final args = call.arguments;
          if (args is Map) {
            handleNotificationPayload(args);
          }
          return true;
        case 'sendInlineReply':
          final args = call.arguments;
          final reply = args is Map ? PushInlineReply.fromMap(args) : null;
          final replyHandler = _onInlineReply;
          if (reply == null || replyHandler == null) {
            throw PlatformException(
              code: 'REPLY_UNAVAILABLE',
              message: 'Hızlı yanıt şu anda işlenemiyor.',
            );
          }
          try {
            await replyHandler(reply);
            return true;
          } catch (error) {
            throw PlatformException(
              code: 'REPLY_FAILED',
              message: error.toString(),
            );
          }
        case 'declineCall':
          final args = call.arguments;
          final callId = args is Map
              ? PushNotificationIntent._str(args['callId'])
              : '';
          if (callId.isNotEmpty) {
            handleNotificationPayload(<String, Object?>{
              'type': 'call',
              'action': 'decline',
              'callId': callId,
            });
          }
          return true;
        default:
          return null;
      }
    });

    try {
      final initial = await _nativeChannel.invokeMapMethod<String, dynamic>(
        'getInitialNotificationAction',
      );
      if (initial != null && initial.isNotEmpty) {
        handleNotificationPayload(initial);
      }
    } on MissingPluginException {
      // Safe fallback in Flutter unit tests without Android host.
    } catch (error, stackTrace) {
      _logPush(
        'getInitialNotificationAction error',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> cancelCallNotification(String callId) async {
    final clean = callId.trim();
    if (clean.isEmpty) return;
    try {
      await _nativeChannel.invokeMethod<bool>(
        'cancelCallNotification',
        <String, Object?>{'callId': clean},
      );
    } on MissingPluginException {
      // Safe fallback in unit tests.
    } catch (error, stackTrace) {
      _logPush(
        'cancelCallNotification error',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void handleNotificationPayload(Map<dynamic, dynamic>? raw) {
    final intent = PushNotificationIntent.fromPayload(raw);
    if (intent == null) {
      return;
    }
    if (intent.type == PushNotificationType.call) {
      final callHandler = _onCallAction;
      if (callHandler != null) {
        unawaited(callHandler(intent));
      } else {
        _pendingCallAction = intent;
      }
      return;
    }
    pendingNavigationIntent.value = intent;
  }

  /// Initializes OneSignal once on cold start. Safe no-op if ONESIGNAL_APP_ID
  /// is empty. Concurrent callers share the same in-flight future.
  Future<void> initialize() {
    if (_sdkReady) {
      return Future<void>.value();
    }
    final inFlight = _initFuture;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _initializeInternal().whenComplete(() {
      _initFuture = null;
    });
    _initFuture = future;
    return future;
  }

  Future<void> _initializeInternal() async {
    final appId = PushNotificationConfig.appId.trim();
    if (appId.isEmpty) {
      _logPush('initialize skipped: ONESIGNAL_APP_ID is empty.');
      return;
    }

    try {
      OneSignal.initialize(appId);
      _sdkReady = true;

      if (!_listenersAttached) {
        _listenersAttached = true;
        OneSignal.Notifications.addForegroundWillDisplayListener((event) {
          final data = event.notification.additionalData;
          final type = data?['type']?.toString().trim();
          _logPush(
            'Foreground notification received: ${event.notification.title} (type=$type)',
          );
          if (type == 'call') {
            // Active app displays IncomingCallScreen via CallOverlayHost.
            event.preventDefault();
            return;
          }
          event.notification.display();
        });
        OneSignal.Notifications.addClickListener((event) {
          final data = event.notification.additionalData;
          _logPush('Notification clicked: $data');
          handleNotificationPayload(data);
        });
      }

      final granted = await OneSignal.Notifications.requestPermission(true);
      _logPush('OneSignal initialized. notificationPermission=$granted');
      if (granted) {
        await OneSignal.User.pushSubscription.optIn();
      }
      _logPush(
        'Push subscription state: '
        'id=${OneSignal.User.pushSubscription.id}, '
        'optedIn=${OneSignal.User.pushSubscription.optedIn}',
      );
    } catch (error, stackTrace) {
      _logPush(
        'PushNotificationService initialization error',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Ensures OneSignal is initialized, then logs in the authenticated user.
  Future<void> login(String uid) async {
    if (!PushNotificationConfig.isConfigured) {
      _logPush('login skipped: ONESIGNAL_APP_ID is empty.');
      return;
    }
    final cleanUid = uid.trim();
    if (cleanUid.isEmpty) return;

    await initialize();
    if (!_sdkReady) {
      _logPush('login skipped: OneSignal SDK is not initialized.');
      return;
    }
    if (_lastLoggedInUid == cleanUid) {
      return;
    }

    try {
      await OneSignal.login(cleanUid);
      _lastLoggedInUid = cleanUid;
      if (!OneSignal.Notifications.permission) {
        final granted = await OneSignal.Notifications.requestPermission(true);
        _logPush('OneSignal post-login permission=$granted');
      }
      _logPush(
        'OneSignal login OK: uid=$cleanUid, '
        'subId=${OneSignal.User.pushSubscription.id}, '
        'optedIn=${OneSignal.User.pushSubscription.optedIn}',
      );
    } catch (error, stackTrace) {
      _logPush(
        'PushNotificationService login error for uid=$cleanUid',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Logs out the user from OneSignal on sign out.
  Future<void> logout() async {
    if (!PushNotificationConfig.isConfigured || !_sdkReady) return;
    try {
      _lastLoggedInUid = null;
      await OneSignal.logout();
      _logPush('OneSignal logout OK.');
    } catch (error, stackTrace) {
      _logPush(
        'PushNotificationService logout error',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Syncs push opt-in / opt-out state with app settings.
  Future<void> setEnabled(bool enabled) async {
    if (!PushNotificationConfig.isConfigured) return;
    await initialize();
    if (!_sdkReady) return;
    try {
      if (enabled) {
        await OneSignal.User.pushSubscription.optIn();
      } else {
        await OneSignal.User.pushSubscription.optOut();
      }
      _logPush(
        'OneSignal pushSubscription enabled=$enabled '
        '(optedIn=${OneSignal.User.pushSubscription.optedIn})',
      );
    } catch (error, stackTrace) {
      _logPush(
        'PushNotificationService setEnabled($enabled) error',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}

class PushDispatchService {
  PushDispatchService._();

  @visibleForTesting
  static Future<void> Function(Map<String, Object?> payload)? testDispatchHook;

  static String formatProfileTitle(
    String? displayName,
    String? username, {
    String fallback = 'ENANO Kullanıcısı',
  }) {
    final cleanName = displayName?.trim() ?? '';
    if (cleanName.isNotEmpty) return cleanName;
    final cleanUsername = username?.trim().replaceFirst(RegExp(r'^@+'), '') ?? '';
    if (cleanUsername.isNotEmpty) return '@$cleanUsername';
    return fallback;
  }

  static bool get isEnabled =>
      PushNotificationConfig.hasWebhook || testDispatchHook != null;

  /// Dispatches a fire-and-forget notification webhook payload if configured.
  /// Never blocks or throws exceptions on network or authentication failure,
  /// but always logs failures and non-2xx HTTP responses for diagnostics.
  static Future<void> dispatch({
    String? recipientUid,
    List<String>? recipientUids,
    required String type,
    required String title,
    required String body,
    Map<String, dynamic>? additionalData,
  }) async {
    final targets = <String>[];
    final seen = <String>{};
    if (recipientUid != null) {
      final clean = recipientUid.trim();
      if (clean.isNotEmpty && seen.add(clean)) {
        targets.add(clean);
      }
    }
    if (recipientUids != null) {
      for (final raw in recipientUids) {
        final clean = raw.trim();
        if (clean.isNotEmpty && seen.add(clean)) {
          targets.add(clean);
        }
      }
    }
    if (targets.isEmpty) {
      _logPush('PushDispatch skipped: recipient list is empty (type=$type).');
      return;
    }

    final payload = <String, Object?>{
      'recipientUid': targets.first,
      'recipientUids': targets,
      'type': type.trim(),
      'title': title.trim(),
      'body': body.trim(),
      'data': additionalData ?? const <String, dynamic>{},
    };

    final hook = testDispatchHook;
    if (hook != null) {
      await hook(payload);
      return;
    }

    final webhook = PushNotificationConfig.webhookUrl.trim();
    if (webhook.isEmpty) {
      _logPush('PushDispatch skipped: NOTIFY_WEBHOOK_URL is empty.');
      return;
    }

    final uri = Uri.tryParse(webhook);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      _logPush('PushDispatch skipped: invalid NOTIFY_WEBHOOK_URL="$webhook".');
      return;
    }

    unawaited(() async {
      try {
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) {
          _logPush(
            'PushDispatch skipped: FirebaseAuth currentUser is null (type=$type).',
          );
          return;
        }
        final token = await user.getIdToken();
        if (token == null || token.isEmpty) {
          _logPush(
            'PushDispatch skipped: Firebase ID token is empty (type=$type).',
          );
          return;
        }

        final response = await http
            .post(
              uri,
              headers: <String, String>{
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 10));

        if (response.statusCode < 200 || response.statusCode >= 300) {
          _logPush(
            'PushDispatch FAILED HTTP ${response.statusCode} '
            '(type=$type, recipients=${targets.length}): ${response.body}',
          );
        } else {
          _logPush(
            'PushDispatch OK HTTP ${response.statusCode} '
            '(type=$type, recipients=${targets.length}): ${response.body}',
          );
        }
      } catch (error, stackTrace) {
        _logPush(
          'PushDispatchService error (type=$type, recipients=${targets.length})',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }());
  }
}
