import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Text shared into Nudge from another Android app (Messages, Slack, Chrome...)
/// through the system Share menu. MainActivity.kt hands it over on channel
/// "nudge/share" (patched in by tool/patch_platforms.py).
class ShareIn {
  static const _ch = MethodChannel('nudge/share');

  /// The latest shared text, waiting to be turned into a task.
  static final ValueNotifier<String?> text = ValueNotifier<String?>(null);

  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'shared' && call.arguments is String) {
        _set(call.arguments as String);
      }
      return null;
    });
    try {
      final t = await _ch.invokeMethod<String>('takeSharedText');
      if (t != null) _set(t);
    } catch (e) {
      debugPrint('share channel unavailable: $e');
    }
  }

  static void _set(String t) {
    final v = t.trim();
    if (v.isEmpty) return;
    text.value = null;
    text.value = v;
  }

  static void clear() => text.value = null;
}
