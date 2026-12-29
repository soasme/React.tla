#!/bin/sh
# Checks each invariant of FormState on its own under React 18 and 19, with
# StrictMode on and off, with Fixed=FALSE (the code as written) and Fixed=TRUE.
# Expected: exit 12 (the invariant is violated) with Fixed=FALSE, 0 with Fixed=TRUE.
cd "$(dirname "$0")"
sed 's/MODULE FormState/MODULE Run/' FormState.tla > Run.tla
for inv in SubmittingMatchesRuns ValidatingMatchesRuns; do
for major in 18 19; do for strict in FALSE TRUE; do for fixed in FALSE TRUE; do
  sed -e "s/ReactMajor = .*/ReactMajor = $major/" \
      -e "s/StrictMode = .*/StrictMode = $strict/" \
      -e "s/Fixed = .*/Fixed = $fixed/" \
      -e "/^INVARIANT/d" -e "1i INVARIANT $inv" FormState.cfg > Run.cfg
  manyan -DTLA-Library=../../modules -noGenerateSpecTE Run.tla >Run.out 2>&1
  echo "$inv React $major StrictMode=$strict Fixed=$fixed -> exit $?"
done; done; done; done
rm -f Run.tla Run.cfg Run.out
