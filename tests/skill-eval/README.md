# Skill evaluation

This directory holds a fixed 8-component benchmark for the `react-tla` skill
([issue #63](https://github.com/soasme/React.tla/issues/63)).

## Layout

- `cases/<id>/buggy.jsx`: a small React 19 component with one known bug.
- `cases/<id>/fixed.jsx`: the same component with that bug fixed.
- `cases/<id>/case.json`: `reactMajor`, `strictMode`, the plain-English
  `expectation` given to the worker, and `knownBug` used only during grading.
- `eval.mjs`: runs Manyan on every `Model.tla` and `Model.cfg` under
  `<results-dir>/<id>/{buggy,fixed}/` and prints a JSON summary.
- `results.json`: the recorded run from 2027-01-02 at commit `047c178`.

## Protocol

Each of the 16 components (8 buggy and 8 fixed) is copied into a blind slot
directory as `Component.jsx`. A fresh worker agent reads only
`skills/react-tla/`, its own `Component.jsx`, `ReactMajor`, `StrictMode`, and
`expectation`. It does not see `cases/`, `case.json`, `examples/`, `tests/`, or
`docs/`, and it does not know whether its input is buggy or fixed.

All 16 generated specs are graded with `node tests/skill-eval/eval.mjs
<results-dir>` on `shire` using Manyan 0.40.2 under `MemoryMax=3G`.

During the 2027-01-02 run, the default `manyan` on `PATH` on the worker host
was 0.18.0 (which lacks `-DTLA-Library`). Fourteen workers self-checked using
a local 0.32.1 build already on disk; the workers for
`06-concurrent-like-toggle/buggy` and `08-effect-subscribe-gap/buggy` did not
run a local check. Final grading for all 16 specs ran with Manyan 0.40.2.

## Results (2027-01-02, commit `047c178`)

- Buggy specs that check (exit 0 or 12): **7 of 8 (87.5%)**.
- Buggy specs that find the known bug (exit 12 with matching counterexample):
  **6 of 8 (75.0%)**.
- Fixed control specs that check (exit 0 or 12): **8 of 8 (100.0%)**.
- Fixed control specs with no counterexample (exit 0): **6 of 8 (75.0%)**.

| Case | Buggy | Fixed control | Notes |
|---|---|---|---|
| `01-stale-counter-closure` | exit 12 (`CountMatchesClicks`, 17/12) | exit 0 (67/27) | Found lost increment across two clicks. |
| `02-leaked-window-listener` | exit 12 (`HitsMatchPings`, 7/7) | exit 12 (`HitsMatchPings`, 9/8) | Found leaked listener under StrictMode. Fixed control failed when `Env` fired `'ping'` before passive effect setup. |
| `03-strictmode-ref-guard` | exit 12 (`MsgMatchesLatest`, 5/5) | exit 0 (21/19) | Found StrictMode unsubscribe with unreset ref guard. |
| `04-debounce-stale-timer` | exit 0 (100/83) | exit 0 (1830/1222) | Missed bug because `Timer` had no `Late`, so equal-delay timers ran strictly FIFO. |
| `05-keyless-user-editor` | exit 12 (`DisplayedMatchesSelected`, 4/4) | exit 0 (9/8) | Found stale state after `userId` changed without `key`. |
| `06-concurrent-like-toggle` | exit 12 (`DisplayedEqualsServer`, 16/12) | exit 12 (`LikedMatchesServer`, 8/7) | Found out-of-order requests on buggy. On fixed, modelled request rejection and found a missing rollback (fixed only prevents concurrency). |
| `07-stale-imperative-handle` | exit 12 (`SubmittedMatchesText`, 22/18) | exit 0 (19/12) | Found stale closure with `[]` deps. |
| `08-effect-subscribe-gap` | exit 150 (parse error) | exit 0 (9/8) | Worker defined `Env`, colliding with `React`'s constant `Env`. |

## Gaps noticed in the run

- `skills/react-tla/references/api.md` does not show argument order for
  `KeyedElement`, `UseSyncExternalStore`, or `Invoke`.
- `skills/react-tla/references/mistakes.md` does not warn against naming a
  local operator `Env` or modelling `setTimeout` + async save as FIFO `Timer`
  without `Late`.
- In `02-leaked-window-listener`, the unguarded `Env` fired between commit and
  passive effect setup, producing a counterexample on the fixed control.
- In `06-concurrent-like-toggle/fixed.jsx`, disabling the button removes the
  concurrency race, but `try { await apiSetLiked(next); } finally {
  setPending(false); }` still leaves `liked` out of sync on rejection.
