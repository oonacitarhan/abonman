"use client";

import * as React from "react";
import { Moon, Sun } from "lucide-react";
import { cn } from "@/lib/utils";

export type AppTheme = "dark" | "light";

const STORAGE_KEY = "abonman-theme";
const THEME_COLORS: Record<AppTheme, string> = {
  dark: "#0B0F0D",
  light: "#F5F6F2",
};

function applyThemeToDocument(theme: AppTheme) {
  const root = document.documentElement;
  if (theme === "light") {
    root.dataset.theme = "light";
  } else {
    delete root.dataset.theme;
  }

  // Update mobile status bar theme-color dynamically (mobile-native rule #10)
  let dynamicMeta = document.querySelector<HTMLMetaElement>(
    'meta[name="theme-color"][data-dynamic-theme="true"]'
  );
  if (!dynamicMeta) {
    dynamicMeta = document.createElement("meta");
    dynamicMeta.name = "theme-color";
    dynamicMeta.dataset.dynamicTheme = "true";
    document.head.appendChild(dynamicMeta);
  }
  dynamicMeta.content = THEME_COLORS[theme];

  try {
    localStorage.setItem(STORAGE_KEY, theme);
  } catch {
    // Ignore storage restriction in private browsing
  }
}

export function useAppTheme() {
  const [theme, setThemeState] = React.useState<AppTheme>("dark");
  const [mounted, setMounted] = React.useState(false);

  React.useEffect(() => {
    const current: AppTheme =
      document.documentElement.dataset.theme === "light" ? "light" : "dark";
    setThemeState(current);
    setMounted(true);
  }, []);

  const setTheme = React.useCallback((next: AppTheme) => {
    setThemeState(next);
    applyThemeToDocument(next);
  }, []);

  const toggleTheme = React.useCallback(() => {
    setThemeState((prev) => {
      const next: AppTheme = prev === "dark" ? "light" : "dark";
      applyThemeToDocument(next);
      return next;
    });
  }, []);

  return { theme, setTheme, toggleTheme, mounted };
}

export interface ThemeToggleProps {
  variant?: "icon" | "segmented";
  className?: string;
}

export function ThemeToggle({
  variant = "icon",
  className,
}: ThemeToggleProps) {
  const { theme, setTheme, toggleTheme, mounted } = useAppTheme();

  if (variant === "segmented") {
    return (
      <div
        role="group"
        aria-label="Görünüm teması"
        className={cn(
          "inline-flex w-full items-center gap-1 rounded-[12px] border border-hairline bg-surface-2 p-1",
          className
        )}
      >
        <button
          type="button"
          onClick={() => setTheme("dark")}
          aria-pressed={mounted ? theme === "dark" : true}
          className={cn(
            "pressable flex h-9 flex-1 items-center justify-center gap-2 rounded-[9px] px-3 text-sm font-medium",
            (!mounted || theme === "dark")
              ? "border border-hairline bg-surface text-ink"
              : "border border-transparent text-ink-secondary hover:text-ink"
          )}
        >
          <Moon className="h-4 w-4" aria-hidden="true" />
          <span>Gece</span>
        </button>
        <button
          type="button"
          onClick={() => setTheme("light")}
          aria-pressed={mounted ? theme === "light" : false}
          className={cn(
            "pressable flex h-9 flex-1 items-center justify-center gap-2 rounded-[9px] px-3 text-sm font-medium",
            mounted && theme === "light"
              ? "border border-hairline bg-surface text-ink"
              : "border border-transparent text-ink-secondary hover:text-ink"
          )}
        >
          <Sun className="h-4 w-4" aria-hidden="true" />
          <span>Gündüz</span>
        </button>
      </div>
    );
  }

  return (
    <button
      type="button"
      onClick={toggleTheme}
      aria-label={
        theme === "dark" ? "Gündüz temasına geç" : "Gece temasına geç"
      }
      title={theme === "dark" ? "Gündüz teması" : "Gece teması"}
      className={cn(
        "pressable inline-flex h-10 w-10 items-center justify-center rounded-control border border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink",
        className
      )}
    >
      {mounted && theme === "light" ? (
        <Moon className="h-4.5 w-4.5" aria-hidden="true" />
      ) : (
        <Sun className="h-4.5 w-4.5" aria-hidden="true" />
      )}
    </button>
  );
}
