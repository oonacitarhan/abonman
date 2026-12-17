# Abonman — Visual Design System (`DESIGN.md`)

## Committed Aesthetic: Night Floodlight / Stadyum Gece
**Physical Scene:** An outdoor artificial-turf pitch at 21:30 under crisp LED floodlights — deep dark-green pitch shadow, sharp chalk markings, electric lime stadium glow reserved strictly for live match actions and active state, and stadium-board numerals that read at a glance from a phone screen in one hand.

**Color Strategy:** **Restrained** (Operate mode). Deep pitch-tinted charcoal surfaces carry 90%+ of the viewport; floodlight lime (`#B8F838`) is reserved strictly for primary actions, active navigation/selection, and live status indicators — never background fills, decorative splashes, or secondary/dismissive `TextButton`s (default `TextButton` foreground is `--ink-primary`, dismissive dialog cancel uses `--ink-secondary`).

**Light Mode Parity ("Maç Programı"):** Clean optional light mode toggled in Profil (or on the groupless `Gruplarım` screen), modeled on a crisp matchday program sheet (warm chalk paper, deep forest ink, grounded pine primary action with ≥6.3:1 text contrast).

---

## Color Tokens (Verified against `lib/theme.dart`)

### Dark Mode (Default — `Night Floodlight`)
| Token | Value | Role |
| :--- | :--- | :--- |
| `--bg-ground` | `#0B0F0D` | Root canvas & app shell backdrop (pitch charcoal) |
| `--bg-surface` | `#121916` | Elevated cards, sheets, dialogs, sidebar rail (night turf) |
| `--bg-surface-2` | `#19231E` | Interactive controls, inputs, subtle row hover, muted pills |
| `--bg-surface-3` | `#223029` | Pressed surface, stronger hover, active chip backdrop |
| `--border-hairline` | `rgba(232, 245, 237, 0.09)` | Primary structural 1px hairlines (`0x17e8f5ed`) |
| `--border-strong` | `rgba(232, 245, 237, 0.16)` | Focused borders, active dividers, control outlines (`0x29e8f5ed`) |
| `--ink-primary` | `#F2F6F3` | Primary chalk-white text (contrast > 16:1 on ground) |
| `--ink-secondary` | `#A4B5AC` | Supporting metadata, labels, timestamps (contrast > 7.5:1) |
| `--ink-muted` | `#82968B` | Placeholders, disabled text, tertiary captions (≥5.0:1 on surface-2) |
| `--accent` | `#B8F838` | Floodlight lime — primary CTA, active nav, live fill bar |
| `--accent-hover` | `#C7FA5E` | Pointer-fine hover state for primary action |
| `--accent-ink` | `#0B0F0D` | High-contrast ink on `--accent` buttons/badges (> 14:1) |
| `--accent-subtle` | `rgba(184, 248, 56, 0.12)` | Selected row tint, active focus/pill wash (`Palette.tint`) |
| `--accent-border` | `rgba(184, 248, 56, 0.30)` | Active badge/control border tint |
| `--status-waitlist` | `#F5A623` | Amber — waitlist (`Yedek`), late-cancel warning, draws (`B`) |
| `--status-danger` | `#F56666` | Crimson — cancel, declined, loss (`M`), destructive actions (`#0B0F0D` ink on filled danger CTA: 6.41:1) |
| `--status-success` | `#34D399` | Pitch emerald — win (`G`), confirmed/ready secondary indicators |
| `--status-info` | `#56B4E9` | Tactical sky — Goalkeeper (`KL`) / informational state |

