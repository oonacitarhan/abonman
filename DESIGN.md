# Abonman — Visual Design System (`DESIGN.md`)

## Committed Aesthetic: Night Floodlight / Stadyum Gece
**Physical Scene:** An outdoor artificial-turf pitch at 21:30 under crisp LED floodlights — deep dark-green pitch shadow, sharp chalk markings, electric lime stadium glow reserved strictly for live match actions and active state, and stadium-board numerals that read at a glance from a phone screen in one hand.

**Color Strategy:** **Restrained** (Operate mode). Deep pitch-tinted charcoal surfaces carry 90%+ of the viewport; floodlight lime (`#B8F838`) is reserved strictly for primary actions, active navigation/selection, and live status indicators — never background fills or decorative splashes.

**Light Mode Parity ("Maç Programı"):** Clean optional light mode toggled via `[data-theme="light"]` on `<html>`, modeled on a crisp matchday program sheet (warm chalk paper, deep forest ink, grounded pine primary action with ≥4.5:1 text contrast).

---

## Color Tokens

### Dark Mode (Default — `Night Floodlight`)
| Token | Value | Role |
| :--- | :--- | :--- |
| `--bg-ground` | `#0B0F0D` | Root canvas & app shell backdrop (pitch charcoal) |
| `--bg-surface` | `#121916` | Elevated cards, sheets, dialogs, sidebar rail (night turf) |
| `--bg-surface-2` | `#19231E` | Interactive controls, inputs, subtle row hover, muted pills |
| `--bg-surface-3` | `#223029` | Pressed surface, stronger hover, active chip backdrop |
| `--border-hairline` | `rgba(232, 245, 237, 0.09)` | Primary structural 1px hairlines (never pure white/gray) |
| `--border-strong` | `rgba(232, 245, 237, 0.16)` | Focused borders, active dividers, control outlines |
| `--ink-primary` | `#F2F6F3` | Primary chalk-white text (contrast > 16:1 on ground) |
| `--ink-secondary` | `#A4B5AC` | Supporting metadata, labels, timestamps (contrast > 7.5:1) |
| `--ink-muted` | `#82968B` | Placeholders, disabled text, tertiary captions (≥5.0:1 on surface-2, ≥5.7:1 on surface) |
| `--accent` | `#B8F838` | Floodlight lime — primary CTA, active nav, live fill bar |
| `--accent-hover` | `#C7FA5E` | Pointer-fine hover state for primary action |
| `--accent-ink` | `#0B0F0D` | High-contrast ink on `--accent` buttons/badges (> 14:1) |
| `--accent-subtle` | `rgba(184, 248, 56, 0.12)` | Selected row tint, active focus/pill wash |
| `--accent-border` | `rgba(184, 248, 56, 0.30)` | Active badge/control border tint |
| `--status-waitlist` | `#F5A623` | Amber — waitlist (`Yedek`), late-cancel warning, draws (`B`) |
| `--status-waitlist-subtle` | `rgba(245, 166, 35, 0.14)` | Waitlist badge & alert tint |
| `--status-danger` | `#F05252` | Crimson — cancel, declined, loss (`M`), destructive actions |
| `--status-danger-subtle` | `rgba(240, 82, 82, 0.14)` | Danger badge & alert tint |
| `--status-success` | `#34D399` | Pitch emerald — win (`G`), confirmed/ready secondary indicators |
| `--status-success-subtle` | `rgba(52, 211, 153, 0.14)` | Success badge tint |
| `--status-info` | `#56B4E9` | Tactical sky — Goalkeeper (`KL`) / informational state |
| `--status-info-subtle` | `rgba(86, 180, 233, 0.14)` | GK badge & info tint |

### Light Mode (`[data-theme="light"]` — `Maç Programı`)
| Token | Value | Role |
| :--- | :--- | :--- |
| `--bg-ground` | `#F5F6F2` | Warm chalk-paper ground |
| `--bg-surface` | `#FFFFFF` | Clean matchday sheet surface |
| `--bg-surface-2` | `#ECEFE8` | Input fills, muted pills, secondary rail |
| `--bg-surface-3` | `#E1E6DC` | Active/pressed surface |
| `--border-hairline` | `rgba(16, 30, 22, 0.10)` | Crisp forest-tinted hairlines |
| `--border-strong` | `rgba(16, 30, 22, 0.20)` | Focused borders & inputs |
| `--ink-primary` | `#101A14` | Deep pitch-forest primary ink |
| `--ink-secondary` | `#44574C` | Supporting labels & metadata |
| `--ink-muted` | `#63766B` | Placeholders & captions (≥4.5:1 on white) |
| `--accent` | `#1E6B38` | Deep pitch emerald primary action (≥6.3:1 with white ink) |
| `--accent-hover` | `#17572D` | Pointer-fine hover for primary action |
| `--accent-ink` | `#F6FAF7` | Crisp chalk ink on light-mode primary CTA |
| `--accent-subtle` | `rgba(30, 107, 56, 0.10)` | Active wash |
| `--accent-border` | `rgba(30, 107, 56, 0.28)` | Active border tint |
| `--status-waitlist` | `#B86E00` | High-contrast amber on chalk ground |
| `--status-danger` | `#C82828` | High-contrast crimson on chalk ground |
| `--status-success` | `#157A4B` | High-contrast win green |
| `--status-info` | `#0E6B9E` | High-contrast GK sky blue |

---

## Typography

