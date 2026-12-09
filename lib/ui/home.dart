import 'dart:io';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../calendar.dart';
import '../logic.dart';
import '../models.dart';
import '../msauth.dart';
import '../notify.dart';
import '../store.dart';
import '../share_in.dart';
import '../updater.dart';
import 'share_sheet.dart';
import 'detail.dart';
import 'widgets.dart';

const _smart = [
  ('myday', 'My Day', Icons.wb_sunny_outlined),
  ('important', 'Important', Icons.star_border),
  ('planned', 'Planned', Icons.calendar_month_outlined),
  ('all', 'All', Icons.all_inbox_outlined),
  ('inbox', 'Tasks', Icons.home_outlined),
];

const _suggestedView = ('suggested', 'Suggested', Icons.auto_awesome_outlined);

const _empty = {
  'suggested': ['Nothing suggested', 'Tasks spotted in your Outlook email and Teams chats show up here for you to add or dismiss.'],
  'myday': ['A fresh day', 'Add what you want to get done today. Tasks due today or overdue land here on their own.'],
  'important': ['Nothing flagged', 'Tap the star on any task, or end a quick add with " !"'],
  'planned': ['Nothing scheduled', 'Tasks with a due date or reminder show up here, grouped by when.'],
  'all': ['No tasks yet', 'Add your first task below.'],
  'inbox': ['No tasks yet', 'Add your first task below.'],
  'search': ['No matches', 'Try a different word.'],
};

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.uid});

  final String uid;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late final Store store = Store(widget.uid);
  final _scaffold = GlobalKey<ScaffoldState>();
  final _search = TextEditingController();
  final Set<String> _showDone = {};
  String view = 'myday';
  String query = '';
  String? selected;
  String? _pendingOpen;
  bool _wide = true;

  @override
  void initState() {
    super.initState();
    store.start();
    store.addListener(_retryOpen);
    Notifier.tapped.addListener(_onTapped);
    ShareIn.text.addListener(_onShared);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Notifier.requestPermissions();
      _onTapped();
      _onShared();
    });
    Future<void>.delayed(const Duration(seconds: 4), Updater.check);
    CalendarSync.start(store);
  }

  Future<void> _calendarSettings() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => _CalendarDialog(store: store),
    );
  }

  Future<void> _checkUpdates() async {
    final m = ScaffoldMessenger.of(context);
    if (!Updater.supported) {
      m.showSnackBar(const SnackBar(
          content: Text('This is a development build; updates are off.')));
      return;
    }
    m.showSnackBar(const SnackBar(
        content: Text('Checking for updates…'), duration: Duration(seconds: 2)));
    final info = await Updater.check();
    if (!mounted) return;
    m.hideCurrentSnackBar();
    if (info == null) {
      m.showSnackBar(SnackBar(
          content: Text('You\'re on the latest version ($currentVersion).')));
    } else {
      _installUpdate(info);
    }
  }

  Future<void> _installUpdate(UpdateInfo info) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Update to ${info.version}?'),
        content: Text([
          if (info.notes.isNotEmpty) info.notes,
          Platform.isWindows
              ? 'Nudge will close, install the update and reopen.'
              : 'The new version will download. Open it and tap Install (your tasks are kept).',
        ].join('\n\n')),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Later')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Update')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    if (Platform.isWindows) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Downloading update'),
          content: ValueListenableBuilder<double?>(
            valueListenable: Updater.progress,
            builder: (_, p, __) => LinearProgressIndicator(value: p),
          ),
        ),
      );
    }
    final err = await Updater.install(info);
    if (!mounted) return;
    if (Platform.isWindows) Navigator.of(context, rootNavigator: true).pop();
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  void dispose() {
    Notifier.tapped.removeListener(_onTapped);
    ShareIn.text.removeListener(_onShared);
    CalendarSync.stop();
    store.removeListener(_retryOpen);
    store.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onTapped() {
    final id = Notifier.tapped.value;
    if (id == null || !mounted) return;
    if (store.task(id) == null) {
      _pendingOpen = id; // tasks not loaded yet; open once they are
    } else {
      _open(id);
    }
  }

  bool _sheetOpen = false;

  void _onShared() {
    final t = ShareIn.text.value;
    if (t == null || !mounted || _sheetOpen) return;
    ShareIn.clear();
    _sheetOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _sheetOpen = false;
        return;
      }
      await showShareSheet(context, store, t);
      _sheetOpen = false;
    });
  }

  void _retryOpen() {
    final id = _pendingOpen;
    if (id == null || store.task(id) == null) return;
    _pendingOpen = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _open(id);
    });
  }

  void _setView(String v) {
    setState(() {
      view = v;
      selected = null;
      if (v != 'search') {
        query = '';
        _search.clear();
      }
    });
    if (_scaffold.currentState?.isDrawerOpen ?? false) {
      _scaffold.currentState?.closeDrawer();
    }
  }

  void _open(String id) {
    if (store.task(id) == null) return;
    if (_wide) {
      setState(() => selected = id);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (ctx) => Scaffold(
        appBar: AppBar(title: const Text('Task')),
        body: SafeArea(
          child: TaskDetail(
            store: store,
            taskId: id,
            showHeader: false,
            onClose: () => Navigator.of(ctx).maybePop(),
          ),
        ),
      ),
    ));
  }

  void _toggle(Task t) {
    final before = t.copy();
    final msg = store.toggleDone(t.id);
    if (msg == null) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text(msg),
      duration: const Duration(seconds: 5),
      action: SnackBarAction(
          label: 'Undo', onPressed: () => store.restore(before)),
    ));
  }

  String _viewName() {
    if (view == 'search') return 'Search';
    if (view == 'suggested') return 'Suggested';
    for (final s in _smart) {
      if (s.$1 == view) return s.$2;
    }
    if (view.startsWith('list:')) {
      return store.list(view.substring(5))?.name ?? 'List';
    }
    return 'Tasks';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => LayoutBuilder(builder: (context, box) {
        _wide = box.maxWidth >= 900;
        if (view.startsWith('list:') &&
            store.list(view.substring(5)) == null &&
            store.online) {
          view = 'myday';
        }
        final selId = selected;
        final sel = selId == null ? null : store.task(selId);
        if (_wide) {
          return Scaffold(
            body: SafeArea(
              child: Row(children: [
                SizedBox(width: 272, child: _sidebar(context)),
                const VerticalDivider(width: 1),
                Expanded(child: _pane(context)),
                if (sel != null) ...[
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: 390,
                    child: TaskDetail(
                      key: ValueKey(sel.id),
                      store: store,
                      taskId: sel.id,
                      onClose: () => setState(() => selected = null),
                    ),
                  ),
                ],
              ]),
            ),
          );
        }
        return Scaffold(
          key: _scaffold,
          drawer: Drawer(child: SafeArea(child: _sidebar(context))),
          body: SafeArea(child: _pane(context)),
        );
      }),
    );
  }

  // ---------- sidebar ----------

  Widget _sidebar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    Widget item(String v, String name, Widget icon) {
      final count = store.activeCount(v);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        child: ListTile(
          leading: icon,
          title: Text(name, overflow: TextOverflow.ellipsis),
          trailing: count > 0 ? Text('$count') : null,
          selected: view == v,
          selectedTileColor: cs.secondaryContainer,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          onTap: () => _setView(v),
        ),
      );
    }

    final online = store.online;
    return Container(
      color: cs.surfaceContainerLowest,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 16, 10),
          child: Row(children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                  color: cs.primary, borderRadius: BorderRadius.circular(8)),
              child: Icon(Icons.check, size: 18, color: cs.onPrimary),
            ),
            const SizedBox(width: 10),
            const Text('Nudge',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: 'Search tasks',
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              filled: true,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none),
            ),
            onChanged: (v) => setState(() {
              query = v.trim();
              selected = null;
              if (query.isNotEmpty) {
                view = 'search';
              } else if (view == 'search') {
                view = 'myday';
              }
            }),
          ),
        ),
        Expanded(
          child: ListView(children: [
            for (final s in _smart) item(s.$1, s.$2, Icon(s.$3)),
            if (view == 'suggested' || store.activeCount('suggested') > 0)
              item(_suggestedView.$1, _suggestedView.$2,
                  Icon(_suggestedView.$3, color: cs.primary)),
            if (store.lists.isNotEmpty)
              const Divider(indent: 16, endIndent: 16),
            for (final l in store.lists)
              item(
                'list:${l.id}',
                l.name,
                Padding(
                  padding: const EdgeInsets.all(5),
                  child: CircleAvatar(radius: 7, backgroundColor: Color(l.color)),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: ListTile(
                leading: Icon(Icons.add, color: cs.primary),
                title: Text('New list', style: TextStyle(color: cs.primary)),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
                onTap: () async {
                  final name = await askText(context,
                      title: 'New list', action: 'Create');
                  if (name != null && name.isNotEmpty) {
                    _setView('list:${store.addList(name)}');
                  }
                },
              ),
            ),
          ]),
        ),
        ValueListenableBuilder<UpdateInfo?>(
          valueListenable: Updater.available,
          builder: (context, info, _) => info == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(44)),
                    onPressed: () => _installUpdate(info),
                    icon: const Icon(Icons.system_update_alt),
                    label: Text('Update to ${info.version}'),
                  ),
                ),
        ),
        const Divider(height: 1),
        ListTile(
          leading: Icon(online ? Icons.cloud_done_outlined : Icons.cloud_off,
              color: online ? cs.primary : cs.error),
          title: Text(store.status, style: const TextStyle(fontSize: 13)),
          subtitle: Text('Version $currentVersion',
              style: const TextStyle(fontSize: 11)),
          trailing: PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (v) async {
              if (v == 'update') {
                _checkUpdates();
                return;
              }
              if (v == 'calendar') {
                _calendarSettings();
                return;
              }
              final ok = await confirm(context,
                  title: 'Sign out?',
                  body:
                      'Your tasks stay in your account. Reminders on this device stop until you sign in again.',
                  action: 'Sign out');
              if (!ok) return;
              await Notifier.clearAll();
              await Supabase.instance.client.auth.signOut();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'calendar', child: Text('Outlook calendar')),
              PopupMenuItem(value: 'update', child: Text('Check for updates')),
              PopupMenuItem(value: 'signout', child: Text('Sign out')),
            ],
          ),
        ),
      ]),
    );
  }

  // ---------- task list ----------

  Widget _tile(Task t) => TaskTile(
        key: ValueKey(t.id),
        task: t,
        store: store,
        showList: !view.startsWith('list:') && view != 'inbox',
        selected: selected == t.id,
        onOpen: () => _open(t.id),
        onToggle: () => _toggle(t),
        onStar: () {
          final c = t.copy();
          c.star = !c.star;
          store.saveTask(c);
        },
        onAccept: () {
          store.accept(t.id);
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Added to your tasks')));
        },
        onDismiss: () {
          final before = t.copy();
          store.deleteTask(t.id);
          final m = ScaffoldMessenger.of(context);
          m.hideCurrentSnackBar();
          m.showSnackBar(SnackBar(
            content: const Text('Suggestion dismissed'),
            action: SnackBarAction(
                label: 'Undo', onPressed: () => store.restore(before)),
          ));
        },
      );

  Widget _group(String label, {bool warn = false}) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 14, 6, 4),
      child: Text(label,
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: warn ? cs.error : cs.onSurfaceVariant)),
    );
  }

  /// Today's Outlook meetings at the top of My Day.
  Widget _schedule() {
    return ValueListenableBuilder<List<Meeting>>(
      valueListenable: CalendarSync.today,
      builder: (context, meetings, _) {
        if (meetings.isEmpty) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        final now = DateTime.now();
        String time(DateTime d) => fmtTime(d.millisecondsSinceEpoch);
        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(top: 4, bottom: 8),
          color: cs.primaryContainer.withAlpha(90),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
                child: Text('Today\'s schedule · ${meetings.length}',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant)),
              ),
              for (final m in meetings)
                InkWell(
                  onTap: m.link == null ? null : () => Updater.openLink(m.link!),
                  child: Opacity(
                    opacity: !m.allDay && m.end.isBefore(now) ? 0.5 : 1,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(
                          width: 84,
                          child: Text(m.allDay ? 'All day' : time(m.start),
                              style: TextStyle(
                                  fontWeight: FontWeight.w600, color: cs.primary)),
                        ),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(m.subject),
                                if (!m.allDay || m.location.isNotEmpty)
                                  Text(
                                    [
                                      if (!m.allDay) 'until ${time(m.end)}',
                                      if (m.location.isNotEmpty) m.location,
                                    ].join(' · '),
                                    style: TextStyle(
                                        fontSize: 12, color: cs.onSurfaceVariant),
                                  ),
                              ]),
                        ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        );
      },
    );
  }

  Widget _emptyMsg(String title, String body) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 24),
      child: Column(children: [
        Text(title,
            style: Theme.of(context)
                .textTheme
                .titleLarge
                ?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(body,
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.onSurfaceVariant)),
      ]),
    );
  }

  Widget _pane(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final items = store.tasksFor(view, query);
    final active = items.where((t) => !t.done).toList()..sort(compareTasks);
    final done = items.where((t) => t.done).toList()
      ..sort((a, b) => (b.doneAt ?? 0).compareTo(a.doneAt ?? 0));

    final children = <Widget>[];
    if (view == 'planned') {
      final td = todayStr();
      String label(Task t) {
        final d = t.due;
        if (d == null) return 'Reminders';
        if (d.compareTo(td) < 0) return 'Overdue';
        if (d == td) return 'Today';
        if (d == addDays(td, 1)) return 'Tomorrow';
        if (d.compareTo(addDays(td, 7)) <= 0) return 'Next 7 days';
        return 'Later';
      }

      final groups = <String, List<Task>>{};
      for (final t in active) {
        groups.putIfAbsent(label(t), () => []).add(t);
      }
      for (final k in const [
        'Overdue', 'Today', 'Tomorrow', 'Next 7 days', 'Later', 'Reminders'
      ]) {
        final g = groups[k];
        if (g == null) continue;
        children.add(_group('$k · ${g.length}', warn: k == 'Overdue'));
        children.addAll(g.map(_tile));
      }
    } else {
      if (view == 'myday') children.add(_schedule());
      children.addAll(active.map(_tile));
    }

    if (active.isEmpty && done.isEmpty) {
      final e = _empty[view] ?? ['Empty list', 'Add a task below to get started.'];
      children.add(_emptyMsg(e[0], e[1]));
    } else if (active.isEmpty) {
      children.add(_emptyMsg('All done', 'Nothing left here. Nice work.'));
    }

    if (done.isNotEmpty && view != 'planned') {
      final open = _showDone.contains(view);
      children.add(Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(children: [
          TextButton.icon(
            onPressed: () => setState(() {
              if (open) {
                _showDone.remove(view);
              } else {
                _showDone.add(view);
              }
            }),
            icon: Icon(open ? Icons.expand_more : Icons.chevron_right),
            label: Text('Completed · ${done.length}'),
          ),
          const Spacer(),
          if (open)
            TextButton(
              onPressed: () async {
                final ok = await confirm(context,
                    title: 'Clear ${done.length} completed?',
                    body:
                        'They will be deleted from all your devices. This can\'t be undone.');
                if (ok) {
                  for (final t in done) {
                    store.deleteTask(t.id);
                  }
                }
              },
              child: const Text('Clear'),
            ),
        ]),
      ));
      if (open) children.addAll(done.map(_tile));
    }

    final now = DateTime.now();
    final sub = view == 'myday'
        ? '${dayNames[now.weekday - 1]}, ${monthNames[now.month - 1]} ${now.day}'
        : view == 'search'
            ? 'Results for "$query"'
            : '';
    final listId = view.startsWith('list:') ? view.substring(5) : null;

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!_wide)
            IconButton(
              tooltip: 'Lists',
              icon: const Icon(Icons.menu),
              onPressed: () => _scaffold.currentState?.openDrawer(),
            ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_viewName(),
                  style: Theme.of(context)
                      .textTheme
                      .headlineMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              if (sub.isNotEmpty)
                Text(sub, style: TextStyle(color: cs.onSurfaceVariant)),
            ]),
          ),
          if (listId != null) ...[
            IconButton(
              tooltip: 'Rename list',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final name = await askText(context,
                    title: 'Rename list',
                    initial: store.list(listId)?.name ?? '');
                if (name != null && name.isNotEmpty) {
                  store.renameList(listId, name);
                }
              },
            ),
            IconButton(
              tooltip: 'Delete list',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final n = store.tasks.where((t) => t.listId == listId).length;
                final ok = await confirm(context,
                    title: 'Delete "${store.list(listId)?.name ?? 'list'}"?',
                    body: n == 0
                        ? 'The list will be deleted from all your devices.'
                        : 'The list and its $n task${n == 1 ? '' : 's'} will be deleted from all your devices. This can\'t be undone.');
                if (ok) {
                  _setView('inbox');
                  store.deleteList(listId);
                }
              },
            ),
          ],
        ]),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: children,
        ),
      ),
      QuickAdd(onAdd: (p) {
        final odd = view == 'search' || view == 'suggested';
        store.addTask(p, odd ? 'inbox' : view);
        if (odd) _setView('inbox');
      }),
    ]);
  }
}

