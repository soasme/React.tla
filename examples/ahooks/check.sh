#!/bin/sh
# Usage: ./check.sh INVARIANT "Const=Value ..." [extra cfg lines]
# Runs Ahooks.tla with Ahooks.cfg, one invariant, and the constants overridden.
# Exit status 12 = the invariant is violated, 0 = it holds.
inv=$1; shift
dir=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
cp "$dir/Ahooks.tla" "$tmp/"
sed -e "/^INVARIANT/d" "$dir/Ahooks.cfg" > "$tmp/Ahooks.cfg"
sed -i "s/^SPECIFICATION Spec/SPECIFICATION Spec\nINVARIANT $inv/" "$tmp/Ahooks.cfg"
for kv in $1; do
  k=${kv%%=*}; v=${kv#*=}
  sed -i "s/^  $k = .*/  $k = $v/" "$tmp/Ahooks.cfg"
done
cd "$tmp" && ${MANYAN:-manyan} -DTLA-Library="$dir/../../modules" -noGenerateSpecTE Ahooks.tla
status=$?
rm -rf "$tmp"
exit $status
