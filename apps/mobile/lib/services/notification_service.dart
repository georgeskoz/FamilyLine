import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../l10n/l10n.dart';

const familyLineAlertChannelId = 'familyline_alerts';
String get familyLineAlertChannelName => l10n.familylineAlerts;
String get familyLineAlertChannelDescription =>
    l10n.callDoorbellAndFamilyActivityAlerts;
const doorbellNotificationId = 4101;
const incomingCallNotificationId = 4102;

class NotificationService {
  NotificationService(this._plugin);

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized || kIsWeb) return;

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: darwin),
    );

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(
      AndroidNotificationChannel(
        familyLineAlertChannelId,
        familyLineAlertChannelName,
        description: familyLineAlertChannelDescription,
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      ),
    );

    _initialized = true;
  }

  Future<bool> requestPermission() async {
    if (kIsWeb) return false;
    await init();

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      final granted = await androidPlugin.requestNotificationsPermission();
      if (granted == false) return false;
    }

    final status = await Permission.notification.request();
    return status.isGranted || status.isLimited;
  }

  Future<void> showDoorbellAlert({
    required String title,
    required String body,
  }) async {
    if (kIsWeb) return;
    await init();
    await _plugin.show(
      doorbellNotificationId,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          familyLineAlertChannelId,
          familyLineAlertChannelName,
          channelDescription: familyLineAlertChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.event,
          playSound: true,
          enableVibration: true,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          presentBadge: true,
        ),
      ),
    );
  }

  Future<void> cancelDoorbellAlert() async {
    if (kIsWeb) return;
    await _plugin.cancel(doorbellNotificationId);
  }

  Future<void> showIncomingCallAlert({
    required String title,
    required String body,
    bool silent = false,
  }) async {
    if (kIsWeb) return;
    await init();
    await _plugin.show(
      incomingCallNotificationId,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          familyLineAlertChannelId,
          familyLineAlertChannelName,
          channelDescription: familyLineAlertChannelDescription,
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.call,
          playSound: !silent,
          enableVibration: !silent,
          ongoing: true,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: !silent,
          presentSound: !silent,
          presentBadge: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
    );
  }

  Future<void> cancelIncomingCallAlert() async {
    if (kIsWeb) return;
    await _plugin.cancel(incomingCallNotificationId);
  }
}

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService(FlutterLocalNotificationsPlugin());
});
