"""Adjusts the Android and Windows folders that `flutter create` generates in CI:
app name, notification permissions and receivers, and Java desugaring
(required by flutter_local_notifications). Safe to run more than once."""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent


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
    manifest.write_text(x)
    print("patched AndroidManifest.xml")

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
        s += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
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
