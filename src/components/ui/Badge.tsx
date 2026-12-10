import * as React from "react";
import { cn, getPositionLabel, type PlayerPosition } from "@/lib/utils";

export type BadgeVariant =
  | "neutral"
  | "accent"
  | "success"
  | "waitlist"
  | "danger"
  | "info";

export type BadgeSize = "sm" | "md";

export interface BadgeProps extends React.HTMLAttributes<HTMLSpanElement> {
  variant?: BadgeVariant;
  size?: BadgeSize;
  dot?: boolean;
}

const VARIANT_CLASSES: Record<BadgeVariant, string> = {
  neutral: "bg-surface-2 text-ink-secondary border-hairline",
  accent: "bg-accent-subtle text-accent border-accent-border",
  success: "bg-success-subtle text-success border-success-border",
  waitlist: "bg-waitlist-subtle text-waitlist border-waitlist-border",
  danger: "bg-danger-subtle text-danger border-danger-border",
  info: "bg-info-subtle text-info border-info-border",
};

const DOT_CLASSES: Record<BadgeVariant, string> = {
  neutral: "bg-ink-muted",
  accent: "bg-accent",
  success: "bg-success",
  waitlist: "bg-waitlist",
  danger: "bg-danger",
  info: "bg-info",
};

const SIZE_CLASSES: Record<BadgeSize, string> = {
  sm: "h-5 px-2 text-[11px] gap-1",
  md: "h-6 px-2.5 text-xs gap-1.5",
};

export function Badge({
  className,
  variant = "neutral",
  size = "md",
  dot = false,
  children,
  ...props
}: BadgeProps) {
  return (
    <span
      className={cn(
        "inline-flex items-center justify-center rounded-full border font-medium leading-none whitespace-nowrap tabular-nums",
        VARIANT_CLASSES[variant],
        SIZE_CLASSES[size],
        className
      )}
      {...props}
    >
      {dot && (
        <span
          className={cn("h-1.5 w-1.5 rounded-full shrink-0", DOT_CLASSES[variant])}
          aria-hidden="true"
        />
      )}
      {children}
    </span>
  );
}

const POSITION_VARIANT: Record<PlayerPosition, BadgeVariant> = {
  KL: "info",
  DEF: "neutral",
  ORT: "success",
  FOR: "waitlist",
};

export interface PositionBadgeProps
  extends Omit<BadgeProps, "variant" | "children"> {
  position: PlayerPosition | string | null | undefined;
  full?: boolean;
}

export function PositionBadge({
  position,
  full = false,
  size = "sm",
  className,
  ...props
}: PositionBadgeProps) {
  const normalized = (position?.toUpperCase() ?? "ORT") as PlayerPosition;
  const variant = POSITION_VARIANT[normalized] ?? "neutral";
  return (
    <Badge
      variant={variant}
      size={size}
      className={cn("font-semibold tracking-wide", className)}
      {...props}
    >
      {getPositionLabel(position, !full)}
    </Badge>
  );
}
