#!/usr/bin/env bash
# Only for a disconnected, disposable PG17 clone at the pilot baseline.
# Everything in the rehearsal transaction rolls back, even on connection loss.
set -euo pipefail
cd "$(dirname "$0")/.."
socket=${MARY_DISPOSABLE_PG_SOCKET:?Set the local PostgreSQL socket directory}
database=${MARY_REHEARSAL_DATABASE:?Set a disposable database name starting with mary_rehearsal}
[[ "$socket" = /* && "$socket" != *,* && "$database" =~ ^mary_rehearsal[a-z0-9_]*$ ]] || exit 1
db() {
  env -i PATH="$PATH" psql -XAtq -h "$socket" -d "$database" -v ON_ERROR_STOP=1 "$@"
}
check_baseline() {
  local result
  result=$(db -f docs/mary-v1/pilot-preflight.sql)
  [[ "$result" = '24|24|[]' ]] || { echo "Pilot mismatch: $result" >&2; exit 1; }
}
check_baseline
files=(supabase/migrations/20261221{210000,220000,230000,235900}_*.sql
       supabase/migrations/202612220{1,2,3,4,5,6}0000_*.sql
       supabase/migrations/20261223160000_mary_nautical_edits.sql)
[[ ${#files[@]} = 11 ]]
args=()
for f in "${files[@]}"; do
  [[ -f "$f" ]]
  if grep -Eiq '^[[:space:]]*(commit|rollback|end transaction|start transaction)[[:space:]]*;' "$f"; then exit 1; fi
  args+=(-f "$f")
done
before=$(db -f docs/mary-v1/readiness-audit.sql)
report=$(db -c "begin; set local lock_timeout='3s'; set local statement_timeout='30s';" \
  "${args[@]}" -f docs/mary-v1/readiness-audit.sql -c rollback)
after=$(db -f docs/mary-v1/readiness-audit.sql)
check_baseline
node --input-type=module - "$before" "$report" "$after" <<'JS'
import assert from 'node:assert/strict';
const [before,report,after]=process.argv.slice(2).map(value=>JSON.parse(value));
for(const key of ['context_migration','nautical_migration','erp_integration']){
 assert.equal(before.database[key],false,key);
 assert.equal(report.database[key],true,key);
}
assert.deepEqual(after.database,before.database);
for(const key of ['catalog','operations','channels']){
 assert.deepEqual(report[key],before[key]);
 assert.deepEqual(after[key],before[key]);
}
console.log('11 migrations applied and rolled back. Pilot objects and operational counts preserved.');
JS
