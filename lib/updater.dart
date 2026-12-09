import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Build number baked in by CI (--dart-define=NUDGE_BUILD=<run number>).
/// 0 means a local build, which never offers updates.
const currentBuild = int.fromEnvironment('NUDGE_BUILD');
String get currentVersion => currentBuild == 0 ? 'dev' : '1.0.$currentBuild';

const _base =
    'https://github.com/Darkness36/nudge-tasks/releases/download/latest';

class UpdateInfo {
  UpdateInfo(this.build, this.version, this.notes);
  final int build;
  final String version;
  final String notes;
}

/// Checks the GitHub "latest" release and installs newer builds.
/// Windows: downloads the installer and runs it silently, then relaunches.
/// Android: opens the APK download; Android's installer takes it from there.
class Updater {
  static final ValueNotifier<UpdateInfo?> available =
      ValueNotifier<UpdateInfo?>(null);
  static final ValueNotifier<double?> progress = ValueNotifier<double?>(null);

  static bool get supported =>
      currentBuild > 0 && (Platform.isWindows || Platform.isAndroid);

  /// Returns the newer build, or null when up to date or unreachable.
  static Future<UpdateInfo?> check() async {
    if (!supported) return null;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse(
          '$_base/version.json?t=${DateTime.now().millisecondsSinceEpoch}'));
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final j = jsonDecode(body) as Map<String, dynamic>;
      final b = (j['build'] as num?)?.toInt() ?? 0;
      final info = b > currentBuild
          ? UpdateInfo(b, (j['version'] as String?) ?? '1.0.$b',
              (j['notes'] as String?) ?? '')
          : null;
      available.value = info;
      return info;
    } catch (e) {
      debugPrint('update check failed: $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Starts the update. Returns an error message, or null when it started.
  static Future<String?> install(UpdateInfo info) async {
    if (Platform.isAndroid) {
      final ok = await launchUrl(Uri.parse('$_base/Nudge.apk'),
          mode: LaunchMode.externalApplication);
      return ok ? null : 'Could not open the download.';
    }
    if (!Platform.isWindows) return 'Updates aren\'t supported here.';

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    final file = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}Nudge-Setup-${info.build}.exe');
    try {
      progress.value = 0;
      final req = await client.getUrl(Uri.parse('$_base/Nudge-Setup.exe'));
      final res = await req.close();
      if (res.statusCode != 200) {
        return 'Download failed (HTTP ${res.statusCode}).';
      }
      final total = res.contentLength;
      var got = 0;
      final sink = file.openWrite();
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) progress.value = got / total;
      }
      await sink.close();
      // Let the on-device copy of tasks finish saving before the app closes.
      await Future<void>.delayed(const Duration(seconds: 1));
      await Process.start(
        file.path,
        ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    } catch (e) {
      return 'Update failed: $e';
    } finally {
      progress.value = null;
      client.close(force: true);
    }
  }

  static Future<bool> openLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') return false;
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
