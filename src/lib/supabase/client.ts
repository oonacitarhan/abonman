import { createBrowserClient } from "@supabase/ssr";

// TODO(phase-2): wire strict Database generic once supabase-backend lands database.types.ts
// import type { Database } from "./database.types";

export function createClient() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;

  if (!url || !anonKey) {
    throw new Error(
      "Supabase ortam değişkenleri eksik: NEXT_PUBLIC_SUPABASE_URL ve NEXT_PUBLIC_SUPABASE_ANON_KEY tanımlanmalıdır."
    );
  }

  return createBrowserClient(url, anonKey);
}
