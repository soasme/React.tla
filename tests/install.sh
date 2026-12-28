#!/bin/sh
# A project outside the repo takes the committed React.tla with tlasm, and
# checks a spec that extends it, with nothing but tlasm_modules/ to find it.
set -eu
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
commit=$(git -C "$root" rev-parse HEAD)
manyan=${MANYAN:-manyan}
project=$(mktemp -d)
trap 'rm -rf "$project"' EXIT
cp "$root"/examples/StaleSearch.tla "$root"/examples/StaleSearchFixed.tla \
   "$root"/examples/StaleSearchFixed.cfg "$project"
cd "$project"
cat > tlasm.json <<END
{
  "tlasm": 1,
  "dependencies": {"React": {"git": "file://$root", "commit": "$commit"}},
  "models": [{"spec": "StaleSearchFixed.tla"}]
}
END
"$manyan" -sync
"$manyan" -test
"$manyan" -sync -locked
