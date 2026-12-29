#!/usr/bin/env bash
# Checks each invariant of a model on its own, under React 18 and 19, with
# StrictMode on and off, and prints one line for each. Usage:
#   ./run.sh Model [Constant=Value ...]
# such as ./run.sh Sonner "Ids={2}" MaxOps=2 FrameGap=FALSE
# INVARIANTS="A B" checks only those; TIMEOUT=200 gives each check that many
# seconds (a check that does not end says so). Needs manyan 0.38.0 on PATH, or
# set MANYAN. The React.tla modules are found from ../../modules, or from
# TLA_LIBRARY.
set -u
model=$1
shift
here=$(cd "$(dirname "$0")" && pwd)
lib=${TLA_LIBRARY:-$here/../../modules}
manyan=${MANYAN:-manyan}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
invariants=${INVARIANTS:-$(sed -n 's/^INVARIANT //p' "$here/$model.cfg")}
for major in 18 19; do
  for strict in TRUE FALSE; do
    for inv in $invariants; do
      sed -e '/^INVARIANT /d' -e '/^ALIAS /d' \
          -e "s/ReactMajor = .*/ReactMajor = $major/" \
          -e "s/StrictMode = .*/StrictMode = $strict/" \
          -e "s/Trace = .*/Trace = FALSE/" "$here/$model.cfg" > "$tmp/$model.cfg"
      for kv in "$@"; do sed -i "s/^  ${kv%%=*} = .*/  ${kv%%=*} = ${kv#*=}/" "$tmp/$model.cfg"; done
      echo "INVARIANT $inv" >> "$tmp/$model.cfg"
      cp "$here/$model.tla" "$tmp/"
      (cd "$tmp" && timeout "${TIMEOUT:-3600}" "$manyan" -DTLA-Library="$lib" -noGenerateSpecTE "$model.tla" > out.txt 2>&1)
      case $? in
        0) r="holds" ;;
        12) r="VIOLATED" ;;
        124) r="no result within ${TIMEOUT:-3600} s" ;;
        *) r="ERROR (see output)"; cat "$tmp/out.txt" ;;
      esac
      printf 'React %s StrictMode=%-5s %-28s %s\n' "$major" "$strict" "$inv" "$r"
    done
  done
done
