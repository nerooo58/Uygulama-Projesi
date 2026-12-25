import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:onesignal_flutter/onesignal_flutter.dart';

abstract final class PushNotificationConfig {
  static const String appId = String.fromEnvironment('ONESIGNAL_APP_ID');
  static const String webhookUrl = String.fromEnvironment('NOTIFY_WEBHOOK_URL');

  static bool get isConfigured => appId.trim().isNotEmpty;
  static bool get hasWebhook => webhookUrl.trim().isNotEmpty;
}

class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService shared = PushNotificationService._();

  bool _initialized = false;

  /// Initializes OneSignal on cold start. Safe no-op if ONESIGNAL_APP_ID is empty.
  /// Subsequent calls (e.g. on resumed) are ignored to prevent re-initialization.
  Future<void> initialize() async {
    if (_initialized) return;
    if (!PushNotificationConfig.isConfigured) {
      if (kDebugMode) {
        debugPrint('PushNotificationService: ONESIGNAL_APP_ID is not configured (no-op).');
      }
      _initialized = true;
      return;
    }

    try {
      OneSignal.initialize(PushNotificationConfig.appId.trim());
      unawaited(OneSignal.Notifications.requestPermission(true));

      OneSignal.Notifications.addClickListener((event) {
        final data = event.notification.additionalData;
        if (data != null) {
          if (kDebugMode) {
            debugPrint('PushNotificationService clicked: $data');
          }
        }
      });

      _initialized = true;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('PushNotificationService initialization error: $error');
      }
    }
  }

  /// Logs in the authenticated user with OneSignal.
  Future<void> login(String uid) async {
    if (!PushNotificationConfig.isConfigured) return;
    final cleanUid = uid.trim();
    if (cleanUid.isEmpty) return;
    try {
      OneSignal.login(cleanUid);
    } catch (error) {
      if (kDebugMode) {
        debugPrint('PushNotificationService login error: $error');
      }
    }
  }

  /// Logs out the user from OneSignal on sign out.
  Future<void> logout() async {
    if (!PushNotificationConfig.isConfigured) return;
    try {
      OneSignal.logout();
    } catch (error) {
      if (kDebugMode) {
        debugPrint('PushNotificationService logout error: $error');
      }
    }
  }

  /// Syncs push opt-in / opt-out state with app settings.
  Future<void> setEnabled(bool enabled) async {
    if (!PushNotificationConfig.isConfigured) return;
    try {
      if (enabled) {
        unawaited(OneSignal.User.pushSubscription.optIn());
      } else {
        unawaited(OneSignal.User.pushSubscription.optOut());
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('PushNotificationService setEnabled error: $error');
      }
    }
  }
}

class PushDispatchService {
  PushDispatchService._();

  /// Dispatches a fire-and-forget notification webhook payload if configured.
  /// Never blocks or throws exceptions on network or authentication failure.
  static Future<void> dispatch({
    required String recipientUid,
    required String type,
    required String title,
    required String body,
    Map<String, dynamic>? additionalData,
  }) async {
    final webhook = PushNotificationConfig.webhookUrl.trim();
    if (webhook.isEmpty) return;

    unawaited(() async {
      try {
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) return;
        final token = await user.getIdToken();
        if (token == null || token.isEmpty) return;

        final uri = Uri.tryParse(webhook);
        if (uri == null) return;

        final payload = <String, Object?>{
          'recipientUid': recipientUid.trim(),
          'type': type.trim(),
          'title': title.trim(),
          'body': body.trim(),
          'data': additionalData ?? const <String, dynamic>{},
        };

        await http
            .post(
              uri,
              headers: <String, String>{
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 10));
      } catch (error) {
        if (kDebugMode) {
          debugPrint('PushDispatchService error: $error');
        }
      }
    }());
  }
}