class _CalendarDialog extends StatefulWidget {
  const _CalendarDialog({required this.store});

  final Store store;

  @override
  State<_CalendarDialog> createState() => _CalendarDialogState();
}

class _CalendarDialogState extends State<_CalendarDialog> {
  bool _busy = false;
  String? _msg;

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    final err = await MsAuth.signIn();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = err;
    });
    if (err == null) CalendarSync.start(widget.store);
  }

  Future<void> _syncNow() async {
    setState(() => _busy = true);
    await CalendarSync.run();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _disconnect() async {
    CalendarSync.stop();
    await MsAuth.signOut();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final email = MsAuth.account.value;
    final List<Widget> body;
    if (!MsAuth.configured) {
      body = const [
        Text('This build doesn\'t have the Microsoft app registration yet. '
            'Add MS_CLIENT_ID and MS_TENANT_ID as GitHub secrets and update.'),
      ];
    } else if (email == null || MsAuth.needsReconnect.value) {
      body = [
        Text(email == null
            ? 'Connect your i-Nett Microsoft account to see today\'s meetings in My Day '
                'and put your tasks on your Outlook calendar.'
            : 'Your Microsoft sign-in expired. Connect again to keep syncing.'),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : _connect,
          icon: const Icon(Icons.login),
          label: Text(_busy ? 'Waiting for sign-in…' : 'Sign in with Microsoft'),
        ),
      ];
    } else {
      body = [
        Row(children: [
          Icon(Icons.check_circle, color: cs.primary, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text('Connected as $email')),
        ]),
        const SizedBox(height: 8),
        ValueListenableBuilder<bool>(
          valueListenable: CalendarSync.writeTasks,
          builder: (_, on, __) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Put my tasks on my Outlook calendar'),
            subtitle: const Text(
                'Turn this on for one device only (your PC). Tasks show as free time, '
                'so they never block meetings.'),
            value: on,
            onChanged: (v) => CalendarSync.setWriteTasks(v),
          ),
        ),
        ValueListenableBuilder<String>(
          valueListenable: CalendarSync.status,
          builder: (_, s, __) => s.isEmpty
              ? const SizedBox.shrink()
              : Text(s, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: _busy ? null : _syncNow,
            icon: const Icon(Icons.sync),
            label: const Text('Sync now'),
          ),
          TextButton(onPressed: _disconnect, child: const Text('Disconnect')),
        ]),
      ];
    }
    return AlertDialog(
      title: const Text('Outlook calendar'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...body,
            if (_msg != null) ...[
              const SizedBox(height: 12),
              Text(_msg!, style: TextStyle(color: cs.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ],
    );
  }
}
