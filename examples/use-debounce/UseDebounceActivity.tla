---- MODULE UseDebounceActivity ----
(***************************************************************************)
(* use-debounce 10.1.3 under React 19's <Activity>:                        *)
(*                                                                         *)
(*   function Host() {                                                     *)
(*     const save = useDebouncedCallback(persist, WAIT, options);          *)
(*     return <button onClick={() => save('n')}>type</button>;             *)
(*   }                                                                     *)
(*   <Activity mode={visible ? 'visible' : 'hidden'}><Host/></Activity>    *)
(*                                                                         *)
(* React.tla does not model <Activity> (soasme/React.tla#32). This module   *)
(* writes it by hand: hiding runs the cleanups of Host's effects, showing   *)
(* runs their setups, and the instance and its refs stay. That is React's   *)
(* documented behaviour, confirmed on real React in repro/. The refs and    *)
(* the timer are in the world here, as this was written when an Env step    *)
(* could not reach React's refs, and the timer fires from Env once it is    *)
(* due.                                                                     *)
(***************************************************************************)
EXTENDS React, DebounceLib, FiniteSets

ASSUME ReactMajor = 19   \* React 18 has no public <Activity>
CONSTANTS MaxTyped, MaxHides, MaxNow

App == Element("Host", NoProps)

World == [now |-> 1, lib |-> LibInit, live |-> FALSE, invoked |-> <<>>,
          typed |-> 0, hides |-> 0, visible |-> TRUE]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("hook", <<>>)>>, {"type"})

Hooks(type, props) == [none |-> 0]

\* Writes what an operator returned into the world. `live` is whether a timer
\* is running: starting sets it, clearing resets it.
Put(w, m) ==
    [w EXCEPT !.lib = m.lib,
              !.invoked = @ \o m.inv,
              !.live = IF m.start THEN TRUE ELSE IF m.clear # 0 THEN FALSE ELSE @]

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "hook">> -> Nothing(Put(w, SetupM(w.lib)))
      [] action = <<"cleanup", "hook">> -> Nothing(Put(w, CleanupM(w.lib, w.now)))
      [] action = <<"event", "type">> ->
           IF w.visible /\ w.typed < MaxTyped
           THEN Nothing(Put([w EXCEPT !.typed = @ + 1], CallM(w.lib, w.now, "n")))
           ELSE Nothing(w)

\* The clock, the timer, and the Activity boundary.
Clock(w) ==
    {Nothing([w EXCEPT !.now = @ + 1]) : x \in IF w.now < MaxNow THEN {0} ELSE {}} \union
    \* setTimeout(timerExpired): the timer was set and is due
    {Nothing(Put([w EXCEPT !.live = FALSE], TimerM(w.lib, w.now))) :
        x \in IF w.live /\ w.now >= w.lib.due THEN {0} ELSE {}} \union
    \* <Activity mode="hidden">
    {Nothing(Put([w EXCEPT !.visible = FALSE, !.hides = @ + 1], CleanupM(w.lib, w.now))) :
        x \in IF w.visible /\ w.hides < MaxHides THEN {0} ELSE {}} \union
    \* <Activity mode="visible">
    {Nothing(Put([w EXCEPT !.visible = TRUE], SetupM(w.lib))) :
        x \in IF ~w.visible THEN {0} ELSE {}}

\* While Host is on screen, isPending() is true only if a timer is running,
\* and a call that is waiting has a timer that will run it.
NothingStuck ==
    (world.visible /\ world.lib.mounted) =>
        /\ (world.lib.timer # 0 => world.live)
        /\ (world.lib.args # <<>> => world.live)

Small == Bounded(2, 0) /\ world.now <= MaxNow

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree}, world |-> world]
====