### Light Mode (`Maç Programı`)
| Token | Value | Role |
| :--- | :--- | :--- |
| `--bg-ground` | `#F5F6F2` | Warm chalk-paper ground |
| `--bg-surface` | `#FFFFFF` | Clean matchday sheet surface |
| `--bg-surface-2` | `#ECEFE8` | Input fills, muted pills, disabled buttons, secondary rail |
| `--bg-surface-3` | `#E1E6DC` | Active/pressed surface |
| `--border-hairline` | `rgba(16, 30, 22, 0.10)` | Crisp forest-tinted hairlines (`0x1a101e16`) |
| `--border-strong` | `rgba(16, 30, 22, 0.20)` | Focused borders & inputs (`0x33101e16`) |
| `--ink-primary` | `#101A14` | Deep pitch-forest primary ink |
| `--ink-secondary` | `#44574C` | Supporting labels & metadata |
| `--ink-muted` | `#56695C` | Placeholders, disabled text, captions (≥5.0:1 on white/field) |
| `--accent` | `#1E6B38` | Deep pitch emerald primary action (≥6.3:1 with chalk ink) |
| `--accent-hover` | `#17572D` | Pointer-fine hover for primary action |
| `--accent-ink` | `#F6FAF7` | Crisp chalk ink on light-mode primary CTA |
| `--accent-subtle` | `rgba(30, 107, 56, 0.10)` | Active wash (`Palette.tint`) |
| `--accent-border` | `rgba(30, 107, 56, 0.28)` | Active border tint |
| `--status-waitlist` | `#945600` | High-contrast amber on chalk ground |
| `--status-danger` | `#B92222` | High-contrast crimson on chalk & tinted ground (> 4.6:1 AA on `ResultMarks`) |
| `--status-success` | `#116B41` | High-contrast win green on chalk & tinted ground (> 4.6:1 AA on `ResultMarks`) |
| `--status-info` | `#0E6B9E` | High-contrast GK sky blue |

---

## Unified Kit Palette (`kitColors` in `lib/theme.dart`)

Every kit picker, match card, team header, and pitch token shares ONE canonical 8-color source of truth:

| Name | Hex | Helper Behavior |
| :--- | :--- | :--- |
| Beyaz | `#F2F6F3` | `needsKitRing(bg, dark)` adds outer ring in Light Mode (`luminance > 0.85`) |
| Siyah | `#1C2420` | `needsKitRing(bg, dark)` adds outer ring in Dark Mode (`luminance < 0.06`) |
| Kırmızı | `#DC2626` | `kitInk(bg)` selects `#F2F6F3` |
| Mavi | `#2563EB` | `kitInk(bg)` selects `#F2F6F3` |
| Yeşil | `#1E8E4E` | `kitInk(bg)` selects `#F2F6F3` |
| Sarı | `#FACC15` | `kitInk(bg)` selects `#0B0F0D` |
| Turuncu | `#EA580C` | `kitInk(bg)` selects `#0B0F0D` / `#F2F6F3` via WCAG luminance threshold (`0.179`) |
| Bordo | `#991B1B` | `kitInk(bg)` selects `#F2F6F3` |

Always parse hex strings through `parseKitColor(hex)` (safe `int.tryParse` fallback) and compute text/icon contrast with `kitInk(bg)` rather than hardcoded hex checks.

---

## 10-Point Rating System (`1–10` Scale)

All skill ratings (pace, shooting, passing, defending, physical), `GEN` overall ratings, recent form, and post-match ballots use a single unified **1–10 point scale** (replacing legacy 5-star ratings):

- **`TenPointPicker` (`lib/widgets.dart`):** One-handed **5×2 tactile grid** (`1–5` on top row, `6–10` on bottom row) with `44px+` accessible tap targets, `BarlowCondensed` tabular numerals, `HapticFeedback.selectionClick()`, `--bg-surface-2` unselected cells with `1px --border-hairline`, and `--accent` filled active cell with `--accent-ink` numerals + a `14×2.5px` bottom indicator bar (WCAG 1.4.1 non-color active state).
- **Overall meter (`_OverallMeter`, `lib/game/ballot.dart`):** The post-match *Genel puan* control. Ten rising bars, tap or drag to scrub, with a large `BarlowCondensed` readout and a plain-language anchor (`Zayıf kaldı`, `İyi oynadı`, `Maçın yıldızı`). Tone follows the score: `--danger` below 5, `--warning` 5–6, `--accent` 7+. Skill pickers sit in a collapsed, optional *Özellik puanları* panel below it.
- **MVP step:** The ballot always ends on *Maçın oyuncusu kim?*, a 2–3 column grid of player tiles. The chosen tile gets a `2px --warning` border, a warning tint and a trophy badge on the avatar; the footer repeats the choice. Gold (`--warning`) is reserved for MVP across the app.
- **`TenPointBar` (`lib/widgets.dart`):** Horizontal **10-segment stadium meter** with fractional boundary fill and right-aligned tabular `BarlowCondensed` Turkish-comma readout (e.g. `8,5` or `8,45`).

---

## Typography

Bundled locally in `assets/fonts/` for Turkish glyph coverage. Zero banned AI defaults (no Inter, Poppins, Outfit, Space Grotesk, Plus Jakarta Sans, DM Sans).

