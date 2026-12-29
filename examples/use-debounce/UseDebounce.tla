---- MODULE UseDebounce ----
(***************************************************************************)
(* A component that debounces a save with use-debounce 10.1.3:            *)
(*                                                                         *)
(*   function Host() {                                                     *)
(*     const save = useDebouncedCallback(persist, WAIT,                    *)
(*                    { leading, trailing, maxWait, flushOnExit });        *)
(*     useEffect(() => { save('m'); }, []);      // if MountCall           *)
(*     return <>                                                           *)
(*       <button onClick={() => save('n')}>type</button>                   *)
(*       <button onClick={() => save.flush()}>flush</button>               *)
(*       <button onClick={() => save.cancel()}>cancel</button>             *)
(*     </>;                                                                *)
(*   }                                                                     *)
(*   function App() { // a button mounts and unmounts <Host/>              *)
(*                                                                         *)
(* The hook's refs are React.tla refs of the Host instance, so StrictMode   *)
(* keeps them and a new mount starts again. Timers are Tasks that may only  *)
(* finish once world.now >= due. world.invoked lists each run of persist.   *)
(***************************************************************************)
EXTENDS React, DebounceLib, FiniteSets

CONSTANTS MountCall, MaxTyped, MaxOps, MaxToggles, MaxNow

App == Element("App", NoProps)

World == [now |-> 1, invoked |-> <<>>, typed |-> 0, ops |-> 0, toggles |-> 0, hostOpen |-> FALSE]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.open THEN Element("Host", NoProps) ELSE Hole>>, <<>>,
                IF w.toggles < MaxToggles THEN {"toggle"} ELSE {})
    ELSE Output(<<>>,
                <<PassiveEffect("hook", <<>>)>> \o
                (IF MountCall THEN <<PassiveEffect("mountCall", <<>>)>> ELSE <<>>),
                (IF w.typed < MaxTyped THEN {"type"} ELSE {}) \union
                (IF w.ops < MaxOps THEN {"flush", "cancel"} ELSE {}))

Hooks(type, props) == IF type = "App" THEN [open |-> FALSE] ELSE [none |-> 0]

\* A handler stays on screen until React renders again, so each one checks its
\* own bound.

\* The refs a Host starts with.
Lib(ctx) == ReadRef(ctx, "lib", LibInit)

\* Applies what an operator returned: the invocations go to the world, the refs
\* are written, a started timer is a Task, a cleared one is cancelled.
Apply1(ctx, w, m, extraUpdates) ==
    LET w1 == [w EXCEPT !.invoked = @ \o [i \in 1..Len(m.inv) |->
                  [v |-> m.inv[i].v, at |-> m.inv[i].at, why |-> m.inv[i].why,
                   open |-> w.hostOpen]]]
        r == Result(w1, <<SetRef(ctx.self, "lib", m.lib)>> \o extraUpdates,
                    IF m.start THEN <<Task("timer", m.lib.timer)>> ELSE <<>>)
    IN IF m.clear # 0 THEN Cancel(r, {Task("timer", m.clear)}) ELSE r

Act(type, action, ctx, w) ==
    LET lib == Lib(ctx)
        t == w.now
    IN CASE action = <<"event", "toggle">> /\ w.toggles >= MaxToggles -> Nothing(w)
         [] action = <<"event", "type">> /\ w.typed >= MaxTyped -> Nothing(w)
         [] action[1] = "event" /\ action[2] \in {"flush", "cancel"} /\ w.ops >= MaxOps ->
              Nothing(w)
         [] action = <<"event", "toggle">> ->
              Result([w EXCEPT !.toggles = @ + 1, !.hostOpen = ~ctx.state.open],
                     <<Set(ctx.self, "open", ~ctx.state.open)>>, <<>>)
         \* useEffect(() => { mounted.current = true; return () => {...}; }, [])
         [] action = <<"setup", "hook">> -> Apply1(ctx, w, SetupM(lib), <<>>)
         [] action = <<"cleanup", "hook">> -> Apply1(ctx, w, CleanupM(lib, t), <<>>)
         \* useEffect(() => { save('m') }, [])
         [] action = <<"setup", "mountCall">> -> Apply1(ctx, w, CallM(lib, t, "m"), <<>>)
         [] action = <<"cleanup", "mountCall">> -> Nothing(w)
         [] action = <<"event", "type">> ->
              Apply1(ctx, [w EXCEPT !.typed = @ + 1], CallM(lib, t, "n"), <<>>)
         [] action = <<"event", "flush">> ->
              Apply1(ctx, [w EXCEPT !.ops = @ + 1], FlushM(lib, t, "flush"), <<>>)
         [] action = <<"event", "cancel">> ->
              Apply1(ctx, [w EXCEPT !.ops = @ + 1], CancelM(lib), <<>>)
         \* setTimeout(timerExpired, ...): it cannot run before it is due.
         [] action[1] = "task" ->
              IF t < lib.due THEN Result(w, <<>>, <<Task("timer", action[3])>>)
              ELSE Apply1(ctx, w, TimerM(lib, t), <<>>)

\* Time passes.
Clock(w) == IF w.now < MaxNow THEN {Nothing([w EXCEPT !.now = @ + 1])} ELSE {}

----------------------------------------------------------------------------
\* persist() is not run by a flush that React causes while the Host stays on
\* screen: only an unmount or flush() is allowed to skip the wait.
\* StrictMode's replay is not an exit.
NoFlushWhileMounted ==
    \A i \in 1..Len(world.invoked) :
        world.invoked[i].why = "exit" => ~world.invoked[i].open

\* When no timer is in flight, a mounted Host has no call waiting and
\* isPending() is false.
NothingStuck ==
    (Quiescent /\ tasks = <<>>) =>
        \A p \in Instances("Host") :
            LET self == [path |-> p, gen |-> tree[p].gen]
            IN self \in DOMAIN refs /\ "lib" \in DOMAIN refs[self] =>
                /\ refs[self]["lib"].timer = 0
                /\ refs[self]["lib"].args = <<>>

Small == Bounded(2, 3) /\ world.now <= MaxNow

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     libs |-> [p \in DOMAIN refs |-> refs[p]],
     world |-> world]
====
