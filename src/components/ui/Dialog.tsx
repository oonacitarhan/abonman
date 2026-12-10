"use client";

import * as React from "react";
import { createPortal } from "react-dom";
import { X } from "lucide-react";
import { cn } from "@/lib/utils";

export interface DialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  title?: string;
  description?: string;
  children: React.ReactNode;
  footer?: React.ReactNode;
  /**
   * "sheet" opens as a native mobile bottom-sheet (< md) and centered dialog (>= md).
   * "dialog" stays centered across all viewports.
   */
  variant?: "sheet" | "dialog";
  className?: string;
  hideCloseButton?: boolean;
}

const EXIT_DURATION_MS = 200;

export function Dialog({
  open,
  onOpenChange,
  title,
  description,
  children,
  footer,
  variant = "dialog",
  className,
  hideCloseButton = false,
}: DialogProps) {
  const [rendered, setRendered] = React.useState(open);
  const [visible, setVisible] = React.useState(false);
  const titleId = React.useId();
  const descriptionId = React.useId();

  // Swipe-to-dismiss state for mobile Sheet handle (direct DOM transform, zero subtree var recalc)
  const panelRef = React.useRef<HTMLDivElement>(null);
  const dragStateRef = React.useRef<{
    active: boolean;
    pointerId: number | null;
    startY: number;
    startTime: number;
    deltaY: number;
  }>({
    active: false,
    pointerId: null,
    startY: 0,
    startTime: 0,
    deltaY: 0,
  });

  // Manage enter/exit transition lifecycle
  React.useEffect(() => {
    if (open) {
      setRendered(true);
      const frame = requestAnimationFrame(() => {
        requestAnimationFrame(() => setVisible(true));
      });
      return () => cancelAnimationFrame(frame);
    } else {
      setVisible(false);
      const timer = setTimeout(() => setRendered(false), EXIT_DURATION_MS);
      return () => clearTimeout(timer);
    }
  }, [open]);

  // Escape key & body scroll lock
  React.useEffect(() => {
    if (!rendered) return;

    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";

    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        onOpenChange(false);
      }
    };
    window.addEventListener("keydown", handleKeyDown);

    return () => {
      document.body.style.overflow = previousOverflow;
      window.removeEventListener("keydown", handleKeyDown);
    };
  }, [rendered, onOpenChange]);

  const handleDragStart = (event: React.PointerEvent<HTMLDivElement>) => {
    if (variant !== "sheet") return;
    if (dragStateRef.current.active) return; // Multi-touch protection

    dragStateRef.current = {
      active: true,
      pointerId: event.pointerId,
      startY: event.clientY,
      startTime: performance.now(),
      deltaY: 0,
    };
    event.currentTarget.setPointerCapture(event.pointerId);
    if (panelRef.current) {
      panelRef.current.style.transition = "none";
    }
  };

  const handleDragMove = (event: React.PointerEvent<HTMLDivElement>) => {
    const state = dragStateRef.current;
    if (!state.active || state.pointerId !== event.pointerId) return;

    const rawDelta = event.clientY - state.startY;
    // Friction when pulling upward past top boundary (emil-design-eng damping)
    const clampedDelta = rawDelta < 0 ? rawDelta * 0.18 : rawDelta;
    state.deltaY = rawDelta;

    if (panelRef.current) {
      panelRef.current.style.transform = `translateY(${clampedDelta}px)`;
    }
  };

  const handleDragEnd = (event: React.PointerEvent<HTMLDivElement>) => {
    const state = dragStateRef.current;
    if (!state.active || state.pointerId !== event.pointerId) return;

    const elapsed = Math.max(1, performance.now() - state.startTime);
    const velocity = state.deltaY / elapsed;
    const shouldDismiss = state.deltaY > 96 || velocity > 0.11;

    dragStateRef.current.active = false;
    dragStateRef.current.pointerId = null;

    if (panelRef.current) {
      panelRef.current.style.transition = "";
      panelRef.current.style.transform = "";
    }

    if (shouldDismiss) {
      onOpenChange(false);
    }
  };

  if (!rendered || typeof document === "undefined") {
    return null;
  }

  const isSheet = variant === "sheet";
  const stateAttr = visible ? "open" : "closed";

  return createPortal(
    <div
      className={cn(
        "fixed inset-0 z-50 flex justify-center",
        isSheet ? "items-end md:items-center md:p-4" : "items-center p-4"
      )}
    >
      {/* Backdrop */}
      <div
        data-state={stateAttr}
        onClick={() => onOpenChange(false)}
        className="overlay-backdrop fixed inset-0 bg-overlay backdrop-blur-[2px]"
        aria-hidden="true"
      />

      {/* Surface Panel */}
      <div
        ref={panelRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby={title ? titleId : undefined}
        aria-describedby={description ? descriptionId : undefined}
        data-state={stateAttr}
        className={cn(
          "relative z-10 flex w-full flex-col border border-hairline bg-surface text-ink shadow-floating",
          isSheet
            ? "sheet-panel max-h-[90dvh] rounded-t-sheet border-b-0 md:max-w-lg md:rounded-card md:border-b"
            : "dialog-panel max-h-[88dvh] max-w-lg rounded-card",
          className
        )}
      >
        {/* Mobile bottom-sheet drag handle */}
        {isSheet && (
          <div
            onPointerDown={handleDragStart}
            onPointerMove={handleDragMove}
            onPointerUp={handleDragEnd}
            onPointerCancel={handleDragEnd}
            style={{ touchAction: "pan-x" }}
            className="flex cursor-grab items-center justify-center pt-3 pb-1.5 active:cursor-grabbing md:hidden"
            aria-hidden="true"
          >
            <span className="h-1 w-10 rounded-full bg-strong" />
          </div>
        )}

        {/* Header */}
        {(title || description || !hideCloseButton) && (
          <div
            className={cn(
              "flex items-start justify-between gap-3 px-5 pb-3",
              isSheet ? "pt-2 md:pt-5" : "pt-5"
            )}
          >
            <div className="min-w-0 flex-1">
              {title && (
                <h2
                  id={titleId}
                  className="text-lg font-semibold leading-snug text-ink"
                >
                  {title}
                </h2>
              )}
              {description && (
                <p
                  id={descriptionId}
                  className="mt-1 text-sm leading-relaxed text-ink-secondary"
                >
                  {description}
                </p>
              )}
            </div>
            {!hideCloseButton && (
              <button
                type="button"
                onClick={() => onOpenChange(false)}
                aria-label="Kapat"
                className="pressable -mr-1.5 -mt-1 flex h-9 w-9 shrink-0 items-center justify-center rounded-control text-ink-secondary hover:bg-surface-2 hover:text-ink"
              >
                <X className="h-4.5 w-4.5" aria-hidden="true" />
              </button>
            )}
          </div>
        )}

        {/* Scrollable body */}
        <div className="scroll-contain flex-1 overflow-y-auto px-5 py-2">
          {children}
        </div>

        {/* Footer or safe-area spacer */}
        {footer ? (
          <div
            className={cn(
              "mt-2 flex items-center justify-end gap-2.5 border-t border-hairline px-5 pt-3.5",
              isSheet
                ? "pb-[calc(0.875rem+env(safe-area-inset-bottom,0px))] md:pb-4"
                : "pb-4"
            )}
          >
            {footer}
          </div>
        ) : (
          <div
            className={cn(
              isSheet
                ? "h-[calc(1rem+env(safe-area-inset-bottom,0px))] md:h-5"
                : "h-5"
            )}
            aria-hidden="true"
          />
        )}
      </div>
    </div>,
    document.body
  );
}

/**
 * Convenience alias for mobile-first bottom sheet drawers.
 */
export function Sheet(props: Omit<DialogProps, "variant">) {
  return <Dialog {...props} variant="sheet" />;
}
