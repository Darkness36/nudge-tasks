int? _int(Object? v) => v is num ? v.toInt() : null;
String? _str(Object? v) => v is String ? v : null;

class Sub {
  Sub(this.id, this.t, this.d);
  final String id;
  String t;
  bool d;

  Map<String, dynamic> toJson() => {'id': id, 't': t, 'd': d};

  factory Sub.fromJson(Map<dynamic, dynamic> m) =>
      Sub('${m['id']}', _str(m['t']) ?? '', m['d'] == true);
}

class Task {
  Task({
    required this.id,
    this.title = '',
    this.listId = 'inbox',
    this.done = false,
    this.doneAt,
    this.star = false,
    this.due,
    this.remindAt,
    this.repeat = '',
    this.anchor,
    List<Sub>? subs,
    this.note = '',
    int? created,
    this.myDay,
    this.lastDone,
    this.doneCount = 0,
    this.updatedAt = 0,
    this.deleted = false,
    this.suggested = false,
    this.source,
    this.link,
    this.calEventId,
    this.calSig,
    this.ticket,
  })  : subs = subs ?? <Sub>[],
        created = created ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  String title;
  String listId;
  bool done;
  int? doneAt;
  bool star;

  /// Due date as yyyy-MM-dd in local time.
  String? due;

  /// Reminder time in milliseconds since epoch.
  int? remindAt;
  String repeat;
  int? anchor;
  List<Sub> subs;
  String note;
  final int created;

  /// yyyy-MM-dd of the day the task was added to My Day.
  String? myDay;
  int? lastDone;
  int doneCount;
  int updatedAt;
  bool deleted;

  /// Added by the Outlook/Teams scan; waits in Suggested until accepted.
  bool suggested;

  /// 'outlook' or 'teams' for scanned suggestions.
  String? source;

  /// https link back to the original email or chat.
  String? link;

  /// Outlook event mirroring this task ('gone' if you deleted it in Outlook).
  String? calEventId;

  /// What the Outlook event was last written from, to skip unchanged tasks.
  String? calSig;

  /// Ticket number when the task came from Annette, the i-Nett ticket co-pilot.
  String? ticket;

  Map<String, dynamic> toData() => {
        'title': title,
        'list': listId,
        'done': done,
        'doneAt': doneAt,
        'star': star,
        'due': due,
        'remindAt': remindAt,
        'repeat': repeat,
        'anchor': anchor,
        'subs': subs.map((s) => s.toJson()).toList(),
        'note': note,
        'created': created,
        'myDay': myDay,
        'lastDone': lastDone,
        'doneCount': doneCount,
        'suggested': suggested,
        'source': source,
        'link': link,
        'calEventId': calEventId,
        'calSig': calSig,
        'ticket': ticket,
      };

  Map<String, dynamic> toRow() => {
        'id': id,
        'kind': 'task',
        'data': toData(),
        'updated_at': updatedAt,
        'deleted': deleted,
      };

  factory Task.fromRow(Map<String, dynamic> r) {
    final raw = r['data'];
    final d = raw is Map ? raw : const <String, dynamic>{};
    final subsRaw = d['subs'];
    return Task(
      id: '${r['id']}',
      title: _str(d['title']) ?? '',
      listId: _str(d['list']) ?? 'inbox',
      done: d['done'] == true,
      doneAt: _int(d['doneAt']),
      star: d['star'] == true,
      due: _str(d['due']),
      remindAt: _int(d['remindAt']),
      repeat: _str(d['repeat']) ?? '',
      anchor: _int(d['anchor']),
      subs: subsRaw is List
          ? subsRaw.whereType<Map>().map(Sub.fromJson).toList()
          : <Sub>[],
      note: _str(d['note']) ?? '',
      created: _int(d['created']),
      myDay: _str(d['myDay']),
      lastDone: _int(d['lastDone']),
      doneCount: _int(d['doneCount']) ?? 0,
      updatedAt: _int(r['updated_at']) ?? 0,
      deleted: r['deleted'] == true,
      suggested: d['suggested'] == true,
      source: _str(d['source']),
      link: _str(d['link']),
      calEventId: _str(d['calEventId']),
      calSig: _str(d['calSig']),
      ticket: _str(d['ticket']),
    );
  }

  Task copy() => Task.fromRow(toRow());
}

class TaskList {
  TaskList({
    required this.id,
    required this.name,
    this.color = 0xFF0B5D63,
    int? created,
    this.updatedAt = 0,
    this.deleted = false,
  }) : created = created ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  String name;
  int color;
  final int created;
  int updatedAt;
  bool deleted;

  Map<String, dynamic> toRow() => {
        'id': id,
        'kind': 'list',
        'data': {'name': name, 'color': color, 'created': created},
        'updated_at': updatedAt,
        'deleted': deleted,
      };

  factory TaskList.fromRow(Map<String, dynamic> r) {
    final raw = r['data'];
    final d = raw is Map ? raw : const <String, dynamic>{};
    return TaskList(
      id: '${r['id']}',
      name: _str(d['name']) ?? 'List',
      color: _int(d['color']) ?? 0xFF0B5D63,
      created: _int(d['created']),
      updatedAt: _int(r['updated_at']) ?? 0,
      deleted: r['deleted'] == true,
    );
  }

  TaskList copy() => TaskList.fromRow(toRow());
}
