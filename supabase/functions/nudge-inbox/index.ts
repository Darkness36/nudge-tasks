// nudge-inbox: lets an outside job (the scheduled Claude scan of Outlook and Teams)
// drop SUGGESTED tasks into one person's Nudge. It can only add new suggestions:
// it never reads, edits or deletes existing tasks, and a suggestion you dismissed
// is never re-added for the same message.
//
// POST /functions/v1/nudge-inbox
// Header:  x-nudge-token: <NUDGE_INBOX_TOKEN>
// Body:    {"tasks":[{"title":"Send AVD report to Dana","sourceId":"<message id>",
//            "source":"outlook"|"teams","due":"2026-12-12","remindAt":1765558800000,
//            "note":"why this was flagged","link":"https://outlook.office.com/..."}]}
//
// Secrets (Supabase -> Edge Functions -> Secrets):
//   NUDGE_INBOX_TOKEN  long random string shared with the scanner
//   NUDGE_USER_ID      your user id from Authentication -> Users
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase automatically.
//
// Deploy with JWT verification OFF (this function checks its own token):
//   supabase functions deploy nudge-inbox --no-verify-jwt

import { createClient } from "npm:@supabase/supabase-js@2";

const TOKEN = Deno.env.get("NUDGE_INBOX_TOKEN") ?? "";
const USER_ID = Deno.env.get("NUDGE_USER_ID") ?? "";
const sb = createClient(
  Deno.env.get("SUPABASE_URL") ?? "",
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
  { auth: { persistSession: false } },
);

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const MAX_TASKS = 50;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length || a.length === 0) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

async function shortHash(s: string): Promise<string> {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return Array.from(new Uint8Array(d))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("")
    .slice(0, 24);
}

function str(v: unknown, max: number): string {
  return typeof v === "string" ? v.trim().slice(0, max) : "";
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  if (!TOKEN || TOKEN.length < 32 || !USER_ID) {
    return json({ error: "function is not configured" }, 500);
  }
  if (!safeEqual(req.headers.get("x-nudge-token") ?? "", TOKEN)) {
    return json({ error: "unauthorized" }, 401);
  }

  let body: { tasks?: unknown };
  try {
    body = await req.json();
  } catch {
    return json({ error: "body must be JSON" }, 400);
  }
  if (!Array.isArray(body?.tasks)) {
    return json({ error: 'expected {"tasks":[...]}' }, 400);
  }

  const input = body.tasks.slice(0, MAX_TASKS) as Record<string, unknown>[];
  const now = Date.now();
  const rows = [];
  for (const t of input) {
    const title = str(t?.title, 300);
    const sourceId = str(t?.sourceId, 500);
    if (!title || !sourceId) continue;
    const dueRaw = str(t.due, 10);
    const due = DATE.test(dueRaw) ? dueRaw : null;
    const r = Number(t.remindAt);
    const remindAt = Number.isFinite(r) && r > now ? Math.round(r) : null;
    const source = t.source === "teams" ? "teams" : "outlook";
    const linkRaw = str(t.link, 2000);
    const link = linkRaw.startsWith("https://") ? linkRaw : null;
    rows.push({
      id: "sg_" + (await shortHash(USER_ID + "|" + sourceId)),
      user_id: USER_ID,
      kind: "task",
      updated_at: now,
      deleted: false,
      data: {
        title,
        list: "inbox",
        done: false,
        star: false,
        due,
        remindAt,
        repeat: "",
        subs: [],
        note: str(t.note, 2000),
        created: now,
        doneCount: 0,
        suggested: true,
        source,
        link,
      },
    });
  }

  if (rows.length === 0) return json({ added: 0, skipped: input.length });

  // ignoreDuplicates: a message already suggested (or dismissed) is left alone.
  const { data, error } = await sb
    .from("items")
    .upsert(rows, { onConflict: "id", ignoreDuplicates: true })
    .select("id");
  if (error) return json({ error: error.message }, 500);
  const added = data?.length ?? 0;
  return json({ added, skipped: input.length - added });
});
