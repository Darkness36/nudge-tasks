import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'logic.dart';
import 'models.dart';
import 'msauth.dart';
import 'store.dart';

class Meeting {
  Meeting({
    required this.subject,
    required this.start,
    required this.end,
    required this.allDay,
    this.location = '',
    this.link,
  });

  final String subject;
  final DateTime start;
  final DateTime end;
  final bool allDay;
  final String location;
  final String? link;
}

/// Two-way glue between Nudge and the signed-in Outlook calendar:
/// pulls today's meetings for My Day, and (when enabled on this device) keeps
/// one Outlook calendar item per task that has a due date or reminder.
class CalendarSync {
  static final ValueNotifier<List<Meeting>> today =
      ValueNotifier<List<Meeting>>(const []);
  static final ValueNotifier<bool> writeTasks = ValueNotifier<bool>(false);
  static final ValueNotifier<String> status = ValueNotifier<String>('');

  static Store? _store;
  static Timer? _timer;
  static Timer? _debounce;
  static bool _pushing = false;
  static String? _tz;

  static const _prefKey = 'cal_write_tasks';

  /// Starts syncing for this signed-in Nudge account.
  static Future<void> start(Store s) async {
    if (MsAuth.account.value == null) return;
    stop();
    _store = s;
    try {
      final p = await SharedPreferences.getInstance();
      // Default: the PC writes tasks to the calendar, the phone only reads.
      writeTasks.value = p.getBool(_prefKey) ?? Platform.isWindows;
    } catch (_) {}
    s.addListener(_onStore);
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => run());
    run();
  }

  static void stop() {
    _timer?.cancel();
    _debounce?.cancel();
    _store?.removeListener(_onStore);
    _store = null;
    today.value = const [];
  }

  static Future<void> setWriteTasks(bool on) async {
    writeTasks.value = on;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_prefKey, on);
    } catch (_) {}
    if (on) pushTasks();
  }

  static void _onStore() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 5), pushTasks);
  }

  static Future<void> run() async {
    await pullMeetings();
    await pushTasks();
  }

  // ---------- meetings into Nudge ----------

  static DateTime _utc(Object? graphDate) {
    final s = (graphDate as Map?)?['dateTime']?.toString() ?? '';
    if (s.length < 19) return DateTime.now();
    return DateTime.parse('${s.substring(0, 19)}Z').toLocal();
  }

  static Future<void> pullMeetings() async {
    final now = DateTime.now();
    final a = DateTime(now.year, now.month, now.day);
    final b = DateTime(now.year, now.month, now.day + 1);
    final q = Uri(queryParameters: {
      'startDateTime': a.toUtc().toIso8601String(),
      'endDateTime': b.toUtc().toIso8601String(),
      r'$select':
          'subject,start,end,isAllDay,location,webLink,onlineMeeting,isCancelled,categories,showAs',
      r'$orderby': 'start/dateTime',
      r'$top': '50',
    }).query;
    final r = await MsAuth.call('GET', '/me/calendarView?$q',
        headers: {'Prefer': 'outlook.timezone="UTC"'});
    if (r.$1 != 200) {
      if (r.$1 != 0) status.value = 'Couldn\'t read your calendar (${r.$1}).';
      return;
    }
    final items = (r.$2?['value'] as List?) ?? const [];
    final list = <Meeting>[];
    for (final e in items.whereType<Map>()) {
      if (e['isCancelled'] == true) continue;
      final cats = (e['categories'] as List?)?.map((c) => '$c').toList() ?? const [];
      if (cats.contains('Nudge')) continue; // our own task items
      final join = (e['onlineMeeting'] as Map?)?['joinUrl']?.toString();
      final web = e['webLink']?.toString();
      list.add(Meeting(
        subject: (e['subject']?.toString() ?? '').isEmpty
            ? '(No title)'
            : e['subject'].toString(),
        start: _utc(e['start']),
        end: _utc(e['end']),
        allDay: e['isAllDay'] == true,
        location: (e['location'] as Map?)?['displayName']?.toString() ?? '',
        link: (join != null && join.startsWith('https://')) ? join : web,
      ));
    }
    list.sort((x, y) {
      if (x.allDay != y.allDay) return x.allDay ? -1 : 1;
      return x.start.compareTo(y.start);
    });
    today.value = list;
    status.value = 'Calendar updated ${fmtTime(DateTime.now().millisecondsSinceEpoch)}';
  }

  // ---------- tasks onto the calendar ----------

  static Future<String> _timeZone() async {
    final cached = _tz;
    if (cached != null) return cached;
    final j = await MsAuth.get('/me/mailboxSettings/timeZone');
    final v = j?['value']?.toString();
    return _tz = (v == null || v.isEmpty) ? 'Pacific Standard Time' : v;
  }

  static String _isoUtc(DateTime u) => u.toUtc().toIso8601String().substring(0, 19);

  static Map<String, dynamic> _eventFor(Task t, String tz) {
    final note = t.note.trim();
    final base = <String, dynamic>{
      'subject': 'Task: ${t.title}',
      'showAs': 'free', // never blocks your availability for meetings
      'isReminderOn': false, // Nudge already reminds you
      'categories': ['Nudge'],
      'body': {
        'contentType': 'text',
        'content': '${note.isEmpty ? '' : '$note\n\n'}Added by Nudge. Complete it in the app.',
      },
    };
    final r = t.remindAt;
    if (r != null) {
      final s = DateTime.fromMillisecondsSinceEpoch(r, isUtc: true);
      return {
        ...base,
        'isAllDay': false,
        'start': {'dateTime': _isoUtc(s), 'timeZone': 'UTC'},
        'end': {
          'dateTime': _isoUtc(s.add(const Duration(minutes: 15))),
          'timeZone': 'UTC'
        },
      };
    }
    final d = t.due ?? todayStr();
    return {
      ...base,
      'isAllDay': true,
      'start': {'dateTime': '${d}T00:00:00', 'timeZone': tz},
      'end': {'dateTime': '${addDays(d, 1)}T00:00:00', 'timeZone': tz},
    };
  }

  static bool _inRange(Task t, String from, String to) {
    final r = t.remindAt;
    final d = t.due ?? (r != null ? ymd(DateTime.fromMillisecondsSinceEpoch(r)) : null);
    return d != null && d.compareTo(from) >= 0 && d.compareTo(to) <= 0;
  }

  static void _mark(Store s, Task t, String? eventId, String? sig) {
    final c = t.copy();
    c.calEventId = eventId;
    c.calSig = sig;
    s.saveTask(c);
  }

  static Future<void> pushTasks() async {
    final s = _store;
    if (s == null || !writeTasks.value || MsAuth.account.value == null || _pushing) {
      return;
    }
    _pushing = true;
    try {
      final tz = await _timeZone();
      final td = todayStr();
      final from = addDays(td, -7);
      final to = addDays(td, 60);
      for (final t in s.allTasks.toList()) {
        final want = !t.deleted &&
            !t.done &&
            !t.suggested &&
            (t.due != null || t.remindAt != null) &&
            _inRange(t, from, to);
        final id = t.calEventId;
        if (!want) {
          if (id != null && id != 'gone') {
            final r = await MsAuth.call('DELETE', '/me/events/$id');
            if (r.$1 == 204 || r.$1 == 404) _mark(s, t, null, null);
          }
          continue;
        }
        final sig = '${t.title}|${t.due}|${t.remindAt}|${t.note.hashCode}';
        if (id == 'gone' || (id != null && t.calSig == sig)) continue;
        final ev = _eventFor(t, tz);
        if (id == null) {
          final r = await MsAuth.call('POST', '/me/events', body: {
            ...ev,
            // Lets Outlook drop a duplicate if two devices create the same item.
            'transactionId': 'nudge-${t.id}',
          });
          final newId = r.$2?['id'];
          if ((r.$1 == 201 || r.$1 == 200) && newId is String) {
            _mark(s, t, newId, sig);
          } else if (r.$1 == 0 || r.$1 == 401) {
            break; // offline or signed out: try again later
          }
        } else {
          final r = await MsAuth.call('PATCH', '/me/events/$id', body: ev);
          if (r.$1 == 200) {
            _mark(s, t, id, sig);
          } else if (r.$1 == 404) {
            _mark(s, t, 'gone', sig); // you deleted it in Outlook: leave it gone
          } else if (r.$1 == 0 || r.$1 == 401) {
            break;
          }
        }
      }
    } catch (e) {
      debugPrint('calendar push failed: $e');
    } finally {
      _pushing = false;
    }
  }
}
