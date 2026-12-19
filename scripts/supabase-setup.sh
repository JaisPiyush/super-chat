#!/usr/bin/env bash
# Links the repo to the cloud Supabase project (free tier) and applies migrations.
# Credentials come from .env (see .env.example). Usage:
#   scripts/supabase-setup.sh           # link + push migrations in supabase/migrations
#   scripts/supabase-setup.sh run ...   # flutter run with SUPABASE_* dart-defines, extra args passed to flutter
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f .env ] || { echo "Missing .env (copy .env.example)"; exit 1; }
set -a; . ./.env; set +a

: "${SUPABASE_URL:?Set SUPABASE_URL in .env}"
: "${SUPABASE_ANON_KEY:?Set SUPABASE_ANON_KEY in .env}"

if [ "${1:-}" = "run" ]; then
  shift
  exec flutter run \
    --dart-define=SUPABASE_URL="$SUPABASE_URL" \
    --dart-define=SUPABASE_ANON_KEY="$SUPABASE_ANON_KEY" "$@"
fi

command -v supabase >/dev/null || { echo "Install the Supabase CLI: brew install supabase/tap/supabase"; exit 1; }
: "${SUPABASE_ACCESS_TOKEN:?Set SUPABASE_ACCESS_TOKEN in .env (https://supabase.com/dashboard/account/tokens)}"
: "${SUPABASE_DB_PASSWORD:?Set SUPABASE_DB_PASSWORD in .env (the database password of the project)}"
export SUPABASE_ACCESS_TOKEN SUPABASE_DB_PASSWORD

# https://<ref>.supabase.co -> <ref>
ref="${SUPABASE_PROJECT_REF:-}"
if [ -z "$ref" ]; then
  ref=$(echo "$SUPABASE_URL" | sed -E 's#^https?://([^.]+)\..*$#\1#')
fi
echo "Linking project $ref"
supabase link --project-ref "$ref" --password "$SUPABASE_DB_PASSWORD"
supabase db push --password "$SUPABASE_DB_PASSWORD"
echo "Done."
