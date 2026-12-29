#!/bin/bash
# Checks each invariant of Formik.tla on its own, in the scenario that exercises
# it, under React 18 and 19, StrictMode off and on, with Fixes = {} (the code as
# written: expected exit 12) and with every fix (expected exit 0).

# usage: ./run-models.sh [bug1 .. bug8 | unmount]
cd "$(dirname "$0")"
ALL='{"latest","count","live","validated","epoch"}'
sed 's/MODULE Formik/MODULE Run/' Formik.tla > Run.tla
# name  invariant  Changes  MaxChanges  MaxBlurs  MaxSubmits  MaxLoads  MaxCloses
scenarios='
bug1|ErrorsMatchValues|{"typeA"}|2|0|0|0|0
bug2|ValidatingMatchesRuns|{"typeA"}|2|0|0|0|0
bug3|ErrorsMatchValues|{"fill"}|1|0|0|0|0
bug4|ValuesKeepWrites|{"fillFn"}|1|0|0|0|0
bug5|SubmittingMatchesRuns|{}|0|0|2|0|0
bug6|SubmitsValidValues|{"typeA","typeB"}|3|0|1|0|0
bug7|ResetIsClean|{"typeA"}|1|0|0|1|0
bug8|SubmittingMatchesRuns|{}|0|0|1|1|0
unmount|NoLateDispatch|{"typeA","typeB"}|2|0|1|0|1
'
echo "$scenarios" | while IFS='|' read -r name inv changes nchg nblur nsub nload nclose; do
  [ -z "$inv" ] && continue
  [ -n "$1" ] && [ "$1" != "$name" ] && continue
  for major in 18 19; do for strict in FALSE TRUE; do for fixes in '{}' "$ALL"; do
    sed -e "s/ReactMajor = .*/ReactMajor = $major/" \
        -e "s/StrictMode = .*/StrictMode = $strict/" \
        -e "s/^  Fixes = .*/  Fixes = $fixes/" \
        -e "s/^  Changes = .*/  Changes = $changes/" \
        -e "s/MaxChanges = .*/MaxChanges = $nchg/" \
        -e "s/MaxBlurs = .*/MaxBlurs = $nblur/" \
        -e "s/MaxSubmits = .*/MaxSubmits = $nsub/" \
        -e "s/MaxLoads = .*/MaxLoads = $nload/" \
        -e "s/MaxCloses = .*/MaxCloses = $nclose/" \
        -e "/^INVARIANT/d" -e "1i INVARIANT $inv" Formik.cfg > Run.cfg
    manyan -DTLA-Library=../../modules -noGenerateSpecTE Run.tla >Run.out 2>&1
    code=$?
    [ "$fixes" = '{}' ] && f=off || f=on
    echo "$name $inv React $major StrictMode=$strict fixes=$f -> exit $code"
  done; done; done
done
rm -f Run.tla Run.cfg Run.out
