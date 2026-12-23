#!/usr/bin/env bash
# Run the PostgreSQL fixtures without sudo, customer connections or shared databases.
set -euo pipefail
cd "$(dirname "$0")/.."
bin="${PG_BINDIR:-$(pg_config --bindir)}"
root=$(mktemp -d)
mkdir -m 700 "$root/socket"
"$bin/initdb" -D "$root/data" --auth-local=trust --auth-host=reject --locale=C -E UTF8 >/dev/null
"$bin/pg_ctl" -D "$root/data" -l "$root/server.log" -o "-k $root/socket -c listen_addresses=''" start
trap '"$bin/pg_ctl" -D "$root/data" stop' EXIT
export MARY_DISPOSABLE_PG_SOCKET="$root/socket"
env -i PATH="$PATH" psql -X -h "$root/socket" -d postgres -v ON_ERROR_STOP=1 \
  -c 'create role anon; create role authenticated; create role service_role;'
node --test tests/*.test.mjs packages/booking/*.test.mjs
