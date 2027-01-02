#!/bin/sh
# Runs each model on React 18 and 19, StrictMode on and off, and checks the exit code.
# Usage: ./run.sh [model]   (needs manyan and `manyan -add https://github.com/soasme/React.tla` done)
cd "$(dirname "$0")"
tmp=$(mktemp -d)
bad=0
only=$1
# model, expected exit, then NAME=VALUE constants to set
run() {
  model=$1; want=$2; shift 2
  [ -n "$only" ] && [ "$only" != "$model" ] && return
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
run ReduxZombie 0 'Mode="list"'                  # parent and child both select: no zombie render
run ReduxZombie 0 'Mode="transition"'            # the render that throws is retried with the transition, as in real React
run ReduxSubscription 0                          # the Subscription tree: holds
run ReduxSubscription 0 LayoutDispatch=TRUE      # a dispatch in a layout effect on mount
run ReduxSubscription 0 PassiveDispatch=TRUE     # a dispatch in a passive effect on mount
run ReduxSubscription 12 Broken=TRUE             # sanity: without React's re-check after subscribing it fails
run ReduxSelector 0 'Eq="same"'                  # the default equalityFn (===): holds
run ReduxSelector 12 'Eq="size"'                 # BUG 1: a lossy equalityFn compares across selectors and stores
run ReduxSelector 0 'Eq="size"' Keep=TRUE        # fix holds: compare only with the same selector and store
rm -rf "$tmp"
exit $bad
