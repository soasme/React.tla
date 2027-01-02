# Goals

The values below are measured. The targets are proposed, not yet set by the
maintainer.

## Project

| Goal | Metric | How measured | Current | Target | Progress |
|---|---|---|---|---|---|
| The model does what React does | conformance checks that pass, of all | `node tests/conformance/run.mjs` (CI workflow `test`) | 255 of 255, 2026-12-30, run 52594734000 | all (proposed) | 255 of 255, 100.0% |
| Common hooks are modelled | hooks modelled, of the 18 listed below | "What is modelled" in README.md | 16 of 18, 2026-12-30 | 18 of 18 by 0.4.0 (proposed) | 16 of 18, 88.9% |
| Real projects get checked | projects with a page in docs/bugs-found, of the 41 listed in ROADMAP.md | rows of docs/bugs-found/index.md | 28 of 41, 2026-12-30 | 41 of 41 (proposed) | 28 of 41, 68.3% |
| Reported bugs are real | bugs reproduced in real React, of the bugs reported | the "reproduced" column of docs/bugs-found/index.md | 131 of 131, 2026-12-30 | all (proposed) | 131 of 131, 100.0% |
| Scans find what was not known | bugs not reported upstream, of the bugs reported | the "upstream status" column of docs/bugs-found/index.md; a bug an upstream issue or PR partly covers counts as reported, a merely related one does not | 93 of 131, 2026-12-30 | no target | 93 of 131, 71.0% |

The 18 hooks are `useActionState`, `useCallback`, `useContext`,
`useDeferredValue`, `useEffect`, `useEffectEvent`, `useFormStatus`, `useId`,
`useImperativeHandle`, `useInsertionEffect`, `useLayoutEffect`, `useMemo`,
`useOptimistic`, `useReducer`, `useRef`, `useState`, `useSyncExternalStore` and
`useTransition`. `useCallback` counts as modelled through the dependency list of
the effect or ref callback that takes it. `useReducer` counts, although a
reducer cannot read props or other state. Missing: `useEffectEvent` and
`useInsertionEffect`.

## The skill

| Goal | Metric | How measured | Current | Target | Progress |
|---|---|---|---|---|---|
| The skill is well formed | skills that pass `skills-ref validate`, of all | CI workflow `skills` | 1 of 1, 2026-12-30 | all (proposed) | 1 of 1, 100.0% |
| An agent finds real bugs with it | buggy components whose generated spec finds the known bug (exit 12 with a matching counterexample), of the 8 cases in `tests/skill-eval` | `tests/skill-eval/results.json`; `node tests/skill-eval/eval.mjs <results-dir>` runs Manyan to record exit status and state counts, and whether a counterexample finds the known bug is judged by hand from the trace (agent runs from the 2027-01-02 blind eval are not reproducible from the repo alone) | 6 of 8, 2027-01-02, `047c178` | 8 of 8 (proposed) | 6 of 8, 75.0% |
| Specs from the skill check | buggy components whose generated spec checks in Manyan (exit 0 or 12), of the 8 cases in `tests/skill-eval` | `tests/skill-eval/results.json`; exit status recorded by `node tests/skill-eval/eval.mjs <results-dir>` | 7 of 8, 2027-01-02, `047c178` | 8 of 8 (proposed) | 7 of 8, 87.5% |
| Specs have no false counterexample | fixed control components whose generated spec passes with no counterexample (exit 0), of the 8 fixed controls in `tests/skill-eval` | `tests/skill-eval/results.json`; exit status recorded by `node tests/skill-eval/eval.mjs <results-dir>` | 6 of 8, 2027-01-02, `047c178` | 8 of 8 (proposed) | 6 of 8, 75.0% |
