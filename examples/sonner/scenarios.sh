#!/usr/bin/env bash
# The seven scenarios of docs/bugs-found/sonner.md, each a bound on what the
# app and the user do, checked under React 18 and 19, StrictMode on and off.
# Usage: ./scenarios.sh [name ...]   (no name: all of them)
# Each check has TIMEOUT seconds (default 200).
set -u
cd "$(dirname "$0")"
export TIMEOUT=${TIMEOUT:-200}
B="MaxMounts=3 MaxTasks=4"
POINTER="NotHeldOpenByNobody NotInteractingAfterRelease"
HOTKEY="TimerRunsWhenIdle $POINTER"
run() { # name invariants ids ops FrameGap CloseButton Pointer [DismissAll=TRUE]
  name=$1; shift
  case " ${ONLY:-$name} " in *" $name "*) ;; *) return ;; esac
  echo "== $name: Ids=$2 MaxOps=$3 FrameGap=$4 CloseButton=$5 Pointer=$6"
  INVARIANTS=$1 ./run.sh Sonner "Ids=$2" MaxOps=$3 FrameGap=$4 CloseButton=$5 Pointer=$6 ${7:-DismissAll=FALSE} $B
}
ALL="LastCallWins StoreMatchesScreen HeightsMatchToasts ExitingGivesUpItsHeight TimerRunsWhenIdle NotHeldOpenByNobody NotInteractingAfterRelease"
for only in ${@:-frames dismissall dismiss auto close hotkey press}; do
  ONLY=$only
  run frames  "$ALL"     "{1}" 2 TRUE  FALSE FALSE   # the app calls dismiss(id) and toast(id)
  run dismissall "$ALL"  "{1}" 3 FALSE FALSE FALSE DismissAll=TRUE   # toast, dismiss(), toast
  run dismiss "$ALL"     "{1}" 3 FALSE FALSE FALSE   # toast, dismiss, toast
  run auto    "$ALL"     "{2}" 2 FALSE FALSE FALSE   # a toast with a duration, twice
  run close   "$ALL"     "{1}" 2 FALSE TRUE  FALSE   # the user closes it, the app toasts
  run hotkey  "$HOTKEY" "{2}" 1 FALSE FALSE TRUE    # Alt+T and a blur
  run press   "$POINTER" "{1}" 2 FALSE FALSE TRUE    # a press while the toast goes
done
