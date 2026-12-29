#!/usr/bin/env bash
# Shows that each invariant of Presence.tla can fail: one line of the model is broken, and the invariant
# that guards it must be violated (exit 12). Usage: ./mutations.sh
cd "$(dirname "$0")"
bad=0
# mut NAME OLD NEW INVARIANT "CONST=VALUE ..."
mut() {
  name=$1; old=$2; new=$3; inv=$4; consts=$5
  d=$(mktemp -d)
  python3 - "$old" "$new" > "$d/Presence.tla" <<'PY'
import sys
s = open('Presence.tla').read()
old, new = sys.argv[1], sys.argv[2]
assert old in s, old
print(s.replace(old, new, 1), end='')
PY
  sed -e '/^INVARIANT /d' -e 's/ReactMajor = .*/ReactMajor = 19/' -e 's/StrictMode = .*/StrictMode = FALSE/' Presence.cfg > "$d/Presence.cfg"
  for kv in $consts; do sed -i -e "s/^  ${kv%%=*} = .*/  ${kv%%=*} = ${kv#*=}/" "$d/Presence.cfg"; done
  echo "INVARIANT $inv" >> "$d/Presence.cfg"
  cp -r tlasm.json tlasm.lock tlasm_modules "$d/"
  (cd "$d" && manyan -noGenerateSpecTE Presence.tla > out.txt 2>&1); code=$?
  [ "$code" = 12 ] && ok=ok || { ok=UNEXPECTED; bad=1; }
  printf '%-34s %-22s exit %s (expected 12) %s\n' "$name" "$inv" "$code" "$ok"
  rm -rf "$d"
}
mut "ANIMATION_END never sent" 'THEN LET s == Send(w, self, "ANIMATION_END") IN Result(s.w, s.ups, <<>>)
    ELSE Nothing(w)' 'THEN Nothing(w)
    ELSE Nothing(w)' GoneAfterExit "MaxEvents=2"
mut "MOUNT never sent" 'THEN LET s == Send([w1 EXCEPT !.mountAnim = cur], ctx.self, "MOUNT") IN Result(s.w, s.ups, <<>>)' 'THEN Nothing(w1)' ShownWhileOpen "MaxEvents=2"
mut "stateRef not written" '[w |-> [w EXCEPT !.sref = next,' '[w |-> [w EXCEPT !.sref = w.sref,' RefIsState "MaxEvents=2"
mut "listeners kept after the node" 'Result([w EXCEPT !.lis = 0, !.styles = 0, !.node = 0' 'Result([w EXCEPT !.styles = 0, !.node = 0' ListenersMatchNode "MaxEvents=2"
mut "listeners kept after unmount" 'Result([w EXCEPT !.lis = 0, !.styles = 0, !.node = 0' 'Result([w EXCEPT !.styles = 0, !.node = 0' NoLeakAfterUnmount "MaxEvents=2 CanUnmount=TRUE"
exit $bad
