import 'package:flutter/material.dart';

import '../logic.dart';
import '../store.dart';

/// Bottom sheet shown when text is shared into Nudge. The title is pre-filled
/// from the shared text and read by the quick-add parser ("tomorrow at 10am"),
/// and the full original text can be kept as the task's note.
Future<void> showShareSheet(BuildContext context, Store store, String shared) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _ShareSheet(store: store, shared: shared),
  );
}

class _ShareSheet extends StatefulWidget {
  const _ShareSheet({required this.store, required this.shared});

  final Store store;
  final String shared;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  late final TextEditingController _c;
  late bool _keepNote;
  String _list = 'inbox';
  bool _myDay = false;
  late Parsed _p;

  @override
  void initState() {
    super.initState();
    final oneLine = widget.shared.replaceAll(RegExp(r'\s+'), ' ').trim();
    final title = oneLine.length > 200 ? '${oneLine.substring(0, 200)}…' : oneLine;
    _c = TextEditingController(text: title);
    _keepNote = oneLine.length > 60 || widget.shared.contains('\n');
    _p = parseQuick(title);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _add() {
    final v = _c.text.trim();
    if (v.isEmpty) return;
    final p = parseQuick(v);
    final view = _myDay
        ? 'myday'
        : _list == 'inbox'
            ? 'inbox'
            : 'list:$_list';
    final messenger = ScaffoldMessenger.of(context);
    widget.store.addTask(p, view,
        listId: _list, note: _keepNote ? widget.shared.trim() : '');
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(
        content: Text('Added to ${widget.store.listName(_list)}')));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final chips = <Widget>[];
    Widget chip(IconData i, String s) => Chip(
          avatar: Icon(i, size: 16),
          label: Text(s),
          visualDensity: VisualDensity.compact,
        );
    final due = _p.due;
    final r = _p.remindAt;
    if (due != null && r == null) {
      chips.add(chip(Icons.calendar_today_outlined, fmtDue(due)));
    }
    if (r != null) chips.add(chip(Icons.notifications_none, fmtWhen(r)));
    if (_p.repeat.isNotEmpty) {
      chips.add(chip(Icons.repeat, repeatNames[_p.repeat] ?? ''));
    }
    final ids = {'inbox', ...widget.store.lists.map((l) => l.id)};
    if (!ids.contains(_list)) _list = 'inbox';

    return Padding(
      padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 8,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(Icons.add_task, color: cs.primary),
            const SizedBox(width: 8),
            Text('Add to Nudge',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            autofocus: true,
            minLines: 1,
            maxLines: 4,
            maxLength: 300,
            textInputAction: TextInputAction.done,
            onChanged: (v) => setState(() => _p = parseQuick(v)),
            onSubmitted: (_) => _add(),
            decoration: const InputDecoration(
              labelText: 'Task',
              helperText: 'Edit it down, and add "tomorrow at 10am" etc. if you like',
              border: OutlineInputBorder(),
            ),
          ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 4, children: chips),
          ],
          const SizedBox(height: 8),
          Row(children: [
            const Icon(Icons.list),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                value: _list,
                items: [
                  const DropdownMenuItem(value: 'inbox', child: Text('Tasks')),
                  for (final l in widget.store.lists)
                    DropdownMenuItem(
                        value: l.id,
                        child: Text(l.name, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _list = v ?? 'inbox'),
              ),
            ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.wb_sunny_outlined),
            title: const Text('Add to My Day'),
            value: _myDay,
            onChanged: (v) => setState(() => _myDay = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.notes),
            title: const Text('Keep the full message as a note'),
            value: _keepNote,
            onChanged: (v) => setState(() => _keepNote = v),
          ),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel')),
            const SizedBox(width: 8),
            FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: const Text('Add task')),
          ]),
        ],
      ),
    );
  }
}
