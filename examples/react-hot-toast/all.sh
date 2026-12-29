#!/bin/sh
# Every scenario, both renderers, React 18 and 19, with and without StrictMode.
for r in r18 r19; do
  cp repro.mjs $r/
  (cd $r; for s in switch-stale switch-crash switch-removes remount late-remove late-remove-control pause promise-icon; do
    for k in toaster headless; do
      timeout 60 node repro.mjs $s $k
      timeout 60 node repro.mjs $s $k strict
    done
  done)
done
