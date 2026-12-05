#!/usr/bin/env bash
# Rehearse both rollbacks on live in one transaction that aborts: apply A, B; roll back B twice; roll back A twice;
# check that live's bodies (header md5s), ACLs, template text and trigger are back. Exit 0 only when every line is PASS.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
m=$root/supabase/migrations; d=$root/dev
md5() { echo "INSERT INTO pg_temp.h VALUES ('$1', (SELECT md5(pg_get_functiondef(to_regprocedure('$2')))));"; }
{
  echo "BEGIN;"
  echo "CREATE TEMP TABLE h (k text, v text);"
  md5 live_rec 'public.reconcile_stale_streaks()'; md5 live_nsu 'public.notify_streak_update()'
  cat "$m/20261205120000_streak_reset_push.sql"; md5 a_rec 'public.reconcile_stale_streaks()'
  cat "$m/20261205121000_reconcile_on_cancel.sql"
  cat "$d/rollback_20261205121000.sql" "$d/rollback_20261205121000.sql"; md5 rb_b_rec 'public.reconcile_stale_streaks()'
  echo "INSERT INTO pg_temp.h VALUES ('rb_b_gone', (to_regprocedure('public._reconcile_streaks(uuid)') IS NULL AND to_regprocedure('public.reconcile_my_streaks()') IS NULL)::text);"
  cat "$d/rollback_20261205120000.sql" "$d/rollback_20261205120000.sql"
  cat <<'SQL'
DO $t$
DECLARE r text[] := '{}'; x text;
  FUNCTION_ACL constant text := '{postgres=X/postgres,service_role=X/postgres}';
BEGIN
  r := r || (CASE WHEN (SELECT v FROM pg_temp.h WHERE k = 'live_rec') = 'a629e06c27e763ddf1ef71d9eb8f0ca8'
                   AND (SELECT v FROM pg_temp.h WHERE k = 'live_nsu') = 'b82ad216cc8e712d4bf240e0583ad326'
             THEN 'PASS' ELSE 'FAIL' END || ' live bodies still match the header md5s (no drift since 2026-12-05)');
  r := r || (CASE WHEN (SELECT v FROM pg_temp.h WHERE k = 'rb_b_rec') = (SELECT v FROM pg_temp.h WHERE k = 'a_rec')
                   AND (SELECT v FROM pg_temp.h WHERE k = 'rb_b_gone') = 'true'
             THEN 'PASS' ELSE 'FAIL' END || ' rollback B (run twice): reconcile_stale_streaks is A''s body again, _reconcile_streaks and reconcile_my_streaks gone');
  r := r || (CASE WHEN md5(pg_get_functiondef('public.reconcile_stale_streaks()'::regprocedure)) = 'a629e06c27e763ddf1ef71d9eb8f0ca8'
                   AND md5(pg_get_functiondef('public.notify_streak_update()'::regprocedure)) = 'b82ad216cc8e712d4bf240e0583ad326'
             THEN 'PASS' ELSE 'FAIL' END || ' rollback A (run twice): both bodies byte-identical to live (md5)');
  SELECT string_agg(title || ' / ' || body, ' | ') INTO x FROM push_templates WHERE key = 'streak_broken';
  r := r || (CASE WHEN x = 'Streak ended / {n} days with {team}. Start the next one today.' THEN 'PASS' ELSE 'FAIL' END || ' old template back -> ' || x);
  r := r || (CASE WHEN to_regprocedure('public._notify_streak_reset(uuid,uuid,uuid[])') IS NULL THEN 'PASS' ELSE 'FAIL' END || ' _notify_streak_reset gone');
  SELECT string_agg(p.oid::regprocedure::text || ' ' || p.proacl::text, '; ') INTO x FROM pg_proc p
  WHERE p.oid IN ('public.reconcile_stale_streaks()'::regprocedure, 'public.notify_streak_update()'::regprocedure);
  r := r || (CASE WHEN x NOT LIKE '%authenticated%' AND x NOT LIKE '%anon%' AND x NOT LIKE '%=X/postgres,=%' AND (length(x) - length(replace(x, FUNCTION_ACL, ''))) = 2 * length(FUNCTION_ACL)
             THEN 'PASS' ELSE 'FAIL' END || ' ACLs service-only -> ' || x);
  r := r || (CASE WHEN EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'on_streak_update' AND tgrelid = 'public.team_streaks'::regclass
                                AND tgfoid = 'public.notify_streak_update()'::regprocedure) THEN 'PASS' ELSE 'FAIL' END || ' on_streak_update still attached');
  RAISE EXCEPTION E'SUITE_RESULTS\n%', array_to_string(r, E'\n');
END $t$;
ROLLBACK;
SQL
} > "$tmp/rb.sql"
supabase db query --linked -f "$tmp/rb.sql" > "$tmp/rb.out" 2>&1 || true
python3 -c '
import json, sys
raw = open(sys.argv[1]).read()
i = raw.find("{\"message\"")
msg = json.JSONDecoder().raw_decode(raw, i)[0]["message"] if i >= 0 else raw
if "SUITE_RESULTS" not in msg:
    print("FAIL no results (crash or connection):"); print(msg[-2000:]); sys.exit(0)
print(msg.split("SUITE_RESULTS\n", 1)[1].split("\nCONTEXT:", 1)[0])' "$tmp/rb.out" | tee "$tmp/rb.res"
! grep -q '^FAIL' "$tmp/rb.res"
