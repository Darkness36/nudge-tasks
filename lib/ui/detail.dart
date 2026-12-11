import 'package:flutter/material.dart';

import '../logic.dart';
import '../models.dart';
import '../store.dart';
import '../updater.dart';

class TaskDetail extends StatefulWidget {
  const TaskDetail({
    super.key,
    required this.store,
    required this.taskId,
    required this.onClose,
    this.showHeader = true,
  });

  final Store store;
  final String taskId;
  final VoidCallback onClose;
  final bool showHeader;

  @override
  State<TaskDetail> createState() => _TaskDetailState();
}

class _TaskDetailState extends State<TaskDetail> {
  late final TextEditingController _title;
  late final TextEditingController _note;
  final _step = TextEditingController();
  final _stepFocus = FocusNode();
  bool _closing = false;

  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    final t = store.task(widget.taskId);
    _title = TextEditingController(text: t?.title ?? '');
    _note = TextEditingController(text: t?.note ?? '');
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _step.dispose();
    _stepFocus.dispose();
    super.dispose();
  }

  void _edit(void Function(Task c) f) {
    final t = store.task(widget.taskId);
    if (t == null) return;
    final c = t.copy();
    f(c);
    store.saveTask(c);
  }

  int _at(int dayOffset, int hour) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + dayOffset, hour).millisecondsSinceEpoch;
  }

  void _setRemind(int? ms) => _edit((c) => c.remindAt = ms);

  Future<void> _pickRemind(Task t) async {
    final now = DateTime.now();
    final r = t.remindAt;
    var init = r != null
        ? DateTime.fromMillisecondsSinceEpoch(r)
        : now.add(const Duration(hours: 1));
    if (init.year < now.year - 1) init = now;
    final d = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 10),
    );
    if (d == null || !mounted) return;
    final tm = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(init));
    if (tm == null) return;
    _setRemind(DateTime(d.year, d.month, d.day, tm.hour, tm.minute)
        .millisecondsSinceEpoch);
  }

  Future<void> _pickDue(Task t) async {
    final now = DateTime.now();
    final due = t.due;
    var init = due != null ? fromYmd(due) : now;
    if (init.year < now.year - 1) init = now;
    final d = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 10),
    );
    if (d == null) return;
    _edit((c) {
      c.due = ymd(d);
      c.anchor = d.day;
    });
  }

  void _delete(Task t) {
    final before = t.copy();
    final m = ScaffoldMessenger.of(context);
    store.deleteTask(t.id);
    _closing = true;
    widget.onClose();
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: const Text('Task deleted'),
      action:
          SnackBarAction(label: 'Undo', onPressed: () => store.restore(before)),
    ));
  }

  void _addStep() {
    final v = _step.text.trim();
    if (v.isEmpty) return;
    _edit((c) => c.subs.add(Sub(newId(), v.length > 200 ? v.substring(0, 200) : v, false)));
    _step.clear();
    _stepFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final t = store.task(widget.taskId);
        if (t == null) {
          if (!_closing) {
            _closing = true;
            WidgetsBinding.instance.addPostFrameCallback((_) => widget.onClose());
          }
          return const SizedBox.shrink();
        }
        return _body(context, t);
      },
    );
  }

  Widget _box(BuildContext context, List<Widget> children) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: cs.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  Widget _body(BuildContext context, Task t) {
    final cs = Theme.of(context).colorScheme;
    final td = todayStr();
    final inMyDay = t.myDay == td;
    final listIds = {'inbox', ...store.lists.map((l) => l.id)};
    final listValue = listIds.contains(t.listId) ? t.listId : 'inbox';
    final r = t.remindAt;
    final due = t.due;

    return Column(children: [
      if (widget.showHeader)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Row(children: [
            IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: widget.onClose),
            const Text('Details',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ]),
        ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (!t.suggested && t.source == 'annette' && t.link != null)
              _box(context, [
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 14, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => Updater.openLink(t.link!),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(t.ticket != null
                          ? 'Open ticket #${t.ticket} in Annette'
                          : 'Open in Annette'),
                    ),
                  ),
                ),
              ]),
            if (t.suggested)
              _box(context, [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                  child: Row(children: [
                    Icon(Icons.auto_awesome_outlined, color: cs.primary, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Suggested from ${t.source == 'teams' ? 'Teams' : 'Outlook'}',
                        style: TextStyle(
                            color: cs.primary, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ]),
                ),
                if (t.link != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 0, 14, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => Updater.openLink(t.link!),
                        icon: const Icon(Icons.open_in_new, size: 18),
                        label: Text(t.source == 'teams'
                            ? 'Open in Teams'
                            : 'Open in Outlook'),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(
                        onPressed: () => _delete(t), child: const Text('Dismiss')),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      onPressed: () => store.accept(t.id),
                      icon: const Icon(Icons.add_task),
                      label: const Text('Add to my tasks'),
                    ),
                  ]),
                ),
              ]),
            _box(context, [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                IconButton(
                  tooltip: t.done ? 'Mark not done' : 'Complete',
                  icon: Icon(
                      t.done ? Icons.check_circle : Icons.radio_button_unchecked,
                      color: cs.primary),
                  onPressed: () {
                    final msg = store.toggleDone(t.id);
                    if (msg != null) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(msg)));
                    }
                  },
                ),
                Expanded(
                  child: TextField(
                    controller: _title,
                    maxLines: null,
                    maxLength: 300,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w600),
                    decoration: const InputDecoration(
                        border: InputBorder.none, counterText: ''),
                    onChanged: (v) => _edit((c) => c.title = v),
                  ),
                ),
                IconButton(
                  tooltip: 'Important',
                  icon: Icon(t.star ? Icons.star : Icons.star_border,
                      color: t.star
                          ? const Color(0xFFC88A12)
                          : cs.onSurfaceVariant),
                  onPressed: () => _edit((c) => c.star = !c.star),
                ),
              ]),
              for (final s in t.subs)
                Container(
                  key: ValueKey(s.id),
                  decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: cs.outlineVariant))),
                  child: Row(children: [
                    IconButton(
                      iconSize: 20,
                      icon: Icon(
                          s.d
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          color: cs.primary),
                      onPressed: () => _edit((c) {
                        for (final x in c.subs) {
                          if (x.id == s.id) x.d = !x.d;
                        }
                      }),
                    ),
                    Expanded(
                      child: TextFormField(
                        initialValue: s.t,
                        style: TextStyle(
                            decoration:
                                s.d ? TextDecoration.lineThrough : null,
                            color: s.d ? cs.onSurfaceVariant : null),
                        decoration:
                            const InputDecoration(border: InputBorder.none),
                        onChanged: (v) => _edit((c) {
                          for (final x in c.subs) {
                            if (x.id == s.id) x.t = v;
                          }
                        }),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove step',
                      iconSize: 18,
                      icon: const Icon(Icons.close),
                      onPressed: () =>
                          _edit((c) => c.subs.removeWhere((x) => x.id == s.id)),
                    ),
                  ]),
                ),
              Container(
                decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: cs.outlineVariant))),
                padding: const EdgeInsets.only(left: 12, right: 8),
                child: TextField(
                  controller: _step,
                  focusNode: _stepFocus,
                  onSubmitted: (_) => _addStep(),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    icon: Icon(Icons.add, color: cs.primary),
                    hintText: t.subs.isEmpty ? 'Add step' : 'Next step',
                    suffixIcon: IconButton(
                        tooltip: 'Add step',
                        icon: const Icon(Icons.subdirectory_arrow_left),
                        onPressed: _addStep),
                  ),
                ),
              ),
            ]),
            _box(context, [
              ListTile(
                leading: Icon(Icons.wb_sunny_outlined,
                    color: inMyDay ? cs.primary : null),
                title: Text(inMyDay ? 'Added to My Day' : 'Add to My Day',
                    style: TextStyle(
                        color: inMyDay ? cs.primary : null,
                        fontWeight: inMyDay ? FontWeight.w600 : null)),
                trailing: inMyDay
                    ? IconButton(
                        tooltip: 'Remove from My Day',
                        icon: const Icon(Icons.close),
                        onPressed: () => _edit((c) => c.myDay = null))
                    : null,
                onTap: inMyDay ? null : () => _edit((c) => c.myDay = td),
              ),
            ]),
            _box(context, [
              ListTile(
                leading: Icon(Icons.notifications_none,
                    color: r != null ? cs.primary : null),
                title: Text(r != null ? 'Remind me ${fmtWhen(r)}' : 'Remind me',
                    style: TextStyle(color: r != null ? cs.primary : null)),
                trailing: r != null
                    ? IconButton(
                        tooltip: 'Clear reminder',
                        icon: const Icon(Icons.close),
                        onPressed: () => _setRemind(null))
                    : null,
                onTap: () => _pickRemind(t),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(56, 0, 12, 10),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  ActionChip(
                      label: const Text('In 1 hour'),
                      onPressed: () => _setRemind(DateTime.now()
                          .add(const Duration(hours: 1))
                          .millisecondsSinceEpoch)),
                  ActionChip(
                      label: const Text('This evening'),
                      onPressed: () {
                        var ms = _at(0, 18);
                        if (ms <= DateTime.now().millisecondsSinceEpoch) {
                          ms = _at(1, 18);
                        }
                        _setRemind(ms);
                      }),
                  ActionChip(
                      label: const Text('Tomorrow 9 AM'),
                      onPressed: () => _setRemind(_at(1, 9))),
                  ActionChip(
                      label: const Text('Next Monday'),
                      onPressed: () {
                        final w = DateTime.now().weekday;
                        _setRemind(_at(8 - w, 9));
                      }),
                ]),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(Icons.calendar_today_outlined,
                    color: due != null ? cs.primary : null),
                title: Text(due != null ? 'Due ${fmtDue(due)}' : 'Add due date',
                    style: TextStyle(color: due != null ? cs.primary : null)),
                trailing: due != null
                    ? IconButton(
                        tooltip: 'Clear due date',
                        icon: const Icon(Icons.close),
                        onPressed: () => _edit((c) {
                              c.due = null;
                              c.repeat = '';
                            }))
                    : null,
                onTap: () => _pickDue(t),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(Icons.repeat,
                    color: t.repeat.isNotEmpty ? cs.primary : null),
                title: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: repeatNames.containsKey(t.repeat) ? t.repeat : '',
                    items: [
                      for (final e in repeatNames.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => _edit((c) {
                      c.repeat = v ?? '';
                      if (c.repeat.isNotEmpty && c.due == null && c.remindAt == null) {
                        c.due = todayStr();
                      }
                      final d = c.due;
                      if (d != null) c.anchor = fromYmd(d).day;
                    }),
                  ),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.list),
                title: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: listValue,
                    items: [
                      const DropdownMenuItem(value: 'inbox', child: Text('Tasks')),
                      for (final l in store.lists)
                        DropdownMenuItem(
                            value: l.id,
                            child: Text(l.name, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => _edit((c) => c.listId = v ?? 'inbox'),
                  ),
                ),
              ),
            ]),
            _box(context, [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  controller: _note,
                  minLines: 4,
                  maxLines: 12,
                  decoration: const InputDecoration(
                      border: InputBorder.none, hintText: 'Add note'),
                  onChanged: (v) => _edit((c) => c.note = v),
                ),
              ),
            ]),
            if (t.doneCount > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'Completed ${t.doneCount} time${t.doneCount == 1 ? '' : 's'}'
                  '${t.lastDone != null ? ', last on ${fmtDue(ymd(DateTime.fromMillisecondsSinceEpoch(t.lastDone!)))}' : ''}.',
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          Expanded(
            child: Text(
              'Created ${fmtDue(ymd(DateTime.fromMillisecondsSinceEpoch(t.created)))}',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
          ),
          IconButton(
            tooltip: 'Delete task',
            icon: Icon(Icons.delete_outline, color: cs.error),
            onPressed: () => _delete(t),
          ),
        ]),
      ),
    ]);
  }
}
