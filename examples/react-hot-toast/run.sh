#!/bin/sh
# usage: run.sh FILTER   checks the runs in runs.txt that match, on 2 cores
mkdir -p out
grep -E "$1" runs.txt | while read c m; do
  start=$(date +%s.%N)
  cp cfg/$c.cfg .
  timeout ${LIMIT:-900} taskset -c 0,1 nice -n 19 manyan -workers 2 -config $c.cfg $m.tla > out/$c.out 2>&1
  code=$?
  rm -f $c.cfg ${m}_TTrace_*
  echo "$c exit=$code secs=$(echo "$(date +%s.%N) - $start" | bc) | $(grep -o '[0-9]* states generated, [0-9]* distinct states' out/$c.out | tail -1)"
  grep -E "^Error|rror:|Unknown|line [0-9]+, col" out/$c.out | grep -v -E "violated|behavior|^State" | head -3
done
