# Abonman repository guidelines

Read PRODUCT.md and DESIGN.md first. Abonman is a mobile-only Flutter project for Android and iOS. Keep all user-facing copy in natural Turkish.

- Use the pinned Flutter version from .metadata and commit pubspec.lock. Run flutter pub get, dart format lib test, flutter analyze and flutter test. Use flutter run --dart-define-from-file=.env for development.
- Keep app startup and navigation in lib/main.dart, shared controls and theme in lib/core.dart, lib/widgets.dart and lib/theme.dart, and features in lib/matches, lib/game, lib/people and lib/management. Use standard Dart naming and formatter conventions.
- Keep tenant checks in PostgreSQL RLS and functions. Every group-specific query must also target the selected group. Use the existing atomic registration RPCs. Never compute a user's place in the queue on the client.
- Add sequential migrations under supabase/migrations. Test on an isolated database before deploying. The SQL smoke test is documented in README.md. Verify a filled match, waitlist, promotion after cancellation and cross-group isolation for roster changes.
- Only public client configuration belongs in .env. Keep credentials, signing keys, session data and private account files out of Git.
- Use lowercase imperative commit prefixes like feat: and fix:. Include test results, screenshots and any required backend steps in PRs.
