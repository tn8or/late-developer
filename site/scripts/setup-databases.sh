#!/usr/bin/env bash
# Creates the databases at Cloudflare for the anonymous statistics and for the
# errors people send, in the EU, and their tables. One that is there already is
# left as it is. Changes nothing else, and is safe to run again.
#
#   site/scripts/setup-databases.sh
#
# Needs Node. Opens the browser to sign in to Cloudflare if you aren't already.
set -euo pipefail
cd "$(dirname "$0")/.."

export CLOUDFLARE_ACCOUNT_ID=41d50f6affa3ee547a0a40ce3ced46a9   # the same as in wrangler.jsonc
wrangler() { npx --yes wrangler@4.177.0 "$@"; }

# Works in a folder of its own, so no file in the repository is changed.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R migrations migrations-errors "$work/"
cd "$work"

wrangler whoami --json >/dev/null 2>&1 || wrangler login

id_of() { # name; prints nothing if there is no such database
  wrangler d1 list --json >list.json
  node -e '
    const all = JSON.parse(require("node:fs").readFileSync("list.json", "utf8"));
    console.log(all.find(({ name }) => name === process.argv[1])?.uuid ?? "")' "$1"
}

ids=
for name in latedeveloper-statistics-staging latedeveloper-statistics latedeveloper-errors-staging latedeveloper-errors; do
  tables=migrations
  [[ $name = latedeveloper-errors* ]] && tables=migrations-errors
  id=$(id_of "$name")
  if [ -z "$id" ]; then
    # The EU can only be chosen now, never later.
    wrangler d1 create "$name" --jurisdiction eu --update-config=false
    id=$(id_of "$name")
    [ -n "$id" ] || { echo "$name was not created."; exit 1; }
  fi
  cat >wrangler.json <<JSON
{ "name": "setup", "d1_databases": [{ "binding": "DATABASE", "database_name": "$name", "database_id": "$id", "migrations_dir": "$tables" }] }
JSON
  wrangler d1 migrations apply DATABASE --remote
  rm wrangler.json
  ids="$ids$name  $id"$'\n'
done

printf '\nReady:\n%s' "$ids"
