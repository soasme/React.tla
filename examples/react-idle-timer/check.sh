#!/bin/sh
# Runs the models under React 18 and 19, StrictMode on and off, one invariant at a time (a run
# stops at its first violation), without and with the fixes.
# Needs manyan 0.38.0 or later on PATH (or MANYAN=/path/to/manyan).
# Prints the exit status of each run: 0 holds, 12 the invariant is violated.
cd "$(dirname "$0")"
M=${MANYAN:-manyan}
LIB=-DTLA-Library=../../modules
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
n=0
run() { # module, invariant, then NAME=value overrides for the cfg
  mod=$1; inv=$2; shift 2
  n=$((n+1))
  grep -v '^INVARIANT' $mod.cfg | sed "1a INVARIANT $inv" >"$tmp/$n.cfg"
  desc=""
  for kv in "$@"; do
    k=${kv%%=*}
    sed -i "s/^  $k = .*/  $k = ${kv#*=}/" "$tmp/$n.cfg"
    desc="$desc $kv"
  done
  "$M" $LIB -noGenerateSpecTE -config "$tmp/$n.cfg" $mod.tla >"$tmp/$n.out" 2>&1
  printf '%-22s exit %-3s%s\n' "$inv" $? "$desc"
}
for fixed in FALSE TRUE; do
  for major in 18 19; do
    for strict in FALSE TRUE; do
      B="ReactMajor=$major StrictMode=$strict Fixed=$fixed"
      echo "== React $major, StrictMode $strict, Fixed $fixed"
      # bug 3: a changed prop ends a pause
      run IdleTimer PausedStaysPaused $B 'Ops={"pause","resume"}'
      # bug 1: pause() and resume() put the timer a phase too far
      run IdleTimer TimerWithinPhase $B 'Ops={"pause","resume"}' CanRetime=FALSE
      # bug 8: pause() with the idle timer overdue (only the fix of bug 1 on, to reach it)
      run IdleTimer TimerWithinPhase $B 'Ops={"pause","resume"}' CanRetime=FALSE FixPhase=TRUE Timeout=5 MaxNow=9
      # bug 2: events unbound when idle
      run IdleTimer IdleCanWake $B 'Ops={"pause","resume","activity"}' CanRetime=FALSE MaxOps=3
      # bug 4: the prompt ends without onActive
      run IdleTimer UiMatchesHook $B 'Ops={"activate"}' CanRedebounce=FALSE CanUnmount=FALSE
      # bug 7: prompted while idle
      run IdleTimer NotPromptedWhenIdle $B StopOnIdle=TRUE 'Ops={}' CanRetime=FALSE
      # bug 5: idle time from the epoch
      run IdleTimer IdleTimeSane $B 'Ops={"reset","activate"}' CanRetime=FALSE
      # bug 6: onAction after unmount
      run IdleTimer NoCallbackAfterUnmount $B 'Ops={"activity"}' CanRetime=FALSE
      # bug 9: crossTab
      run CrossTab NoIdleWhileOtherActive $B
      run CrossTab NoIdleWhileOtherActive $B SyncTimers=TRUE
      run CrossTab NoIdleWhileOtherActive $B LateB=FALSE
    done
  done
done
# The checks can fail: CrossTab reaches onIdle in tab B; IdleTimer calls onIdle.
echo "== sanity: these must exit 12"
run CrossTab BNeverIdle
run CrossTab NeverIdle
