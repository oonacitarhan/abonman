import { createClient } from "npm:@supabase/supabase-js@2.120.0";
import { withCors } from "./cors.ts";

export const MAX_BODY_BYTES = 4096;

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

export function clientIp(request: Request): string {
  return request.headers.get("cf-connecting-ip")?.trim() ||
    request.headers.get("x-real-ip")?.trim() ||
    request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ||
    "unknown";
}

export async function readJsonBody(
  request: Request,
  maxBytes = MAX_BODY_BYTES,
): Promise<
  { ok: true; data: Record<string, unknown> | null } | {
    ok: false;
    response: Response;
  }
> {
  const declared = request.headers.get("content-length");
  if (declared !== null && Number(declared) > maxBytes) {
    return { ok: false, response: replyError("Geçersiz istek.", 413) };
  }
  if (!request.body) {
    return { ok: true, data: null };
  }

  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;

  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel().catch(() => {});
        return { ok: false, response: replyError("Geçersiz istek.", 413) };
      }
      chunks.push(value);
    }
  } catch {
    return { ok: false, response: replyError("Geçersiz istek.", 400) };
  }

  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }

  try {
    const text = new TextDecoder().decode(bytes);
    const parsed = text ? JSON.parse(text) : null;
    if (parsed !== null && typeof parsed === "object" && !Array.isArray(parsed)) {
      return { ok: true, data: parsed as Record<string, unknown> };
    }
    return { ok: true, data: null };
  } catch {
    return { ok: true, data: null };
  }
}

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
  if (Number(request.headers.get("content-length")) > MAX_BODY_BYTES) {
    return replyError("Geçersiz istek.", 413);
  }
  return limited(
    action + ":" + clientIp(request),
    action === "register" ? 30 : 120,
  );
}
