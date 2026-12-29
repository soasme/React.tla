#!/usr/bin/env bash
# The scenarios of docs/bugs-found/notistack.md, each with its bounds and the
# invariants it is about. Usage: ./scenarios.sh [name ...]   (no name: all)
#   keyreuse  closeAll  key0  prevent  twice  timer  unmount  persist queuekey
set -u
cd "$(dirname "$0")"
run() { INVARIANTS="$1" ./run.sh "${MODEL:-NotistackQueue}" "${@:2}" 2>&1 | cut -c1-120 | head -20; }
want=${*:-keyreuse closeall key0 prevent twice timer unmount persist queuekey}
for s in $want; do
  echo "== $s"
  case $s in
    keyreuse) run NoLostSnack 'Keys={"a"}' MaxOps=3 MaxSnack=3 ;;
    closeall) run CloseAllEmptiesQueue 'Keys={"a"}' MaxOps=4 MaxSnack=1 CloseAll=TRUE CloseKey=FALSE ;;
    key0)     run NoThrow 'Keys={"0"}' MaxOps=1 CloseKey=FALSE ;;
    prevent)  run NoDropForClosing 'Keys={"a"}' MaxOps=3 Prevent=TRUE ;;
    twice)    run OneCloseCall 'Keys={"a"}' MaxOps=2 AutoHide=TRUE Pointer=TRUE ;;
    timer)    run TimerFollowsUser 'Keys={"a"}' MaxUi=4 MaxOps=1 MaxSnack=1 AutoHide=TRUE Pointer=TRUE WinFocus=TRUE CloseKey=FALSE ;;
    unmount)  run NoCallbackAfterUnmount 'Keys={"a"}' MaxOps=2 CanUnmount=TRUE ;;
    persist)  run "NoLostSnack QueueDrains" 'Keys={"a","b"}' 'PersistKeys={"a"}' Distinct=TRUE MaxOps=4 MaxSnack=1 ;;
    queuekey) run NoLostSnack 'Keys={"a","b"}' Distinct=FALSE MaxOps=2 MaxSnack=1 CloseKey=FALSE ;;
  esac
done
