#!/bin/sh
# Checks each invariant of RadixToast on React 18 and 19, StrictMode on and off, and compares the
# exit code with what is expected (0 holds, 12 violated). Each bug has the setting that shows it
# and the same setting with its change in Fix.
# Usage: ./run.sh   (needs manyan 0.38.0 and `manyan -add https://github.com/soasme/React.tla` done)
cd "$(dirname "$0")"
tmp=$(mktemp -d)
bad=0
# check "NAME=VALUE ..." INVARIANT EXPECTED_EXIT
check() {
  consts=$1; inv=$2; want=$3
  for major in 18 19; do for strict in FALSE TRUE; do
    sed -e '/^INVARIANT /d' -e '/^ALIAS /d' \
        -e "s/ReactMajor = .*/ReactMajor = $major/" -e "s/StrictMode = .*/StrictMode = $strict/" RadixToast.cfg > "$tmp/RadixToast.cfg"
    for kv in $consts; do sed -i -e "s/^  ${kv%%=*} = .*/  ${kv%%=*} = ${kv#*=}/" "$tmp/RadixToast.cfg"; done
    echo "INVARIANT $inv" >> "$tmp/RadixToast.cfg"
    cp RadixToast.tla "$tmp/"; cp -r tlasm.json tlasm.lock tlasm_modules "$tmp/"
    (cd "$tmp" && manyan -noGenerateSpecTE RadixToast.tla >out.txt 2>&1); code=$?
    if [ "$code" = "$want" ]; then ok=ok; else ok=UNEXPECTED; bad=1; tail -5 "$tmp/out.txt"; fi
    printf '%-78s %-20s React %s StrictMode=%-5s exit %s (expected %s) %s\n' "$consts" "$inv" "$major" "$strict" "$code" "$want" "$ok"
  done; done
}
# What the user can do: Hover (pointer), Focus (focus in the viewport or toast), Blur (the window),
# Remount (the Viewport leaves, or gets a new key), Hide (the Toast leaves and comes back),
# DurChange, Esc. None of them is on unless a line says so.
OFF="Hover=FALSE Focus=FALSE Blur=FALSE Remount=FALSE Hide=FALSE DurChange=FALSE Esc=FALSE"
Z='Fix={"zero"}'
# Bug 1: a pause when the duration has just passed
check "$OFF Hover=TRUE MaxEvents=2" NotStuck 12
check "$OFF Hover=TRUE MaxEvents=2 $Z" NotStuck 0
# Bug 2: one flag for the pointer, the focus and the window
for s in "Hover=TRUE Focus=TRUE" "Hover=TRUE Blur=TRUE" "Focus=TRUE Blur=TRUE"; do
  check "$OFF $s MaxEvents=4" NotRunningWhileHeld 12
  check "$OFF $s MaxEvents=4"' Fix={"held"}' NotRunningWhileHeld 0
done
# Bug 3: held before the first toast, and so before the listeners
for s in "Blur=TRUE Hide=TRUE" "Focus=TRUE Hide=TRUE"; do
  check "$OFF $s MaxEvents=3" NotRunningWhileHeld 12
  check "$OFF $s MaxEvents=3"' Fix={"mount"}' NotRunningWhileHeld 0
done
# Bug 4: a new Viewport while paused (bug 1 is fixed so that it does not hide this one)
check "$OFF Hover=TRUE Remount=TRUE MaxEvents=3 $Z" NotStuck 12
check "$OFF Hover=TRUE Remount=TRUE MaxEvents=3"' Fix={"zero","swap"}' NotStuck 0
# Bug 5: the timer runs without a Viewport
check "$OFF Remount=TRUE MaxEvents=2" NoEarlyClose 12
check "$OFF Remount=TRUE MaxEvents=2"' Fix={"early"}' NoEarlyClose 0
check "$OFF Remount=TRUE LateViewport=TRUE MaxEvents=2" NoEarlyClose 12
check "$OFF Remount=TRUE LateViewport=TRUE MaxEvents=2"' Fix={"early"}' NoEarlyClose 0
# Bug 6: Escape calls onEscapeKeyDown twice
check "$OFF Focus=TRUE Esc=TRUE MaxEvents=2" EscapeOnce 12
check "$OFF Focus=TRUE Esc=TRUE MaxEvents=2"' Fix={"esc"}' EscapeOnce 0
# No bug found: no timer and no listener after unmount, and toastCount, with everything the user can do
ALL="Hover=TRUE Focus=TRUE Blur=TRUE Remount=TRUE Hide=TRUE DurChange=TRUE Esc=TRUE"
for c in "Controlled=FALSE ForceMount=FALSE LateViewport=FALSE" "Controlled=TRUE ForceMount=FALSE LateViewport=TRUE" \
         "Controlled=FALSE ForceMount=TRUE LateViewport=TRUE" "Controlled=TRUE ForceMount=TRUE LateViewport=FALSE"; do
  for inv in NoTimerAfterUnmount CountMatches; do check "$ALL $c MaxEvents=4" $inv 0; done
done
# With the six changes, every invariant holds, with everything the user can do
FIX='Fix={"zero","held","mount","swap","early","esc"}'
for c in "Controlled=FALSE ForceMount=FALSE LateViewport=FALSE" "Controlled=TRUE ForceMount=TRUE LateViewport=TRUE"; do
  for inv in NotRunningWhileHeld NotStuck NoEarlyClose EscapeOnce NoTimerAfterUnmount CountMatches; do
    check "$ALL $c MaxEvents=4 $FIX" $inv 0
  done
done
rm -rf "$tmp"
exit $bad
