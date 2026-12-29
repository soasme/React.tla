------------------------------ MODULE OnScroll ------------------------------
(***************************************************************************)
(* The onScroll passthrough of <InfiniteScroll> in                         *)
(* react-infinite-scroll-component 7.2.1: Effect 3 (src/index.tsx:248-261). *)
(* The effect adds a scroll listener when onScroll is given. The listener   *)
(* does not call onScroll, it starts a timer for it; the cleanup removes    *)
(* the listener and leaves the timers.                                      *)
(*                                                                         *)
(*   <InfiniteScroll onScroll={log} height={400} ...>                      *)
(*                                                                         *)
(* Source: https://github.com/ankeetmaini/react-infinite-scroll-component/ *)
(* tree/v7.2.1 (8f5ee8c782e9542009c53d3cf09a4e548c4660d5). Line numbers in *)
(* comments are those of that tag. No code is copied.                      *)
(*                                                                         *)
(* The app can stop passing onScroll and can unmount the component. The    *)
(* user scrolls; a timer fires some time later.                            *)
(***************************************************************************)
EXTENDS React, Naturals, Sequences, FiniteSets

CONSTANTS
    MaxEvents,   \* scrolls, prop changes and unmounts
    FixTimer     \* the cleanup clears the timers it started

App == Element("App", NoProps)

\* timers: how many setTimeout(() => onScroll(e), 0) are pending, per the run of the effect that made them
World ==
    [ listening |-> 0,        \* the run of the effect whose listener is on the element (0: none)
      run       |-> 0,        \* runs of the effect so far
      timers    |-> {},       \* runs of the effect that have a pending timer (a set is enough: one scroll each)
      mounted   |-> FALSE,
      offered   |-> FALSE,    \* the app passes onScroll right now (props of the last commit)
      afterUnmount |-> FALSE, \* onScroll was called after the component unmounted
      afterOff  |-> FALSE,    \* onScroll was called after the app stopped passing it
      calls     |-> 0,
      n         |-> 0 ]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.open THEN Element("Scroller", [on |-> state.on]) ELSE Hole>>, <<>>,
                IF w.n < MaxEvents THEN {"unmount", "toggle"} ELSE {})
    ELSE Output(<<>>,
                <<PassiveEffect("mount", <<>>),               \* lifetime of the component
                  PassiveEffect("scroll", <<props.on>>)>>,     \* Effect 3, deps [onScroll, height, getScrollableNode]
                {})

Hooks(type, props) ==
    IF type = "App" THEN [open |-> TRUE, on |-> TRUE] ELSE [x |-> 0]

\* The run number is kept by the world: the effect's setup says which one it is.
Act(type, action, ctx, w) ==
    IF type = "App"
    THEN IF w.n >= MaxEvents THEN Nothing(w)          \* the render that hides the buttons may not have happened yet
         ELSE CASE action = <<"event", "unmount">> ->
                Result([w EXCEPT !.n = @ + 1], <<Set(ctx.self, "open", FALSE)>>, <<>>)
           [] action = <<"event", "toggle">> ->
                Result([w EXCEPT !.n = @ + 1], <<Set(ctx.self, "on", ~ctx.state.on)>>, <<>>)
           [] OTHER -> Nothing(w)
    ELSE CASE action = <<"setup", "mount">> -> Nothing([w EXCEPT !.mounted = TRUE])
           [] action = <<"cleanup", "mount">> -> Nothing([w EXCEPT !.mounted = FALSE])
           [] action = <<"setup", "scroll">> ->
                IF ~ctx.props.on THEN Nothing([w EXCEPT !.offered = FALSE])         \* if (!onScroll) return, :249
                ELSE Nothing([w EXCEPT !.run = @ + 1, !.listening = @ + 1, !.offered = TRUE])   \* addEventListener, :258
           [] action = <<"cleanup", "scroll">> ->
                Nothing([w EXCEPT !.listening = 0,                                    \* removeEventListener, :259-260
                                  !.timers = IF FixTimer THEN {r \in @ : r # w.listening} ELSE @])
           [] OTHER -> Nothing(w)

Outside(w) ==
      \* a scroll event: the listener starts a timer
      { Result([w EXCEPT !.timers = @ \cup {w.listening}, !.n = @ + 1], <<>>, <<>>) :
          x \in IF w.listening # 0 /\ w.n < MaxEvents THEN {0} ELSE {} }
      \* the timer fires: onScroll(e) of that run
      \cup { Result([w EXCEPT !.timers = @ \ {r}, !.calls = @ + 1,
                              !.afterUnmount = @ \/ ~w.mounted,
                              !.afterOff = @ \/ (w.mounted /\ ~w.offered)], <<>>, <<>>) :
               r \in w.timers }

NoCallAfterUnmount == ~world.afterUnmount
NoCallAfterOff == ~world.afterOff

Small == Bounded(1, 1)

Brief == [w |-> world]
=============================================================================
