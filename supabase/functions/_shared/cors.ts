// Native clients send no Origin. Browser clients use bearer tokens, never cookies.
const allowed = new Set(["https://abonman.vercel.app"]);
const development = /^http:\/\/(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/;

// Allow localhost dev servers unless explicitly disabled in production via
// ABONMAN_ALLOW_LOCALHOST_CORS=false. Catch permission errors when tests run
// without --allow-env.
function envAllowsLocalhost(): boolean {
  try {
    return Deno.env.get("ABONMAN_ALLOW_LOCALHOST_CORS")?.toLowerCase() !==
      "false";
  } catch {
    return true;
  }
}

type Handler = (request: Request) => Promise<Response>;

export type CorsOptions = {
  allowLocalhost?: boolean;
};

export function withCors(handle: Handler, options?: CorsOptions): Handler {
  return async (request) => {
    const origin = request.headers.get("origin");
    if (origin === null) return handle(request);
    const localhostAllowed = options?.allowLocalhost ?? envAllowsLocalhost();
    if (
      !allowed.has(origin) && !(localhostAllowed && development.test(origin))
    ) {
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
