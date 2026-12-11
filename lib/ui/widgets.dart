import 'package:flutter/material.dart';

import '../logic.dart';
import '../models.dart';
import '../store.dart';

class TaskTile extends StatelessWidget {
  const TaskTile({
    super.key,
    required this.task,
    required this.store,
    required this.showList,
    required this.selected,
    required this.onOpen,
    required this.onToggle,
    required this.onStar,
    this.onAccept,
    this.onDismiss,
  });

  final Task task;
  final Store store;
  final bool showList;
  final bool selected;
  final VoidCallback onOpen;
  final VoidCallback onToggle;
  final VoidCallback onStar;
  final VoidCallback? onAccept;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mute = cs.onSurfaceVariant;
    final td = todayStr();
    final t = task;

    Widget meta(IconData i, String s, [Color? c]) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(i, size: 14, color: c ?? mute),
            const SizedBox(width: 3),
            Text(s,
                style: TextStyle(
                    fontSize: 12,
                    color: c ?? mute,
                    fontWeight: c == null ? null : FontWeight.w600)),
          ],
        );

    final parts = <Widget>[];
    final src = t.source;
    if (t.suggested && src != null) {
      parts.add(meta(src == 'teams' ? Icons.forum_outlined : Icons.mail_outline,
          src == 'teams' ? 'From Teams' : 'From Outlook'));
    }
    final tk = t.ticket;
    if (tk != null) parts.add(meta(Icons.confirmation_number_outlined, '#$tk'));
    if (showList && !t.suggested) parts.add(meta(Icons.list, store.listName(t.listId)));
    final due = t.due;
    if (due != null) {
      final c = !t.done && due.compareTo(td) < 0
          ? cs.error
          : due == td
              ? cs.primary
              : null;
      parts.add(meta(Icons.calendar_today_outlined, fmtDue(due), c));
    }
    final r = t.remindAt;
    if (r != null && !t.done) {
      parts.add(meta(Icons.notifications_none, fmtWhen(r),
          r < DateTime.now().millisecondsSinceEpoch ? cs.error : null));
    }
    if (t.repeat.isNotEmpty) {
      parts.add(meta(Icons.repeat, repeatNames[t.repeat] ?? ''));
    }
    if (t.subs.isNotEmpty) {
      parts.add(meta(Icons.checklist,
          '${t.subs.where((s) => s.d).length} of ${t.subs.length}'));
    }
    if (t.note.isNotEmpty) parts.add(meta(Icons.notes, 'Note'));

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      elevation: 0,
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: selected ? cs.primary : cs.outlineVariant,
            width: selected ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              IconButton(
                tooltip: t.done ? 'Mark not done' : 'Complete',
                onPressed: onToggle,
                icon: Icon(
                    t.done ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: cs.primary),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.title,
                        style: TextStyle(
                          fontSize: 15,
                          decoration:
                              t.done ? TextDecoration.lineThrough : null,
                          color: t.done ? mute : null,
                        ),
                      ),
                      if (parts.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Wrap(spacing: 12, runSpacing: 2, children: parts),
                      ],
                    ],
                  ),
                ),
              ),
              if (t.suggested && onAccept != null && onDismiss != null) ...[
                IconButton(
                  tooltip: 'Dismiss',
                  onPressed: onDismiss,
                  icon: Icon(Icons.close, color: mute),
                ),
                IconButton(
                  tooltip: 'Add to my tasks',
                  onPressed: onAccept,
                  icon: Icon(Icons.add_task, color: cs.primary),
                ),
              ] else
                IconButton(
                  tooltip: 'Important',
                  onPressed: onStar,
                  icon: Icon(t.star ? Icons.star : Icons.star_border,
                      color: t.star ? const Color(0xFFC88A12) : mute),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class QuickAdd extends StatefulWidget {
  const QuickAdd({super.key, required this.onAdd});

  final void Function(Parsed p) onAdd;

  @override
  State<QuickAdd> createState() => _QuickAddState();
}

class _QuickAddState extends State<QuickAdd> {
  final _c = TextEditingController();
  final _focus = FocusNode();
  Parsed? _p;

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String v) =>
      setState(() => _p = v.trim().isEmpty ? null : parseQuick(v));

  void _submit() {
    final v = _c.text.trim();
    if (v.isEmpty) return;
    widget.onAdd(parseQuick(v));
    _c.clear();
    setState(() => _p = null);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = _p;
    final chips = <Widget>[];
    if (p != null) {
      Widget chip(IconData i, String s) => Chip(
            avatar: Icon(i, size: 16),
            label: Text(s),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          );
      final due = p.due;
      final r = p.remindAt;
      if (due != null && r == null) {
        chips.add(chip(Icons.calendar_today_outlined, fmtDue(due)));
      }
      if (r != null) chips.add(chip(Icons.notifications_none, fmtWhen(r)));
      if (p.repeat.isNotEmpty) {
        chips.add(chip(Icons.repeat, repeatNames[p.repeat] ?? ''));
      }
      if (p.star) chips.add(chip(Icons.star, 'Important'));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _c,
            focusNode: _focus,
            onChanged: _changed,
            onSubmitted: (_) => _submit(),
            textInputAction: TextInputAction.done,
            maxLength: 300,
            decoration: InputDecoration(
              hintText: 'Add a task',
              counterText: '',
              prefixIcon: Icon(Icons.add, color: cs.primary),
              suffixIcon: IconButton(
                  tooltip: 'Add task',
                  icon: Icon(Icons.send, color: cs.primary),
                  onPressed: _submit),
              filled: true,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: cs.primary)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: cs.primary)),
            ),
          ),
          const SizedBox(height: 6),
          if (chips.isNotEmpty)
            Wrap(spacing: 6, runSpacing: 4, children: chips)
          else
            Text(
              'Try: "Pay rent on the 1st every month" · "Call dentist tomorrow at 10am"',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

Future<String?> askText(BuildContext context,
    {required String title, String initial = '', String action = 'Save'}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        maxLength: 60,
        onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.of(ctx).pop(c.text.trim()),
            child: Text(action)),
      ],
    ),
  );
}

Future<bool> confirm(BuildContext context,
    {required String title, required String body, String action = 'Delete'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return r ?? false;
}
