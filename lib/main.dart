import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'msauth.dart';
import 'notify.dart';
import 'share_in.dart';
import 'ui/auth.dart';
import 'ui/home.dart';

// Filled in at build time: --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseUrl.isEmpty || supabaseKey.isEmpty) {
    runApp(const _MissingConfig());
    return;
  }
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  try {
    await Notifier.init();
  } catch (e) {
    debugPrint('notifications unavailable: $e');
  }
  await ShareIn.init();
  await MsAuth.init();
  runApp(const NudgeApp());
}

ThemeData nudgeTheme(Brightness b) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0B5D63), brightness: b),
    );

class NudgeApp extends StatelessWidget {
  const NudgeApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Nudge',
        debugShowCheckedModeBanner: false,
        theme: nudgeTheme(Brightness.light),
        darkTheme: nudgeTheme(Brightness.dark),
        home: const AuthGate(),
      );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = Supabase.instance.client.auth;
    return StreamBuilder<AuthState>(
      stream: auth.onAuthStateChange,
      builder: (context, _) {
        final user = auth.currentUser;
        if (user == null) return const AuthScreen();
        return HomeShell(key: ValueKey(user.id), uid: user.id);
      },
    );
  }
}

class _MissingConfig extends StatelessWidget {
  const _MissingConfig();

  @override
  Widget build(BuildContext context) => MaterialApp(
        theme: nudgeTheme(Brightness.light),
        home: const Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'This build has no sync server set.\n\n'
                'Add SUPABASE_URL and SUPABASE_ANON_KEY as GitHub secrets '
                'and run the build again.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}
