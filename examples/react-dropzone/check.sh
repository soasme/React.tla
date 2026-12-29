#!/bin/sh
# Runs the models of this directory under React 18 and 19, StrictMode on and
# off. Needs manyan 0.38.x on PATH (or MANYAN=/path/to/manyan).
# Prints the exit status of each run: 0 holds, 12 an invariant is violated.
# Writes nothing into the repository. The four Fixed runs take about a
# minute each; FAST=1 skips them.
cd "$(dirname "$0")"
M=${MANYAN:-manyan}
LIB=-DTLA-Library=../../modules
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
run() { # spec, label, then NAME=value overrides for the cfg
  spec=$1; name=$2; shift 2
  cp "$spec.cfg" "$tmp/$spec.cfg"
  for kv in "$@"; do
    sed -i "s/^  ${kv%%=*} = .*/  ${kv%%=*} = ${kv#*=}/" "$tmp/$spec.cfg"
  done
  "$M" $LIB -noGenerateSpecTE -config "$tmp/$spec.cfg" "$spec.tla" >"$tmp/out" 2>&1
  status=$?
  printf '%-18s %-36s exit %s %s\n' "$spec" "$name" "$status" "$(grep -m1 -o 'Invariant [A-Za-z]* is violated' "$tmp/out")"
}
for major in 18 19; do
  for strict in TRUE FALSE; do
    o="ReactMajor=$major StrictMode=$strict"
    label="React $major strict=$strict"
    run DropzoneDrag     "$label" $o
    run DropzoneLate     "$label" $o
    run DropzoneDialog   "$label" $o
    run DropzoneRun      "$label" $o
    run DropzoneCancel   "$label" $o
    run DropzoneUnmount  "$label" $o
    if [ -z "$FAST" ]; then
      run DropzoneFixed  "$label fs=FALSE fixed" $o Fs=FALSE
      run DropzoneFixed  "$label fs=TRUE fixed" $o Fs=TRUE
    fi
  done
done
