"use client";

import * as React from "react";
import { cn } from "@/lib/utils";

export interface SwitchProps {
  checked: boolean;
  onCheckedChange: (checked: boolean) => void;
  disabled?: boolean;
  label?: string;
  description?: string;
  id?: string;
  className?: string;
}

export function Switch({
  checked,
  onCheckedChange,
  disabled = false,
  label,
  description,
  id,
  className,
}: SwitchProps) {
  const generatedId = React.useId();
  const switchId = id ?? generatedId;

  const toggle = (
    <button
      id={switchId}
      type="button"
      role="switch"
      aria-checked={checked}
      disabled={disabled}
      onClick={() => onCheckedChange(!checked)}
      className={cn(
        "relative inline-flex h-7 w-12 shrink-0 cursor-pointer items-center rounded-full border p-0.5",
        "transition-[background-color,border-color] duration-200 ease-out",
        "disabled:cursor-not-allowed disabled:opacity-45",
        checked
          ? "border-transparent bg-accent"
          : "border-strong bg-surface-3"
      )}
    >
      <span
        aria-hidden="true"
        className={cn(
          "pointer-events-none block h-5 w-5 rounded-full shadow-sm",
          "transition-transform duration-200 [transition-timing-function:var(--ease-out)]",
          checked
            ? "translate-x-5 bg-accent-ink"
            : "translate-x-0 bg-ink-secondary"
        )}
      />
    </button>
  );

  if (!label && !description) {
    return <span className={className}>{toggle}</span>;
  }

  return (
    <div
      className={cn(
        "flex items-center justify-between gap-4 py-1",
        disabled && "opacity-60",
        className
      )}
    >
      <label
        htmlFor={switchId}
        className={cn(
          "flex flex-1 flex-col gap-0.5",
          disabled ? "cursor-not-allowed" : "cursor-pointer"
        )}
      >
        {label && (
          <span className="text-[15px] font-medium text-ink leading-snug">
            {label}
          </span>
        )}
        {description && (
          <span className="text-xs text-ink-secondary leading-relaxed">
            {description}
          </span>
        )}
      </label>
      {toggle}
    </div>
  );
}
