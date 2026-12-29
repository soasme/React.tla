#!/bin/sh
# Runs the model on React 18 and 19, StrictMode on and off, one invariant at a time.
# Prints: invariant, config, exit status (12 = violated, 0 = holds).
# Usage: ./run.sh [extra constants as NAME=VALUE ...], e.g. ./run.sh StaleZero=TRUE
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for inv in InvalidationKept NoLostRetry NoStuckFetching ScreenIsQuery DataNeverGoesBack; do
  for react in 18 19; do
    for strict in FALSE TRUE; do
      cfg="$tmp/$inv-$react-$strict.cfg"
      sed -e "/^INVARIANT/d" -e "s/ReactMajor = .*/ReactMajor = $react/" -e "s/StrictMode = .*/StrictMode = $strict/" TanstackQuery.cfg > "$cfg"
      sed -i "1a INVARIANT $inv" "$cfg"
      for kv in "$@"; do
        k=${kv%%=*}; v=${kv#*=}
        sed -i "s/^  $k = .*/  $k = $v/" "$cfg"
      done
      out=$(manyan -DTLA-Library=../../modules -noGenerateSpecTE -config "$cfg" TanstackQuery.tla 2>&1)
      st=$?
      n=$(echo "$out" | sed -n 's/^\([0-9,]*\) states generated.*/\1/p' | tail -1)
      echo "$inv React $react StrictMode $strict $* -> exit $st ${n:+($n states)}"
    done
  done
done
