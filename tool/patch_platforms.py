"""Adjusts the Android and Windows folders that `flutter create` generates in CI:
app name, notification permissions and receivers, and Java desugaring
(required by flutter_local_notifications). Safe to run more than once."""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent

MAIN_ACTIVITY = '''package __PACKAGE__

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Receives text from Android's Share menu and hands it to Flutter (lib/share_in.dart).
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var authChannel: MethodChannel? = null
    private var pending: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pending = extract(intent)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nudge/share")
        ch.setMethodCallHandler { call, result ->
            if (call.method == "takeSharedText") {
                result.success(pending)
                pending = null
            } else {
                result.notImplemented()
            }
        }
        channel = ch
        authChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nudge/auth")
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val data = intent.data
        if (intent.action == Intent.ACTION_VIEW && data != null && data.scheme == "com.darkness36.nudgetasks") {
            authChannel?.invokeMethod("oauth", data.toString())
            return
        }
        val text = extract(intent) ?: return
        val ch = channel
        if (ch != null) ch.invokeMethod("shared", text) else pending = text
    }

    private fun extract(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_SEND) return null
        if (intent.type?.startsWith("text/") != true) return null
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString() ?: return null
        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
        return if (!subject.isNullOrBlank() && !text.contains(subject)) subject + "\\n" + text else text
    }
}
'''


def fail(msg):
    print(f"patch_platforms: {msg}", file=sys.stderr)
    sys.exit(1)


# ---------- Android manifest ----------
manifest = root / "android/app/src/main/AndroidManifest.xml"
if manifest.exists():
    x = manifest.read_text()
    perms = (
        '    <uses-permission android:name="android.permission.INTERNET"/>\n'
        '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n'
        '    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n'
        '    <uses-permission android:name="android.permission.VIBRATE"/>\n'
        '    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" android:maxSdkVersion="32"/>\n'
        '    <uses-permission android:name="android.permission.USE_EXACT_ALARM"/>\n'
    )
    if "USE_EXACT_ALARM" not in x:
        x, n = re.subn(r"(<manifest[^>]*>)", lambda m: m.group(1) + "\n" + perms, x, count=1)
        if n != 1:
            fail("could not find <manifest> tag")
    receivers = (
        '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />\n'
        '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">\n'
        '            <intent-filter>\n'
        '                <action android:name="android.intent.action.BOOT_COMPLETED"/>\n'
        '                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>\n'
        '                <action android:name="android.intent.action.QUICKBOOT_POWERON" />\n'
        '                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>\n'
        '            </intent-filter>\n'
        '        </receiver>\n'
    )
    if "ScheduledNotificationReceiver" not in x:
        if "</application>" not in x:
            fail("could not find </application>")
        x = x.replace("</application>", receivers + "    </application>", 1)
    x = re.sub(r'android:label="[^"]*"', 'android:label="Nudge"', x, count=1)
    # url_launcher: let the app open https links (update download, Outlook/Teams links)
    view_https = (
        '        <intent>\n'
        '            <action android:name="android.intent.action.VIEW"/>\n'
        '            <data android:scheme="https"/>\n'
        '        </intent>\n'
    )
    if 'android:scheme="https"' not in x:
        if "<queries>" in x:
            x = x.replace("<queries>", "<queries>\n" + view_https, 1)
        else:
            x = x.replace("</manifest>", "    <queries>\n" + view_https + "    </queries>\n</manifest>", 1)
    # Share to Nudge: appear in Android's Share menu for text
    share_filter = (
        '            <intent-filter>\n'
        '                <action android:name="android.intent.action.SEND"/>\n'
        '                <category android:name="android.intent.category.DEFAULT"/>\n'
        '                <data android:mimeType="text/plain"/>\n'
        '            </intent-filter>\n'
    )
    auth_filter = (
        '            <intent-filter>\n'
        '                <action android:name="android.intent.action.VIEW"/>\n'
        '                <category android:name="android.intent.category.DEFAULT"/>\n'
        '                <category android:name="android.intent.category.BROWSABLE"/>\n'
        '                <data android:scheme="com.darkness36.nudgetasks" android:host="auth"/>\n'
        '            </intent-filter>\n'
    )
    if "com.darkness36.nudgetasks" not in x:
        if "</activity>" not in x:
            fail("could not find </activity>")
        x = x.replace("</activity>", auth_filter + "        </activity>", 1)
    if "android.intent.action.SEND" not in x:
        if "</activity>" not in x:
            fail("could not find </activity>")
        x = x.replace("</activity>", share_filter + "        </activity>", 1)
    # One Nudge window: a share opens the running app instead of a second copy
    x = re.sub(r'android:launchMode="[^"]*"', 'android:launchMode="singleTask"', x, count=1)
    manifest.write_text(x)
    print("patched AndroidManifest.xml")

