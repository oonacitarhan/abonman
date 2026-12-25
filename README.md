# Abonman

Private Turkish football groups, squads and season results on Android, iOS and [the web](https://abonman.vercel.app). All three use the same Flutter project, Supabase accounts and group data. Vercel serves the compiled web app.

| Maçlar | Takımlar | Oyuncu kartı |
| --- | --- | --- |
| ![Match list](docs/screenshots/maclar-dark.png) | ![Pitch](docs/screenshots/game_pitch.png) | ![Card](docs/screenshots/people_dark.png) |

These previews use sample players and scores. See the roster in [dark](docs/screenshots/roster-dark.png) and [light](docs/screenshots/roster-light.png) themes, [player setup](docs/screenshots/player-setup.png), [season dates](docs/screenshots/season-editor.png), the [light match list](docs/screenshots/maclar-light.png), [match totals](docs/screenshots/match-totals.png), [voting](docs/screenshots/game_vote.png) and [individual rankings](docs/screenshots/ballot-results.png).

## Joining the project on a Mac

Accept the GitHub collaborator invitation, then clone the repository.

```sh
git clone https://github.com/oonacitarhan/abonman.git
cd abonman
```

Ask the project owner for the client `.env` and place it here. If you received `Abonman-env.zip`, run `unzip -n ~/Downloads/Abonman-env.zip` from this directory. Check with `ls -a`. Follow the iOS setup below and create your own player account. A group invite code lets you join the same group as another developer. For an isolated test, create a new group.

For changes, start a branch from an up-to-date `main`, run the checks under Verification and open a pull request. Keep signing settings and local files out of commits. Both devices use the same live database. Coordinate backend changes before applying migrations or deploying functions.

## Run locally

1. Install Flutter **3.50.3** stable (Dart 3.14.3). Use the same SDK on both computers and commit `pubspec.lock`.
2. Clone the repository or unzip the source. Put the shared **.env** next to **pubspec.yaml**. Finder hides dotfiles by default. Press Cmd + Shift + . to show them.
3. From that folder, run the following commands with an emulator, simulator or device available.

```sh
flutter doctor -v
flutter pub get
flutter devices
flutter run --dart-define-from-file=.env
```

Pass `-d DEVICE_ID` when there are multiple devices. Rebuild after changing .env. To use the VS Code Flutter extension, select the Abonman launch configuration.

The shared `.env` contains the public **SUPABASE_URL**, **SUPABASE_ANON_KEY** (publishable key) and **WEB_URL** (HTTPS origin without a trailing slash). **VERCEL_ORG_ID** and **VERCEL_PROJECT_ID** identify the deployment for maintainers. These IDs grant no access. Never put service-role keys, database passwords, signing credentials or Vercel tokens here. Local builds need no dashboard login. Use a separate group for tests and an isolated database for destructive testing.

### Web and Vercel

```sh
flutter run -d chrome --dart-define-from-file=.env
flutter build web --release --no-web-resources-cdn --web-content-hash --dart-define-from-file=.env
```

The Vercel project **abonman** deploys pushes to `main` at [abonman.vercel.app](https://abonman.vercel.app). It uses `vercel.json` and `tool/build_web.sh` to build the pinned Flutter release and serve only `build/web`. Configure the three public app values above in Vercel project settings. Keep the shared file out of Git. The account functions accept the production origin and HTTP localhost development servers. Preview domains need explicit approval in `supabase/functions/_shared/cors.ts` before testing username login, signup or account deletion there.

Shared links use `/davet/CODE` and `/mac/UUID`. A direct visit or refresh loads Flutter. Players can paste the same invitation code in the mobile app. Old `abonman://` links still work on installed devices.

Installed apps open these HTTPS links directly. iOS uses the `applinks:abonman.vercel.app` entitlement and `web/.well-known/apple-app-site-association` for team J6KMZQ3J2M. Android uses an `autoVerify` intent filter and `web/.well-known/assetlinks.json`. That file lists the SHA-256 fingerprints of two development signing certificates. Add the release and Google Play signing fingerprints before Play distribution. Each developer's debug fingerprint is needed for local verification. Without the app, links open the web app. If you change the domain or bundle identifier, update both files, the entitlement and the manifest.

The [Kadrodayım artwork](assets/brand/app-icon.svg) is the source for the app mark, launcher and startup images. Keep the iOS app icons square and opaque. When replacing the artwork, update the web icon URLs in both `web/index.html` and `web/manifest.json` so returning players pick up the new images.

### iPhone and iPad

Use a Mac with Flutter, Xcode and its iOS platform installed. Resolve iOS entries from `flutter doctor -v`, including CocoaPods if requested. Deployment target is iOS 15. Start a simulator with `open -a Simulator`, then run the commands above.

For an actual iPhone, open `ios/Runner.xcworkspace` in Xcode. Choose Runner → Signing & Capabilities, enable automatic signing and select a development team. The proposed identifier is **app.abonman.mobile**. If unavailable, agree on a unique identifier and update it for all Runner build configurations. Keep signing accounts, certificates and provisioning profiles local. Trust the Mac and enable Developer Mode on the phone if prompted. Run from Flutter so the public configuration is supplied.

```sh
flutter build ios --simulator --dart-define-from-file=.env
```

This command checks a simulator build.

#### TestFlight

Signing stays local. Copy `ios/Flutter/Signing.xcconfig.example` to `ios/Flutter/Signing.xcconfig`, which Git ignores, and set `DEVELOPMENT_TEAM`. Create the app in App Store Connect with the bundle identifier **app.abonman.mobile**. The app ships for iPhone only. Raise the build number after `+` in `pubspec.yaml` for every upload (`1.0.0+4` was the first App Store candidate), then build the IPA:

```sh
flutter build ipa --release --dart-define-from-file=.env --export-options-plist=ios/ExportOptions.plist
```

Automatic signing creates the distribution certificate and profile on the first run. Upload `build/ios/ipa/*.ipa` with the Transporter app, or open `build/ios/archive/Runner.xcarchive` and choose Distribute App → App Store Connect in Xcode. `ITSAppUsesNonExemptEncryption` is false because the app only uses standard HTTPS. Never share an Apple account or a signing identity in .env. Store listing, privacy answers and review notes are in [docs/app-store.md](docs/app-store.md).

### Android

Use Java 17 and the Android SDK with API 36. Install missing SDK packages listed by Flutter. Connect a phone with USB debugging or start an emulator.

```sh
flutter build apk --debug --dart-define-from-file=.env
```

The test APK is in `build/app/outputs/flutter-apk/app-debug.apk`. For Play distribution configure your own ignored `android/key.properties` with storeFile (path relative to android/), storePassword, keyAlias and keyPassword. Then run `flutter build appbundle --release --dart-define-from-file=.env`. Release builds do not silently fall back to debug signing.

## First group

Select **Yeni hesap oluştur** and enter your name, username or email, and password. Enter a group invitation code or link, leave it blank to join later, or choose **Davetim yok, grup kuracağım** and name a new group. Its first member becomes the owner. Share invitations from **Profil → Yönetim paneli**. Match times use Turkish local time.

After signup, choose at least one position and your preferred foot. Your first selection is your main position. A shirt number and photo are optional. Players without a group then see [**Gruplarım**](docs/screenshots/join-later.png) and can join or create one. **Hesabımı sil** is available during setup, on the empty group screen and in **Profil**. Edit your details from **Profil → Düzenle** or **Profil → Profil fotoğrafı**.

Tap the **group name** above any tab to [switch groups](docs/screenshots/groups-dark.png), join with an invitation, or create a group. The checkmark identifies the active group.

- **Gruptan ayrıl** cancels upcoming registrations and promotes eligible substitutes. If a match blocks cancellation, the whole operation rolls back. A valid invitation restores the same player history without restoring admin access.
- Owners can use [**Kuruculuğu devret**](docs/screenshots/groups-light.png) to choose a successor before leaving. **Grubu sil** requires the owner to [type the current name](docs/screenshots/delete-light.png) and permanently removes the group's data for everyone.

Owners and admins create or edit seasons in **Profil → Yönetim paneli → Sezonlar**. Both dates are inclusive in Türkiye. The end date can be left open. Date changes also recalculate past matches. An active season opens by default in the standings and takes priority if ranges overlap. Without a matching active season, the most recently started matching season wins. Matches outside these dates appear in all-time statistics.

## After the match

The **Takımlar** pitch shows goals and assists as ball and boot icons beside each player. After voting closes and results are published, a colored badge under each portrait shows the player's average match rating. In **Skor ve oy**, use **Oyuncu sıralaması** to sort by points, average rating, goals, assists or MVP votes.

In the match's **Skor ve oy** tab, organizers can use **Golleri ve asistleri düzenle** to adjust every player's totals in one list. Save once, then use **Skoru gir** to confirm the score and complete the match. The goal counters and the official score can differ, for example when a scorer is unknown.

Players who took part get a prompt on launch or resume while voting is open. **Şimdi değil** dismisses it on that device. The ballot stays accessible from the match. **Atla** skips one player. **Puan vermeden bitir** records a response without giving anyone a score. The MVP pick is optional. Goalkeepers can vote but receive no skill ratings.

## Backend maintainers only

For existing installations, check the hosted migration history before applying missing [migrations](supabase/migrations) in order. This client requires [0021_overall_match_rating.sql](supabase/migrations/0021_overall_match_rating.sql) after 0019 and 0020, and [0022_remove_group_member.sql](supabase/migrations/0022_remove_group_member.sql) for removing players. It accepts an overall score without a skill breakdown and preserves support for older ballots. Apply it once, before releasing the client. Replaying it would overwrite newer overall scores on detailed ballots.

The hosted database already has [0023_block_players.sql](supabase/migrations/0023_block_players.sql) under the name `block_players`. For **Saha hesabı**, apply [0024_self_report_match_fees.sql](supabase/migrations/0024_self_report_match_fees.sql) once before releasing this client. With `fee_ledger` enabled, players can report their own share in **Kadro → Saha hesabı → Ödedim** and withdraw it with **Geri al**. Existing organizer records remain under organizer control.

For a **new empty project** apply migrations 0001–0024 in order using the Supabase CLI, then deploy the functions from the repository root.

```sh
supabase login
supabase link --project-ref YOUR_NEW_PROJECT
supabase db push
supabase functions deploy password-register
supabase functions deploy password-login
supabase functions deploy delete-account
```

Before updating an existing project compare migration history by name and SQL. The hosted project's original migration IDs are timestamps while repository files use sequential prefixes. Avoid replaying earlier migrations. The Edge runtime supplies SUPABASE_URL, SUPABASE_ANON_KEY and SUPABASE_SERVICE_ROLE_KEY. Public sign-in and registration validate requests and apply rate limits server-side. Account deletion verifies both the bearer session and password. Group ownership must be transferred before deleting an owner who still has other members.

Registration signs players in immediately without verifying email ownership. Treat email as a login identifier. Before broader distribution review signup abuse controls and privacy. HTTPS links open the installed app or else the web app. Native push needs additional platform configuration. Realtime currently updates the open app.

## Verification

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
deno test supabase/tests/cors_test.ts
```

For browser tests, run `flutter test --platform chrome --dart-define-from-file=.env test/web_test.dart`. On Windows, Flutter 3.50.3's test server can return 404 for CanvasKit and stall before the tests start. If this happens, use the Chrome run command above. Check that an invitation opens registration with the code filled in when signed out. After signing in, resize the window and check that **Kadro** opens from both the sidebar and the bottom tabs.

Optional isolated PostgreSQL tests use Node.js and a disposable PGlite database. No live data or user credentials are needed.

```sh
npm install --prefix supabase/tests --no-save --no-package-lock @electric-sql/pglite@0.6.3
node --test supabase/tests/match-flow.test.cjs
```

Before releases, test two devices with different accounts in a private group. Fill a 3v3, join as seventh player, withdraw a starter and check the promotion. Check team swaps, results, anonymous voting, image sharing, photo permissions and session persistence on Android, iOS and web.
