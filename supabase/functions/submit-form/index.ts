// submit-form: the only way public form data reaches the database.
// 1. Verifies the Cloudflare Turnstile token (spam protection)
// 2. Validates and inserts into `submissions` with the service role (anon has no insert access)
// 3. Emails the team inbox via Resend
//
// Secrets (set with `supabase secrets set ...`, never commit):
//   TURNSTILE_SECRET_KEY, RESEND_API_KEY, TEAM_INBOX, FROM_EMAIL (optional), ALLOWED_ORIGINS (optional, comma-separated)
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided automatically.

import { createClient } from "npm:@supabase/supabase-js@2";

const KINDS = ["contact", "partner_interest", "listing_submission"] as const;
type Kind = (typeof KINDS)[number];

const allowedOrigins = (Deno.env.get("ALLOWED_ORIGINS") ?? "*")
  .split(",")
  .map((s) => s.trim())
  .filter(Boolean);

function corsHeaders(origin: string | null): Record<string, string> {
  const allow = allowedOrigins.includes("*")
    ? "*"
    : origin && allowedOrigins.includes(origin)
      ? origin
      : allowedOrigins[0] ?? "";
  return {
    "Access-Control-Allow-Origin": allow,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    Vary: "Origin",
  };
}

function json(body: unknown, status: number, origin: string | null) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders(origin), "Content-Type": "application/json" },
  });
}

const clean = (v: unknown, max: number): string | null => {
  if (typeof v !== "string") return null;
  const s = v.trim();
  return s ? s.slice(0, max) : null;
};

const escapeHtml = (s: string) =>
  s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);

async function verifyTurnstile(token: string, ip: string | null): Promise<boolean> {
  const secret = Deno.env.get("TURNSTILE_SECRET_KEY");
  if (!secret) {
    console.error("TURNSTILE_SECRET_KEY not set");
    return false;
  }
  const form = new FormData();
  form.append("secret", secret);
  form.append("response", token);
  if (ip) form.append("remoteip", ip);
  const res = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
    method: "POST",
    body: form,
  });
  const data = await res.json();
  return data.success === true;
}

Deno.serve(async (req) => {
  const origin = req.headers.get("origin");
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders(origin) });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405, origin);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid JSON" }, 400, origin);
  }

  // Honeypot field: real users never fill it.
  if (typeof body.website === "string" && body.website.length > 0) {
    return json({ ok: true }, 200, origin);
  }

  const token = clean(body.turnstileToken, 2048);
  const ip = req.headers.get("cf-connecting-ip") ?? req.headers.get("x-forwarded-for")?.split(",")[0] ?? null;
  if (!token || !(await verifyTurnstile(token, ip))) {
    return json({ error: "Spam check failed. Please try again." }, 400, origin);
  }

  const kind = body.kind as Kind;
  if (!KINDS.includes(kind)) return json({ error: "Invalid form type" }, 400, origin);

  const row = {
    kind,
    name: clean(body.name, 200),
    email: clean(body.email, 320),
    phone: clean(body.phone, 50),
    org_name: clean(body.orgName, 200),
    message: clean(body.message, 5000),
    payload: typeof body.payload === "object" && body.payload !== null ? body.payload : {},
  };
  if (!row.message) return json({ error: "Message is required" }, 400, origin);
  if (row.email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(row.email)) {
    return json({ error: "Invalid email" }, 400, origin);
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  const { data, error } = await supabase.from("submissions").insert(row).select("id").single();
  if (error) {
    console.error("insert failed", error);
    return json({ error: "Could not save your message. Please try again." }, 500, origin);
  }

  // Email the team. A failed email should not fail the submission (it's already saved).
  const resendKey = Deno.env.get("RESEND_API_KEY");
  const teamInbox = Deno.env.get("TEAM_INBOX");
  if (resendKey && teamInbox) {
    const label = { contact: "Contact form", partner_interest: "Partner interest", listing_submission: "Listing submission" }[kind];
    const lines = [
      ["Name", row.name],
      ["Email", row.email],
      ["Phone", row.phone],
      ["Organization", row.org_name],
      ["Message", row.message],
    ].filter(([, v]) => v);
    const html = lines
      .map(([k, v]) => `<p><strong>${k}:</strong><br>${escapeHtml(String(v)).replace(/\n/g, "<br>")}</p>`)
      .join("");
    try {
      const res = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: { Authorization: `Bearer ${resendKey}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          from: Deno.env.get("FROM_EMAIL") ?? "Pipelines <onboarding@resend.dev>",
          to: teamInbox.split(",").map((s) => s.trim()),
          reply_to: row.email ?? undefined,
          subject: `[Pipelines] ${label}${row.name ? ` from ${row.name}` : ""}`,
          html: html + `<p style="color:#888">Submission ID: ${data.id}</p>`,
        }),
      });
      if (!res.ok) console.error("resend failed", res.status, await res.text());
    } catch (e) {
      console.error("resend error", e);
    }
  }

  return json({ ok: true }, 200, origin);
});
