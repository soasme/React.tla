------------------------------ MODULE ObserveLib ------------------------------
(***************************************************************************)
(* The part of react-intersection-observer 11.0.1 that is not React: the   *)
(* module-level cache of observers in src/observe.ts, and the browser's    *)
(* IntersectionObserver that sits under it.                                *)
(*                                                                         *)
(* Source: https://github.com/thebuilder/react-intersection-observer/tree/ *)
(* v11.0.1 (aa231b3a23ec000db0edb434693f9661ff422970). Line numbers in     *)
(* comments are those of that tag. No code is copied.                      *)
(*                                                                         *)
(* Two elements, "A" and "B", can be on the page. Each can be in view or   *)
(* not, and scrolls by itself (an event of the root component). The        *)
(* options of a subscriber are reduced to an id, 1 or 2: what              *)
(* optionsToId returns (observe.ts:47-62). Two subscribers with the same   *)
(* id share one IntersectionObserver.                                      *)
(*                                                                         *)
(* The browser's rules, from the IntersectionObserver specification:       *)
(*  - observe(target) on a target the observer already has does nothing;   *)
(*  - observe(target) on a new target means the observer has no value for  *)
(*    it yet;                                                              *)
(*  - when the browser next renders (a "compute" task), each observer      *)
(*    compares what is true for each of its targets with the value it      *)
(*    last computed, and queues an entry if they differ;                   *)
(*  - entries are delivered later, in order, also after unobserve          *)
(*    (a "deliver" task, one for each entry).                              *)
(***************************************************************************)
EXTENDS React, Naturals, Sequences, FiniteSets

CONSTANTS
    MaxEvents        \* scrolls, option changes and mounts the checker may use

EmptyFn == [x \in {} |-> 0]
Put(f, k, v) == (k :> v) @@ f

NoEl == "none"              \* no element
NoH == 0                    \* no handle (a function that was never made)
NoOwner == <<>>             \* no setRef
Und == "undefined"          \* a boolean that was never given, or "true", "false"
Str(b) == IF b THEN "true" ELSE "false"
NoIO == [io |-> 0, els |-> [e \in {"A", "B"} |-> <<>>], prev |-> [e \in {"A", "B"} |-> "unset"]]   \* no entry in observerMap
Els == {"A", "B"}
Ids == {1, 2}

\* observerMap, the callbacks (one per observe() call that has not been
\* undone), the entries the browser has queued, the refs of each hook instance,
\* and how many times each instance was told it is in view.
World0 ==
    [ vis   |-> [e \in Els |-> FALSE],
      map   |-> [i \in Ids |-> NoIO],   \* [io |-> number of the observer, els |-> [e |-> <<handles>>], prev |-> [e |-> last computed]]
      nio   |-> 0,
      ncb   |-> 0,
      cbs   |-> EmptyFn,                \* handle -> [self, el, id, once]
      q     |-> <<>>,
      ask   |-> FALSE,                  \* a compute task has to be started
      hk    |-> EmptyFn,                \* self -> refs of the hook; the model of the component says which
      calls |-> EmptyFn,                \* self -> what onChange was told, see Calls0
      n     |-> 0 ]

\* What onChange has been told, for each instance: how many times it was called with
\* true (counted up to 2), the last value, and whether it was ever called twice in a row
\* with the same value.
Calls0 == [t |-> 0, last |-> "none", dup |-> FALSE]
CallsOf(w, self) == IF self \in DOMAIN w.calls THEN w.calls[self] ELSE Calls0
Seen(w, self) == CallsOf(w, self).t
Told(w, self, v) ==
    LET c == CallsOf(w, self)
    IN [w EXCEPT !.calls = Put(@, self,
          [t |-> IF v /\ c.t < 2 THEN c.t + 1 ELSE c.t,
           last |-> Str(v),
           dup |-> c.dup \/ c.last = Str(v)])]

(***************************************************************************)
(* observe(element, callback, options): observe.ts:122-179                  *)
(***************************************************************************)
\* The handle of the callback is w.ncb + 1 afterwards.
Observe(w, el, id, rec) ==
    LET h == w.ncb + 1
        none == w.map[id].io = 0
        cur == IF none THEN [NoIO EXCEPT !.io = w.nio + 1]                 \* createObserver, :64-113
               ELSE w.map[id]
        new == cur.els[el] = <<>>                                   \* elements.has(element) is false
    IN [w EXCEPT !.ncb = h,
                 !.nio = IF none THEN @ + 1 ELSE @,
                 !.map[id] = [cur EXCEPT !.els[el] = Append(@, h),    \* :151-156
                                         !.prev[el] = IF new THEN "unset" ELSE @],
                 !.cbs = Put(@, h, rec),
                 \* observer.observe(element) (:157): a no-op if the element is a target already
                 !.ask = @ \/ new]

\* The function observe() returns (:159-178). Calling it twice does nothing the second time.
Unobserve(w, h) ==
    IF h = 0 \/ h \notin DOMAIN w.cbs THEN w
    ELSE LET c == w.cbs[h]
             inst == w.map[c.id]
             left == SelectSeq(inst.els[c.el], LAMBDA x : x # h)     \* :165
             inst2 == [inst EXCEPT !.els[c.el] = left]
             empty == \A e \in Els : inst2.els[e] = <<>>              \* :167-176
         IN [w EXCEPT !.cbs = [x \in DOMAIN @ \ {h} |-> @[x]],
                      !.map[c.id] = IF empty THEN NoIO ELSE inst2]

(***************************************************************************)
(* The page scrolls: the element is in view, or it is not. The observers    *)
(* find out when the browser next renders.                                  *)
(***************************************************************************)
Scroll(w, el) == [w EXCEPT !.vis[el] = ~@, !.ask = TRUE]

Pairs == <<<<1, "A">>, <<1, "B">>, <<2, "A">>, <<2, "B">>>>

RECURSIVE ComputeFrom(_, _)
\* For each observer and each of its targets, in order: queue an entry if the value changed.
ComputeFrom(w, ps) ==
    IF ps = <<>> THEN w
    ELSE LET id == Head(ps)[1]
             el == Head(ps)[2]
             inst == w.map[id]
             v == w.vis[el]
             todo == inst.io # 0 /\ inst.els[el] # <<>> /\ inst.prev[el] # Str(v)
         IN ComputeFrom(IF ~todo THEN w
                        ELSE [w EXCEPT !.map[id].prev[el] = Str(v),
                                       !.q = Append(@, [io |-> inst.io, id |-> id, el |-> el, vis |-> v])],
                        Tail(ps))

\* The tasks that deliver what Compute queued, one for each entry.
Compute(w) == ComputeFrom(w, Pairs)
EntryTasks(w, w2) == [i \in 1..(Len(w2.q) - Len(w.q)) |-> Task("deliver", 0)]

(***************************************************************************)
(* Delivery of the oldest entry: the callback of new IntersectionObserver   *)
(* (observe.ts:74-94). `Run(w, item, inView)` is what one callback does,    *)
(* and returns [w, ups].                                                    *)
(***************************************************************************)
RECURSIVE EachCb(_, _, _, _, _)
EachCb(Run(_, _, _), w, ups, items, inView) ==
    IF items = <<>> THEN [w |-> w, ups |-> ups]
    ELSE LET r == Run(w, Head(items), inView)
         IN EachCb(Run, r.w, ups \o r.ups, Tail(items), inView)

Deliver(w, Run(_, _, _)) ==
    LET e == Head(w.q)
        w1 == [w EXCEPT !.q = Tail(@)]
        inst == w1.map[e.id]
        \* The observer that queued the entry has to be the one in observerMap, or
        \* its own `elements` is empty by now.
        live == inst.io = e.io
        inView == e.vis
        \* [...elements.get(entry.target)]: a copy, so a callback that is
        \* removed by an earlier one still runs (:90).
        hs == IF live THEN inst.els[e.el] ELSE <<>>
        items == [i \in 1..Len(hs) |-> [h |-> hs[i], rec |-> w1.cbs[hs[i]]]]
    IN EachCb(Run, w1, <<>>, items, inView)

(***************************************************************************)
(* What every handler, effect and task returns: if observe or scrolling     *)
(* asked for it, a compute task starts.                                     *)
(***************************************************************************)
Finish(w, ups) ==
    Result([w EXCEPT !.ask = FALSE], ups, IF w.ask THEN <<Task("compute", 0)>> ELSE <<>>)

=============================================================================
