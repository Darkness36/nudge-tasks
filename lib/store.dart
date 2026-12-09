import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'logic.dart';
import 'models.dart';
import 'notify.dart';

const listColors = [
  0xFF0B5D63, 0xFF990F3D, 0xFFB7791F, 0xFF3B5BDB,
  0xFF2F7D32, 0xFF7048E8, 0xFFD9480F, 0xFF0C8599,
];

int compareTasks(Task a, Task b) {
  const far = '9999-99-99';
  const never = 8640000000000000;
  final c1 = (a.due ?? far).compareTo(b.due ?? far);
  if (c1 != 0) return c1;
  final c2 = (a.remindAt ?? never).compareTo(b.remindAt ?? never);
  if (c2 != 0) return c2;
  return b.created.compareTo(a.created);
}

/// Holds every task and list, keeps a copy on the device, and syncs with
/// Supabase. Edits save locally first, then upload; the newest edit wins.
class Store extends ChangeNotifier {
  Store(this.uid);

  final String uid;
  final SupabaseClient _sb = Supabase.instance.client;
  final Map<String, Task> _tasks = {};
  final Map<String, TaskList> _lists = {};
  final Set<String> _pending = {};

  String status = 'Connecting…';
  bool online = false;

  StreamSubscription<List<Map<String, dynamic>>>? _sub;
  Timer? _pushTimer;
  Timer? _retryTimer;
  Timer? _cacheTimer;
  bool _pushing = false;
  bool _disposed = false;
  int _lastStamp = 0;
  SharedPreferences? _prefs;

  String get _cacheKey => 'nudge_cache_$uid';

  Iterable<Task> get tasks => _tasks.values.where((t) => !t.deleted);

  /// Every task, deleted ones included (the calendar sync cleans those up).
  Iterable<Task> get allTasks => _tasks.values;

  List<TaskList> get lists =>
      _lists.values.where((l) => !l.deleted).toList()
        ..sort((a, b) => a.created.compareTo(b.created));

  Task? task(String id) {
    final t = _tasks[id];
    return (t == null || t.deleted) ? null : t;
  }

  TaskList? list(String id) {
    final l = _lists[id];
    return (l == null || l.deleted) ? null : l;
  }

  String listName(String id) =>
      id == 'inbox' ? 'Tasks' : (list(id)?.name ?? 'Tasks');

  Future<void> start() async {
    _prefs = await SharedPreferences.getInstance();
    _loadCache();
    _changed(cache: false);
    _listen();
    _retryTimer =
        Timer.periodic(const Duration(seconds: 20), (_) => _push());
  }

  // ---------- device cache ----------

