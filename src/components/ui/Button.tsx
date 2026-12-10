"use client";

import * as React from "react";
import { Loader2 } from "lucide-react";
import { cn } from "@/lib/utils";

export type ButtonVariant =
  | "primary"
  | "secondary"
  | "ghost"
  | "danger"
  | "danger-solid"
  | "waitlist";

export type ButtonSize = "sm" | "md" | "lg" | "icon";

export interface ButtonProps
  extends React.ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: ButtonVariant;
  size?: ButtonSize;
  loading?: boolean;
  loadingText?: string;
  fullWidth?: boolean;
}

const VARIANT_CLASSES: Record<ButtonVariant, string> = {
  primary:
    "bg-accent text-accent-ink border border-transparent font-semibold hover:bg-accent-hover active:bg-accent-active",
  secondary:
    "bg-surface-2 text-ink border border-hairline font-medium hover:bg-surface-3 hover:border-strong",
  ghost:
    "bg-transparent text-ink-secondary border border-transparent font-medium hover:bg-surface-2 hover:text-ink",
  danger:
    "bg-danger-subtle text-danger border border-danger-border font-medium hover:bg-danger/20",
  "danger-solid":
    "bg-danger text-white border border-transparent font-semibold hover:opacity-90",
  waitlist:
    "bg-waitlist-subtle text-waitlist border border-waitlist-border font-medium hover:bg-waitlist/20",
};

const SIZE_CLASSES: Record<ButtonSize, string> = {
  sm: "h-9 px-3 text-sm gap-1.5 rounded-[9px]",
  md: "h-11 px-4 text-[15px] gap-2 rounded-control",
  lg: "h-12 px-5 text-base gap-2 rounded-control",
  icon: "h-10 w-10 p-0 rounded-control shrink-0",
};

export const Button = React.forwardRef<HTMLButtonElement, ButtonProps>(
  function Button(
    {
      className,
      variant = "primary",
      size = "md",
      loading = false,
      loadingText,
      fullWidth = false,
      disabled,
      type = "button",
      children,
      ...props
    },
    ref
  ) {
    const isDisabled = disabled || loading;

    return (
      <button
        ref={ref}
        type={type}
        disabled={isDisabled}
        aria-busy={loading || undefined}
        className={cn(
          "pressable inline-flex items-center justify-center whitespace-nowrap leading-none",
          "disabled:pointer-events-none disabled:opacity-45",
          VARIANT_CLASSES[variant],
          SIZE_CLASSES[size],
          fullWidth && "w-full",
          className
        )}
        {...props}
      >
        {loading ? (
          <>
            <Loader2 className="h-4 w-4 shrink-0 animate-spin" aria-hidden="true" />
            {size !== "icon" && (
              <span>{loadingText ?? children}</span>
            )}
          </>
        ) : (
          children
        )}
      </button>
    );
  }
);
