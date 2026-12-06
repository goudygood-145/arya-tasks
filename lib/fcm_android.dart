import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'core.dart';

@pragma('vm:entry-point')
Future<void> _firebaseBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

bool _fcmInitialized = false;

Future<void> _saveFcmToken(String? token) async {
  if (token == null || token.isEmpty) return;
  final uid = supabase.auth.currentUser?.id;
  if (uid == null) return;
  try {
    await supabase.from('user_fcm_tokens').upsert({
      'user_id': uid,
      'token': token,
      'platform': 'android',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  } catch (_) {}
}

Future<void> initAndroidPushNotifications({
  required void Function(String? listId, String? taskId) onNotificationTap,
}) async {
  if (!Platform.isAndroid) return;
  try {
    if (!_fcmInitialized) {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(_firebaseBackgroundHandler);
      _fcmInitialized = true;

      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        _saveFcmToken(newToken);
      });

      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage msg) {
        final lid = msg.data['list_id']?.toString();
        final tid = msg.data['task_id']?.toString();
        onNotificationTap(
          (lid != null && lid.isNotEmpty) ? lid : null,
          (tid != null && tid.isNotEmpty) ? tid : null,
        );
      });

      final initialMsg = await FirebaseMessaging.instance.getInitialMessage();
      if (initialMsg != null) {
        final lid = initialMsg.data['list_id']?.toString();
        final tid = initialMsg.data['task_id']?.toString();
        onNotificationTap(
          (lid != null && lid.isNotEmpty) ? lid : null,
          (tid != null && tid.isNotEmpty) ? tid : null,
        );
      }
    }

    await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    final token = await FirebaseMessaging.instance.getToken();
    await _saveFcmToken(token);
  } catch (_) {}
}
