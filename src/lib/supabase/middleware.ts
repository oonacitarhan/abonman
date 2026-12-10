import { createServerClient, type CookieOptions } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";

type CookieToSet = {
  name: string;
  value: string;
  options: CookieOptions;
};

// TODO(phase-2): wire strict Database generic once supabase-backend lands database.types.ts
// import type { Database } from "./database.types";

const PUBLIC_EXACT_ROUTES = new Set([
  "/",
  "/giris",
  "/kayit",
  "/manifest.webmanifest",
  "/sw.js",
  "/favicon.ico",
  "/robots.txt",
  "/sitemap.xml",
]);

const PUBLIC_PREFIX_ROUTES = [
  "/giris/",
  "/kayit/",
  "/davet/",
  "/auth/",
  "/api/og/",
  "/icons/",
];

function isPublicPath(pathname: string): boolean {
  if (PUBLIC_EXACT_ROUTES.has(pathname)) return true;
  if (PUBLIC_PREFIX_ROUTES.some((prefix) => pathname.startsWith(prefix))) {
    return true;
  }
  // Allow Next.js dynamic OpenGraph image routes (e.g. /mac/[id]/opengraph-image)
  if (
    pathname.endsWith("/opengraph-image") ||
    pathname.includes("/opengraph-image") ||
    pathname.endsWith("/twitter-image")
  ) {
    return true;
  }
  return false;
}

export async function updateSession(request: NextRequest) {
  let supabaseResponse = NextResponse.next({
    request,
  });

  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;

  // Gracefully pass through when env vars are not yet configured
  if (!url || !anonKey) {
    return supabaseResponse;
  }

  const supabase = createServerClient(url, anonKey, {
    cookies: {
      getAll() {
        return request.cookies.getAll();
      },
      setAll(cookiesToSet: CookieToSet[]) {
        cookiesToSet.forEach(({ name, value }) =>
          request.cookies.set(name, value)
        );
        supabaseResponse = NextResponse.next({
          request,
        });
        cookiesToSet.forEach(({ name, value, options }) =>
          supabaseResponse.cookies.set(name, value, options)
        );
      },
    },
  });

  // Always call getUser() so expired access tokens refresh reliably
  const {
    data: { user },
  } = await supabase.auth.getUser();

  const { pathname, search } = request.nextUrl;

  if (!user && !isPublicPath(pathname)) {
    const loginUrl = request.nextUrl.clone();
    loginUrl.pathname = "/giris";
    const nextTarget = `${pathname}${search}`;
    if (nextTarget && nextTarget !== "/") {
      loginUrl.searchParams.set("next", nextTarget);
    }
    return NextResponse.redirect(loginUrl);
  }

  return supabaseResponse;
}
