# Abonman

Abonman is a Turkish-language Flutter app for private amateur football groups on Android, iOS and the web. A player can belong to several groups, organize a weekly match with one and play in another. Start with 100–200 players across groups. Invitations stay private. There is no public marketplace or paid tier.

## First use

Register with a display name, password, and a username, email address or both. Enter an invitation code, paste a link, create a new group, or skip this step and join later with a code. Keep group permissions and results separate. Turkish wall-clock time determines match and registration times.

After registration each player selects their positions and preferred foot. The first position is primary. A shirt number from 1 to 99 and a profile photo are optional. Setup belongs to the account and resumes on the next sign-in if unfinished.

## Groups

Tap the group name above any main tab to switch, join or create a group. Switching keeps the current tab and reloads its data for the selected group. Players with no memberships can join or create a group from **Gruplarım**.

Members and admins can leave the selected group after confirming. Existing cancellation rules protect locked or started matches. Returning with a valid invitation restores past results as a regular member. Owners must transfer ownership before leaving. Only the current owner can permanently delete a group by typing its name. Player accounts and other groups stay intact.

## Seasons

Groups start without a season. An owner or admin can set a name, start date and optional end date. Kickoff dates in Türkiye determine which matches count, including both endpoints. Changes apply to past and future matches. When ranges overlap, the active season takes priority within its dates, followed by the most recent start. Matches outside all seasons still count toward lifetime statistics.

## Four destinations

- **Maçlar** shows the upcoming match, signup time, venue, remaining places, live squad, substitutes and results. Players can join, decline or leave. PostgreSQL serializes changes and promotes eligible substitutes in queue order, including when goalkeeper slots are reserved. The detail screen contains the roster, tactical pitch and post-match scoring and voting.
- **Kadro** shows each player's three most recent completed appearances in the group, with the newest result on the right. The average gives equal weight to each match with published votes in that window. Field players have five skills rated from one to five stars. Goalkeepers keep their match records without skill ratings.
- **İstatistik** shows season and lifetime standings, scoring, assists, MVPs, form, attendance and playing partnerships.
- **Profil** contains personal details, profile photo, theme, privacy, sign-out and account deletion. Group administrators manage matches, invitations, guests, venues, seasons and defaults. Only owners assign roles and transfer ownership.

## After a match

Organizers enter goals and assists for the whole lineup and save once. The official score is confirmed separately. For the latest completed, scored match with voting still open, ask participating players to rate others on launch or resume. Dismissing a prompt keeps the ballot available from the match. Players can skip individuals, skip everyone or choose an MVP from the players they rated. An empty response counts toward closing the vote and never becomes a zero rating.

A goalkeeper slot or a primary goalkeeper position excludes the player from receiving skill ratings. Goalkeepers can still vote. Outfield ratings use pace, shooting, passing, defending and physical ability.

## Team balance

The draw and the pitch balance indicator use the same calculation. The team-average comparison for field players gives 60% weight to the gap in overall skill and 40% to the gap in recent form from Kadro. Players without published ratings in their last three appearances use their overall skill for both measures. The draw also considers the strongest players, individual attributes, positions, squad sizes and goalkeeper allocation.

## Boundaries

Keep match-day actions fast, readable one-handed, and usable in a dark venue. Use natural Turkish copy and complete Turkish glyphs. No mini-games, public discovery, payments or match galleries. Wide browser windows use a side menu for the same four destinations. Shared invitations include an HTTPS link and a plain code for existing app installs. Match links require group membership. Realtime updates require an active app. Native background push is a separate integration.
