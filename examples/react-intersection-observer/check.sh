#!/bin/bash
# Runs one model over React 18/19, StrictMode on/off, one invariant at a time.
# usage: [CFG=Name] ./check.sh Spec [key=value ...]   e.g. ./check.sh UseInView TriggerOnce=FALSE
#        CFG=UseInViewFixed ./check.sh UseInView TriggerOnce=FALSE   (the settings come from UseInViewFixed.cfg)
# Prints, for each combination, the exit status of Manyan (0 holds, 12 violated) and the states visited.
spec=$1; shift
dir=$(mktemp -d)
base=${CFG:-$spec}
for inv in $(grep '^INVARIANT' $base.cfg | awk '{print $2}'); do
  for major in 18 19; do for strict in FALSE TRUE; do
    cp $base.cfg $dir/$spec.cfg
    sed -i "/^INVARIANT/d; s/ReactMajor = .*/ReactMajor = $major/; s/StrictMode = .*/StrictMode = $strict/; s/^SPECIFICATION Spec/SPECIFICATION Spec\nINVARIANT $inv/" $dir/$spec.cfg
    for kv in "$@"; do k=${kv%%=*}; v=${kv#*=}; sed -i "s/^  $k = .*/  $k = $v/" $dir/$spec.cfg; done
    out=$(timeout ${RUN_TIMEOUT:-900} manyan -DTLA-Library=../../modules -noGenerateSpecTE -config $dir/$spec.cfg $spec.tla 2>&1); st=$?
    n=$(echo "$out" | grep -oE '[0-9,]+ distinct states found' | tail -1)
    echo "$inv React $major StrictMode $strict: exit $st ${n}"; [ $st = 124 ] && echo "  (timeout)"
  done; done
done
rm -rf $dir