Loaded via `next/font/google` with `subsets: ["latin", "latin-ext"]` for complete Turkish glyph coverage (`ğ ş ı İ ö ü ç`). Zero banned AI defaults (no Inter, Poppins, Outfit, Space Grotesk, Plus Jakarta Sans, DM Sans).

| Voice | Family | Weights | Usage |
| :--- | :--- | :--- | :--- |
| **UI Body & Controls** (`--font-sans`) | **Barlow** | `400`, `500`, `600`, `700` | All body copy, navigation, buttons, form inputs, tables, labels, match details (verified 2-component Turkish `ğ`/`Ğ` breve glyphs, harmonizes natively with Barlow Condensed) |
| **Scoreboard & Display** (`--font-display`) | **Barlow Condensed** | `600`, `700`, `800` | Scoreboard numerals (`7 - 5`), `GEN` overall ratings, countdown digits, matchday hero titles ONLY — never in form labels, body paragraphs, or standard buttons |

### Type Discipline
- **Fixed `rem` scale** for Operate UI (no fluid `clamp()` headings that jump weirdly in sidebars).
- **Tight tracking floor:** Never tighter than `-0.04em` (prefer `-0.02em` on display titles, `0` on body).
- **`font-variant-numeric: tabular-nums`** enforced on every score, countdown timer, queue number (`#1`), `GEN` rating, stat table cell, and date/time stamp.
- **Line length:** 65–75ch max for prose descriptions; data tables and compact rosters run denser.

---

## Elevation, Radii & Layout
- **Declare elevation once:** Use crisp 1px `--border-hairline` borders on flat surfaces (`--bg-surface` over `--bg-ground`). Reserve shadows exclusively for floating layers (dialogs, bottom sheets, toasts, popovers) with real vertical offset and soft blur — never ghost cards (border + wide shadow) and never zero-offset neon glows.
- **No nested cards:** Inside a surface panel, separate sections with 1px hairlines, subtle `--bg-surface-2` rows, or spacing — never a bordered card inside a bordered card.
- **Radii:**
  - Panels / cards / sheets: `14px` (`--radius-card`)
  - Buttons / inputs / selects: `10px` (`--radius-control`)
  - Badges / status pills: `9999px` (pills reserved for small status/filter controls only)
- **Spacing Rhythm:** Tight grouping (`4px`–`8px`) inside a cluster, generous separation (`20px`–`28px`) between sections, strictly more vertical space above headings than below them.

---

## Motion & Mobile-Native Physics
Grounded in `emil-design-eng` and `mobile-native`:

| Token | Value | Use |
| :--- | :--- | :--- |
| `--ease-out` | `cubic-bezier(0.23, 1, 0.32, 1)` | Primary UI feedback, dialogs, tabs, switches |
| `--ease-in-out` | `cubic-bezier(0.77, 0, 0.175, 1)` | On-screen layout/morph movement |
| `--ease-drawer` | `cubic-bezier(0.32, 0.72, 0, 1)` | Mobile bottom sheet entrance & exit |

### Hard Platform Rules
1. **Viewport & Safe Areas:** `viewport-fit=cover`, `interactive-widget=resizes-content`, `100dvh` app shell, `env(safe-area-inset-*)` on headers, mobile bottom nav, sheets, and toasts. Never disable pinch zoom (`user-scalable=no` / `maximum-scale=1` banned).
2. **Touch Feel:** `-webkit-tap-highlight-color: transparent` globally on `html`; `touch-action: manipulation` on all interactive controls; `user-select: none` on buttons/tabs/chips (never on `body`); `overscroll-behavior: none` on `html, body` and `overscroll-behavior: contain` inside sheets/scroll containers.
3. **Input Zoom Floor:** All `input`, `textarea`, `select` enforce `font-size: 16px` minimum so iOS Safari never auto-zooms.
4. **Hover Gating:** Every `:hover` visual change is gated inside `@media (hover: hover) and (pointer: fine)` so touch devices never get sticky hover states.
5. **Tactile Press:** Every pressable control responds immediately on `:active` with `transform: scale(0.97)` over `120ms var(--ease-out)` (specifying exact properties, never `transition: all`).
6. **Enter/Exit Realism:** Overlays enter from `scale(0.96)` + `opacity: 0` (never `scale(0)`), bottom sheets slide via `translateY(100%)` to `translateY(0)`. Exit is faster than enter (`180ms` vs `240ms`).
7. **Reduced Motion:** `@media (prefers-reduced-motion: reduce)` removes translation/scale motion while keeping gentle opacity/color cues.
8. **Browser Surfaces:** Custom tinted `::selection`, `caret-color`, `:focus-visible` outline (`2px solid var(--accent)` with `2px` offset), subtle themed scrollbars, and dynamic `theme-color` meta tags matching `--bg-ground` for dark & light modes.

---

## Anti-AI-Slop Enforcement (Non-Negotiable)
- **Zero purple/indigo/blue-violet gradients** or neon glowing halos.
- **Zero eyebrow/kicker pills above headings** — headings speak for themselves.
- **Zero nested cards** or repetitive uniform icon-heading-text marketing grids.
- **Zero emoji icons** — every icon comes from `lucide-react` or crisp geometric SVG (`1.75px` stroke consistency).
- **Zero stock unstyled states** — every interactive primitive implements default, hover (gated), focus-visible, active, disabled, loading, and error states; every view provides content-shaped skeletons and actionable Turkish empty/error states.
- **Zero hard offset shadows** (`4px 4px 0`), zero gradient text, zero one-sided accent stripe bars on rounded boxes.
