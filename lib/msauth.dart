import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';

// Entra app registration (filled in at build time from GitHub secrets).
const msClientId = String.fromEnvironment('MS_CLIENT_ID');
const msTenantId = String.fromEnvironment('MS_TENANT_ID');

const _scopes =
    'offline_access User.Read Calendars.ReadWrite MailboxSettings.Read';
const _androidRedirect = 'com.darkness36.nudgetasks://auth';

/// Microsoft sign-in (authorization code + PKCE, no client secret) and a small
/// Microsoft Graph client. Windows gets the code back on a localhost port;
/// Android through the com.darkness36.nudgetasks://auth link (MainActivity.kt).
class MsAuth {
  static const _vault = FlutterSecureStorage();
  static const _ch = MethodChannel('nudge/auth');

  /// The signed-in Microsoft account's email, or null.
  static final ValueNotifier<String?> account = ValueNotifier<String?>(null);

  /// True when the saved sign-in stopped working and needs a fresh sign-in.
  static final ValueNotifier<bool> needsReconnect = ValueNotifier<bool>(false);

  static String? _access;
  static DateTime _expires = DateTime(2000);
  static Completer<String>? _androidReturn;
  static Future<String?>? _refreshing;

  static bool get configured => msClientId.isNotEmpty && msTenantId.isNotEmpty;
  static String get _authBase =>
      'https://login.microsoftonline.com/$msTenantId/oauth2/v2.0';

  static Future<void> init() async {
    if (!configured) return;
    if (Platform.isAndroid) {
      _ch.setMethodCallHandler((call) async {
        if (call.method == 'oauth' && call.arguments is String) {
          final c = _androidReturn;
          if (c != null && !c.isCompleted) c.complete(call.arguments as String);
        }
        return null;
      });
    }
    try {
      account.value = await _vault.read(key: 'ms_account');
    } catch (e) {
      debugPrint('secure storage unavailable: $e');
    }
  }

  static String _random(int n) {
    const cs =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = Random.secure();
    return List.generate(n, (_) => cs[r.nextInt(cs.length)]).join();
  }

  /// Opens the Microsoft sign-in page in the browser. Returns an error
  /// message, or null when signed in.
  static Future<String?> signIn() async {
    if (!configured) return 'Microsoft sign-in isn\'t set up in this build.';
    final verifier = _random(64);
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    final state = _random(24);

    HttpServer? server;
    final String redirect;
    if (Platform.isWindows) {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      redirect = 'http://localhost:${server.port}';
    } else if (Platform.isAndroid) {
      redirect = _androidRedirect;
    } else {
      return 'Microsoft sign-in isn\'t supported on this device.';
    }

    final url = Uri.parse('$_authBase/authorize').replace(queryParameters: {
      'client_id': msClientId,
      'response_type': 'code',
      'redirect_uri': redirect,
      'response_mode': 'query',
      'scope': _scopes,
      'state': state,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'prompt': 'select_account',
    });

    try {
      final Uri back;
      if (server != null) {
        final incoming = server.firstWhere((r) =>
            r.uri.queryParameters.containsKey('code') ||
            r.uri.queryParameters.containsKey('error'));
        if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
          return 'Could not open the browser.';
        }
        final req = await incoming.timeout(const Duration(minutes: 5));
        back = req.uri;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.html
          ..write('<html><body style="font-family:Segoe UI,sans-serif;padding:48px">'
              '<h2>Nudge is connected</h2><p>You can close this tab and go back to the app.</p>'
              '</body></html>');
        await req.response.close();
      } else {
        final c = Completer<String>();
        _androidReturn = c;
        if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
          return 'Could not open the browser.';
        }
        back = Uri.parse(await c.future.timeout(const Duration(minutes: 5)));
      }

      final q = back.queryParameters;
      if (q['state'] != state) return 'Sign-in was interrupted. Try again.';
      final err = q['error'];
      if (err != null) return q['error_description'] ?? err;
      final code = q['code'];
      if (code == null) return 'No sign-in code came back.';

      final tok = await _token({
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': redirect,
        'code_verifier': verifier,
      });
      if (tok == null) return 'Microsoft refused the sign-in.';

      final me = await get(r'/me?$select=mail,userPrincipalName');
      final email =
          (me?['mail'] ?? me?['userPrincipalName'])?.toString() ?? 'Microsoft account';
      account.value = email;
      needsReconnect.value = false;
      await _vault.write(key: 'ms_account', value: email);
      return null;
    } on TimeoutException {
      return 'Sign-in timed out.';
    } catch (e) {
      return 'Sign-in failed: $e';
    } finally {
      await server?.close(force: true);
      _androidReturn = null;
    }
  }

  static Future<void> signOut() async {
    _access = null;
    account.value = null;
    needsReconnect.value = false;
    try {
      await _vault.delete(key: 'ms_refresh');
      await _vault.delete(key: 'ms_account');
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> _token(Map<String, String> form) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(Uri.parse('$_authBase/token'));
      req.headers.contentType =
          ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      req.write(Uri(queryParameters: {
        'client_id': msClientId,
        'scope': _scopes,
        ...form,
      }).query);
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await res.transform(utf8.decoder).join();
      final j = jsonDecode(body) as Map<String, dynamic>;
      final at = j['access_token'];
      if (res.statusCode != 200 || at is! String) {
        debugPrint('token error: ${j['error']} ${j['error_description']}');
        if (j['error'] == 'invalid_grant') needsReconnect.value = true;
        return null;
      }
      _access = at;
      final secs = (j['expires_in'] as num?)?.toInt() ?? 3600;
      _expires = DateTime.now().add(Duration(seconds: secs - 120));
      final rt = j['refresh_token'];
      if (rt is String) await _vault.write(key: 'ms_refresh', value: rt);
      return j;
    } catch (e) {
      debugPrint('token request failed: $e');
      return null;
    } finally {
      client.close();
    }
  }

  /// A valid access token, refreshed when needed. Null when signed out.
  static Future<String?> accessToken() async {
    final a = _access;
    if (a != null && DateTime.now().isBefore(_expires)) return a;
    if (account.value == null) return null;
    return _refreshing ??= () async {
      try {
        final rt = await _vault.read(key: 'ms_refresh');
        if (rt == null) {
          needsReconnect.value = true;
          return null;
        }
        final j = await _token({'grant_type': 'refresh_token', 'refresh_token': rt});
        return j == null ? null : _access;
      } catch (_) {
        return null;
      } finally {
        _refreshing = null;
      }
    }();
  }

  /// Calls Microsoft Graph v1.0. Returns (HTTP status, JSON body); status 0
  /// means no network and 401 also covers "not signed in".
  static Future<(int, Map<String, dynamic>?)> call(String method, String path,
      {Object? body, Map<String, String>? headers}) async {
    final t = await accessToken();
    if (t == null) return (401, null);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.openUrl(
          method, Uri.parse('https://graph.microsoft.com/v1.0$path'));
      req.headers.set('Authorization', 'Bearer $t');
      headers?.forEach((k, v) => req.headers.set(k, v));
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await res.transform(utf8.decoder).join();
      Map<String, dynamic>? j;
      if (text.isNotEmpty) {
        try {
          final d = jsonDecode(text);
          if (d is Map<String, dynamic>) j = d;
        } catch (_) {}
      }
      if (res.statusCode == 401) _access = null;
      return (res.statusCode, j);
    } catch (e) {
      debugPrint('graph $method failed: $e');
      return (0, null);
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>?> get(String path,
      {Map<String, String>? headers}) async {
    final r = await call('GET', path, headers: headers);
    return r.$1 == 200 ? r.$2 : null;
  }
}
