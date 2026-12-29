#!/usr/bin/env bash
# Checks the invariants of Presence.tla on React 18 and 19, StrictMode on and off, for several setups of the
# page and its CSS, and compares each exit code with what is expected (0 holds, 12 violated).
# Usage: ./run.sh   (needs manyan 0.38.x and `manyan -add https://github.com/soasme/React.tla` done)
cd "$(dirname "$0")"
tmp=$(mktemp -d)
jobs_file=$tmp/jobs
: > "$jobs_file"
SETTLED=GoneAfterExit,ShownWhileOpen,RefIsState,ListenersMatchNode,NoLeakAfterUnmount
# job "CONSTS" INVARIANTS EXPECTED, once for each React and StrictMode
job() { for major in 18 19; do for strict in FALSE TRUE; do echo "$1|$2|$3|$major|$strict" >> "$jobs_file"; done; done; }
# Every constant is given, so the defaults of Presence.cfg do not matter.
D="Prefix=FALSE Rekey=FALSE CanUnmount=FALSE ExitAnim=TRUE EnterAnim=TRUE Fixed=FALSE"
BASE="$D Rekey=TRUE CanUnmount=TRUE MaxEvents=3"
job "$BASE"                      $SETTLED 0
job "$BASE Prefix=TRUE"          $SETTLED 0
job "$BASE ExitAnim=FALSE"       $SETTLED 0
job "$BASE EnterAnim=FALSE"      $SETTLED 0
job "$D MaxEvents=2"          ExitNotCut 0        # two toggles: the exit animation of a different name is never cut
job "$BASE"                      ExitNotCut 12       # BUG 2: three toggles
job "$D MaxEvents=2 Prefix=TRUE" ExitNotCut 12       # BUG 1
job "$BASE ExitAnim=FALSE"       ExitNotCut 0
job "$BASE Prefix=TRUE Fixed=TRUE" $SETTLED,ExitNotCut 0   # the change
job "$BASE Fixed=TRUE"           $SETTLED,ExitNotCut 0
check() {
  IFS='|' read -r consts inv want major strict <<EOF2
$1
EOF2
  d=$(mktemp -d -p "$tmp")
  sed -e '/^INVARIANT /d' -e "s/ReactMajor = .*/ReactMajor = $major/" -e "s/StrictMode = .*/StrictMode = $strict/" Presence.cfg > "$d/Presence.cfg"
  for kv in $consts; do sed -i -e "s/^  ${kv%%=*} = .*/  ${kv%%=*} = ${kv#*=}/" "$d/Presence.cfg"; done
  for i in $(echo "$inv" | tr , ' '); do echo "INVARIANT $i" >> "$d/Presence.cfg"; done
  cp Presence.tla "$d/"; cp -r tlasm.json tlasm.lock tlasm_modules "$d/"
  (cd "$d" && manyan -noGenerateSpecTE Presence.tla >out.txt 2>&1); code=$?
  if [ "$code" = "$want" ]; then ok=ok; else ok=UNEXPECTED; fi
  printf '%-52s %-44s React %s StrictMode=%-5s exit %s (expected %s) %s\n' "$consts" "$inv" "$major" "$strict" "$code" "$want" "$ok"
}
# run four at a time
bad=0
while IFS= read -r line; do
  while [ "$(jobs -r | wc -l)" -ge 4 ]; do wait -n; done
  check "$line" >> "$tmp/results" &
done < "$jobs_file"
wait
sort "$tmp/results"
grep -q UNEXPECTED "$tmp/results" && bad=1
rm -rf "$tmp"
exit $bad
