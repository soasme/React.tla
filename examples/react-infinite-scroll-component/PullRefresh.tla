----------------------------- MODULE PullRefresh -----------------------------
(***************************************************************************)
(* Pull-to-refresh of <InfiniteScroll> in react-infinite-scroll-component   *)
(* 7.2.1: Effect 4 (src/index.tsx:263-352): native touch and mouse          *)
(* listeners that it adds to the scroll element and removes in its          *)
(* cleanup, the drag refs, and the state pullToRefreshThresholdBreached.    *)
(*                                                                         *)
(*   <InfiniteScroll pullDownToRefresh refreshFunction={reload}            *)
(*      pullDownToRefreshThreshold={100} height={400} ...>                 *)
(*                                                                         *)
(* Source: https://github.com/ankeetmaini/react-infinite-scroll-component/ *)
(* tree/v7.2.1 (8f5ee8c782e9542009c53d3cf09a4e548c4660d5). Line numbers in *)
(* comments are those of that tag. No code is copied.                      *)
(*                                                                         *)
(* The pointer is at height 0..3 (pixels, scaled: the threshold is 2). A   *)
(* mouse press starts a pull at 0. With `height`, the listeners are on the *)
(* scroll container, so a release outside it reaches no listener; without  *)
(* it they are on window. The setState updater of onEnd calls              *)
(* refreshFunction (:322-330); the model calls it where the updater sees   *)
(* the last queued value (bq). That the updater runs twice in StrictMode   *)
(* cannot be written down: Apply cannot touch the world.                   *)
(***************************************************************************)
EXTENDS React, Naturals, Sequences, FiniteSets

CONSTANTS
    MaxEvents,     \* presses, moves and releases the checker may use
    HasHeight,     \* the `height` prop is given: the listeners are on the container, not on window
    FixRetract     \* the breached flag is set again to FALSE when the pointer moves back above the threshold

Threshold == 2     \* pullDownToRefreshThreshold, in the scale of the pointer

App == Element("App", NoProps)

World ==
    [ listening |-> FALSE,    \* the six listeners are on the scroll element
      dragging  |-> FALSE,    \* draggingRef
      y         |-> 0,        \* currentYRef (the start is 0)
      down      |-> FALSE,    \* the mouse button is down, in the real world
      inside    |-> TRUE,     \* the pointer is over the scroll element
      bq        |-> FALSE,    \* the value of pullToRefreshThresholdBreached after the updates that are queued
      refreshes |-> 0,
      bad       |-> FALSE,    \* refreshFunction was called while the pull was shorter than the threshold
      me        |-> [path |-> <<>>, gen |-> 0],
      n         |-> 0 ]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("ptr", <<>>)>>, {})     \* deps: pullDownToRefresh, height, getScrollableNode

Hooks(type, props) == [breached |-> FALSE]

Updater(fn, value, arg) == IF fn = "end" THEN FALSE ELSE value

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "ptr">> ->
            Nothing([w EXCEPT !.listening = TRUE, !.me = ctx.self])     \* addEventListener x6, :332-337
      [] action = <<"cleanup", "ptr">> ->
            Nothing([w EXCEPT !.listening = FALSE])                      \* removeEventListener x6, :339-344
      [] OTHER -> Nothing(w)

Atom(self, v) == Set(self, "breached", v)

Outside(w) ==
    IF w.me.gen = 0 THEN {}
    ELSE
      \* mousedown (:276-296): the press is over the element; scrollTop is 0
      { Result([w EXCEPT !.down = TRUE, !.n = @ + 1,
                         !.dragging = IF w.listening /\ w.inside THEN TRUE ELSE @,
                         !.y = IF w.listening /\ w.inside THEN 0 ELSE @],
               <<>>, <<>>) : x \in IF ~w.down /\ w.inside /\ w.n < MaxEvents THEN {0} ELSE {} }
      \* mousemove (:298-320): to y, over the element
      \cup { LET w1 == [w EXCEPT !.y = y, !.n = @ + 1]
                 pastIt == y >= Threshold
             IN IF w.listening /\ w.inside /\ w.dragging
                THEN IF pastIt
                     THEN Result([w1 EXCEPT !.bq = TRUE], <<Atom(w.me, TRUE)>>, <<>>)        \* setPullToRefreshThresholdBreached(true), :311
                     ELSE IF FixRetract /\ w.bq
                          THEN Result([w1 EXCEPT !.bq = FALSE], <<Atom(w.me, FALSE)>>, <<>>)
                          ELSE Result(w1, <<>>, <<>>)
                ELSE Result([w EXCEPT !.n = @ + 1], <<>>, <<>>)
           : y \in IF w.n < MaxEvents THEN 0..3 ELSE {} }
      \* mouseup (:322-338) on the element
      \cup { Result([w EXCEPT !.down = FALSE, !.n = @ + 1,
                              !.dragging = IF w.listening THEN FALSE ELSE @,
                              !.bq = IF w.listening THEN FALSE ELSE @,
                              !.refreshes = IF w.listening /\ w.bq THEN @ + 1 ELSE @,
                              !.bad = @ \/ (w.listening /\ w.bq /\ w.y < Threshold)],   \* the updater calls refreshFunction when breached
                    IF w.listening THEN <<Update(w.me, "breached", "end", 0)>> ELSE <<>>, <<>>) :
               x \in IF w.down /\ w.inside /\ w.n < MaxEvents THEN {0} ELSE {} }
      \* the pointer leaves or enters the element
      \cup { Result([w EXCEPT !.inside = ~@, !.n = @ + 1], <<>>, <<>>) :
               x \in IF HasHeight /\ w.n < MaxEvents THEN {0} ELSE {} }
      \* mouseup outside the element: with `height` no listener sees it
      \cup { Result([w EXCEPT !.down = FALSE, !.n = @ + 1], <<>>, <<>>) :
               x \in IF HasHeight /\ w.down /\ ~w.inside /\ w.n < MaxEvents THEN {0} ELSE {} }

Quiet == Quiescent


\* "Release to refresh" is shown only while the pointer is held down past the threshold.
ReleaseTextIsTrue ==
    Quiescent => \A p \in Instances("App") :
        StateOf(p).breached => (world.dragging /\ world.y >= Threshold)

\* refreshFunction is called only when the pull ended past the threshold.
RefreshOnlyPastThreshold == ~world.bad

\* After the button is up, the next mouse move does not drag the list.
NoDragWithoutButton ==
    Quiescent => (~world.down => ~world.dragging)

Small == Bounded(1, 1)

Brief ==
    [breached |-> {tree[p].state.breached : p \in DOMAIN tree},
     w |-> world]
=============================================================================
