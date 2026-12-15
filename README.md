# Abonman

Private Turkish football groups, squads and season results on Android and iOS. Both platforms use one Flutter project and one Supabase backend. The app runs without a web server.

| Maçlar | Takımlar | Oyuncu kartı |
| --- | --- | --- |
| ![Match list](docs/screenshots/maclar-dark.png) | ![Pitch](docs/screenshots/game_pitch.png) | ![Card](docs/screenshots/people_dark.png) |

These previews use sample players and scores. See the roster in [dark](docs/screenshots/roster-dark.png) and [light](docs/screenshots/roster-light.png) themes, [player setup](docs/screenshots/player-setup.png), [season dates](docs/screenshots/season-editor.png), the [light match list](docs/screenshots/maclar-light.png) and [voting](docs/screenshots/game_vote.png).

## Joining the project on a Mac

Accept the GitHub collaborator invitation, then clone the repository.

```sh
git clone https://github.com/oonacitarhan/abonman.git
cd abonman
```

Ask the project owner for the client `.env` and place it here. If you received `Abonman-env.zip`, run `unzip -n ~/Downloads/Abonman-env.zip` from this directory. Check with `ls -a`. Follow the iOS setup below and create your own player account. A group invite code lets you join the same group as another developer. For an isolated test, create a new group.

For changes, start a branch from an up-to-date `main`, run the checks under Verification and open a pull request. Keep signing settings and local files out of commits. Both devices use the same live database. Coordinate backend changes before applying migrations or deploying functions.

## Run on either platform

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

The file has only **SUPABASE_URL** and **SUPABASE_ANON_KEY**. The second value can be a publishable key or legacy anon key. The values are compiled into the app. Never put service-role keys, database passwords, signing credentials, login lookup keys or Vercel tokens here. The mobile build needs no Supabase dashboard login. Friends who use the same file will see the same backend, so create a separate test group or use a separate Supabase project for destructive testing.

### iPhone and iPad

Use a Mac with Flutter, Xcode and its iOS platform installed. Resolve iOS entries from `flutter doctor -v`, including CocoaPods if requested. Deployment target is iOS 15. Start a simulator with `open -a Simulator`, then run the commands above.

For an actual iPhone, open `ios/Runner.xcworkspace` in Xcode. Choose Runner → Signing & Capabilities, enable automatic signing and select a development team. The proposed identifier is **app.abonman.mobile**. If unavailable, agree on a unique identifier and update it for all Runner build configurations. Keep signing accounts, certificates and provisioning profiles local. Trust the Mac and enable Developer Mode on the phone if prompted. Run from Flutter so the public configuration is supplied.

```sh
flutter build ios --simulator --dart-define-from-file=.env
flutter build ipa --release --dart-define-from-file=.env
```

The first command checks a simulator build. The second needs distribution signing and produces an archive and IPA for TestFlight. Neither an Apple account nor a signing identity should be shared in .env.

### Android

Use Java 17 and the Android SDK with API 36. Install missing SDK packages listed by Flutter. Connect a phone with USB debugging or start an emulator.

```sh
flutter build apk --debug --dart-define-from-file=.env
```

The test APK is in `build/app/outputs/flutter-apk/app-debug.apk`. For Play distribution configure your own ignored `android/key.properties` with storeFile (path relative to android/), storePassword, keyAlias and keyPassword. Then run `flutter build appbundle --release --dart-define-from-file=.env`. Release builds do not silently fall back to debug signing.

## First group

Select **Yeni hesap oluştur**, enter your name and username or email, then choose **Davetim yok, grup kuracağım**. Choose a group name and a password. The first member of that group becomes its owner. Share the invitation from **Profil → Yönetim paneli**. A player who already has an account can join from **Profil → Gruplarım**. Both the plain invitation code and an Abonman invitation link work. Match times are Turkish local time.

After signup, choose at least one position and your preferred foot. Your first selection is your main position. A shirt number and photo are optional. Change these later from **Profil → Düzenle** or **Profil → Profil fotoğrafı**.

Owners and admins create or edit seasons in **Profil → Yönetim paneli → Sezonlar**. Both dates are inclusive in Türkiye. The end date can be left open. Date changes also recalculate past matches. An active season opens by default in the standings and takes priority if ranges overlap. Without a matching active season, the most recently started matching season wins. Matches outside these dates appear in all-time statistics.

## Password recovery

Players who registered with an email address can use **Şifremi unuttum**. Enter the code in the app, choose a new password and sign in again. Username-only accounts have no recovery mailbox.

Configure this once per Supabase project. The iOS and Android builds use the existing client `.env` unchanged.

1. Verify a sender with the email provider and activate transactional SMTP. For Brevo, use its [SMTP setup](https://help.brevo.com/hc/en-us/articles/7924908994450-Send-transactional-emails-using-Brevo-SMTP). Use a dedicated SMTP key for Abonman.
2. In Supabase Authentication → Emails → SMTP Settings, enable custom SMTP. Set the verified address, sender name **Abonman**, host `smtp-relay.brevo.com`, port `587`, Brevo SMTP login and SMTP key. Store the key only in the provider and Supabase settings. Leave link tracking off.
3. On the hosted project, set **Reset password** under Email Templates to [recovery.html](supabase/templates/recovery.html) with subject **Abonman şifre sıfırlama kodun**. The app expects the numeric `{{ .Token }}`. The local template configuration in `supabase/config.toml` does not change the hosted project.
4. Test with a separate email account you control. Confirm a bad code fails, a correct one allows a new password, and the old password stops working. Check SMTP delivery logs and Supabase rate limits if delivery fails.

## Backend maintainers only

Existing mobile clients need only the configured project. For a **new empty project** apply migrations 0001–0014 in order using the Supabase CLI, then deploy the functions from the repository root.

```sh
supabase login
supabase link --project-ref YOUR_NEW_PROJECT
supabase db push
supabase functions deploy password-register
supabase functions deploy password-login
supabase functions deploy delete-account
```

Before updating an existing project compare migration history by name and SQL. The hosted project's original migration IDs are timestamps while repository files use sequential prefixes. Avoid replaying earlier migrations. The Edge runtime supplies SUPABASE_URL, SUPABASE_ANON_KEY and SUPABASE_SERVICE_ROLE_KEY. Public sign-in and registration validate requests and apply rate limits server-side. Account deletion verifies both the bearer session and password. Group ownership must be transferred before deleting an owner who still has other members.

The inherited immediate sign-in registration flow does not verify email ownership. Anyone who controls the registered mailbox can recover the account. Before public distribution add signup email verification, abuse monitoring, and a privacy review. Custom URLs (`abonman://davet/CODE`, `abonman://mac/UUID`) require the app and some chat clients display them as plain text. Native push and verified HTTPS links need additional platform and domain configuration. Realtime currently updates the open app. Old web deployments, if any, must be retired separately.

## Verification

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

Optional isolated PostgreSQL tests use Node.js and a disposable PGlite database. No live data or user credentials are needed.

```sh
npm install --prefix supabase/tests --no-save --no-package-lock @electric-sql/pglite@0.6.3
node --test supabase/tests/match-flow.test.cjs
```

Before releases, test two devices with different accounts in a private group. Fill a 3v3, join as seventh player, withdraw a starter and check the promotion. Check team swaps, results, anonymous voting, image sharing, photo permissions and session persistence on both platforms.
