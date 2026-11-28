import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Local notifications for "the agent needs you" while the app is backgrounded.
/// No server, no FCM: the socket keeps running briefly and raises a local
/// notification; a future phase can add ntfy for true push.
class Notifications {
  Notifications._();

  static final Notifications instance = Notifications._();
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> init() async {
    if (_ready) {
      return;
    }
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _plugin.initialize(const InitializationSettings(android: android));
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  Future<void> approval(String sessionTitle, String command) async {
    if (!_ready) {
      return;
    }
    try {
      await _plugin.show(
        command.hashCode & 0x7fffffff,
        'Alice needs your approval',
        sessionTitle.isEmpty ? command : '$sessionTitle · $command',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'alice_approvals',
            'Approvals',
            channelDescription: 'Commands and questions waiting for you',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
    } catch (_) {}
  }
}
