# Nudge

A simple to-do app for Windows and Android with lists, steps (subtasks), due dates,
repeating tasks and reminders that fire even when the app is closed. Tasks sync
between devices through your own free Supabase project.

## Features

- **Smart views:** My Day, Important, Planned (grouped by Overdue, Today, Tomorrow, Next 7 days, Later), All, Tasks
- **Your own lists**, plus search across everything
- **Steps, notes, due dates, reminders, repeats** (daily, weekdays, weekly, every 2 weeks, monthly, yearly)
- **Plain-English quick add:** `Pay rent on the 1st every month`, `Call dentist tomorrow at 10am`,
  `Take out trash every monday`, `Email Sam friday at 3:30pm !` (the `!` marks it important)
- **OS-level reminders:** Android alarms and Windows scheduled toasts, so they show with the app closed
- **Offline first:** edits save on the device right away and upload when you're back online; the newest edit wins

## One-time setup

### 1. Supabase (the sync server)

1. Create a free project at [supabase.com](https://supabase.com).
2. Open **SQL Editor → New query**, paste everything from [`supabase/schema.sql`](supabase/schema.sql) and click **Run**.
3. Optional but easier for personal use: **Authentication → Sign In / Providers → Email**, turn off
   **Confirm email**. Otherwise you'll need to click the link in the confirmation email once after signing up.
4. Copy your **Project URL** and **anon public key** from **Project Settings → API**.

### 2. GitHub secrets (so the builds can reach your Supabase)

In this repo: **Settings → Secrets and variables → Actions → New repository secret**

| Name | Value |
| --- | --- |
| `SUPABASE_URL` | `https://<your-project>.supabase.co` (no `/rest/v1/` at the end) |
| `SUPABASE_ANON_KEY` | the anon public key |

Then **Actions → Build apps → Run workflow** (or push any commit).

### 3. Install

Each successful build publishes a release named **Latest build** with:

- `Nudge-Setup.exe`: Windows installer (also offers "Start Nudge when I sign in")
- `Nudge-Windows-portable.zip`: no-install version
- `Nudge.apk`: Android app. Open the release page on your phone, download it, and allow
  "Install unknown apps" for your browser when Android asks.

Windows SmartScreen may warn because the installer isn't code-signed: **More info → Run anyway**.

On first launch on Android, allow notifications. Sign in with the same email and password on both devices.

## How it's built

- Flutter 3.32 (one codebase for Windows and Android)
- `supabase_flutter` for sign-in and realtime sync, one `items` table protected by row-level security
- `flutter_local_notifications` for reminders scheduled with the operating system
- `shared_preferences` for the on-device copy

The `android/` and `windows/` folders aren't kept in the repo. CI generates them with `flutter create`
and `tool/patch_platforms.py` adds the notification permissions, receivers and app name.

### Building locally (optional)

```bash
flutter create --project-name nudge_tasks --org com.darkness36 --platforms=android,windows .
rm -f test/widget_test.dart
python tool/patch_platforms.py
flutter run --dart-define=SUPABASE_URL=https://xxxx.supabase.co --dart-define=SUPABASE_ANON_KEY=xxxx
```
