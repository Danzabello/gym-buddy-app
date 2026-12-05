#!/usr/bin/env bash
# Rehearse 20261205120000 + 20261205121000 on live inside transactions that abort (nothing persists).
#   dev/hygiene/p2e_streak_push_rehearse.sh
# Exit 0 only when every line is PASS. Same result parsing as suite/run.sh.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat "$root"/supabase/migrations/20261205120000_streak_reset_push.sql "$root"/supabase/migrations/20261205121000_reconcile_on_cancel.sql > "$tmp/mig.sql"
fails=0
for f in p2e_streak_push_grants p2e_streak_push_rehearsal; do
  python3 -c '
import sys
s, m = open(sys.argv[1]).read(), open(sys.argv[2]).read()
assert s.count("-- @@MIGRATION@@\n") == 1, "marker"
sys.stdout.write(s.replace("-- @@MIGRATION@@\n", m))' "$root/dev/hygiene/$f.sql" "$tmp/mig.sql" > "$tmp/$f.sql"
  supabase db query --linked -f "$tmp/$f.sql" > "$tmp/$f.out" 2>&1 || true
  echo "== $f"
  python3 -c '
import json, sys
raw = open(sys.argv[1]).read()
i = raw.find("{\"message\"")
msg = json.JSONDecoder().raw_decode(raw, i)[0]["message"] if i >= 0 else raw
if "SUITE_RESULTS" not in msg:
    print("FAIL no results (crash or connection):"); print(msg[-2000:]); sys.exit(0)
print(msg.split("SUITE_RESULTS\n", 1)[1].split("\nCONTEXT:", 1)[0])' "$tmp/$f.out" | tee "$tmp/$f.res"
  n=$(grep -c '^FAIL ' "$tmp/$f.res" || true)
  fails=$((fails + n))
done
echo "== total FAIL: $fails"
[[ $fails -eq 0 ]]
