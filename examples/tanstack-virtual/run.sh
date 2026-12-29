#!/bin/sh
# Checks FollowOnAppend.tla under React 18 and 19, StrictMode on and off, for each
# invariant, as the project's code is (Fixed = FALSE) and with the repair (Fixed = TRUE).
# Exit status of Manyan: 0 holds, 12 violated.
cd "$(dirname "$0")" || exit 1
cfg=$(mktemp)
for inv in NoYankWithoutAppend FollowOnlyAtEnd; do
  for fixed in FALSE TRUE; do
    for major in 18 19; do
      for strict in FALSE TRUE; do
        sed -e "s/^INVARIANT .*/INVARIANT $inv/" \
            -e "s/ReactMajor = .*/ReactMajor = $major/" \
            -e "s/StrictMode = .*/StrictMode = $strict/" \
            -e "s/Fixed = .*/Fixed = $fixed/" FollowOnAppend.cfg > "$cfg"
        out=$(manyan -DTLA-Library=../../modules -noGenerateSpecTE -config "$cfg" FollowOnAppend.tla 2>&1)
        status=$?
        states=$(printf '%s\n' "$out" | sed -n 's/^\([0-9]*\) states generated, \([0-9]*\) distinct.*/\1 generated, \2 distinct/p' | tail -1)
        echo "$inv Fixed=$fixed React $major StrictMode=$strict: exit $status ($states)"
      done
    done
  done
done
rm -f "$cfg"
