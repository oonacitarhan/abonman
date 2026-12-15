#!/usr/bin/env bash
set -euo pipefail

: "${SUPABASE_URL:?Configure SUPABASE_URL in Vercel}"
: "${SUPABASE_ANON_KEY:?Configure SUPABASE_ANON_KEY in Vercel}"
: "${WEB_URL:?Configure WEB_URL in Vercel}"
[[ "$SUPABASE_URL" == https://* && "$WEB_URL" == https://* ]] || exit 1
[[ "$SUPABASE_ANON_KEY" == sb_publishable_* ]] || {
  echo 'Use the public Supabase publishable key for this web build.' >&2
  exit 1
}

version=3.50.3
sdk="$PWD/node_modules/.cache/flutter-$version"
if [[ ! -x "$sdk/bin/flutter" ]]; then
  git clone --depth 1 --branch "$version" https://github.com/flutter/flutter.git "$sdk"
fi
export PATH="$sdk/bin:$PATH"
export FLUTTER_SUPPRESS_ANALYTICS=true
flutter pub get --enforce-lockfile
flutter build web --release --no-pub --no-web-resources-cdn --web-content-hash \
  --dart-define="SUPABASE_URL=$SUPABASE_URL" \
  --dart-define="SUPABASE_ANON_KEY=$SUPABASE_ANON_KEY" \
  --dart-define="WEB_URL=$WEB_URL"
