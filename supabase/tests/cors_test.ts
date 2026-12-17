import { withCors } from "../functions/_shared/cors.ts";

const origin = "https://abonman.vercel.app";
const request = (source?: string, method = "POST") =>
  new Request("https://example.invalid", {
    headers: source ? { origin: source } : {},
    method,
  });

Deno.test("Web preflight never reaches the account handler", async () => {
  const handle = withCors(() => {
    throw new Error("Unexpected account operation");
  });
  for (const source of [origin, "http://localhost:5678", "http://127.0.0.1"]) {
    const r = await handle(request(source, "OPTIONS"));
    if (
      r.status !== 204 ||
      r.headers.get("Access-Control-Allow-Origin") !== source ||
      !r.headers.get("Access-Control-Allow-Headers")?.includes("apikey")
    ) throw new Error("Missing preflight response");
  }
  for (
    const source of [origin + ".invalid", "null", "https://example.invalid"]
  ) {
    const r = await handle(request(source));
    if (r.status !== 403 || r.headers.has("Access-Control-Allow-Origin")) {
      throw new Error("Unexpected cross-origin access");
    }
  }
});

Deno.test("Localhost origins can be disabled for production CORS", async () => {
  const handle = withCors(
    () => Promise.resolve(Response.json({ ok: true })),
    { allowLocalhost: false },
  );
  for (const source of ["http://localhost:5678", "http://127.0.0.1"]) {
    const r = await handle(request(source, "OPTIONS"));
    if (r.status !== 403 || r.headers.has("Access-Control-Allow-Origin")) {
      throw new Error("Localhost origin should be blocked when disabled");
    }
  }
  const prod = await handle(request(origin, "OPTIONS"));
  if (
    prod.status !== 204 ||
    prod.headers.get("Access-Control-Allow-Origin") !== origin
  ) {
    throw new Error("Production origin must remain allowed");
  }
  const native = await handle(request(undefined, "POST"));
  if (native.status !== 200 || !(await native.json()).ok) {
    throw new Error("Native requests without Origin must remain allowed");
  }
});

Deno.test("Web and native requests preserve the original response", async () => {
  for (const status of [200, 401, 429]) {
    const handle = withCors(() =>
      Promise.resolve(Response.json({ ok: true }, {
        status,
        headers: { "Cache-Control": "no-store" },
      }))
    );
    for (const source of [origin, undefined]) {
      const r = await handle(request(source));
      if (
        r.status !== status || !(await r.json()).ok ||
        r.headers.get("Cache-Control") !== "no-store" ||
        r.headers.get("Access-Control-Allow-Origin") !== (source ?? null)
      ) throw new Error("Changed handler response");
    }
  }
});
