import { createClient } from "@supabase/supabase-js";

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const anonKey = import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined;

if (!url || !anonKey) {
  throw new Error("Missing VITE_SUPABASE_URL or VITE_SUPABASE_ANON_KEY. Copy frontend/.env.example to frontend/.env.");
}

// The anon key is safe in the browser: row-level security decides what it can read.
export const supabase = createClient(url, anonKey, {
  auth: { persistSession: true, detectSessionInUrl: true },
});

// ---------- Typed helpers for the public pages ----------

export type JobFilters = {
  q?: string;
  type?: "job" | "apprenticeship" | "training";
  trade?: string;        // trade slug
  city?: string;
  fairChanceOnly?: boolean;
  freeTrainingOnly?: boolean;
  postedWithinDays?: number;
};

export async function fetchOpportunities(f: JobFilters = {}) {
  let query = supabase
    .from("public_opportunities")
    .select("*")
    .order("published_at", { ascending: false });

  if (f.q) query = query.textSearch("search", f.q, { type: "websearch", config: "english" });
  if (f.type) query = query.eq("type", f.type);
  if (f.trade) query = query.eq("trade_slug", f.trade);
  if (f.city) query = query.ilike("city", f.city);
  if (f.fairChanceOnly) query = query.eq("fair_chance", true);
  if (f.freeTrainingOnly) query = query.eq("cost", 0);
  if (f.postedWithinDays) {
    const since = new Date(Date.now() - f.postedWithinDays * 86_400_000).toISOString();
    query = query.gte("published_at", since);
  }

  const { data, error } = await query;
  if (error) throw error;
  return data;
}

export async function fetchOpportunity(id: string) {
  const { data, error } = await supabase.from("public_opportunities").select("*").eq("id", id).maybeSingle();
  if (error) throw error;
  return data;
}

export async function fetchTrades() {
  const { data, error } = await supabase.from("trades").select("slug, name").order("sort_order");
  if (error) throw error;
  return data;
}

export async function fetchResources(categorySlug?: string) {
  let query = supabase
    .from("resources")
    .select("*, category:resource_categories!inner(slug, name)")
    .order("name");
  if (categorySlug) query = query.eq("category.slug", categorySlug);
  const { data, error } = await query;
  if (error) throw error;
  return data;
}

export async function fetchResourceCategories() {
  const { data, error } = await supabase.from("resource_categories").select("slug, name").order("sort_order");
  if (error) throw error;
  return data;
}

export function logoUrl(path: string | null | undefined) {
  if (!path) return null;
  return supabase.storage.from("logos").getPublicUrl(path).data.publicUrl;
}

// ---------- Forms (go through the submit-form Edge Function, which checks Turnstile) ----------

export type SubmissionInput = {
  kind: "contact" | "partner_interest" | "listing_submission";
  name?: string;
  email?: string;
  phone?: string;
  orgName?: string;
  message: string;
  payload?: Record<string, unknown>;
  turnstileToken: string;
  website?: string; // honeypot: leave empty, hide the input with CSS
};

export async function submitForm(input: SubmissionInput) {
  const { data, error } = await supabase.functions.invoke("submit-form", { body: input });
  if (error) throw error;
  return data as { ok: true };
}

// ---------- Admin login (magic link; admins and partners only) ----------

export async function sendMagicLink(email: string) {
  const { error } = await supabase.auth.signInWithOtp({
    email,
    options: { shouldCreateUser: false, emailRedirectTo: `${window.location.origin}/admin` },
  });
  if (error) throw error;
}
