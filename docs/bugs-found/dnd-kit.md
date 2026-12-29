# @dnd-kit/core 6.3.1 and @dnd-kit/sortable 10.0.0

Project: [clauderic/dnd-kit](https://github.com/clauderic/dnd-kit), `@dnd-kit/core` 6.3.1 (tag `@dnd-kit/core@6.3.1`, commit [`e9215e8`](https://github.com/clauderic/dnd-kit/tree/e9215e820798459ae036896fce7fd9a6fe855772)) and `@dnd-kit/sortable` 10.0.0 (commit `2d86292`), the latest releases on npm, MIT license. `main` of the repository is now the rewrite (`@dnd-kit/react` 0.5.x); this page is about the released `core` and `sortable` packages. Checked with React.tla 0.2.0 and Manyan 0.38.1, under React 18 and 19, StrictMode on and off.

Files: [examples/dnd-kit](../../examples/dnd-kit).

## What the model covers

About 750 lines of source: [`DndContext.tsx`](https://github.com/clauderic/dnd-kit/blob/e9215e820798459ae036896fce7fd9a6fe855772/packages/core/src/components/DndContext/DndContext.tsx) (768 lines), [`AbstractPointerSensor.ts`](https://github.com/clauderic/dnd-kit/blob/e9215e820798459ae036896fce7fd9a6fe855772/packages/core/src/sensors/pointer/AbstractPointerSensor.ts) (275), [`KeyboardSensor.ts`](https://github.com/clauderic/dnd-kit/blob/e9215e820798459ae036896fce7fd9a6fe855772/packages/core/src/sensors/keyboard/KeyboardSensor.ts) (the lifecycle part) and [`useDroppableMeasuring.ts`](https://github.com/clauderic/dnd-kit/blob/e9215e820798459ae036896fce7fd9a6fe855772/packages/core/src/hooks/utilities/useDroppableMeasuring.ts) (169). Why this part: it is all timers, listeners on `document` and `window`, refs that a closure reads later, and an `await`, which is where React bugs live. `Dnd.tla` models:

* `instantiateSensor` and its `onStart`, and the handler of `createHandler(DragEnd | DragCancel)` that calls `onDragEnd` or `onDragCancel`, with its optional `await cancelDrop(event)`. `activeRef.current` (who may start a drag) and `sensorContext.current.active` (set by a layout effect, so it follows a commit) are read when a handler runs, not when it was made.
* `AbstractPointerSensor`: the listeners it attaches, the optional `delay` activation constraint and its timer, `handleEnd`, `handleCancel`, `handleKeydown` (Escape), `onAbort`, and `detach()` with its `setTimeout(removeAll, 50)` of the document listeners.
* `KeyboardSensor`: `attach()` with the `setTimeout` that adds the `keydown` listener, `handleEnd` (Enter), `handleCancel` (Escape, window `resize`).
* `useDroppableMeasuring`'s `queue` (`measureDroppableContainers` with and without ids, the effect that empties it, `measuringScheduled`), and `SortableContext`'s call to `measureDroppableContainers(items)` when `items` change during a drag.
* The unmount of `DndContext` at any point, including during a drag, during a pending delay and while `cancelDrop` is awaited.

The browser is the world: each event a sensor listens to (pointerup, Escape, Enter, `resize`) and each timer is a task of the `DndContext` that made the sensor. It ends at any time, and finds the listener attached or not.

## Invariants

| Invariant | Says | Why |
|---|---|---|
| `NoMeasuringAtRest` | at rest, with no drag, nothing is queued to measure (`measuringScheduled` is false) | the queue exists to be emptied after a measurement |
| `NoCallbackAfterUnmount` | `onDragEnd` and `onDragCancel` are not called after `DndContext` unmounted | the props belong to the unmounted tree |
| `NoListenerAfterUnmount` | at rest, after the unmount, no sensor is left running | an unmounted tree must not keep `document` listeners |
| `EndedSensorIsDeaf` | a sensor that ended or cancelled never runs `handleEnd` or `handleCancel` again | |
| `OneOutcomePerDrag` | one drag gives `onDragEnd` or `onDragCancel`, not both | |
| `AbortOnce` | `onDragAbort` is called once for a drag that never activated | |
| `KeyboardListenerReleased` | a keyboard sensor that ended has no `keydown` listener | |

Four confirmed bugs. I confirmed each in real React 18.3.1 and 19.3.1, in jsdom, with `@dnd-kit/core` 6.3.1 from npm, with and without StrictMode (`npm test`: 9 bug tests fail, 4 controls pass, in all four setups).

| # | Bug | Severity | Upstream |
|---|---|---|---|
| 1 | `measuringScheduled` stays true after the first drag | low | not reported (related open issue [#2148](https://github.com/clauderic/dnd-kit/issues/2148), another defect of the same effect) |
| 2 | `DndContext` does not detach the active sensor when it unmounts: listeners leak and `onDragEnd` is called after the unmount | medium | open issue [#2179](https://github.com/clauderic/dnd-kit/issues/2179) and open PR [#2186](https://github.com/clauderic/dnd-kit/pull/2186); the `cancelDrop` in flight case not mentioned there |
| 3 | A pointer sensor handles Escape twice if it comes within 50 ms of pointerup: two outcomes, or `onDragAbort` twice | low | not reported |
| 4 | A keyboard sensor cancelled before its `setTimeout` runs leaks a `keydown` listener that ends the next drag | low | not reported as such; open PR [#2186](https://github.com/clauderic/dnd-kit/pull/2186) clears that timer in `detach()` |

## Bugs

### 1. `measuringScheduled` stays true after the first drag

Severity: low. `useDndContext().measuringScheduled` is part of the public context. Anything that reads it to wait for a measurement waits forever. Nothing in `core` or `sortable` reads it.

Upstream: not reported. [#2148](https://github.com/clauderic/dnd-kit/issues/2148) (open) is about the same effect dropping ids queued in a window, a different defect.

Cause: [`useDroppableMeasuring.ts:118`](https://github.com/clauderic/dnd-kit/blob/e9215e820798459ae036896fce7fd9a6fe855772/packages/core/src/hooks/utilities/useDroppableMeasuring.ts#L113-L133) calls `measureDroppableContainers()` with no ids when a drag starts, and `setQueue` turns `null` into `[]`. The effect that empties the queue tests `queue && queue.length > 0` ([line 126](https://github.com/clauderic/dnd-kit/blob/e9215e820798459ae036896fce7fd9a6fe855772/packages/core/src/hooks/utilities/useDroppableMeasuring.ts#L124-L132)), which is false for `[]`. `measuringScheduled` is `queue != null`, so it is true until a call with ids empties it.

Counterexample from `Dnd.tla`, `NoMeasuringAtRest`:

```
1. user: pointerdown on the draggable      sensor made, onStart, active = TRUE
2. commit; effect [dragging]               measureDroppableContainers(): queue = 0 (an empty array)
3. effect [queue]                          queue.length > 0 is false: queue stays
4. pointerup, commit                       active = FALSE, queue = 0: measuringScheduled is true at rest
```

Repro: `npm test`, `bug 1: measuringScheduled is false when no drag is going on` fails with `true !== false` ("after the drag ended"). The control `a measure with ids does empty the queue` passes.

Fix: test `queue != null` in that effect, and run it after every render (no dependency array). The model with `Fixed = TRUE` holds. With only the test changed and the dependency `[JSON.stringify(queue)]` kept, the checker still finds one order on React 18 that leaves `measuringScheduled` set: a drag cancelled before the passive effect of its start has run, then a second drag started before the render of the clear. I did not reproduce that order in real React.

### 2. `DndContext` does not detach the active sensor when it unmounts

Severity: medium. A drag that is live when the tree goes away (a route change during a keyboard drag, a list that unmounts on pointerdown) leaves the sensor's listeners on `document` and `window` (the keyboard sensor's `keydown`, `resize` and `visibilitychange`). The next Enter, Space or Escape anywhere on the page runs the orphaned sensor, `onDragEnd` or `onDragCancel` of the unmounted tree is called, and a pointer drag ends at the next pointerup the same way. The same happens when the unmount comes while `cancelDrop` is awaited: the handler resumes and calls `onDragEnd`.

Upstream: open issue [#2179](https://github.com/clauderic/dnd-kit/issues/2179), open PR [#2186](https://github.com/clauderic/dnd-kit/pull/2186) (tears down the active sensor on unmount). Its description and tests cover the keyboard and pointer sensors; I found no mention of the `cancelDrop` in flight case.

Cause: [`DndContext.tsx`](https://github.com/clauderic/dnd-kit/blob/e9215e820798459ae036896fce7fd9a6fe855772/packages/core/src/components/DndContext/DndContext.tsx#L326) keeps the sensor in `activeSensorRef` and nothing cleans it up on unmount; `detach()` runs only from `handleEnd` and `handleCancel`. The handler of `createHandler` ([line 430](https://github.com/clauderic/dnd-kit/blob/e9215e820798459ae036896fce7fd9a6fe855772/packages/core/src/components/DndContext/DndContext.tsx#L430-L470)) reads `latestProps.current` and does not check that the component is mounted.

Counterexample from `Dnd.tla`, `NoCallbackAfterUnmount`:

```
1. user: Space on the draggable           keyboard sensor, onStart, active = TRUE, sensorContext.active = TRUE
2. user: the page unmounts DndContext     the sensor is not detached
3. setTimeout: keydown listener added
4. user: Enter                            handleEnd -> onEnd -> onDragEnd(event) of the unmounted tree: late = 1
```

Repro, `npm test` (React 18 and 19): `no onDragEnd after DndContext unmounted (keyboard sensor)` fails with `+ 'end'` in the calls (expected `['start']`); the same for the pointer sensor and for `cancelDrop` still pending; `no listener left on the document after DndContext unmounted` fails with `keydown: 1, resize: 1, visibilitychange: 1` left. Control `the drag ends, no unmount` passes: one `onDragEnd`, no listener left.

Fix: detach the active sensor in an unmount effect (what #2186 does), and make the handler of `createHandler` skip the callbacks when unmounted. The model with `Fixed = TRUE` holds.

### 3. A pointer sensor handles Escape twice within 50 ms of pointerup

Severity: low (a 50 ms window). `detach()` removes the pointer listeners at once but the document ones, among them the Escape handler, [after 50 ms](https://github.com/clauderic/dnd-kit/blob/e9215e820798459ae036896fce7fd9a6fe855772/packages/core/src/sensors/pointer/AbstractPointerSensor.ts#L159) (`setTimeout(this.documentListeners.removeAll, 50)`). An Escape in that window runs `handleCancel` on a sensor that has already ended. With an activation constraint (`delay`) and a release before it, `onDragAbort` is called twice for one press. With an async `cancelDrop`, which is awaited after pointerup, the second call goes through `createHandler` while the first waits: `onDragCancel` is called, and when `cancelDrop` resolves `false`, `onDragEnd` is called as well, for one drag.

Upstream: not reported.

Counterexample from `Dnd.tla`, `OneOutcomePerDrag` (`Cancelable = TRUE`):

```
1. pointerdown, onStart                    sensorContext.active = TRUE
2. pointerup                               handleEnd: detach (the Escape listener stays 50 ms); the handler awaits cancelDrop
3. Escape                                  handleKeydown -> handleCancel -> handler: onDragCancel(event), activeRef = null
4. cancelDrop resolves false               the first handler goes on: onDragEnd(event)
```

Repro, `npm test`: `Escape within 50 ms of pointerup does not give a second outcome (cancelDrop)` fails with `calls: start,cancel,end`; `Escape within 50 ms of a released pending drag aborts it once (delay)` fails with the calls `['abort', 'abort']`. Control: Escape after 80 ms does nothing.

Fix: ignore `handleEnd` and `handleCancel` on a sensor that has ended (a flag set in `detach()`), or remove the Escape listener with the others. The model with `Fixed = TRUE` holds.

### 4. A keyboard sensor cancelled before its `setTimeout` runs leaks a `keydown` listener

Severity: low (the cancel must come before a timer of 0 ms, as a `resize` right after Space). [`KeyboardSensor.attach()`](https://github.com/clauderic/dnd-kit/blob/e9215e820798459ae036896fce7fd9a6fe855772/packages/core/src/sensors/keyboard/KeyboardSensor.ts#L66) adds the window listeners at once and the `keydown` listener in `setTimeout(() => this.listeners.add(...))`. If `handleCancel` (window `resize`, `visibilitychange`) runs first, `detach()` removes nothing from `listeners`, then the timer adds the listener to a dead sensor and nothing removes it. A later Enter, Space or Escape runs it: `onEnd` of that dead sensor reaches `DndContext`, which ends whatever drag is live then, and clears `activeRef`.

Upstream: not reported as such. Open PR [#2186](https://github.com/clauderic/dnd-kit/pull/2186) makes `KeyboardSensor.detach()` clear that timer, which fixes this too.

Counterexample from `Dnd.tla`, `KeyboardListenerReleased`:

```
1. user: Space                  keyboard sensor, onStart; the setTimeout is queued
2. window resize                handleCancel: detach (listeners empty), onDragCancel
3. the timer runs               keydown listener added to the ended sensor
```

With `MaxSensors = 2`, `EndedSensorIsDeaf` shows the consequence: a pointer drag started after step 3 is ended by Enter.

Repro, `npm test`: `a cancelled keyboard sensor leaves no keydown listener` fails with `1 !== undefined`; `Enter does not end a pointer drag through a cancelled keyboard sensor` fails with the calls `start,cancel,start,end`. The test holds the sensor's `setTimeout(fn)` until after the resize, to put the two in the order that a browser can produce. Control: without the cancelled sensor, Enter does not end the pointer drag.

Fix: clear the timer in `detach()`, or have it check that the sensor has not been detached. The model with `Fixed = TRUE` holds.

## Checked, no bug found

* The registry of draggables (`draggableNodes` in a layout effect, the `key` check in the cleanup) and of droppables (`RegisterDroppable`, `UnregisterDroppable` and `SetDroppableDisabled` with their `key` check): read, not modelled. A droppable that remounts with the same id in one commit unregisters before it registers, and the `key` check protects the new one.
* The delay timer: `detach()` clears it, so a released pending drag does not start.
* The `SortableContext` call `measureDroppableContainers(items)` while dragging does empty the queue (control of bug 1).
* The cancel of the `cancelDrop` Promise: while it is awaited `activeRef` stays set, so no second drag starts (by design).
* With `Fixed = TRUE`, every invariant holds: React 18 and 19, StrictMode on and off, two sensors, one unmount, delay and `cancelDrop` (about 5 minutes each).

## Not modelled

Coordinates, the distance constraint and tolerance, `onDragMove`, `onDragOver`, collisions and `over` (its `rect` is a copy taken when `overId` changes, so it can go stale after a remeasure; not checked), rect measurement and the numeric `frequency` timer of `useDroppableMeasuring` (its timeout is not cleared on unmount, and has no visible effect), auto-scroll, the Mouse and Touch sensors, the drag overlay, accessibility announcements and `RestoreFocus`, a draggable that unmounts while a drag is pending (`onStart` then returns early and leaves `activeRef` set until the pointer is released), and the bug of [#2148](https://github.com/clauderic/dnd-kit/issues/2148) (ids are not tracked, only the length of the queue).

Gaps in React.tla found on the way: [#125](https://github.com/soasme/React.tla/issues/125) (task `arg`s of different types), [#126](https://github.com/soasme/React.tla/issues/126) (invariants cannot read refs; `activeRef` is mirrored in the world), [#127](https://github.com/soasme/React.tla/issues/127) (listeners that stay attached; each event a sensor listens to is a task made when the sensor is). The model also lets a handler run before the mount's passive effects ([#82](https://github.com/soasme/React.tla/issues/82)), which is why the fix of bug 2 in `Dnd.tla` acts only after the unmount.

## Rerun

```sh
cd examples/dnd-kit
FAST=1 ./check.sh      # the model checks without the fixes, a minute
./check.sh             # and with the fixes, 4 runs of about 5 minutes
npm install
for v in 18 19; do npm run react:$v && STRICT=0 npm test; STRICT=1 npm test; done
```

`npm test` fails 9 tests and passes 4 in each setup. See [examples/dnd-kit/README.md](../../examples/dnd-kit/README.md).
