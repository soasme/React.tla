#!/bin/sh
# Runs each model on React 18 and 19, StrictMode on and off.
# Usage: ./run.sh   (needs manyan 0.38.0 and `manyan -add https://github.com/soasme/React.tla` done)
cd "$(dirname "$0")"
tmp=$(mktemp -d)
run() { # model, extra constant line, expected exit
  for major in 18 19; do for strict in FALSE TRUE; do
    sed -e "s/ReactMajor = .*/ReactMajor = $major/" -e "s/StrictMode = .*/StrictMode = $strict/" \
        -e "s/^  $2 = .*/  $2 = $3/" "$1.cfg" > "$tmp/$1.cfg"
    cp "$1.tla" "$tmp/"
    cp -r tlasm.json tlasm.lock tlasm_modules "$tmp/" 2>/dev/null
    (cd "$tmp" && manyan -noGenerateSpecTE "$1.tla" >out.txt 2>&1); code=$?
    [ "$code" = "$4" ] && ok=ok || ok="UNEXPECTED"
    echo "$1 $2=$3 React $major StrictMode=$strict: exit $code (expected $4) $ok"
  done; done
}
run JotaiAtomValue Broken FALSE 0
run JotaiAtomValue Broken TRUE 12
run JotaiSuspense Fixed FALSE 12
run JotaiSuspense Fixed TRUE 0
rm -rf "$tmp"
