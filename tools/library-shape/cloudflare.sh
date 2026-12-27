#!/usr/bin/env bash
# The temporary database and Worker at Cloudflare that test builds send library summaries to (LATE-83).
# Everything it makes is called latedeveloper-library-shape-temporary, and it changes nothing else.
#
#   tools/library-shape/cloudflare.sh setup    make both. Safe to run again
#   tools/library-shape/cloudflare.sh show     print what has come in
#   tools/library-shape/cloudflare.sh remove   delete both for good (LATE-84)
#
# Needs Node. Opens the browser to sign in to Cloudflare if you aren't already.
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in setup | show | remove) ;; *) sed -n '2,10s/^# \{0,1\}//p' cloudflare.sh; exit 1 ;; esac

name=latedeveloper-library-shape-temporary
wrangler() { npx --yes wrangler@4.177.0 "$@"; }

# Works in a folder of its own, so no file in the repository is changed.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp worker.js answers.json schema.sql wrangler.json "$work/"
cd "$work"
export CLOUDFLARE_ACCOUNT_ID=41d50f6affa3ee547a0a40ce3ced46a9   # the same as in wrangler.json

wrangler whoami --json >/dev/null 2>&1 || wrangler login

find_id() { # sets id, empty if there is no such database
  mv wrangler.json aside.json   # its id isn't filled in yet
  wrangler d1 list --json >list.json
  mv aside.json wrangler.json
  id=$(node -e '
    const all = JSON.parse(require("node:fs").readFileSync("list.json", "utf8"));
    console.log(all.find(({ name }) => name === process.argv[1])?.uuid ?? "")' "$name")
}
fill_in_id() { sed -i.bak "s/filled-in-by-cloudflare.sh/$id/" wrangler.json; }

case "${1:-}" in
  setup)
    find_id
    if [ -z "$id" ]; then
      # The EU can only be chosen now, never later.
      mv wrangler.json aside.json
      wrangler d1 create "$name" --jurisdiction eu --update-config=false
      mv aside.json wrangler.json
      find_id
      [ -n "$id" ] || { echo "The database was not created."; exit 1; }
    fi
    fill_in_id
    wrangler d1 execute SHAPES --remote --yes --file schema.sql
    wrangler deploy
    printf '\nReady. It stops accepting on 15 February 2027. Remove it afterwards with: %s remove\n' "$0"
    ;;
  show)
    find_id
    [ -n "$id" ] || { echo "There is no such database."; exit 1; }
    fill_in_id
    wrangler d1 execute SHAPES --remote --json --command "SELECT * FROM shapes"
    ;;
  remove)
    find_id
    [ -z "$id" ] || fill_in_id
    wrangler delete --name "$name" || echo "The Worker was not deleted. Is it gone already?"
    # Asks first.
    [ -z "$id" ] || wrangler d1 delete "$name"
    ;;
esac
