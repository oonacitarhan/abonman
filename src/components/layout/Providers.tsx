"use client";

import * as React from "react";
import { Toaster } from "sonner";

export function Providers({ children }: { children: React.ReactNode }) {
  // Register PWA Service Worker on client mount
  React.useEffect(() => {
    if (
      typeof window !== "undefined" &&
      "serviceWorker" in navigator &&
      process.env.NODE_ENV === "production"
    ) {
      navigator.serviceWorker
        .register("/sw.js", { scope: "/" })
        .catch(() => {
          // Non-fatal: app works fully without SW
        });
    }
  }, []);

  return (
    <>
      {children}
      <Toaster
        position="top-center"
        closeButton
        duration={3600}
        toastOptions={{
          style: {
            background: "var(--bg-surface)",
            color: "var(--ink-primary)",
            border: "1px solid var(--border-strong)",
            boxShadow: "var(--shadow-toast)",
            borderRadius: "12px",
            fontFamily: "var(--font-sans)",
            fontSize: "14px",
          },
        }}
      />
    </>
  );
}
