#!/bin/sh
# Checks each invariant of DrawerRoot on React 18 and 19, StrictMode on and off,
# and compares the exit code with what is expected (0 holds, 12 violated).
# Usage: ./run.sh   (needs manyan 0.38.0 and `manyan -add https://github.com/soasme/React.tla` done)
cd "$(dirname "$0")"
tmp=$(mktemp -d)
bad=0
# check "NAME=VALUE ..." INVARIANT EXPECTED_EXIT
check() {
  consts=$1; inv=$2; want=$3
  for major in 18 19; do for strict in FALSE TRUE; do
    sed -e '/^INVARIANT /d' -e '/^ALIAS /d' \
        -e "s/ReactMajor = .*/ReactMajor = $major/" -e "s/StrictMode = .*/StrictMode = $strict/" DrawerRoot.cfg > "$tmp/DrawerRoot.cfg"
    for kv in $consts; do sed -i -e "s/^  ${kv%%=*} = .*/  ${kv%%=*} = ${kv#*=}/" "$tmp/DrawerRoot.cfg"; done
    echo "INVARIANT $inv" >> "$tmp/DrawerRoot.cfg"
    cp DrawerRoot.tla "$tmp/"; cp -r tlasm.json tlasm.lock tlasm_modules "$tmp/"
    (cd "$tmp" && manyan -noGenerateSpecTE DrawerRoot.tla >out.txt 2>&1); code=$?
    if [ "$code" = "$want" ]; then ok=ok; else ok=UNEXPECTED; bad=1; cat "$tmp/out.txt" | tail -5; fi
    printf '%-52s %-24s React %s StrictMode=%-5s exit %s (expected %s) %s\n' "$consts" "$inv" "$major" "$strict" "$code" "$want" "$ok"
  done; done
}
U="Controlled=FALSE Drawers=1"
C="Controlled=TRUE Drawers=1"
S="Controlled=FALSE Drawers=2"
N="Controlled=FALSE Drawers=1 Nested=TRUE"
NC="Controlled=TRUE Drawers=1 Nested=TRUE"
# Uncontrolled, one drawer
check "$U" EveryCloseAnnounced 0
check "$U" LockedWhileOpen 0
check "$U" UnlockedWhenClosed 0
check "$U" NoResetWhileOpen 12            # BUG 4
check "$U" NoCallbackAfterUnmount 12      # BUG 5
# Controlled
check "$C" EveryCloseAnnounced 12         # BUG 1
check "$C" LockedWhileOpen 12             # BUG 2
check "$C" UnlockedWhenClosed 0
# Two drawers
check "$S" LockedWhileOpen 12             # BUG 6
check "$S" UnlockedWhenClosed 0
# Nested
check "$N" ParentRestored 12            # BUG 3: unmounted while open
check "$N" ParentScaled 0
check "$NC" ParentRestored 12             # BUG 3
check "$NC" ParentScaled 12               # BUG 3
# The fix
for c in "$U" "$C" "$S" "$N" "$NC"; do
  for inv in EveryCloseAnnounced LockedWhileOpen UnlockedWhenClosed NoResetWhileOpen NoCallbackAfterUnmount ParentRestored ParentScaled; do
    check "$c Fixed=TRUE" $inv 0
  done
done
rm -rf "$tmp"
exit $bad
