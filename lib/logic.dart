// Pure date, repeat and quick-add logic. No Flutter imports, so it can be unit tested.
import 'dart:math';

String pad2(int n) => n.toString().padLeft(2, '0');

String ymd(DateTime d) => '${d.year}-${pad2(d.month)}-${pad2(d.day)}';

DateTime fromYmd(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

String todayStr([DateTime? now]) => ymd(now ?? DateTime.now());

String addDays(String s, int n) {
  final d = fromYmd(s);
  return ymd(DateTime(d.year, d.month, d.day + n));
}

int dayDiff(String a, String b) =>
    (fromYmd(b).difference(fromYmd(a)).inHours / 24).round();

final _rand = Random();
String newId() =>
    DateTime.now().microsecondsSinceEpoch.toRadixString(36) +
    _rand.nextInt(1 << 30).toRadixString(36);

const repeatNames = <String, String>{
  '': 'Does not repeat',
  'daily': 'Every day',
  'weekdays': 'Weekdays',
  'weekly': 'Every week',
  'biweekly': 'Every 2 weeks',
  'monthly': 'Every month',
  'yearly': 'Every year',
};

const monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
];
const dayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'
];

/// One step forward from date [s] for repeat rule [r].
/// [anchor] is the day of month a monthly or yearly task belongs on, so that
/// Jan 31 -> Feb 28 -> Mar 31 instead of drifting to the 28th.
String stepDate(String s, String r, [int? anchor]) {
  final d = fromYmd(s);
  switch (r) {
    case 'daily':
      return ymd(DateTime(d.year, d.month, d.day + 1));
    case 'weekdays':
      var n = DateTime(d.year, d.month, d.day + 1);
      while (n.weekday == DateTime.saturday || n.weekday == DateTime.sunday) {
        n = DateTime(n.year, n.month, n.day + 1);
      }
      return ymd(n);
    case 'weekly':
      return ymd(DateTime(d.year, d.month, d.day + 7));
    case 'biweekly':
      return ymd(DateTime(d.year, d.month, d.day + 14));
    case 'monthly':
    case 'yearly':
      final day = anchor ?? d.day;
      final y = r == 'yearly' ? d.year + 1 : d.year;
      final m = r == 'monthly' ? d.month + 1 : d.month;
      final last = DateTime(y, m + 1, 0).day;
      return ymd(DateTime(y, m, day < last ? day : last));
  }
  return s;
}

class Advance {
  Advance(this.due, this.remindAt, this.anchor);
  final String? due;
  final int? remindAt;
  final int anchor;
}

/// Where a repeating task goes after it is completed: the first occurrence
/// after today, with its reminder moved by the same number of days.
Advance nextOccurrence({
  String? due,
  int? remindAt,
  required String repeat,
  int? anchor,
  DateTime? now,
}) {
  final td = todayStr(now);
  final base = due ??
      (remindAt != null
          ? ymd(DateTime.fromMillisecondsSinceEpoch(remindAt))
          : td);
  final a = anchor ?? fromYmd(base).day;
  var next = stepDate(base, repeat, a);
  var guard = 0;
  while (next.compareTo(td) <= 0 && guard < 800) {
    next = stepDate(next, repeat, a);
    guard++;
  }
  final newDue = (due != null || remindAt == null) ? next : null;
  int? newRemind;
  if (remindAt != null) {
    final r = DateTime.fromMillisecondsSinceEpoch(remindAt);
    final shifted = DateTime(
        r.year, r.month, r.day + dayDiff(base, next), r.hour, r.minute);
    newRemind = shifted.millisecondsSinceEpoch;
  }
  return Advance(newDue, newRemind, a);
}

class Parsed {
  String title = '';
  String? due;
  int? remindAt;
  String repeat = '';
  bool star = false;
}

const _dows = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

/// The next date falling on weekday [name]. With [strict], today does not count.
String nextDow(String name, DateTime now, {bool strict = true}) {
  final want = _dows.indexOf(name.substring(0, 3).toLowerCase()) + 1;
  var k = (want - now.weekday + 7) % 7;
  if (k == 0 && strict) k = 7;
  return ymd(DateTime(now.year, now.month, now.day + k));
}

