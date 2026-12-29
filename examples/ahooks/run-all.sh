#!/bin/bash
# Runs the checks reported in docs/bugs-found/ahooks.md, on React 18 and 19, StrictMode on and off.
# "violated" rows must exit 12, "holds" rows 0. Takes about 20 minutes.
cd "$(dirname "$0")"
bad=0
run() { # expected-status invariant "constants"
  local want=$1 inv=$2 cfg=$3 s=$(date +%s) out st
  out=$(./check.sh "$inv" "$cfg" 2>&1); st=$?
  local n=$(echo "$out" | grep -oE '[0-9]+ distinct states found' | tail -1)
  local mark=ok; [ "$st" = "$want" ] || { mark=FAIL; bad=1; }
  echo "$mark exit $st (want $want) $inv [$cfg] $n $(( $(date +%s)-s ))s"
}
ALL="FixStop=TRUE FixReturn=TRUE FixUnsub=TRUE FixResub=TRUE"
for rm in 19 18; do for sm in FALSE TRUE; do
  R="ReactMajor=$rm StrictMode=$sm"
  echo "== React $rm, StrictMode $sm"
  run 12 NoStuckLoading "$R"                                                   # bug 1
  run 12 PollingAlive "$R UsePolling=TRUE UseCache=TRUE"                       # bug 2
  run 12 NoStuckLoading "$R FixStop=TRUE UseLoadingDelay=TRUE UseCache=TRUE"   # bug 3
  run 12 Subscribed "$R UseCache=TRUE HasPeer=TRUE FixResub=TRUE"              # bug 4
  [ $sm = TRUE ] && run 12 Subscribed "$R UseCache=TRUE HasPeer=TRUE FixUnsub=TRUE"   # bug 5
  [ $sm = FALSE ] && run 0 Subscribed "$R UseCache=TRUE HasPeer=TRUE FixUnsub=TRUE"    # bug 4 alone
  run 0 NoStuckLoading "$R FixStop=TRUE FixReturn=TRUE UseLoadingDelay=TRUE UseCache=TRUE UseRetry=TRUE"
  run 0 PollingAlive "$R UsePolling=TRUE"
  run 0 PollingAlive "$R FixReturn=TRUE FixStop=TRUE UsePolling=TRUE UseCache=TRUE UseRetry=TRUE"
  run 0 Subscribed "$R $ALL UseCache=TRUE HasPeer=TRUE"
  # StrictMode runs every effect twice: two hooks would need more than the 8 tasks the bound allows
  PEER=HasPeer=TRUE; [ $sm = TRUE ] && PEER=HasPeer=FALSE
  run 0 NoTimerAfterUnmount "$R UsePolling=TRUE UseRetry=TRUE UseLoadingDelay=TRUE UseCache=TRUE $PEER"
done; done
exit $bad
