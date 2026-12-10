"use client";

import * as React from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { BarChart3, CalendarDays, Shield, User, Users } from "lucide-react";
import { cn, getInitials } from "@/lib/utils";
import { ThemeToggle } from "@/components/ui/ThemeToggle";

export interface NavItem {
  href: string;
  label: string;
  icon: React.ComponentType<{ className?: string; "aria-hidden"?: boolean }>;
  matchPaths: string[];
}

export const PRIMARY_NAV_ITEMS: readonly NavItem[] = [
  {
    href: "/",
    label: "Maçlar",
    icon: CalendarDays,
    matchPaths: ["/", "/mac"],
  },
  {
    href: "/kadro",
    label: "Kadro",
    icon: Users,
    matchPaths: ["/kadro", "/oyuncu"],
  },
  {
    href: "/istatistik",
    label: "İstatistik",
    icon: BarChart3,
    matchPaths: ["/istatistik"],
  },
  {
    href: "/profil",
    label: "Profil",
    icon: User,
    matchPaths: ["/profil", "/yonetim"],
  },
] as const;

function isNavItemActive(pathname: string, item: NavItem): boolean {
  if (item.href === "/") {
    return pathname === "/" || pathname.startsWith("/mac/");
  }
  return item.matchPaths.some(
    (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`)
  );
}

export function BrandMark({ className }: { className?: string }) {
  return (
    <svg
      viewBox="0 0 36 36"
      fill="none"
      aria-hidden="true"
      className={cn("h-8 w-8 shrink-0", className)}
    >
      <rect
        width="36"
        height="36"
        rx="9"
        className="fill-surface-2 stroke-strong"
        strokeWidth="1"
      />
      <line
        x1="6"
        y1="18"
        x2="30"
        y2="18"
        className="stroke-strong"
        strokeWidth="1.2"
        strokeLinecap="round"
      />
      <circle
        cx="18"
        cy="18"
        r="5.5"
        className="stroke-strong"
        strokeWidth="1.2"
      />
      <path
        d="M11.8 26.5L17 9.8H19L24.2 26.5H21.1L20 22.8H16L14.9 26.5H11.8ZM16.7 20.1H19.3L18 15.4L16.7 20.1Z"
        className="fill-accent"
      />
      <circle cx="18" cy="7.3" r="1.3" className="fill-ink" />
    </svg>
  );
}

export interface AppShellUser {
  displayName: string;
  position?: string | null;
  roleLabel?: string | null;
  role?: "owner" | "admin" | "member" | null;
  isAdmin?: boolean;
  avatarUrl?: string | null;
}

export interface AppShellProps {
  children: React.ReactNode;
  groupName?: string;
  pageTitle?: string;
  headerAction?: React.ReactNode;
  user?: AppShellUser | null;
  isAdmin?: boolean;
  hideNav?: boolean;
  className?: string;
}

export function AppShell({
  children,
  groupName = "Abonman",
  pageTitle,
  headerAction,
  user,
  isAdmin,
  hideNav = false,
  className,
}: AppShellProps) {
  const pathname = usePathname() ?? "/";
  const showAdminShortcut = Boolean(
    isAdmin ||
      user?.isAdmin ||
      user?.role === "owner" ||
      user?.role === "admin"
  );
  const isAdminRoute =
    pathname === "/yonetim" || pathname.startsWith("/yonetim/");

  if (hideNav) {
    return (
      <div className="min-h-[100dvh] bg-ground text-ink flex flex-col pt-safe pb-safe">
        <main className={cn("flex-1", className)}>{children}</main>
      </div>
    );
  }

  return (
    <div className="min-h-[100dvh] bg-ground text-ink lg:flex">
      {/* Desktop Left Sidebar Rail */}
      <aside
        aria-label="Ana menü"
        className="hidden lg:sticky lg:top-0 lg:flex lg:h-[100dvh] lg:w-[var(--sidebar-width)] lg:shrink-0 lg:flex-col lg:border-r lg:border-hairline lg:bg-surface"
      >
        <div className="flex h-16 items-center gap-3 border-b border-hairline px-5">
          <Link
            href="/"
            className="flex min-w-0 items-center gap-2.5 focus-visible:rounded-control"
          >
            <BrandMark />
            <span className="truncate font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink">
              {groupName}
            </span>
          </Link>
        </div>

        <nav className="scroll-contain flex-1 overflow-y-auto px-3 py-4">
          <ul className="space-y-1">
            {PRIMARY_NAV_ITEMS.map((item) => {
              // On desktop, keep Profil and Yönetim distinctly highlighted
              const active =
                item.href === "/profil" && showAdminShortcut
                  ? pathname === "/profil" || pathname.startsWith("/profil/")
                  : isNavItemActive(pathname, item);
              const Icon = item.icon;
              return (
                <li key={item.href}>
                  <Link
                    href={item.href}
                    aria-current={active ? "page" : undefined}
                    className={cn(
                      "pressable flex h-11 items-center gap-3 rounded-control border px-3.5 text-[15px] font-medium",
                      active
                        ? "border-accent-border bg-accent-subtle text-accent"
                        : "border-transparent text-ink-secondary hover:bg-surface-2 hover:text-ink"
                    )}
                  >
                    <Icon className="h-[18px] w-[18px] shrink-0" aria-hidden />
                    <span>{item.label}</span>
                  </Link>
                </li>
              );
            })}
          </ul>

          {showAdminShortcut && (
            <div className="mt-4 border-t border-hairline pt-4">
              <Link
                href="/yonetim"
                aria-current={isAdminRoute ? "page" : undefined}
                className={cn(
                  "pressable flex h-11 items-center justify-between gap-2 rounded-control border px-3.5 text-[15px] font-medium",
                  isAdminRoute
                    ? "border-accent-border bg-accent-subtle text-accent"
                    : "border-transparent text-ink-secondary hover:bg-surface-2 hover:text-ink"
                )}
              >
                <span className="flex items-center gap-3">
                  <Shield className="h-[18px] w-[18px] shrink-0" aria-hidden />
                  <span>Yönetim</span>
                </span>
                <span className="rounded-full border border-accent-border bg-accent-subtle px-2 py-0.5 text-[10px] font-semibold text-accent">
                  Yetkili
                </span>
              </Link>
            </div>
          )}
        </nav>

        <div className="border-t border-hairline p-4 space-y-3">
          {user && (
            <Link
              href="/profil"
              className="pressable flex items-center gap-3 rounded-control border border-hairline bg-surface-2 px-3 py-2.5 hover:border-strong"
            >
              <span className="flex h-8 w-8 shrink-0 items-center justify-center overflow-hidden rounded-full bg-surface-3 text-xs font-semibold text-ink">
                {user.avatarUrl ? (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img
                    src={user.avatarUrl}
                    alt={user.displayName}
                    className="h-full w-full object-cover"
                  />
                ) : (
                  getInitials(user.displayName)
                )}
              </span>
              <span className="min-w-0 flex-1">
                <span className="block truncate text-sm font-medium text-ink">
                  {user.displayName}
                </span>
                {(user.roleLabel || user.position) && (
                  <span className="block truncate text-xs text-ink-muted">
                    {[user.position, user.roleLabel].filter(Boolean).join(" · ")}
                  </span>
                )}
              </span>
            </Link>
          )}
          <ThemeToggle variant="segmented" />
        </div>
      </aside>

      {/* Main Column */}
      <div className="flex min-h-[100dvh] min-w-0 flex-1 flex-col">
        {/* Mobile Sticky Top Header */}
        <header className="sticky top-0 z-30 border-b border-hairline bg-ground/92 backdrop-blur-md pt-safe lg:hidden">
          <div className="flex h-14 items-center justify-between gap-3 px-4">
            <Link
              href="/"
              className="flex min-w-0 items-center gap-2.5 focus-visible:rounded-control"
            >
              <BrandMark className="h-7 w-7" />
              <span className="truncate font-scoreboard text-[22px] font-bold uppercase leading-none text-ink">
                {pageTitle ?? groupName}
              </span>
            </Link>
            <div className="flex items-center gap-2">
              {headerAction}
              {showAdminShortcut && (
                <Link
                  href="/yonetim"
                  aria-label="Yönetim Paneli"
                  className={cn(
                    "pressable inline-flex h-9 items-center gap-1.5 rounded-control border px-2.5 text-xs font-semibold",
                    isAdminRoute
                      ? "border-accent-border bg-accent-subtle text-accent"
                      : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
                  )}
                >
                  <Shield className="h-3.5 w-3.5 shrink-0" aria-hidden />
                  <span className="hidden xs:inline sm:inline">Yönetim</span>
                </Link>
              )}
              <ThemeToggle variant="icon" className="h-9 w-9" />
            </div>
          </div>
        </header>

        {/* Desktop Optional Context Bar when pageTitle or headerAction provided */}
        {(pageTitle || headerAction) && (
          <div className="hidden lg:flex lg:h-16 lg:items-center lg:justify-between lg:border-b lg:border-hairline lg:bg-ground/90 lg:px-8">
            <h1 className="font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink">
              {pageTitle ?? groupName}
            </h1>
            {headerAction && (
              <div className="flex items-center gap-2.5">{headerAction}</div>
            )}
          </div>
        )}

        {/* Page Content */}
        <main
          className={cn(
            "mx-auto w-full max-w-5xl flex-1 px-4 pt-5 lg:px-8 lg:py-7",
            "pb-[calc(var(--mobile-nav-height)+env(safe-area-inset-bottom,0px)+24px)] lg:pb-10",
            className
          )}
        >
          {children}
        </main>
      </div>

      {/* Mobile 4-Tab Bottom Navigation */}
      <nav
        aria-label="Alt gezinme"
        className="fixed inset-x-0 bottom-0 z-40 border-t border-hairline bg-surface/95 backdrop-blur-md pb-safe lg:hidden"
      >
        <ul className="mx-auto grid h-[var(--mobile-nav-height)] max-w-lg grid-cols-4 items-center px-2">
          {PRIMARY_NAV_ITEMS.map((item) => {
            const active = isNavItemActive(pathname, item);
            const Icon = item.icon;
            return (
              <li key={item.href} className="h-full">
                <Link
                  href={item.href}
                  aria-current={active ? "page" : undefined}
                  className={cn(
                    "pressable flex h-full w-full flex-col items-center justify-center gap-1 rounded-control text-[11px] font-medium",
                    active ? "text-accent" : "text-ink-muted"
                  )}
                >
                  <span
                    className={cn(
                      "flex h-7 w-12 items-center justify-center rounded-full transition-colors duration-150",
                      active && "bg-accent-subtle"
                    )}
                  >
                    <Icon className="h-5 w-5" aria-hidden />
                  </span>
                  <span className="leading-none">{item.label}</span>
                </Link>
              </li>
            );
          })}
        </ul>
      </nav>
    </div>
  );
}
