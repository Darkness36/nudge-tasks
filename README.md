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

After the first install, the app updates itself: it checks for a new build on launch (and from the
sidebar's **⋮ → Check for updates**). On Windows it downloads and runs the installer silently and
reopens; on Android it downloads the new APK for you to tap Install.

Android updates only install over the old app when every build is signed with the same key, so add
two more secrets: `ANDROID_KEYSTORE_BASE64` (the base64 of your release keystore, alias `nudge`) and
`ANDROID_KEYSTORE_PASSWORD`. Keep a backup of that keystore; a lost key means uninstalling to update.

Windows SmartScreen may warn because the installer isn't code-signed: **More info → Run anyway**.

On first launch on Android, allow notifications. Sign in with the same email and password on both devices.

## Suggested tasks from Outlook and Teams (optional)

`supabase/functions/nudge-inbox` is a small endpoint that a scheduled scan can post
suggested tasks to. They appear in a **Suggested** view where you add or dismiss each one;
nothing lands in your real lists without your OK, and a dismissed suggestion never comes back.
The endpoint can only add suggestions. It can't read, change or delete your tasks.

1. **Edge Functions → Deploy a new function → Via Editor**, name it `nudge-inbox`, paste
   `supabase/functions/nudge-inbox/index.ts`, deploy.
2. Open the function's settings and turn **off** "Verify JWT with legacy secret" /
   "Enforce JWT verification" (the function checks its own token).
3. **Edge Functions → Secrets**: add `NUDGE_INBOX_TOKEN` (a long random string) and
   `NUDGE_USER_ID` (your id from **Authentication → Users**).

Test it:

```bash
curl -X POST https://<project>.supabase.co/functions/v1/nudge-inbox \
  -H "x-nudge-token: <NUDGE_INBOX_TOKEN>" -H "content-type: application/json" \
  -d '{"tasks":[{"title":"Test suggestion","sourceId":"test-1","source":"outlook"}]}'
```

## Annette (ticket co-pilot) link (optional)

Annette, the i-Nett ticket dashboard, reads and writes this same `items` table through the
Supabase connector in Claude. Tasks it creates go in a **Tickets** list with `source: "annette"`,
a `ticket` number and a link back to the ticket; Nudge shows the ticket number on the row and an
**Open in Annette** button in the details. Mention a ticket number (like `#39693`) in any Nudge
task and its title, notes and completion show up on that ticket in Annette. No setup is needed on
this side beyond running this build.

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
