# react-hot-toast 2.6.1

Project: [timolins/react-hot-toast](https://github.com/timolins/react-hot-toast), version 2.6.1, commit [`e725d38`](https://github.com/timolins/react-hot-toast/tree/e725d38e0faec05f7b8fb10644b616ef978d2f4d), MIT license. Checked with React.tla 0.2.0 and Manyan 0.38.0, under React 18 and 19, StrictMode on and off.

Files: [examples/react-hot-toast](../../examples/react-hot-toast). The full report, with draft upstream issues, is [a gist](https://gist.github.com/soasme/7b3373770242ef0c574c9c323419a8d7).

## What the model covers

* `ToastStore.tla`: the reducer ([src/core/store.ts:65](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/src/core/store.ts#L65)), `dispatch` and its listeners, `toast()`, `toast.loading`, `toast.success`, `toast.dismiss`, the `useStore` hook, the three effects of `useToaster`, the pause, and the ref callback of `ToastWrapper`.
* `Headless = TRUE` models a renderer built on `useToaster()`, without the ref callback. `Headless = FALSE` models `<Toaster>`.
* Each scenario module has its own app, its user actions and its invariant: `Switch.tla`, `Remount.tla`, `Timing.tla` and `Promise.tla`.


## Invariants

| Invariant | Says | Config |
|---|---|---|
| `ShowsItsToaster` | at rest, a toaster shows the toasts of its `toasterId` | `SwitchShows` |
| `NeverCrashes` | no render throws | `SwitchCrash` |
| `DismissedIsRemoved` | at rest, no dismissed toast is left | `SwitchRemoves` |
| `NeverRemovesVisible` | a remove timer never takes away a toast that is showing | `Remount`, `TimingRemove` |
| `PausedOnlyWhileShown` | a pause adds at most the time a toast spent paused | `TimingPause` |
| `SuccessHasItsOwnIcon` | a success toast does not keep the loading icon | `PromiseIcon` |

Six confirmed bugs. Open upstream pull requests already describe the first five. I found no issue or pull request for the sixth. One "model only" finding and one "by design" finding follow.

I confirmed each bug with the library's own code under React 18.3.1 and 19.3.1, in jsdom, with and without StrictMode. The published npm package `react-hot-toast@2.6.1` behaves the same under React 19.3.1.

| # | Bug | Severity | Fixed by open pull request |
| --- | --- | --- | --- |
| 1 | Changing `toasterId` can crash the component | medium | [pull request 443](https://github.com/timolins/react-hot-toast/pull/443) |
| 2 | After a `toasterId` change, dismissed toasts are never removed | medium | [pull request 440](https://github.com/timolins/react-hot-toast/pull/440) or [pull request 445](https://github.com/timolins/react-hot-toast/pull/445) |
| 3 | `useToaster` keeps showing the previous toaster's toasts | low | [pull request 443](https://github.com/timolins/react-hot-toast/pull/443) |
| 4 | A remounted toaster removes a toast that was shown again | low | [pull request 440](https://github.com/timolins/react-hot-toast/pull/440) |
| 5 | A toast created during a pause lives longer than its duration | low | [pull request 445](https://github.com/timolins/react-hot-toast/pull/445) |
| 6 | A toast shown again just before its remove timer is removed | low | none of the three |

I ran the repros against the head of each pull request on 2026-12-29: 440 at 9d434ed, 443 at e4a07d5 and 445 at 46b87ba. The last column lists the ones whose head passes the repro. I did not try to merge the three together.

## Bugs

### 1. Changing `toasterId` can crash the component

Severity: medium. The render throws, and without an error boundary React removes the whole tree. It needs a `toasterId` that changes at run time.

Already reported: [pull request 443](https://github.com/timolins/react-hot-toast/pull/443) describes it for `useToasterStore`. It happens with `<Toaster>` too.

Documented behaviour: "You can change the toasterId to have a different toaster instance." ([toaster docs](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/site/pages/docs/toaster.mdx))

Cause: [src/core/store.ts:192](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/src/core/store.ts#L192-L197) compares the new toaster's entry with the entry that existed at the first mount. If the first toaster had an entry and the new one has none, the effect calls `setState(undefined)`. The next render reads `state.toasts`.

Repro: `node repro.mjs switch-crash toaster`

`TypeError: Cannot read properties of undefined (reading 'toasts')`. The new `toasterId` has never had a toast. With `<Toaster>`, the old toaster must also be empty at the switch, because a rendered toast measures its height again and so creates the new toaster's entry first.

Counterexample from `SwitchCrash-toaster-19-plain-asis`, showing only what changes in each state:

```
1. Initial: clicks = 0, pending = 0, toasterId = {}, shown = {}, store = <<>>, mounted = "new"
2. Mount: mounted = "mounted"
3. Next: clicks = 1, store = [a |-> <<>>]
4. Next: clicks = 2
5. Internal: toasterId = {"a"}, shown = {<<>>}
7. Next: clicks = 3
8. Internal: toasterId = {"b"}
10. Internal: toasterId = {}, shown = {}, mounted = "unmounted"
```

Model check of the fix: the effect sets the current entry, or the empty state, every time. With it, `SwitchCrash` passes under React 18 and 19, with and without StrictMode, for both renderers.

### 2. After a `toasterId` change, dismissed toasts are never removed

Severity: medium. Hidden toasts stay in the DOM and in the store, where they count toward the limit of 20.

Already reported: [pull request 445](https://github.com/timolins/react-hot-toast/pull/445) ("stale toaster dispatch").

Documented behaviour: "Toasts will auto-remove after 1 second by default." ([toast docs](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/site/pages/docs/toast.mdx))

Cause: [src/core/use-toaster.ts:17](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/src/core/use-toaster.ts#L17-L33): `addToRemoveQueue` is a `useCallback` with `[]` dependencies. It keeps the first render's `dispatch`, so it sends `REMOVE_TOAST` to the first `toasterId`.

Repro: `node repro.mjs switch-removes toaster`

The dismissed toast of toaster `b` is still there 60 seconds later.

Counterexample from `SwitchRemoves-toaster-19-plain-asis`, showing only what changes in each state:

```
1. Initial: clicks = 0, pending = 0, toasterId = {}, shown = {}, store = <<>>, mounted = "new"
2. Mount: toasterId = {"a"}, shown = {<<>>}, mounted = "mounted"
4. Next: clicks = 1
5. Internal: toasterId = {"b"}
7. Next: clicks = 2, store = [b |-> <<<<"tb", TRUE>>>>]
8. Internal: shown = {<<<<"tb", TRUE>>>>}
12. Next: clicks = 3, store = [b |-> <<<<"tb", FALSE>>>>]
13. Internal: shown = {<<<<"tb", FALSE>>>>}
14. Internal: pending = 1
16. Next: pending = 0, store = [a |-> <<>>, b |-> <<<<"tb", FALSE>>>>]
```

Model check of the fix: the removal goes to the current toaster. With it, `SwitchRemoves` passes under React 18 and 19, with and without StrictMode, for both renderers.

### 3. `useToaster` keeps showing the previous toaster's toasts

Severity: low. It lasts until the new toaster gets a toast. `<Toaster>` does not show it.

Already reported: [pull request 443](https://github.com/timolins/react-hot-toast/pull/443).

Documented behaviour: "You can create multiple independent toaster instances by providing a unique `toasterId`." ([useToaster docs](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/site/pages/docs/use-toaster.mdx))

Cause: The same comparison as bug 1, [src/core/store.ts:192](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/src/core/store.ts#L192-L197). When neither the first mount nor the new toaster has an entry, the two are equal and the old state stays.

Repro: `node repro.mjs switch-stale headless`

Toaster `b` has no toasts and shows the toast of toaster `a`.

Counterexample from `SwitchShows-headless-19-plain-asis`, showing only what changes in each state:

```
1. Initial: clicks = 0, pending = 0, toasterId = {}, shown = {}, store = <<>>, mounted = "new"
2. Mount: toasterId = {"a"}, shown = {<<>>}, mounted = "mounted"
3. Next: clicks = 1, store = [a |-> <<<<"ta", TRUE>>>>]
5. Next: clicks = 2
6. Internal: toasterId = {"b"}, shown = {<<<<"ta", TRUE>>>>}
```

Model check of the fix: the same change as for bug 1. With it, `SwitchShows` passes under React 18 and 19, with and without StrictMode, for both renderers.

### 4. A remounted toaster removes a toast that was shown again

Severity: low. The toaster must unmount and mount again within the remove delay of a dismiss, and the app must reuse the toast id.

Already reported: [pull request 440](https://github.com/timolins/react-hot-toast/pull/440). Its description says a plain `<Toaster />` setup is not affected. The repro shows it with one `<Toaster />` that remounts.

Documented behaviour: "To prevent duplicates of the same kind, you can provide a unique permanent id." A `blank` toast lasts 4000 ms. ([toast docs](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/site/pages/docs/toast.mdx))

Cause: [src/core/use-toaster.ts:13](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/src/core/use-toaster.ts#L13-L33): the remove timers belong to one instance and are not cleared when it unmounts. The new instance cannot cancel them.

Repro: `node repro.mjs remount toaster`

The toast, shown again with a 4000 ms duration, is gone after 900 ms.

Counterexample from `Remount-toaster-19-plain-asis`, showing only what changes in each state:

```
1. Initial: clicks = 0, now = 1, mountedToasters = 0, pending = 0, store = <<>>, removedVisible = FALSE
2. Mount: mountedToasters = 1
3. Next: clicks = 1, store = [default |-> <<<<"x", TRUE>>>>]
5. Next: clicks = 2, store = [default |-> <<<<"x", FALSE>>>>]
7. Internal: pending = 2
10. Next: clicks = 3
11. Internal: mountedToasters = 0
12. Internal: pending = 1
13. Next: clicks = 4, store = [default |-> <<<<"x", TRUE>>>>]
14. External: now = 2
15. Next: pending = 0, store = [default |-> <<>>], removedVisible = TRUE
```

Model check of the fix: an unmounting toaster clears its remove timers. With it, `Remount` passes under React 18 and 19, with and without StrictMode, for both renderers.

### 5. A toast created during a pause lives longer than its duration

Severity: low. A toast stays on screen longer than asked, by the time the pointer was already there before the toast was created.

Already reported: [pull request 445](https://github.com/timolins/react-hot-toast/pull/445) ("pause timing").

Documented behaviour: "`startPause()`: Pause all toast timers" ([useToaster docs](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/site/pages/docs/use-toaster.mdx)). A pause should add only the time a toast spent paused.

Cause: [src/core/store.ts:122](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/src/core/store.ts#L122-L130): `END_PAUSE` adds the whole pause to every toast, including a toast created or updated after the pause began.

Repro: `node repro.mjs pause toaster`

The pointer stays 10 seconds, a second toast appears, and the pointer leaves 0.1 seconds later. The second toast has a 4 second duration and is still visible after 4.1 seconds. It is dismissed about 14 seconds after the pointer leaves.

In the trace, the second `toast()` call stands for code, such as a finished request, not for a click: the pointer is still over the toasts.

Counterexample from `TimingPause-toaster-19-plain-asis`, showing only what changes in each state:

```
1. Initial: clicks = 0, now = 1, pending = 0, hovered = <<>>, store = <<>>, removedVisible = FALSE
3. Next: clicks = 1, hovered = [x |-> 0], store = [ default |-> <<0, <<[id |-> "x", visible |-> TRUE, created |-> 1, extra |-> 0]>>>> ]
4. Next: clicks = 2, store = [ default |-> <<1, <<[id |-> "x", visible |-> TRUE, created |-> 1, extra |-> 0]>>>> ]
6. External: now = 2, hovered = [x |-> 1]
7. Next: clicks = 3, hovered = [x |-> 0], store = [ default |-> <<1, <<[id |-> "x", visible |-> TRUE, created |-> 2, extra |-> 0]>>>> ]
12. Next: clicks = 4, store = [ default |-> <<0, <<[id |-> "x", visible |-> TRUE, created |-> 2, extra |-> 1]>>>> ]
```

Model check of the fix: `END_PAUSE` counts from the later of the pause start and the creation time. With it, `TimingPause` passes under React 18 and 19, with and without StrictMode, for both renderers.

### 6. A toast shown again just before its remove timer is removed

Severity: low. The second call must come from outside an event handler, such as a finished request, and the old timer must fire before React has run its effects. That window is short.

Already reported: I found no issue or pull request. The heads of pull requests 440, 443 and 445 all show it.

Documented behaviour: "Each toast call returns a unique id. Use in the toast options to update the existing toast." A `blank` toast lasts 4000 ms. ([toast docs](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/site/pages/docs/toast.mdx))

Cause: [src/core/use-toaster.ts:23](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/src/core/use-toaster.ts#L23-L30): the timer dispatches `REMOVE_TOAST` without looking at the toast. Only an effect cancels it, and that effect runs after the next render ([src/core/use-toaster.ts:101](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/src/core/use-toaster.ts#L101-L115)).

Repro: `node repro.mjs late-remove toaster`

A toast is dismissed. 999 ms later the same id is shown again, and the timer fires 1 ms after that. The toast is gone. In the control, `node repro.mjs late-remove-control toaster`, React runs its effects before the timer fires and the toast stays.

Counterexample from `TimingRemove-toaster-19-plain-asis`, showing only what changes in each state:

```
1. Initial: clicks = 0, now = 1, pending = 0, hovered = <<>>, store = <<>>, removedVisible = FALSE
3. Next: clicks = 1, hovered = [x |-> 0], store = [ default |-> <<0, <<[id |-> "x", visible |-> TRUE, created |-> 1, extra |-> 0]>>>> ]
5. Next: clicks = 2, store = [ default |-> <<0, <<[id |-> "x", visible |-> FALSE, created |-> 1, extra |-> 0]>>>> ]
7. Internal: pending = 2
10. Next: clicks = 3, pending = 3
11. Next: pending = 2, store = [ default |-> <<0, <<[id |-> "x", visible |-> TRUE, created |-> 1, extra |-> 0]>>>> ]
12. External: now = 2
13. Next: pending = 1, store = [default |-> <<0, <<>>>>], removedVisible = TRUE
```

Model check of the fix: the timer removes the toast only if it is still dismissed. With it, `TimingRemove` passes under React 18 and 19, with and without StrictMode, for both renderers.

## Model only

`<Toaster>` shows the previous toaster's toasts after a `toasterId` change. My first model predicted this. The real library does not do it: each rendered toast's ref callback dispatches to the new toaster, and that refreshes the state. I added the ref callback to the model, and `SwitchShows` now holds for `<Toaster>`. Bug 3 is what remains, in the headless hook.

## By design, or intent unclear

**A loading icon stays on the success toast.** With `toast.promise(p, msgs, { loading: { icon } })`, the success toast keeps the loading icon instead of the checkmark. `node repro.mjs promise-icon toaster` shows it, and `PromiseIcon.tla` finds it. The reducer merges an update into the toast it replaces ([src/core/store.ts:76](https://github.com/timolins/react-hot-toast/blob/e725d38e0faec05f7b8fb10644b616ef978d2f4d/src/core/store.ts#L76)), and updating by id is documented. The docs also call `loading` a type-specific option, so a user may expect the icon to end with the loading state. I don't know which the author intends. I found no issue or pull request about it.

```
1. Initial: clicks = 0, pending = 0, store = <<>>
3. Next: clicks = 1, pending = 1, store = [default |-> <<<<"loading", "hourglass">>>>]
4. Next: pending = 0, store = [default |-> <<<<"success", "hourglass">>>>]
```

## What the model leaves out

* Styles, animation, `calculateOffset`, the measured heights and the `MutationObserver`.
* The limit of 20 toasts, `toast.error`, `toast.custom`, `toast.remove`, the error path of `toast.promise`, and merging of `toastOptions`.
* Where the pointer is. The model allows a hover only while a visible toast exists.
* Two toasters mounted at the same time.
* Real time. The clock has three ticks, a `blank` toast lasts two, and the remove delay is one. Each scenario allows 1 to 5 user actions.

A check that holds means no counterexample within these limits, not that the library is correct.


## Method

1. Write invariants from a reading of the source, then find the sentence in the project's docs that each one rests on.
2. Check the model against it.
3. Reproduce the counterexample with the library's own code. A counterexample that the library does not show is a modelling error.
4. Change the model the way a fix would change the code, and check that the invariant then holds.

I chose the scenarios and invariants before I read the upstream pull requests. I wrote the `Remount` module after I had seen their titles, but it was already on my list, and I had seen issues 409 and 428 before the final model. I read the pull requests afterwards to see what was already known.

Four errors in my own work showed up:

* The first model left out the ref callback and predicted a bug that `<Toaster>` does not have.
* A 0 ms timer on the coarse clock fired again and again, so the state space had no end.
* My first fix for the `toasterId` bugs passed under React 19 and failed under React 18: it skipped `setState` while an older update was still queued.
* Every toast in the first timing model came from a click, so React flushed its effects at once and `TimingRemove` seemed to hold. Adding a toast from a finished request found bug 6.


## Checks

104 runs: 7 scenarios, both renderers, React 18 and 19, with and without StrictMode, each as the library is and, where there is a fix, with the fix. They ran on 2 cores at a time on two shared Linux machines and took 63 minutes of wall time in all. The largest was `TimingPause-toaster-18-strict-fixed` with 443,515 distinct states. A violated run stops at the first counterexample, so its state count is partial.


## Reproduce

In `examples/react-hot-toast`:

```sh
manyan -add https://github.com/soasme/React.tla
manyan TimingRemove.tla      # one of the seven configs
python3 gen.py && sh run.sh .   # all runs, on Linux

sh setup.sh r18 18.3.1 && sh setup.sh r19 19.3.1 && sh all.sh   # real React
```

`node repro.mjs` runs in the `r18` and `r19` folders that `setup.sh` makes. In the repository itself, `node tests/models.mjs` checks the seven configs.
