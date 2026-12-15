import { createClient } from "npm:@supabase/supabase-js@2.120.0";
import { withCors } from "./cors.ts";

export const serve = (handler: (request: Request) => Promise<Response>) =>
  Deno.serve(withCors(handler));

const options = {
  auth: {
    persistSession: false,
    autoRefreshToken: false,
    detectSessionInUrl: false,
  },
};
const url = Deno.env.get("SUPABASE_URL")!;
export const admin = createClient(
  url,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  options,
);
export const clientForRequest = () =>
  createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, options);
export const replyError = (error: string, status = 400) =>
  Response.json({ error }, {
    status,
    headers: { "Cache-Control": "no-store" },
  });
export const unavailable = () =>
  replyError("İşlem tamamlanamadı. Daha sonra tekrar dene.", 503);
export const invalid = () =>
  replyError("Kullanıcı adı, e-posta veya şifre hatalı.", 400);

export async function limited(key: string, limit: number) {
  const { data, error } = await admin.rpc("rpc_mobile_auth_limit", {
    p_key: key,
    p_limit: limit,
  });
  if (error) return unavailable();
  return data === true
    ? null
    : replyError("Çok fazla deneme yaptın. Biraz bekleyip tekrar dene.", 429);
}

export async function guard(request: Request, action: string) {
  if (request.method !== "POST") return replyError("Geçersiz istek.", 405);
  if (Number(request.headers.get("content-length")) > 4096) {
    return replyError("Geçersiz istek.", 413);
  }
  const source = request.headers.get("cf-connecting-ip") ||
    request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() || "unknown";
  return limited(action + ":" + source, action === "register" ? 30 : 120);
}
