#!/bin/sh
# Runs UseDebounce.tla under React 18 and 19, StrictMode on and off, for a few
# option sets. Needs manyan 0.38.0 on PATH (or MANYAN=/path/to/manyan).
# Prints the exit status of each run: 0 holds, 12 an invariant is violated.
cd "$(dirname "$0")"
M=${MANYAN:-manyan}
LIB=-DTLA-Library=../../modules
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
run() { # name, then NAME=value overrides for the cfg
  name=$1; shift
  cp UseDebounce.cfg "$tmp/$name.cfg"
  for kv in "$@"; do
    k=${kv%%=*}
    sed -i "s/^  $k = .*/  $k = ${kv#*=}/" "$tmp/$name.cfg"
  done
  "$M" $LIB -noGenerateSpecTE -config "$tmp/$name.cfg" UseDebounce.tla >"$tmp/$name.out" 2>&1
  printf '%-52s exit %s %s\n' "$name" $? "$(grep -m1 -o 'Invariant [A-Za-z]* is violated' "$tmp/$name.out")"
}
for major in 18 19; do
  for strict in TRUE FALSE; do
    for flush in TRUE FALSE; do
      run "React$major strict=$strict flushOnExit=$flush mountCall" ReactMajor=$major StrictMode=$strict FlushOnExit=$flush MountCall=TRUE
      run "React$major strict=$strict flushOnExit=$flush no mountCall" ReactMajor=$major StrictMode=$strict FlushOnExit=$flush MountCall=FALSE
    done
    run "React$major strict=$strict leading trailing maxWait=3" ReactMajor=$major StrictMode=$strict Leading=TRUE MaxWait=3 FlushOnExit=FALSE
    run "React$major strict=$strict throttle (maxWait=wait=2)" ReactMajor=$major StrictMode=$strict Leading=TRUE MaxWait=2 FlushOnExit=FALSE
    run "React$major strict=$strict leading only" ReactMajor=$major StrictMode=$strict Leading=TRUE Trailing=FALSE FlushOnExit=FALSE
  done
done

# The hide and show of <Activity>, React 19 only.
for fixed in FALSE TRUE; do
  for strict in TRUE FALSE; do
    name="Activity React19 strict=$strict fixed=$fixed"
    cp UseDebounceActivity.cfg "$tmp/a.cfg"
    sed -i "s/^  StrictMode = .*/  StrictMode = $strict/;s/^  Fixed = .*/  Fixed = $fixed/" "$tmp/a.cfg"
    "$M" $LIB -noGenerateSpecTE -config "$tmp/a.cfg" UseDebounceActivity.tla >"$tmp/a.out" 2>&1
    printf '%-52s exit %s %s\n' "$name" $? "$(grep -m1 -o 'Invariant [A-Za-z]* is violated' "$tmp/a.out")"
  done
done