| Voice | Family | Weights | Usage |
| :--- | :--- | :--- | :--- |
| **UI Body & Controls** (`--font-sans`) | **Barlow** | `400`, `500`, `600`, `700` | All body copy, navigation, buttons, form inputs, tables, labels, match details |
| **Scoreboard & Display** (`--font-display`) | **Barlow Condensed** | `600`, `700`, `800` | Scoreboard numerals (`7 - 5`), `GEN` overall ratings, 1–10 rating cells, countdown digits, matchday hero titles ONLY |

### Type Discipline
- **Fixed logical pixel scale with system text scaling** for Operate UI.
- **Tight tracking floor:** Never tighter than `-0.04em` (prefer `-0.015em` on display numerals, `0` on body).
- **`FontFeature.tabularFigures()`** enforced on `bodyMedium`, `bodySmall`, and `board()` (every score, countdown, queue number, `GEN`, stat table cell, and timestamp).
- **Line length:** 65–75ch max for prose descriptions; data tables and compact rosters run denser.

---

## Elevation, Radii & Layout
- **Declare elevation once:** Use crisp 1px `--border-hairline` borders on flat surfaces (`--bg-surface` over `--bg-ground`). Dialogs use `1px --border-hairline` + `14px` radius.
- **No nested cards:** Inside a `Panel`, separate sections with 1px hairlines, subtle `--bg-surface-2` rows, or spacing — never a bordered card inside a bordered card.
- **Radii:**
  - Panels / cards / dialogs / bottom sheets: `14px`
  - Buttons / inputs / selects / rating cells: `10px`
  - Badges / status pills: `9999px`
- **Responsive Navigation:** Bottom `TabStrip` (`Material` surface with `2px` top active lime indicator bar) below `900px`; sidebar rail (`_WebMenu` with `GroupPicker` at top and tinted active pill) at `width >= 900px` on both tablets and desktop browsers.

---

## Motion & Mobile-Native Physics
Grounded in `emil-design-eng` and `mobile-native`:

| Token | Value | Use |
| :--- | :--- | :--- |
| `--ease-out` | `cubic-bezier(0.23, 1, 0.32, 1)` | `PressableScale` (`0.97`, `120ms`), tab indicator (`160ms`), dialogs, switches |
| `--ease-in-out` | `cubic-bezier(0.77, 0, 0.175, 1)` | On-screen layout/morph movement |
| `--ease-drawer` | `cubic-bezier(0.32, 0.72, 0, 1)` | Bottom sheet entrance (`280ms`) & exit (`200ms` asymmetric) |

### Mobile & Web Implementation
- Use `SafeArea` and respect keyboard insets in pages, sheets, bottom bars and dialogs (`interactive-widget=resizes-content` on web).
- Keep `-webkit-tap-highlight-color: transparent`, `overscroll-behavior: none`, `-webkit-text-size-adjust: 100%`, and dynamic `<meta name="theme-color">` synced with the in-app theme switch (`syncWebThemeColor`).
- Use at least `16px` in text fields, `48px` tap targets on primary/text buttons, meaningful semantics, and `HapticFeedback.lightImpact()` / `selectionClick()` where appropriate.
- Respect `MediaQuery.disableAnimationsOf(context)` across `PressableScale`, tab indicators, and content-shaped skeletons (`MatchCardSkeleton`, `RosterListSkeleton`, `PitchSkeleton`, `StatsSkeleton` — `1.4s` opacity pulse `0.45 → 0.85`, static when reduced motion is enabled).

## Anti-AI-Slop Enforcement (Non-Negotiable)
- **Zero purple/indigo/blue-violet gradients** or neon glowing halos.
- **Zero eyebrow/kicker pills above headings** — headings speak for themselves.
- **Zero nested cards** or repetitive uniform icon-heading-text marketing grids.
- **Zero emoji icons** — every icon comes from `lucide_icons_flutter` or crisp geometric vector drawing.
- **Zero stock unstyled states** — every interactive primitive implements default, hover (pointer-fine), focus-visible, active (`PressableScale`), disabled (`--bg-surface-2` / `--ink-muted`), loading (foreground-matched spinner keeping button fill alive), and error states.
- **Zero hard offset shadows**, zero gradient text, zero one-sided accent stripe bars on rounded boxes.
