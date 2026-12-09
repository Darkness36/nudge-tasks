import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'models.dart';

/// Hands every upcoming reminder to the operating system, so it fires even
/// when the app is closed (Android alarms, Windows scheduled toasts).
class Notifier {
  static final FlutterLocalNotificationsPlugin _p =
      FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static bool _exact = true;
  static Timer? _debounce;
  static List<Task> _last = const [];

  /// The id of a task whose reminder was tapped.
  static final ValueNotifier<String?> tapped = ValueNotifier<String?>(null);

  static const windowsAppId = 'Darkness36.Nudge.Tasks';

  static Future<void> init() async {
    tzdata.initializeTimeZones();
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    final windows = WindowsInitializationSettings(
      appName: 'Nudge',
      appUserModelId: windowsAppId,
      guid: '5f1c2a7e-3b9d-4c8a-9e21-7d6b4a0c1f38',
    );
    await _p.initialize(
      InitializationSettings(android: android, windows: windows),
      onDidReceiveNotificationResponse: (r) => _open(r.payload),
    );
    _ready = true;
    try {
      final launch = await _p.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        _open(launch?.notificationResponse?.payload);
      }
    } catch (_) {}
  }

  static void _open(String? payload) {
    if (payload == null || payload.isEmpty) return;
    final id = payload.split('|').first;
    tapped.value = null;
    tapped.value = id;
  }

  /// Android 13+ asks for notification permission; exact alarms keep
  /// reminders on time.
  static Future<void> requestPermissions() async {
    if (!_ready) return;
    try {
      final a = _p.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (a == null) return;
      await a.requestNotificationsPermission();
      _exact = await a.canScheduleExactNotifications() ?? false;
      if (!_exact) {
        await a.requestExactAlarmsPermission();
        _exact = await a.canScheduleExactNotifications() ?? false;
      }
      reschedule(_last);
    } catch (e) {
      debugPrint('permission request failed: $e');
    }
  }

  static int idFor(String s) {
    var h = 0;
    for (final c in s.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h;
  }

  static void reschedule(List<Task> tasks) {
    _last = tasks;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1500), _apply);
  }

  static Future<void> _apply() async {
    if (!_ready) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final upcoming = _last
        .where((t) =>
            !t.done &&
            !t.deleted &&
            !t.suggested &&
            t.remindAt != null &&
            t.remindAt! > now + 5000)
        .toList()
      ..sort((a, b) => a.remindAt!.compareTo(b.remindAt!));
    final want = <String, Task>{
      for (final t in upcoming.take(60)) '${t.id}|${t.remindAt}': t
    };

    // Only touch what changed, so a reminder already showing stays put.
    var scheduled = <String>{};
    try {
      final pending = await _p.pendingNotificationRequests();
      for (final p in pending) {
        final key = p.payload ?? '';
        if (want.containsKey(key)) {
          scheduled.add(key);
        } else {
          await _p.cancel(p.id);
        }
      }
    } catch (e) {
      debugPrint('pending list unavailable, rescheduling all: $e');
      try {
        await _p.cancelAll();
      } catch (_) {}
      scheduled = <String>{};
    }

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'reminders',
        'Reminders',
        channelDescription: 'Task reminders',
        importance: Importance.max,
        priority: Priority.high,
      ),
    );
    for (final e in want.entries) {
      if (scheduled.contains(e.key)) continue;
      final t = e.value;
      try {
        await _p.zonedSchedule(
          idFor(t.id),
          t.title,
          'Reminder from Nudge',
          tz.TZDateTime.fromMillisecondsSinceEpoch(tz.UTC, t.remindAt!),
          details,
          androidScheduleMode: _exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
          payload: e.key,
        );
      } catch (err) {
        debugPrint('schedule failed: $err');
      }
    }
  }

  static Future<void> clearAll() async {
    _debounce?.cancel();
    _last = const [];
    try {
      await _p.cancelAll();
    } catch (_) {}
  }
}
