#!/bin/sh
# Runs Dnd.tla under React 18 and 19, StrictMode on and off.
# Needs manyan 0.38.x on PATH (or MANYAN=/path/to/manyan).
# Prints the exit status of each run (0 holds, 12 an invariant is violated)
# and what it should be; exits 1 if any differs. Writes nothing into the
# repository. The Fixed runs explore the whole space and take minutes each;
# FAST=1 skips them.
cd "$(dirname "$0")"
M=${MANYAN:-manyan}
LIB=-DTLA-Library=$(cd ../../modules && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bad=0
# run EXPECTED "INVARIANT ..." NAME=value ...
run() {
  want=$1; invs=$2; shift 2
  sed -e '/^INVARIANT /d' Dnd.cfg > "$tmp/Dnd.cfg"
  for i in $invs; do echo "INVARIANT $i" >> "$tmp/Dnd.cfg"; done
  for kv in "$@"; do sed -i "s/^  ${kv%%=*} = .*/  ${kv%%=*} = ${kv#*=}/" "$tmp/Dnd.cfg"; done
  cp Dnd.tla "$tmp/"
  (cd "$tmp" && "$M" $LIB -noGenerateSpecTE -config Dnd.cfg Dnd.tla >out.txt 2>&1)
  code=$?
  [ "$code" = "$want" ] && ok=ok || { ok=UNEXPECTED; bad=1; }
  printf '%-70s %-26s exit %-3s (expected %s) %s\n' "$*" "$(echo $invs | cut -c1-26)" "$code" "$want" "$ok"
}
for major in 18 19; do
  for strict in TRUE FALSE; do
    o="ReactMajor=$major StrictMode=$strict"
    # The code as it is. Each of these is a bug of the write-up.
    run 12 NoMeasuringAtRest        $o                      # bug 1
    run 12 NoCallbackAfterUnmount   $o                      # bug 2
    run 12 NoListenerAfterUnmount   $o                      # bug 2
    run 12 OneOutcomePerDrag        $o                      # bug 3
    run 12 AbortOnce                $o                      # bug 3
    run 12 KeyboardListenerReleased $o                      # bug 4
    # Without the unmount, nothing is left running or called after it.
    run 0 "NoCallbackAfterUnmount NoListenerAfterUnmount" $o MaxToggles=0 Cancelable=FALSE Delay=FALSE
    if [ -z "$FAST" ]; then
      # With the fixes, every invariant holds.
      run 0 "NoMeasuringAtRest NoCallbackAfterUnmount NoListenerAfterUnmount EndedSensorIsDeaf KeyboardListenerReleased AbortOnce OneOutcomePerDrag" $o Fixed=TRUE
    fi
  done
done
exit $bad
