// Native clients send no Origin. Browser clients use bearer tokens, never cookies.
const allowed = new Set(["https://abonman.vercel.app"]);
const development = /^http:\/\/(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/;

type Handler = (request: Request) => Promise<Response>;

export function withCors(handle: Handler): Handler {
  return async (request) => {
    const origin = request.headers.get("origin");
    if (origin === null) return handle(request);
    if (!allowed.has(origin) && !development.test(origin)) {
      return new Response(null, { status: 403, headers: { Vary: "Origin" } });
    }

    const headers = {
      "Access-Control-Allow-Origin": origin,
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      "Access-Control-Allow-Headers":
        "authorization, apikey, x-client-info, content-type, x-region, x-supabase-api-version",
      "Access-Control-Max-Age": "600",
      "Vary": "Origin",
    };
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers });
    }

    const response = await handle(request);
    for (const [key, value] of Object.entries(headers)) {
      response.headers.set(key, value);
    }
    return response;
  };
}
