# Abonman

Abonman is a Turkish-language Flutter app for private amateur football groups on Android, iOS and the web. A player can belong to several groups, organize a weekly match with one and play in another. Start with 100–200 players across groups. Invitations stay private. There is no public marketplace or paid tier.

## First use

Register with a display name, password, and a username, email address or both. Enter an invitation code, paste a link or WhatsApp invite message, create a new group, or skip this step and join later with a code. Email-based accounts can request a password reset link from sign-in. Keep group permissions and results separate. Turkish wall-clock time determines match and registration times.

After registration each player selects their positions and preferred foot. The first position is primary. A shirt number from 1 to 99 and a profile photo are optional. Setup belongs to the account and resumes on the next sign-in if unfinished.

## Groups

Tap the group name above any main tab (or at the top of the side rail on wide screens) to switch, join or create a group. Switching keeps the current tab and reloads its data for the selected group. Players with no memberships can join or create a group from **Gruplarım**.

Members and admins can leave the selected group after confirming. Existing cancellation rules protect locked or started matches. Returning with a valid invitation restores past results as a regular member. Owners must transfer ownership before leaving. Only the current owner can permanently delete a group by typing its name. Player accounts and other groups stay intact.

Group administrators configure group-level defaults and `feature_toggles` (`voting`, `assists`, `attribute_cards`, `reliability`, `minigames`, `fee_ledger`) so each squad enables only what it uses.

## Seasons

Groups start without a season. An owner or admin can set a name, start date and optional end date. Kickoff dates in Türkiye determine which matches count, including both endpoints. Changes apply to past and future matches. When ranges overlap, the active season takes priority within its dates, followed by the most recent start. Matches outside all seasons still count toward lifetime statistics.

## Four destinations

- **Maçlar** shows the upcoming match, signup time, venue and venue notes, remaining places, live squad, substitutes, calendar export (`.ics`) and results. Players can join, decline or leave. PostgreSQL serializes changes and promotes eligible substitutes in queue order, including when goalkeeper slots are reserved. The detail screen contains the roster, tactical pitch and post-match scoring and voting.
- **Kadro** shows each player's three most recent completed appearances in the group, with the newest result on the right. The average gives equal weight to each match with published votes in that window. Field players have five skills rated on a **1 to 10 point scale** (`1–10`, displayed as `1,0–10,0`). Goalkeepers keep their match records without skill ratings.
- **İstatistik** shows season and lifetime standings, scoring, assists, MVPs, form, attendance, head-to-head rivalries and playing partnerships.
- **Profil** contains personal details, profile photo, theme, privacy, sign-out and account deletion. Group administrators manage matches, invitations, guests, venues, seasons and defaults. Only owners assign roles and transfer ownership. Admins can remove regular players from the group, owners can also remove admins. Any player can report another player's name or photo from the player card; reports go to the support email and are reviewed within 24 hours.

## After a match

Organizers enter goals and assists for the whole lineup and save once. The official score is confirmed separately. For the latest completed, scored match with voting still open, ask participating players to rate others on launch or resume. Dismissing a prompt keeps the ballot available from the match. Each rated player receives one required overall match score (**Genel puan** on the **1–10 point scale**), which drives match points, averages and form. The optional skill scores start expanded and only update player cards when all five are set. After the last player, a dedicated MVP step presents the rated players so the voter can pick at most one MVP or continue without choosing one before reviewing and submitting. Players can skip individuals (with undo) or skip everyone; an empty response counts toward closing the vote and never becomes a zero rating.

Goalkeeper status at full time determines eligibility for match and skill ratings. Players recorded as goalkeepers receive neither. Goalkeepers can still vote.

**Takımlar** shows the formation with circular profile photos or initials in team colors. A football at the upper right marks a goal and a boot at the lower right marks an assist. Repeated contributions get a number. The lists below show full names and numerical totals. Zero counts stay hidden and assists follow the group setting.

Once the match votes are published, each rated field player's average appears beneath their photo and beside their name in the team list. The badge uses one decimal place on the 1–10 scale. Players without votes and goalkeepers have no badge.

**Skor ve oy** shows the published **Oyuncu sıralaması** in the official points order. Members can also compare rated players by average rating, goals, assists or MVP votes and tap a player for the points breakdown.

## Team balance

The draw and the pitch balance indicator use the same calculation. The team-average comparison for field players gives 60% weight to the gap in overall skill and 40% to the gap in recent form from Kadro. Players without published ratings in their last three appearances use their overall skill for both measures. The draw also considers the strongest players, individual attributes, positions, squad sizes and goalkeeper allocation.

## Optional group modules

When enabled via `feature_toggles`, groups may unlock lightweight companion tools without cluttering the core four-tab match-day flow:

- **Soyunma Odası (`minigames`)**: Optional social and trivia games built strictly around the group's own roster and matches — such as *Kaptan Draftı* (live captain snake draft), *Maç İddiası* (pre-match score/MVP predictions), *Kim Bu?* (teammate guessing puzzle), *Gizli Görev* (matchday stat missions), and *Hangisi Daha Yüksek?* (teammate stat streaks). Arcade reflex games such as penalty shootouts are intentionally excluded.
- **Saha Hesabı (`fee_ledger`)** splits the pitch fee and lets players copy the IBAN. Players in the main squad who owe a share can tap **Ödedim** to mark themselves as paid and **Geri al** to withdraw their own report. Organizers can see who reported a payment and correct any entry. Abonman never processes payments, holds funds, or connects to payment gateways.

## Boundaries

Keep match-day actions fast, uncluttered, readable one-handed, and usable in a dark venue. Keep the four-tab navigation intact and never let optional modules delay RSVP or squad checks. Use natural Turkish copy and complete Turkish glyphs. No public discovery, no in-app payment processing, no match photo galleries, and no arcade penalty mini-games. Wide screens (`>= 900px` on tablets and browsers) use a side rail for the same four destinations. Shared invitations include an HTTPS link and a plain code for existing app installs. Match links require group membership. Realtime updates require an active app. Native background push is a separate integration.