/// Reads plain-English dates, times and repeats out of a quick-add line.
/// "Pay rent on the 1st every month" -> title "Pay rent", due the 1st, monthly.
Parsed parseQuick(String raw, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final td = todayStr(n);
  final o = Parsed();
  var s = ' $raw ';
  int? h;
  int? mi;
  var tonight = false;

  void take(String pattern, void Function(Match m) fn) {
    s = s.replaceFirstMapped(RegExp(pattern, caseSensitive: false), (m) {
      fn(m);
      return ' ';
    });
  }

  const full = '(sunday|monday|tuesday|wednesday|thursday|friday|saturday)';

  take(r'\s(every\s+weekday|weekdays)(?=\s)', (_) => o.repeat = 'weekdays');
  take(r'\s(every\s+day|everyday|daily)(?=\s)', (_) => o.repeat = 'daily');
  take(r'\s(every\s+other\s+week|every\s+2\s+weeks|biweekly)(?=\s)',
      (_) => o.repeat = 'biweekly');
  take(r'\severy\s+' + full + r'(?=\s)', (m) {
    o.repeat = 'weekly';
    o.due = nextDow(m.group(1)!, n, strict: false);
  });
  take(r'\s(every\s+week|weekly)(?=\s)', (_) => o.repeat = 'weekly');
  take(r'\s(every\s+month|monthly)(?=\s)', (_) => o.repeat = 'monthly');
  take(r'\s(every\s+year|yearly|annually)(?=\s)', (_) => o.repeat = 'yearly');

  take(r'\s(?:on\s+)?the\s+(\d{1,2})(?:st|nd|rd|th)(?=\s)', (m) {
    final d = int.parse(m.group(1)!);
    if (d < 1 || d > 31) return;
    var t = DateTime(n.year, n.month, d);
    if (ymd(t).compareTo(td) < 0) t = DateTime(n.year, n.month + 1, d);
    o.due = ymd(t);
  });
  take(r'\s(today|tonight)(?=\s)', (m) {
    o.due = td;
    if (m.group(1)!.toLowerCase() == 'tonight') tonight = true;
  });
  take(r'\s(tomorrow|tmrw|tmr)(?=\s)', (_) => o.due = addDays(td, 1));
  take(r'\snext\s+week(?=\s)', (_) => o.due = nextDow('mon', n));
  take(r'\snext\s+month(?=\s)',
      (_) => o.due = ymd(DateTime(n.year, n.month + 1, 1)));
  take(r'\s(?:on\s+|next\s+|this\s+)?' + full + r'(?=\s)',
      (m) => o.due = nextDow(m.group(1)!, n));
  take(r'\s(?:on|next)\s+(sun|mon|tue|tues|wed|thu|thur|thurs|fri|sat)(?=\s)',
      (m) => o.due = nextDow(m.group(1)!, n));
  take(r'\s(?:on\s+)?(\d{1,2})/(\d{1,2})(?=\s)', (m) {
    final mo = int.parse(m.group(1)!);
    final da = int.parse(m.group(2)!);
    if (mo < 1 || mo > 12 || da < 1 || da > 31) return;
    var t = DateTime(n.year, mo, da);
    if (ymd(t).compareTo(td) < 0) t = DateTime(n.year + 1, mo, da);
    o.due = ymd(t);
  });

  take(r'\s(?:at\s+|@\s*)?(\d{1,2})(?::(\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)(?=\s)',
      (m) {
    var hour = int.parse(m.group(1)!) % 12;
    if (m.group(3)!.toLowerCase().startsWith('p')) hour += 12;
    h = hour;
    mi = int.parse(m.group(2) ?? '0');
  });
  if (h == null) {
    take(r'\s(?:at\s+|@\s*)(\d{1,2}):(\d{2})(?=\s)', (m) {
      h = int.parse(m.group(1)!);
      mi = int.parse(m.group(2)!);
    });
  }
  if (h == null) {
    take(r'\s(?:at\s+)?noon(?=\s)', (_) {
      h = 12;
      mi = 0;
    });
  }
  if (h == null && tonight) {
    h = 20;
    mi = 0;
  }
  take(r'\s!(?=\s)', (_) => o.star = true);

  final hh = h;
  final mm = mi ?? 0;
  if (hh != null && hh < 24 && mm < 60) {
    final dueNow = o.due;
    final base = fromYmd(dueNow ?? td);
    var d = DateTime(base.year, base.month, base.day, hh, mm);
    if (dueNow == null && !d.isAfter(n)) {
      d = DateTime(d.year, d.month, d.day + 1, hh, mm);
    }
    o.remindAt = d.millisecondsSinceEpoch;
    o.due = ymd(d);
  }
  if (o.repeat.isNotEmpty && o.due == null && o.remindAt == null) o.due = td;

  final title = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  o.title = title.isEmpty ? raw.trim() : title;
  return o;
}

String fmtDue(String s, [DateTime? now]) {
  final td = todayStr(now);
  final n = dayDiff(td, s);
  if (n == 0) return 'Today';
  if (n == 1) return 'Tomorrow';
  if (n == -1) return 'Yesterday';
  final d = fromYmd(s);
  if (n > 1 && n < 7) return dayNames[d.weekday - 1];
  final yr = (now ?? DateTime.now()).year;
  final yearPart = d.year != yr ? ', ${d.year}' : '';
  return '${dayNames[d.weekday - 1].substring(0, 3)}, ${monthNames[d.month - 1]} ${d.day}$yearPart';
}

String fmtTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${pad2(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
}

String fmtWhen(int ms, [DateTime? now]) {
  final s = ymd(DateTime.fromMillisecondsSinceEpoch(ms));
  final prefix = s == todayStr(now) ? '' : '${fmtDue(s, now)}, ';
  return prefix + fmtTime(ms);
}
