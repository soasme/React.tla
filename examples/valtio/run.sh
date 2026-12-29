#!/bin/sh
# Runs each model on React 18 and 19, StrictMode on and off, and checks the exit code.
# Usage: ./run.sh   (needs manyan 0.38.0 and `manyan -add https://github.com/soasme/React.tla` done)
cd "$(dirname "$0")"
tmp=$(mktemp -d)
bad=0
# model, expected exit, then NAME=VALUE constants to set
run() {
  model=$1; want=$2; shift 2
  for major in 18 19; do for strict in FALSE TRUE; do
    cp "$model.cfg" "$tmp/$model.cfg"
    sed -i -e "s/ReactMajor = .*/ReactMajor = $major/" -e "s/StrictMode = .*/StrictMode = $strict/" "$tmp/$model.cfg"
    for kv in "$@"; do
      sed -i -e "s/^  ${kv%%=*} = .*/  ${kv%%=*} = ${kv#*=}/" "$tmp/$model.cfg"
    done
    cp "$model.tla" "$tmp/"
    cp -r tlasm.json tlasm.lock tlasm_modules "$tmp/" 2>/dev/null
    (cd "$tmp" && manyan -noGenerateSpecTE "$model.tla" >out.txt 2>&1); code=$?
    if [ "$code" = "$want" ]; then ok=ok; else ok=UNEXPECTED; bad=1; fi
    echo "$model $* React $major StrictMode=$strict: exit $code (expected $want) $ok"
  done; done
}
run ValtioSnapshot 0 Sync=FALSE                       # batched notification: holds
run ValtioSnapshot 0 Sync=TRUE                        # sync notification: holds
run ValtioSnapshot 12 Broken=TRUE                     # sanity: without cb() it fails
run ValtioSnapshot 12 Sync=FALSE Thrower=TRUE         # BUG 2: a throwing sync listener first, batched useSnapshot
run ValtioSnapshot 12 Sync=TRUE Thrower=TRUE          # BUG 2: the same, sync useSnapshot
run ValtioSnapshot 0 Sync=FALSE Thrower=TRUE Isolate=TRUE  # fix holds
run ValtioSnapshot 0 Sync=TRUE Thrower=TRUE Isolate=TRUE   # fix holds
run ValtioSnapCache 12 Fixed=FALSE                    # BUG 1: throwing getter, cached partial snapshot
run ValtioSnapCache 0 Fixed=TRUE                      # fix holds
rm -rf "$tmp"
exit $bad
