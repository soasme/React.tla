#!/bin/sh
# Checks each invariant of Hover.tla on four setups, React 18 and 19, StrictMode on and off,
# as the library is and with the changes of the write-up (Fixed = TRUE), and compares the exit
# code with what is expected (0 holds, 12 violated).
# Usage: ./run.sh   (needs manyan and `manyan -add https://github.com/soasme/React.tla` done)
cd "$(dirname "$0")"
tmp=$(mktemp -d)
bad=0
# check "OD CD Safe Focus" FIXED INVARIANT EXPECTED_EXIT
check() {
  set -- $1 "$2" "$3" "$4"
  od=$1; cd_=$2; safe=$3; focus=$4; fixed=$5; inv=$6; want=$7
  # A model that holds is the long run: it is checked on the two settings that differ most.
  if [ "$fixed" = TRUE ]; then MODES="18:FALSE 19:TRUE"; else MODES="18:FALSE 18:TRUE 19:FALSE 19:TRUE"; fi
  for mode in $MODES; do major=${mode%:*}; strict=${mode#*:}
    sed -e '/^INVARIANT /d' -e '/^ALIAS /d' \
        -e "s/ReactMajor = .*/ReactMajor = $major/" -e "s/StrictMode = .*/StrictMode = $strict/" \
        -e "s/^  OD = .*/  OD = $od/" -e "s/^  CD = .*/  CD = $cd_/" -e "s/^  Safe = .*/  Safe = $safe/" \
        -e "s/^  Focus = .*/  Focus = $focus/" -e "s/^  Fixed = .*/  Fixed = $fixed/" Hover.cfg > "$tmp/Hover.cfg"
    echo "INVARIANT $inv" >> "$tmp/Hover.cfg"
    cp Hover.tla "$tmp/"; cp -r tlasm.json tlasm.lock tlasm_modules "$tmp/"
    (cd "$tmp" && manyan -noGenerateSpecTE Hover.tla >out.txt 2>&1); code=$?
    if [ "$code" = "$want" ]; then ok=ok; else ok=UNEXPECTED; bad=1; tail -5 "$tmp/out.txt"; fi
    printf 'OD=%s CD=%s Safe=%s Focus=%s Fixed=%-5s %-26s React %s StrictMode=%-5s exit %s (expected %s) %s\n' \
      "$od" "$cd_" "$safe" "$focus" "$fixed" "$inv" "$major" "$strict" "$code" "$want" "$ok"
  done
}
# The setups: OD (delay.open), CD (delay.close), Safe (safePolygon), Focus (useFocus).
# C1: hover card: delay.open, safePolygon, useFocus
check "TRUE FALSE TRUE TRUE" FALSE NoStuckOpen 12
check "TRUE FALSE TRUE TRUE" FALSE NoHandlerWhenClosed 12
check "TRUE FALSE TRUE TRUE" FALSE NoCallbackAfterUnmount 12
check "TRUE FALSE TRUE TRUE" FALSE NoPolygonTimerWhenClosed 12
check "TRUE FALSE TRUE TRUE" FALSE NoCloseUnderPointer 12
check "TRUE FALSE TRUE TRUE" FALSE CloseMeansOpen 12
check "TRUE FALSE TRUE TRUE" TRUE NoStuckOpen 0
check "TRUE FALSE TRUE TRUE" TRUE NoHandlerWhenClosed 0
check "TRUE FALSE TRUE TRUE" TRUE NoCallbackAfterUnmount 0
check "TRUE FALSE TRUE TRUE" TRUE NoPolygonTimerWhenClosed 0
check "TRUE FALSE TRUE TRUE" TRUE NoCloseUnderPointer 0
check "TRUE FALSE TRUE TRUE" TRUE CloseMeansOpen 12
# C2: tooltip: delay.close, no safePolygon, useFocus
check "FALSE TRUE FALSE TRUE" FALSE NoStuckOpen 12
check "FALSE TRUE FALSE TRUE" FALSE NoHandlerWhenClosed 0
check "FALSE TRUE FALSE TRUE" FALSE NoCallbackAfterUnmount 12
check "FALSE TRUE FALSE TRUE" FALSE NoPolygonTimerWhenClosed 0
check "FALSE TRUE FALSE TRUE" FALSE NoCloseUnderPointer 0
check "FALSE TRUE FALSE TRUE" FALSE CloseMeansOpen 12
check "FALSE TRUE FALSE TRUE" TRUE NoStuckOpen 0
check "FALSE TRUE FALSE TRUE" TRUE NoHandlerWhenClosed 0
check "FALSE TRUE FALSE TRUE" TRUE NoCallbackAfterUnmount 0
check "FALSE TRUE FALSE TRUE" TRUE NoPolygonTimerWhenClosed 0
check "FALSE TRUE FALSE TRUE" TRUE NoCloseUnderPointer 0
check "FALSE TRUE FALSE TRUE" TRUE CloseMeansOpen 12
# C3: delay.close and safePolygon
check "FALSE TRUE TRUE FALSE" FALSE NoStuckOpen 12
check "FALSE TRUE TRUE FALSE" FALSE NoHandlerWhenClosed 12
check "FALSE TRUE TRUE FALSE" FALSE NoCallbackAfterUnmount 12
check "FALSE TRUE TRUE FALSE" FALSE NoPolygonTimerWhenClosed 12
check "FALSE TRUE TRUE FALSE" FALSE NoCloseUnderPointer 12
check "FALSE TRUE TRUE FALSE" FALSE CloseMeansOpen 12
check "FALSE TRUE TRUE FALSE" TRUE NoStuckOpen 0
check "FALSE TRUE TRUE FALSE" TRUE NoHandlerWhenClosed 0
check "FALSE TRUE TRUE FALSE" TRUE NoCallbackAfterUnmount 0
check "FALSE TRUE TRUE FALSE" TRUE NoPolygonTimerWhenClosed 0
check "FALSE TRUE TRUE FALSE" TRUE NoCloseUnderPointer 0
check "FALSE TRUE TRUE FALSE" TRUE CloseMeansOpen 12
# C4: safePolygon alone
check "FALSE FALSE TRUE FALSE" FALSE NoStuckOpen 12
check "FALSE FALSE TRUE FALSE" FALSE NoHandlerWhenClosed 12
check "FALSE FALSE TRUE FALSE" FALSE NoCallbackAfterUnmount 12
check "FALSE FALSE TRUE FALSE" FALSE NoPolygonTimerWhenClosed 12
check "FALSE FALSE TRUE FALSE" FALSE NoCloseUnderPointer 12
check "FALSE FALSE TRUE FALSE" FALSE CloseMeansOpen 12
check "FALSE FALSE TRUE FALSE" TRUE NoStuckOpen 0
check "FALSE FALSE TRUE FALSE" TRUE NoHandlerWhenClosed 0
check "FALSE FALSE TRUE FALSE" TRUE NoCallbackAfterUnmount 0
check "FALSE FALSE TRUE FALSE" TRUE NoPolygonTimerWhenClosed 0
check "FALSE FALSE TRUE FALSE" TRUE NoCloseUnderPointer 0
check "FALSE FALSE TRUE FALSE" TRUE CloseMeansOpen 0
rm -rf "$tmp"
# Position.tla: Async = TRUE is a platform whose measurements finish in any order.
tmp=$(mktemp -d)
checkp() {  # ASYNC FIXED INVARIANT EXPECTED_EXIT
  for major in 18 19; do for strict in FALSE TRUE; do
    sed -e '/^INVARIANT /d' -e '/^ALIAS /d' -e "s/ReactMajor = .*/ReactMajor = $major/" -e "s/StrictMode = .*/StrictMode = $strict/" \
        -e "s/Async = .*/Async = $1/" -e "s/Fixed = .*/Fixed = $2/" -e 's/MaxEvents = .*/MaxEvents = 4/' Position.cfg > "$tmp/Position.cfg"
    echo "INVARIANT $3" >> "$tmp/Position.cfg"
    cp "${POSITION:-Position.tla}" "$tmp/Position.tla"; cp -r tlasm.json tlasm.lock tlasm_modules "$tmp/"
    (cd "$tmp" && manyan -noGenerateSpecTE Position.tla >out.txt 2>&1); code=$?
    if [ "$code" = "$4" ]; then ok=ok; else ok=UNEXPECTED; bad=1; tail -5 "$tmp/out.txt"; fi
    printf 'Position Async=%-5s Fixed=%-5s %-28s React %s StrictMode=%-5s exit %s (expected %s) %s\n' "$1" "$2" "$3" "$major" "$strict" "$code" "$4" "$ok"
  done; done
}
for async in FALSE TRUE; do
  for inv in SubscribedToWhatIsOnScreen ClosedIsNotPositioned; do checkp $async FALSE $inv 0; done
done
checkp FALSE FALSE PositionIsCurrent 0
checkp TRUE FALSE PositionIsCurrent 12      # BUG 6
for inv in PositionIsCurrent SubscribedToWhatIsOnScreen ClosedIsNotPositioned; do checkp TRUE TRUE $inv 0; done
# The two invariants that never fail above must be able to fail: break the model and check again.
sed 's/Nothing(\[w EXCEPT !.subs = @ \\ {<<ctx.state.re, ctx.state.fe>>}\])/Nothing(w)/' Position.tla > "$tmp/Broken1.tla"
sed 's/IF ~ctx.state.open \/\\ w.dr.placed/IF FALSE \/\\ w.dr.placed/' Position.tla > "$tmp/Broken2.tla"
POSITION="$tmp/Broken1.tla"; checkp FALSE FALSE SubscribedToWhatIsOnScreen 12
POSITION="$tmp/Broken2.tla"; checkp FALSE FALSE ClosedIsNotPositioned 12
rm -rf "$tmp"
exit $bad
