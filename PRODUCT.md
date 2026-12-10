# Abonman — Product Truth (`PRODUCT.md`)

## Identity & Purpose
**Abonman** is a focused, mobile-first Turkish halı saha (weekly amateur football) web application and installable PWA built for a tight-knit ~30-player WhatsApp group (default `7v7`, customizable per match to any `XvX`).

Its job is to replace chaotic WhatsApp roll-calls and bloated social football apps with a fast, fair, single-tap matchday instrument: atomic squad & waitlist queueing, auto-balanced team draws with a 2D tactical pitch, FIFA-style peer-voted player cards, post-match scoring & anonymous MVP voting, custom seasons, and instant WhatsApp sharing.

## Platform & Usage Scene
- **Platform:** Adaptive Web App & Installable PWA (`100dvh`, `viewport-fit=cover`, Web Push, iOS "Ana Ekrana Ekle" support).
- **Primary Scene:** Evening and late-night mobile usage — players tapping in from WhatsApp links when signup opens at 21:00, checking lineups at the astro-turf pitch under floodlights before kickoff, and rating teammates on the ride home.
- **Language:** 100% natural Turkish (`tr-TR`) UI copy, error states, notifications, and date/time formatting with full Turkish diacritics (`ğ ş ı İ ö ü ç`).
- **Surface Mode:** **Operate** — players arrive to complete a concrete task in seconds (join squad, check sub position, inspect balanced teams, cast ratings, read season table). Clarity, speed, native touch feel, and earned familiarity always outrank decoration.

## Audience & Roles (RBAC)
1. **Kurucu (Owner):** Group creator; manages Co-Admins, invite link & signup switch, group defaults, venues, seasons, matches, guest merges.
2. **Yönetici (Co-Admin):** Creates/repeats matches, toggles overrides, builds/swaps teams, records scores/goals/assists/no-shows, manages guests & seasons.
3. **Oyuncu (Member):** Joins/declines/cancels matches, views live Realtime rosters & tactical pitch, votes on teammates' FIFA card attributes and post-match ratings/MVP, shares lineups to WhatsApp, tracks season & all-time stats.

## Core Functional Pillars
1. **Access & Invite Guard:** Shareable WhatsApp invite link (`/davet/[code]`) gated by an Admin ON/OFF `signups_enabled` switch and code regeneration. Google OAuth + Username/Email & Password auth (`$0` cost); Apple Sign-In gated by `NEXT_PUBLIC_ENABLE_APPLE_AUTH`. Single-group UX backed by a multi-group-ready `groups` schema.
2. **Atomic Matchday Queue:** Saved group defaults (`7v7`, saved pitches with Maps links, default day/time) with per-match `XvX` overrides, optional dedicated Goalkeeper (`Kaleci`) quota, optional scheduled `signup_opens_at` countdown, and 1-tap `"Sonraki Haftayı Aç"` repeat. Strictly FIFO atomic queue (`Asil Kadro`, `Yedek #1, #2...`, `Gelemiyorum`), instant automatic promotion of `Yedek #1` on cancel/decline with transparent activity log & Web Push alert, configurable late-cancel threshold & optional cancel lock, plus Guest players with future atomic account merge.
3. **Player Cards & Auto-Balanced Teams:** Public FIFA-style player cards (`Hız`, `Şut`, `Pas`, `Defans`, `Fizik` with outlier-dampened trimmed averages and position-weighted `GEN` overall) anonymously voted by teammates. Auto-balanced team draw with fairness indicator (`Denge %XX`), 1-tap re-roll, manual tap-to-swap, custom team names & bib colors, and interactive 2D tactical pitch formation view scaling cleanly to any `XvX`.
4. **Post-Match Voting, Seasons & Leaderboards:** Score, Goal & Assist logs, anonymous 1–10 participant-only ratings & MVP (`Maçın Oyuncusu`) ballot (revealed when all vote or window expires), Attendance & Reliability (`Katılım`, `Son Dakika İptal`, `Gelmedi`), Admin-defined Seasons + All-Time toggle with Win Rate, Scorers, Assists, MVPs, Avg Rating, Recent Form (`G/B/M`), and Best Teammate Duo (`En İyi İkili / Uyum`).
5. **WhatsApp & PWA Ergonomics:** Live Realtime sync, dynamic WhatsApp OpenGraph match previews, 1-tap formatted Turkish WhatsApp text copy, shareable PNG lineup & result/MVP cards, Web Push notifications.

## Explicit Non-Goals (Out of Scope)
- No mini-games (*Kim Daha İyi?*, *Kadro Ligi*, *Arena*) or gamified streak bloat.
- No public marketplace, discovery feed (*Keşfet*), or open matchmaking.
- No fee collection, balance tracking, or payment processing.
- No match photo/video gallery uploads.
- No native App Store wrapper friction.

## Navigation Architecture (Turkish)
4 primary destinations — mobile bottom tab bar (`env(safe-area-inset-bottom)`) transforming to a structured left sidebar rail on desktop (`lg:`):
1. **Maçlar** (`/`) — Active matchday hub, next match hero & 1-tap join/cancel, match list, match detail (`/mac/[id]`) with `Kadro & Yedekler`, `Takımlar & Saha`, and `Skor & Oylama`.
2. **Kadro** (`/kadro`) — Searchable 30-player + guest roster & FIFA player card pages (`/oyuncu/[id]`).
3. **İstatistik** (`/istatistik`) — Season/All-Time leaderboards, form guides, Best Duo (`Uyum`), and reliability metrics.
4. **Profil** (`/profil`) — Personal player profile, appearance & Web Push settings, and **Yönetim Paneli** (Owner & Co-Admins).