# ---------- Android MainActivity (share channel) ----------
acts = list((root / "android/app/src/main").glob("kotlin/**/MainActivity.kt"))
if acts:
    act = acts[0]
    src = act.read_text()
    m = re.search(r"^package\s+([\w.]+)", src, re.M)
    if not m:
        fail("package line not found in MainActivity.kt")
    if "nudge/share" not in src:
        act.write_text(MAIN_ACTIVITY.replace("__PACKAGE__", m.group(1)))
        print(f"wrote {act.relative_to(root)}")

# ---------- Android Gradle ----------
kts = root / "android/app/build.gradle.kts"
groovy = root / "android/app/build.gradle"
if kts.exists():
    s = kts.read_text()
    if "isCoreLibraryDesugaringEnabled" not in s:
        if "compileOptions {" not in s:
            fail("compileOptions block not found in build.gradle.kts")
        s = s.replace("compileOptions {", "compileOptions {\n        isCoreLibraryDesugaringEnabled = true", 1)
        s = re.sub(r"ndkVersion\s*=\s*[^\n]+", 'ndkVersion = "27.0.12077973"', s, count=1)
        # flutter_secure_storage needs Android 6.0+
        s = re.sub(r"minSdk\s*=\s*[^\n]+", "minSdk = 23", s, count=1)
        s += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    # A fixed release signing key (from android/key.properties, written by CI)
    # so each new APK installs over the old one.
    if "keystoreProperties" not in s:
        if 'signingConfig = signingConfigs.getByName("debug")' not in s:
            fail("debug signingConfig line not found in build.gradle.kts")
        if "\nandroid {" not in s:
            fail("android block not found in build.gradle.kts")
        s = "import java.util.Properties\nimport java.io.FileInputStream\n\n" + s
        s = s.replace("\nandroid {", '''
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = (keystoreProperties["storeFile"] as String?)?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }''', 1)
        s = s.replace('signingConfig = signingConfigs.getByName("debug")',
                      'signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")', 1)
    kts.write_text(s)
    print("patched build.gradle.kts")
elif groovy.exists():
    s = groovy.read_text()
    if "coreLibraryDesugaringEnabled" not in s:
        if "compileOptions {" not in s:
            fail("compileOptions block not found in build.gradle")
        s = s.replace("compileOptions {", "compileOptions {\n        coreLibraryDesugaringEnabled true", 1)
        s = re.sub(r"ndkVersion\s*=?\s*[^\n]+", 'ndkVersion = "27.0.12077973"', s, count=1)
        s += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
    groovy.write_text(s)
    print("patched build.gradle")

# ---------- Windows ----------
cmake = root / "windows/CMakeLists.txt"
if cmake.exists():
    s = cmake.read_text()
    s = re.sub(r'set\(BINARY_NAME "[^"]*"\)', 'set(BINARY_NAME "Nudge")', s, count=1)
    cmake.write_text(s)
    print("patched windows/CMakeLists.txt")
main_cpp = root / "windows/runner/main.cpp"
if main_cpp.exists():
    s = main_cpp.read_text()
    s = s.replace('L"nudge_tasks"', 'L"Nudge"')
    main_cpp.write_text(s)
    print("patched windows/runner/main.cpp")
rc = root / "windows/runner/Runner.rc"
if rc.exists():
    s = rc.read_text(encoding="utf-8", errors="replace")
    s = s.replace('"nudge_tasks.exe"', '"Nudge.exe"').replace('"nudge_tasks"', '"Nudge"')
    rc.write_text(s, encoding="utf-8")
    print("patched windows/runner/Runner.rc")
