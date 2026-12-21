import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'api_service.dart';
import '../../firebase_options.dart';

/// Registers the current installation with ServiceHub.
///
/// Delivery is deliberately independent from registration. If Firebase has
/// not been configured for the current platform yet, the app continues
/// normally and the failure is ignored until the next authenticated startup.
class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();
  final ApiService _api = ApiService();
  StreamSubscription<String>? _tokenSubscription;
  bool _initializing = false;
  static const _webVapidKey = String.fromEnvironment('FCM_WEB_VAPID_KEY');

  Future<void> registerForUser(String accessToken) async {
    if (_initializing) return;
    _initializing = true;
    try {
      try {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      } on FirebaseException catch (error) {
        // Firebase reports already-initialized when another plugin initialized
        // the default app first. That is a valid state for registration.
        if (error.code != 'duplicate-app') rethrow;
      }

      final messaging = FirebaseMessaging.instance;
      // Permission is a one-time device decision. Asking on every login made
      // Android/Chrome show the prompt repeatedly and was especially painful
      // when switching accounts. Only request it while undecided.
      var permission = await messaging.getNotificationSettings();
      if (permission.authorizationStatus == AuthorizationStatus.notDetermined) {
        permission = await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
          provisional: false,
        );
      }
      if (permission.authorizationStatus == AuthorizationStatus.denied) return;

      await _tokenSubscription?.cancel();
      _tokenSubscription = FirebaseMessaging.instance.onRegistered.listen(
        (nextToken) => _register(nextToken, accessToken),
      );
      if (kIsWeb && _webVapidKey.isEmpty) return;
      await messaging.register(
        vapidKey: kIsWeb ? _webVapidKey : null,
        serviceWorkerScriptPath: kIsWeb ? 'firebase-messaging-sw.js' : null,
      );
    } catch (_) {
      // Push must never block login or reservation flows. Configuration and
      // delivery errors are observable in Firebase/backend logs later.
    } finally {
      _initializing = false;
    }
  }

  Future<void> _register(String token, String accessToken) async {
    try {
      await _api.postAuthorized('/notifications/devices', {
        'token': token,
        'platform': kIsWeb
            ? 'web'
            : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android'),
        'app_version': '1.1.1',
      }, accessToken);
    } catch (_) {
      // A temporary API failure is retried on the next login/token refresh.
    }
  }

  Future<void> dispose() async {
    await _tokenSubscription?.cancel();
    _tokenSubscription = null;
  }
}