  void _loadCache() {
    final raw = _prefs?.getString(_cacheKey);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      for (final r in (m['rows'] as List)) {
        _apply(Map<String, dynamic>.from(r as Map), force: true);
      }
      _pending.addAll((m['pending'] as List).map((e) => e.toString()));
    } catch (e) {
      debugPrint('cache unreadable: $e');
    }
  }

  void _saveCache() {
    _cacheTimer?.cancel();
    _cacheTimer = Timer(const Duration(milliseconds: 400), () {
      final rows = [
        ..._tasks.values.map((t) => t.toRow()),
        ..._lists.values.map((l) => l.toRow()),
      ];
      _prefs?.setString(
          _cacheKey, jsonEncode({'rows': rows, 'pending': _pending.toList()}));
    });
  }

  // ---------- sync ----------

  void _apply(Map<String, dynamic> r, {bool force = false}) {
    final id = r['id']?.toString();
    if (id == null) return;
    final upd = (r['updated_at'] as num?)?.toInt() ?? 0;
    final local = _tasks[id]?.updatedAt ?? _lists[id]?.updatedAt;
    if (!force && local != null && local > upd) return; // ours is newer
    if (r['kind'] == 'list') {
      _lists[id] = TaskList.fromRow(r);
    } else {
      _tasks[id] = Task.fromRow(r);
    }
    if (!force) _pending.remove(id);
  }

  void _listen() {
    _sub?.cancel();
    _sub = _sb.from('items').stream(primaryKey: ['id']).listen((rows) {
      for (final r in rows) {
        _apply(r);
      }
      online = true;
      status = _pending.isEmpty ? 'Synced' : 'Saving…';
      _changed();
      _push();
    }, onError: (Object e) {
      online = false;
      status = 'Offline · saved on this device';
      _notify();
      Future.delayed(const Duration(seconds: 15), () {
        if (!_disposed) _listen();
      });
    });
  }

  void _queuePush() {
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(milliseconds: 700), _push);
  }

  Future<void> _push() async {
    if (_pushing || _pending.isEmpty || _disposed) return;
    _pushing = true;
    final rows = <Map<String, dynamic>>[];
    final stamps = <String, int>{};
    for (final id in _pending.toList()) {
      final row = _tasks[id]?.toRow() ?? _lists[id]?.toRow();
      if (row == null) {
        _pending.remove(id);
        continue;
      }
      rows.add(row);
      stamps[id] = row['updated_at'] as int;
    }
    try {
      if (rows.isNotEmpty) await _sb.from('items').upsert(rows);
      for (final e in stamps.entries) {
        final cur = _tasks[e.key]?.updatedAt ?? _lists[e.key]?.updatedAt;
        if (cur == e.value) _pending.remove(e.key);
      }
      status = _pending.isEmpty ? 'Synced' : 'Saving…';
    } catch (e) {
      debugPrint('push failed: $e');
      status = 'Offline · saved on this device';
    } finally {
      _pushing = false;
    }
    _saveCache();
    _notify();
  }

  int _stamp() {
    final n = DateTime.now().millisecondsSinceEpoch;
    _lastStamp = n > _lastStamp ? n : _lastStamp + 1;
    return _lastStamp;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _changed({bool cache = true}) {
    if (cache) _saveCache();
    _notify();
    Notifier.reschedule(tasks.toList());
  }

  // ---------- edits ----------

  void saveTask(Task t) {
    t.updatedAt = _stamp();
    _tasks[t.id] = t;
    _pending.add(t.id);
    status = 'Saving…';
    _changed();
    _queuePush();
  }

  void saveList(TaskList l) {
    l.updatedAt = _stamp();
    _lists[l.id] = l;
    _pending.add(l.id);
    status = 'Saving…';
    _changed();
    _queuePush();
  }

  void addTask(Parsed p, String view, {String? listId, String note = ''}) {
    final td = todayStr();
    final title = p.title.length > 300 ? p.title.substring(0, 300) : p.title;
    final t = Task(
      id: newId(),
      title: title,
      listId: listId ?? (view.startsWith('list:') ? view.substring(5) : 'inbox'),
      star: p.star || view == 'important',
      due: p.due ?? (view == 'planned' ? td : null),
      remindAt: p.remindAt,
      repeat: p.repeat,
      myDay: view == 'myday' ? td : null,
      note: note.length > 5000 ? note.substring(0, 5000) : note,
    );
    final d = t.due;
    if (t.repeat.isNotEmpty && d != null) t.anchor = fromYmd(d).day;
    saveTask(t);
  }

  /// Completes or reopens a task. A repeating task moves to its next date
  /// instead. Returns a message for the snack bar, or null.
  String? toggleDone(String id) {
    final t = task(id);
    if (t == null) return null;
    final c = t.copy();
    if (!c.done && c.repeat.isNotEmpty) {
      final a = nextOccurrence(
          due: c.due, remindAt: c.remindAt, repeat: c.repeat, anchor: c.anchor);
      c
        ..due = a.due
        ..remindAt = a.remindAt
        ..anchor = a.anchor
        ..lastDone = DateTime.now().millisecondsSinceEpoch
        ..doneCount = c.doneCount + 1
        ..myDay = null;
      for (final s in c.subs) {
        s.d = false;
      }
      saveTask(c);
      final r = a.remindAt;
      final when =
          a.due ?? (r != null ? ymd(DateTime.fromMillisecondsSinceEpoch(r)) : null);
      return when == null ? 'Done' : 'Done. Next one: ${fmtDue(when)}';
    }
    c.done = !c.done;
    c.doneAt = c.done ? DateTime.now().millisecondsSinceEpoch : null;
    saveTask(c);
    return c.done ? 'Task completed' : null;
  }

  void accept(String id) {
    final t = task(id);
    if (t == null) return;
    final c = t.copy();
    c.suggested = false;
    saveTask(c);
  }

  void restore(Task before) {
    final c = before.copy();
    c.deleted = false;
    saveTask(c);
  }

  void deleteTask(String id) {
    final t = _tasks[id];
    if (t == null) return;
    final c = t.copy();
    c.deleted = true;
    saveTask(c);
  }

  String addList(String name) {
    final l = TaskList(
      id: 'l${newId()}',
      name: name.length > 60 ? name.substring(0, 60) : name,
      color: listColors[lists.length % listColors.length],
    );
    saveList(l);
    return l.id;
  }

  void renameList(String id, String name) {
    final l = list(id);
    if (l == null) return;
    final c = l.copy();
    c.name = name;
    saveList(c);
  }

  void deleteList(String id) {
    for (final t in tasks.where((t) => t.listId == id).toList()) {
      deleteTask(t.id);
    }
    final l = list(id);
    if (l == null) return;
    final c = l.copy();
    c.deleted = true;
    saveList(c);
  }

  // ---------- views ----------

  bool _inView(Task t, String view, String query, String td) {
    if (view == 'suggested') return t.suggested && !t.done;
    if (t.suggested) return false; // kept out of every other view until accepted
    switch (view) {
      case 'search':
        final q = query.toLowerCase();
        return t.title.toLowerCase().contains(q) ||
            t.note.toLowerCase().contains(q) ||
            t.subs.any((s) => s.t.toLowerCase().contains(q));
      case 'myday':
        final due = t.due;
        final hit = t.myDay == td || (due != null && due.compareTo(td) <= 0);
        if (!t.done) return hit;
        final at = t.doneAt;
        return hit &&
            at != null &&
            ymd(DateTime.fromMillisecondsSinceEpoch(at)) == td;
      case 'important':
        return t.star;
      case 'planned':
        return t.due != null || t.remindAt != null;
      case 'all':
        return true;
      case 'inbox':
        return t.listId == 'inbox' || list(t.listId) == null;
    }
    return view.startsWith('list:') && t.listId == view.substring(5);
  }

  List<Task> tasksFor(String view, [String query = '']) {
    final td = todayStr();
    return tasks.where((t) => _inView(t, view, query, td)).toList();
  }

  int activeCount(String view) =>
      tasksFor(view).where((t) => !t.done).length;

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _pushTimer?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }
}
